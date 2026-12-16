import FormEngine
import Foundation

/// Meters: x is where the athlete faces, y is up from the floor, z is to the athlete's right.
struct Vector3: Equatable, Sendable {
    var x = 0.0, y = 0.0, z = 0.0

    static func + (a: Self, b: Self) -> Self { .init(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
    static func - (a: Self, b: Self) -> Self { .init(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z) }
    static func * (a: Self, k: Double) -> Self { .init(x: a.x * k, y: a.y * k, z: a.z * k) }
    func dot(_ b: Self) -> Double { x * b.x + y * b.y + z * b.z }
    var length: Double { dot(self).squareRoot() }
    var unit: Self { self * (1 / max(length, 1e-9)) }
}

/// Body proportions. They vary between subjects around average adult proportions.
struct BodyShape: Sendable {
    let torso, thigh, shin, upperArm, forearm, neck, head, shoulderWidth, hipWidth: Double
    static let ankleHeight = 0.08

    init(using random: inout SeededGenerator) {
        let height = random.number(1.5...1.98)
        func part(_ share: Double, _ spread: Double = 0.09) -> Double {
            height * share * random.number((1 - spread)...(1 + spread))
        }
        torso = part(0.29)
        thigh = part(0.245)
        shin = part(0.235)
        upperArm = part(0.175)
        forearm = part(0.15)
        neck = part(0.03, 0.3)
        head = part(0.1)
        shoulderWidth = part(0.21, 0.15)
        hipWidth = part(0.115, 0.2)
    }

    var leg: Double { thigh + shin }
    var arm: Double { upperArm + forearm }
}

/// A body at one moment, described the way movements are: where the pelvis and the feet are, how
/// the torso leans and where the hands go. Knees and elbows follow from the segment lengths.
struct BodyPosture {
    enum Arm {
        /// The hand goes to this point; the elbow bends towards `pole`.
        case reach(Vector3, pole: Vector3)
        /// Degrees: 0 hangs down, 90 points forward / sideways; `bend` folds the elbow.
        case angles(raise: Double, side: Double, bend: Double)
    }

    var pelvis: Vector3
    /// Degrees from the vertical, forward positive; about 80 in a push-up.
    var lean = 0.0
    /// Degrees of sideways bend, to the right positive.
    var sideBend = 0.0
    var leftAnkle: Vector3
    var rightAnkle: Vector3
    /// Where the knees point.
    var leftKneePole = Vector3(x: 1)
    var rightKneePole = Vector3(x: 1)
    var leftArm = Arm.angles(raise: 5, side: 6, bend: 12)
    var rightArm = Arm.angles(raise: 5, side: 6, bend: 12)

    func joints(of shape: BodyShape) -> [Joint: Vector3] {
        let lean = lean * .pi / 180, bend = sideBend * .pi / 180
        let up = Vector3(x: sin(lean) * cos(bend), y: cos(lean) * cos(bend), z: sin(bend))
        // Forward of the chest: perpendicular to the spine.
        let front = Vector3(x: cos(lean), y: -sin(lean))
        let across = Vector3(y: -sin(bend), z: cos(bend))
        let chest = pelvis + up * shape.torso
        let neck = chest + up * shape.neck
        let face = neck + up * (shape.head * 0.6)

        var joints: [Joint: Vector3] = [
            .root: pelvis, .neck: neck,
            .nose: face + front * (shape.head * 0.6),
            .leftEye: face + front * (shape.head * 0.5) + up * 0.03 - across * 0.03,
            .rightEye: face + front * (shape.head * 0.5) + up * 0.03 + across * 0.03,
            .leftEar: face + up * 0.01 - across * 0.075,
            .rightEar: face + up * 0.01 + across * 0.075,
        ]
        func limbs(
            _ sign: Double, shoulder: Joint, elbow: Joint, wrist: Joint, arm: Arm,
            hip: Joint, knee: Joint, ankle: Joint, foot: Vector3, kneePole: Vector3
        ) {
            let shoulderPoint = chest + across * (sign * shape.shoulderWidth / 2)
            joints[shoulder] = shoulderPoint
            switch arm {
            case .reach(let target, let pole):
                let (middle, end) = Self.limb(
                    from: shoulderPoint, to: target, first: shape.upperArm, second: shape.forearm, pole: pole
                )
                joints[elbow] = middle
                joints[wrist] = end
            case .angles(let raise, let side, let bend):
                func direction(_ raise: Double) -> Vector3 {
                    let raise = raise * .pi / 180, side = side * .pi / 180
                    return (up * (-cos(raise) * cos(side)) + front * (sin(raise) * cos(side)) + across * (sign * sin(side))).unit
                }
                let middle = shoulderPoint + direction(raise) * shape.upperArm
                joints[elbow] = middle
                joints[wrist] = middle + direction(raise + bend) * shape.forearm
            }
            let hipPoint = pelvis + Vector3(z: sign * shape.hipWidth / 2)
            joints[hip] = hipPoint
            let (middle, end) = Self.limb(from: hipPoint, to: foot, first: shape.thigh, second: shape.shin, pole: kneePole)
            joints[knee] = middle
            joints[ankle] = end
        }
        limbs(
            -1, shoulder: .leftShoulder, elbow: .leftElbow, wrist: .leftWrist, arm: leftArm,
            hip: .leftHip, knee: .leftKnee, ankle: .leftAnkle, foot: leftAnkle, kneePole: leftKneePole
        )
        limbs(
            1, shoulder: .rightShoulder, elbow: .rightElbow, wrist: .rightWrist, arm: rightArm,
            hip: .rightHip, knee: .rightKnee, ankle: .rightAnkle, foot: rightAnkle, kneePole: rightKneePole
        )
        return joints
    }

    /// The middle and the end of a two-segment limb. A target out of reach is approached as far
    /// as the limb allows.
    static func limb(from start: Vector3, to target: Vector3, first: Double, second: Double, pole: Vector3) -> (Vector3, Vector3) {
        let offset = target - start
        let direction = offset.unit
        let distance = min(max(offset.length, abs(first - second) + 0.01), (first + second) * 0.999)
        let along = (first * first - second * second + distance * distance) / (2 * distance)
        let aside = max(first * first - along * along, 0).squareRoot()
        let bend = (pole - direction * pole.dot(direction)).unit
        return (start + direction * along + bend * aside, start + direction * distance)
    }
}
