import FormEngine
import Foundation

/// Turns a window of poses into the numbers the model is trained on.
///
/// The trainer and the app share this code, so both always compute the same features. They don't
/// depend on where the athlete stands, how large they are in the picture or which side faces the
/// camera: lengths are in units of body size, and left and right are combined symmetrically.
public struct PoseWindowFeatures: Equatable, Sendable {
    /// Length of the window in seconds: most of a repetition even at a slow pace.
    public static let windowDuration: TimeInterval = 3
    /// Stands for a value that could not be measured. Outside the range of every feature.
    public static let missing = -10.0

    /// Feature names in the order of `values`; the model's input columns.
    public static let names: [String] = Signal.allCases.flatMap { signal in
        ["low", "mid", "high"].map { "\(signal.rawValue)_\($0)" }
    } + ["hipTravel", "shoulderTravel", "wristMotion", "ankleMotion"]

    public let values: [Double]

    /// Quantities measured in every frame, then summarized over the window.
    private enum Signal: String, CaseIterable {
        /// Degrees between the torso and the vertical; over 90 when the shoulders are below the hips.
        case torsoTilt
        case straighterKnee, bentKnee, kneeDifference
        case elbow
        case hipAngle
        case ankleGap, kneeHeightDifference
        case hipHeight, shoulderHeight, wristHeight
        case wristToShoulder
    }

    private static let minimumFrames = 12
    /// Share of the frames in which a quantity must be measurable to be summarized.
    private static let minimumCoverage = 0.3

    /// - Returns: `nil` if the torso is visible in too few frames.
    public init?(_ frames: [PoseFrame], aspectRatio: Double) {
        let bodies = frames.compactMap { Body($0, aspectRatio: aspectRatio) }
        guard bodies.count >= Self.minimumFrames, Double(bodies.count) >= Double(frames.count) * 0.5 else { return nil }

        // One size for the whole window: the apparent torso shrinks when it leans to the camera.
        let sizes = bodies.map(\.size).sorted()
        let size = sizes[sizes.count * 9 / 10]
        guard size > 0.02 else { return nil }

        let needed = max(3, Int(Double(bodies.count) * Self.minimumCoverage))
        var values: [Double] = []
        for signal in Signal.allCases {
            let samples = bodies.compactMap { $0.value(of: signal, size: size) }.sorted()
            guard samples.count >= needed else {
                values += [Self.missing, Self.missing, Self.missing]
                continue
            }
            values += [0.1, 0.5, 0.9].map { samples[Int((Double(samples.count - 1) * $0).rounded())] }
        }

        func spread(_ points: [Vector]) -> Double {
            guard points.count >= needed else { return Self.missing }
            func range(_ numbers: [Double]) -> Double {
                let sorted = numbers.sorted()
                let last = Double(sorted.count - 1)
                return sorted[Int((last * 0.95).rounded())] - sorted[Int((last * 0.05).rounded())]
            }
            return hypot(range(points.map(\.x)), range(points.map(\.y))) / size
        }
        // Walking moves the whole body sideways; the exercises keep the feet or the hands in place.
        values.append(spread(bodies.map(\.hip)))
        values.append(spread(bodies.map(\.shoulder)))
        values.append(spread(bodies.compactMap(\.wrist)))
        values.append(spread(bodies.compactMap(\.ankle)))
        self.values = values
    }

    /// One frame in image heights, y down.
    private struct Body {
        let shoulder: Vector
        let hip: Vector
        let ankle: Vector?
        let wrist: Vector?
        let knees: [Double]
        let elbows: [Double]
        let hipAngles: [Double]
        let ankleGap: Double?
        let kneeGap: Double?
        let size: Double

        init?(_ frame: PoseFrame, aspectRatio: Double) {
            func point(_ joint: Joint) -> Vector? {
                frame.point(joint).map { Vector(x: $0.x * aspectRatio, y: $0.y) }
            }
            func middle(_ a: Joint, _ b: Joint) -> Vector? {
                switch (point(a), point(b)) {
                case let (a?, b?): Vector(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                case let (a, b): a ?? b
                }
            }
            func angle(_ a: Joint, _ vertex: Joint, _ b: Joint) -> Double? {
                guard let a = frame.point(a), let v = frame.point(vertex), let b = frame.point(b) else { return nil }
                return Geometry.angle(a, vertex: v, b, aspectRatio: aspectRatio)
            }
            guard let shoulder = middle(.leftShoulder, .rightShoulder) ?? point(.neck),
                  let hip = middle(.leftHip, .rightHip) ?? point(.root)
            else { return nil }
            self.shoulder = shoulder
            self.hip = hip
            ankle = middle(.leftAnkle, .rightAnkle)
            wrist = middle(.leftWrist, .rightWrist)
            knees = [angle(.leftHip, .leftKnee, .leftAnkle), angle(.rightHip, .rightKnee, .rightAnkle)].compactMap(\.self)
            elbows = [
                angle(.leftShoulder, .leftElbow, .leftWrist), angle(.rightShoulder, .rightElbow, .rightWrist),
            ].compactMap(\.self)
            hipAngles = [angle(.leftShoulder, .leftHip, .leftKnee), angle(.rightShoulder, .rightHip, .rightKnee)].compactMap(\.self)
            ankleGap = point(.leftAnkle).flatMap { left in point(.rightAnkle).map { $0.distance(to: left) } }
            kneeGap = point(.leftKnee).flatMap { left in point(.rightKnee).map { abs($0.y - left.y) } }

            // The torso and one leg, whichever side is seen longer.
            func length(_ a: Joint, _ b: Joint) -> Double? {
                point(a).flatMap { a in point(b).map { a.distance(to: $0) } }
            }
            let thigh = max(length(.leftHip, .leftKnee) ?? 0, length(.rightHip, .rightKnee) ?? 0)
            let shin = max(length(.leftKnee, .leftAnkle) ?? 0, length(.rightKnee, .rightAnkle) ?? 0)
            let torso = shoulder.distance(to: hip)
            // Hidden legs are as long as 1.6 torsos on average.
            size = thigh > 0 && shin > 0 ? torso + thigh + shin : torso * 2.6
        }

        func value(of signal: Signal, size: Double) -> Double? {
            switch signal {
            case .torsoTilt: Geometry.degrees(atan2(abs(shoulder.x - hip.x), hip.y - shoulder.y))
            case .straighterKnee: knees.max()
            case .bentKnee: knees.min()
            case .kneeDifference: knees.count == 2 ? abs(knees[0] - knees[1]) : nil
            case .elbow: elbows.isEmpty ? nil : elbows.reduce(0, +) / Double(elbows.count)
            case .hipAngle: hipAngles.isEmpty ? nil : hipAngles.reduce(0, +) / Double(hipAngles.count)
            case .ankleGap: ankleGap.map { $0 / size }
            case .kneeHeightDifference: kneeGap.map { $0 / size }
            case .hipHeight: ankle.map { ($0.y - hip.y) / size }
            case .shoulderHeight: ankle.map { ($0.y - shoulder.y) / size }
            case .wristHeight: wrist.flatMap { wrist in ankle.map { ($0.y - wrist.y) / size } }
            case .wristToShoulder: wrist.map { $0.distance(to: shoulder) / size }
            }
        }
    }
}

private struct Vector {
    var x: Double
    var y: Double

    func distance(to other: Vector) -> Double { hypot(x - other.x, y - other.y) }
}
