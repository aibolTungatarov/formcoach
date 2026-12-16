import FormEngine
import Foundation

/// A phone filming the athlete, and the mistakes of a pose detector looking at the picture.
struct SyntheticCamera: Sendable {
    /// How difficult the recordings are.
    enum Difficulty: Sendable {
        /// What the model is trained for: the camera roughly at the side, as the app asks.
        case normal
        /// Steeper angles, more noise and more hidden joints than in training.
        case hard
    }

    let aspectRatio: Double
    let framesPerSecond: Double
    private let eye: Vector3
    private let right: Vector3, up: Vector3, forward: Vector3
    private let focal: Double
    private let center: (x: Double, y: Double)
    private let isMirrored: Bool

    private let jitter: Double
    private let missRate: Double
    private let farSideConfidence: Double
    private let outlierRate: Double
    private let swapRate: Double
    /// Joints that are never found, e.g. behind furniture or in loose clothes.
    private let hidden: Set<Joint>

    /// - Parameter samples: Bodies from the whole recording, which the picture has to hold.
    init(filming samples: [[Joint: Vector3]], difficulty: Difficulty, using random: inout SeededGenerator) {
        let isHard = difficulty == .hard
        aspectRatio = [9.0 / 16, 9.0 / 16, 3.0 / 4, 16.0 / 9].randomElement(using: &random)!
        framesPerSecond = [12, 15, 24, 30].randomElement(using: &random)!

        let points = samples.flatMap(\.values)
        let low = Vector3(x: points.map(\.x).min()!, y: points.map(\.y).min()!, z: points.map(\.z).min()!)
        let high = Vector3(x: points.map(\.x).max()!, y: points.map(\.y).max()!, z: points.map(\.z).max()!)
        let target = (low + high) * 0.5

        // 0 looks exactly from the side. Either side can face the camera.
        let offSide = isHard ? random.number(35...75) : random.number(0...45)
        let azimuth = (90 * (random.chance(0.5) ? 1 : -1) + offSide * (random.chance(0.5) ? 1 : -1)) * Double.pi / 180
        let distance = random.number(1.8...4.5)
        let height = isHard ? random.number(0.05...2) : random.number(0.15...1.4)
        eye = Vector3(x: target.x + cos(azimuth) * distance, y: height, z: target.z + sin(azimuth) * distance)
        forward = (target - eye).unit
        let level = Vector3(x: -forward.z, z: forward.x).unit
        let upright = Vector3(
            x: level.y * forward.z - level.z * forward.y,
            y: level.z * forward.x - level.x * forward.z,
            z: level.x * forward.y - level.y * forward.x
        )
        let roll = random.noise() * (isHard ? 6 : 2.5) * .pi / 180
        right = level * cos(roll) + upright * sin(roll)
        up = upright * cos(roll) - level * sin(roll)

        // The athlete fills the picture as far as they keep to it.
        var width = 0.0, tall = 0.0
        for point in points {
            let ray = point - eye
            let depth = max(ray.dot(forward), 0.3)
            width = max(width, abs(ray.dot(right) / depth) * 2)
            tall = max(tall, abs(ray.dot(up) / depth) * 2)
        }
        let fill = isHard ? random.number(0.4...1.1) : random.number(0.45...0.95)
        focal = fill * min(aspectRatio / max(width, 1e-6), 1 / max(tall, 1e-6))
        center = (0.5 + random.noise() * 0.03, 0.5 + random.noise() * 0.03)
        isMirrored = random.chance(0.5)

        jitter = isHard ? random.number(0.006...0.02) : random.number(0.001...0.009)
        missRate = isHard ? random.number(0.05...0.3) : random.number(0...0.1)
        farSideConfidence = random.number(0.1...0.85)
        outlierRate = isHard ? 0.02 : random.number(0...0.006)
        swapRate = isHard ? 0.06 : random.number(0...0.02)
        var hidden: Set<Joint> = []
        if random.chance(isHard ? 0.4 : 0.12) {
            let groups: [Set<Joint>] = [
                [.leftWrist, .leftElbow], [.rightWrist, .rightElbow], [.leftAnkle], [.rightAnkle],
                [.leftKnee, .leftAnkle], [.rightKnee, .rightAnkle], [.nose, .leftEye, .rightEye, .leftEar, .rightEar],
            ]
            hidden = groups.randomElement(using: &random)!
        }
        self.hidden = hidden
    }

    func frame(of body: [Joint: Vector3], at time: TimeInterval, using random: inout SeededGenerator) -> PoseFrame {
        var body = body
        if random.chance(swapRate) { body = Self.swappingLegs(body) }
        var joints: [Joint: JointPoint] = [:]
        for joint in Joint.allCases {
            guard let point = body[joint], !hidden.contains(joint), !random.chance(missRate) else { continue }
            let ray = point - eye
            let depth = ray.dot(forward)
            guard depth > 0.1 else { continue }
            // The errors grow with the size of the body in the picture.
            let error = random.chance(outlierRate) ? 0.12 : jitter
            let x = focal * ray.dot(right) / depth + random.noise() * error * 0.8
            let y = focal * ray.dot(up) / depth + random.noise() * error * 0.8
            var location = Point2D(x: center.x + x / aspectRatio, y: center.y - y)
            if isMirrored { location.x = 1 - location.x }
            guard (0...1).contains(location.x), (0...1).contains(location.y) else { continue }

            var confidence = random.number(0.6...0.95)
            if let twin = joint.twin.flatMap({ body[$0] }), (point - twin).dot(forward) > 0.08 {
                // Covered by the near side of the body.
                confidence = min(confidence, farSideConfidence + random.noise() * 0.12)
            }
            joints[joint] = JointPoint(location: location, confidence: min(max(confidence, 0), 1))
        }
        return PoseFrame(timestamp: time, joints: joints)
    }

    /// Detectors mix up the legs when they cross or overlap.
    private static func swappingLegs(_ body: [Joint: Vector3]) -> [Joint: Vector3] {
        var body = body
        for (left, right) in [(Joint.leftKnee, Joint.rightKnee), (.leftAnkle, .rightAnkle)] {
            (body[left], body[right]) = (body[right], body[left])
        }
        return body
    }
}

extension Joint {
    /// The same joint on the other side of the body.
    fileprivate var twin: Joint? {
        switch self {
        case .nose, .neck, .root: nil
        case .leftEye: .rightEye
        case .rightEye: .leftEye
        case .leftEar: .rightEar
        case .rightEar: .leftEar
        case .leftShoulder: .rightShoulder
        case .rightShoulder: .leftShoulder
        case .leftElbow: .rightElbow
        case .rightElbow: .leftElbow
        case .leftWrist: .rightWrist
        case .rightWrist: .leftWrist
        case .leftHip: .rightHip
        case .rightHip: .leftHip
        case .leftKnee: .rightKnee
        case .rightKnee: .leftKnee
        case .leftAnkle: .rightAnkle
        case .rightAnkle: .leftAnkle
        }
    }
}
