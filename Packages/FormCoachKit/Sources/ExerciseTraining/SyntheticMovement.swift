import ExerciseML
import FormEngine
import Foundation

/// A movement with its personal style: a posture for every moment.
struct SyntheticMovement: Sendable {
    let label: ExerciseLabel
    let name: String
    let posture: @Sendable (TimeInterval) -> BodyPosture

    static let otherKinds = [
        "standing", "idleArms", "walkingInPlace", "walkingAcross", "highKnees", "jumpingJacks", "toeTouch", "sitting",
        "sideBends", "armRaises", "plank", "lying", "splitStance", "gettingDown", "squatHold", "calfRaises",
    ]

    static func make(_ label: ExerciseLabel, shape: BodyShape, kind: String? = nil, using random: inout SeededGenerator) -> Self {
        switch label {
        case .squat: squat(shape, &random)
        case .pushUp: pushUp(shape, &random)
        case .lunge: lunge(shape, &random)
        case .other: other(kind ?? otherKinds.randomElement(using: &random)!, shape, &random)
        }
    }

    // MARK: - Pace

    /// Depth 0...1 over time: lowering, a pause at the bottom, rising, a pause at the top.
    private struct Pace: Sendable {
        let down, bottom, up, top, offset: Double
        /// Every repetition differs a little from the others.
        let depths: [Double]

        init(_ random: inout SeededGenerator, depth: ClosedRange<Double>) {
            let seconds = random.number(1.4...4.2)
            let split = random.number(0.4...0.6)
            let pauses = random.chance(0.5) ? random.number(0...0.25) : 0
            down = seconds * (1 - pauses) * split
            up = seconds * (1 - pauses) * (1 - split)
            bottom = seconds * pauses * 0.5
            top = seconds * pauses * 0.5
            offset = random.number(0...seconds)
            depths = (0..<8).map { _ in random.number(depth) }
        }

        var period: Double { down + bottom + up + top }
        func repetition(at time: Double) -> Int { Int((time + offset) / period) }

        func phase(at time: Double) -> Double {
            let t = (time + offset).truncatingRemainder(dividingBy: period)
            func smooth(_ x: Double) -> Double { (1 - cos(.pi * min(max(x, 0), 1))) / 2 }
            if t < down { return smooth(t / down) }
            if t < down + bottom { return 1 }
            if t < down + bottom + up { return 1 - smooth((t - down - bottom) / up) }
            return 0
        }

        func depth(at time: Double) -> Double { phase(at: time) * depths[repetition(at: time) % depths.count] }
    }

    // MARK: - Exercises

    private static func squat(_ shape: BodyShape, _ random: inout SeededGenerator) -> Self {
        let pace = Pace(&random, depth: 0.55...1)
        let stance = random.number(0.12...0.3)
        let toes = random.number(0...0.6)
        let shinTilt = random.number(15...38), thighTilt = random.number(75...108)
        let topLean = random.number(0...8), bottomLean = random.number(18...55)
        let caveIn = random.chance(0.2) ? random.number(0.2...0.7) : 0
        let arms = Int.random(in: 0..<4, using: &random)
        let reach = random.number(60...100)
        return Self(label: .squat, name: "squat") { time in
            let d = pace.depth(at: time)
            let shin = shinTilt * d * .pi / 180, thigh = thighTilt * d * .pi / 180
            var body = BodyPosture(
                pelvis: Vector3(
                    x: shape.shin * sin(shin) - shape.thigh * sin(thigh),
                    y: BodyShape.ankleHeight + shape.shin * cos(shin) + shape.thigh * cos(thigh)
                ),
                lean: topLean + (bottomLean - topLean) * d,
                leftAnkle: Vector3(y: BodyShape.ankleHeight, z: -stance),
                rightAnkle: Vector3(y: BodyShape.ankleHeight, z: stance)
            )
            let out = toes - caveIn * d * 1.5
            body.leftKneePole = Vector3(x: 1, z: -out)
            body.rightKneePole = Vector3(x: 1, z: out)
            let arm: BodyPosture.Arm = switch arms {
            case 0: .angles(raise: 10 + reach * d, side: 4, bend: 10) // forward for balance
            case 1: .angles(raise: 45, side: 10, bend: 125) // at the chest
            case 2: .angles(raise: 5 + 12 * d, side: 5, bend: 10) // along the body
            default: .angles(raise: 95, side: 35, bend: 130) // behind the head
            }
            body.leftArm = arm
            body.rightArm = arm
            return body
        }
    }

    private static func pushUp(_ shape: BodyShape, _ random: inout SeededGenerator) -> Self {
        let pace = Pace(&random, depth: 0.55...1)
        return plankBased(shape, &random, label: .pushUp, name: "pushUp", depth: pace.depth(at:))
    }

    /// A straight-arm support that bends the arms by `depth`.
    private static func plankBased(
        _ shape: BodyShape, _ random: inout SeededGenerator, label: ExerciseLabel, name: String,
        depth: @escaping @Sendable (TimeInterval) -> Double
    ) -> Self {
        let feet = random.number(0...0.15)
        let hands = shape.shoulderWidth / 2 + random.number(0...0.2)
        let handOffset = random.number(-0.05...0.12)
        let flare = random.number(0.2...1.5)
        let bottomHeight = random.number(0.12...0.22)
        // Positive sags, negative pikes.
        let hips = random.chance(0.3) ? random.number(-0.12...0.14) : random.number(-0.03...0.03)
        let hipsFollowDepth = random.chance(0.5)
        let ankle = Vector3(y: 0.1)
        let body = shape.leg + shape.torso
        let topHeight = shape.arm * random.number(0.93...0.99)
        let topPitch = asin(min(0.9, (topHeight - ankle.y) / body))
        let wristX = cos(topPitch) * body + handOffset
        return Self(label: label, name: name) { time in
            let d = depth(time)
            let height = topHeight + (bottomHeight - topHeight) * d
            let pitch = asin(min(0.9, max(0, (height - ankle.y) / body)))
            let shoulder = ankle + Vector3(x: cos(pitch), y: sin(pitch)) * body
            let drop = hips * (hipsFollowDepth ? d : 1)
            let pelvis = ankle + Vector3(x: cos(pitch), y: sin(pitch)) * (shape.leg * 0.995) - Vector3(y: drop)
            let spine = shoulder - pelvis
            var posture = BodyPosture(
                pelvis: pelvis,
                lean: atan2(spine.x, spine.y) * 180 / .pi,
                leftAnkle: ankle - Vector3(z: feet + 0.03),
                rightAnkle: ankle + Vector3(z: feet + 0.03)
            )
            posture.leftKneePole = Vector3(y: -1)
            posture.rightKneePole = Vector3(y: -1)
            posture.leftArm = .reach(Vector3(x: wristX, y: 0.03, z: -hands), pole: Vector3(x: -1, y: 0.2, z: -flare))
            posture.rightArm = .reach(Vector3(x: wristX, y: 0.03, z: hands), pole: Vector3(x: -1, y: 0.2, z: flare))
            return posture
        }
    }

    private static func lunge(_ shape: BodyShape, _ random: inout SeededGenerator) -> Self {
        let pace = Pace(&random, depth: 0.6...1)
        /// The feet stay apart, or every repetition steps out from standing.
        let steps = random.chance(0.6)
        let alternates = steps && random.chance(0.6)
        let backward = random.chance(0.4)
        let rightFirst = random.chance(0.5)
        let stance = shape.leg * random.number(0.75...1.15)
        let width = random.number(0.05...0.14)
        let lean = random.number(0...14), extraLean = random.chance(0.2) ? random.number(10...35) : 0
        let kneeGap = random.number(0.04...0.16)
        let arms = Int.random(in: 0..<3, using: &random)
        return Self(label: .lunge, name: steps ? "steppingLunge" : "splitLunge") { time in
            let d = pace.depth(at: time), phase = pace.phase(at: time)
            // The step is done before the body sinks.
            let apart = steps ? min(1, phase * 1.8) : 1
            let gap = stance * apart
            let lift = steps ? 0.1 * sin(.pi * apart) : 0
            let h = BodyShape.ankleHeight
            let rear = backward ? -gap : 0
            let front = Vector3(x: rear + gap, y: h + (backward ? 0 : lift))
            let back = Vector3(x: rear, y: h + 0.08 * d * apart + (backward ? lift : 0))
            let pelvisX = (front.x + back.x) / 2 + 0.02 * d
            // As high as both legs reach; at the bottom the back knee is near the floor.
            let reach = (shape.leg * shape.leg * 0.985 - gap * gap / 4).squareRoot()
            let bottom = kneeGap + shape.thigh * 0.95
            var body = BodyPosture(
                pelvis: Vector3(x: pelvisX, y: h + reach + (bottom - h - reach) * d * apart),
                lean: lean * (0.3 + 0.7 * d) + extraLean * d,
                leftAnkle: back, rightAnkle: front
            )
            let rightInFront = alternates ? (pace.repetition(at: time) % 2 == 0) == rightFirst : rightFirst
            if !rightInFront { swap(&body.leftAnkle, &body.rightAnkle) }
            body.leftAnkle.z = -width
            body.rightAnkle.z = width
            let arm: BodyPosture.Arm = switch arms {
            case 0: .angles(raise: -35, side: 25, bend: 95) // on the hips
            case 1: .angles(raise: 8, side: 6, bend: 12)
            default: .angles(raise: 45, side: 8, bend: 120)
            }
            body.leftArm = arm
            body.rightArm = arm
            return body
        }
    }

    // MARK: - Everything else

    private static func standing(_ shape: BodyShape, stance: Double = 0.12) -> BodyPosture {
        BodyPosture(
            pelvis: Vector3(y: BodyShape.ankleHeight + shape.leg * 0.993),
            lean: 3,
            leftAnkle: Vector3(y: BodyShape.ankleHeight, z: -stance),
            rightAnkle: Vector3(y: BodyShape.ankleHeight, z: stance)
        )
    }

    private static func other(_ kind: String, _ shape: BodyShape, _ random: inout SeededGenerator) -> Self {
        let pace = Pace(&random, depth: 0.5...1)
        let stance = random.number(0.07...0.25)
        let amount = random.number(0.4...1)
        let speed = random.number(0.5...1.6)
        let start = random.number(0...10)
        let secondSpeed = random.number(0.2...0.9)
        @Sendable func wave(_ time: Double, _ rate: Double) -> Double { sin(2 * .pi * rate * (time + start)) }
        let base = standing(shape, stance: stance)

        func make(_ posture: @escaping @Sendable (TimeInterval) -> BodyPosture) -> Self {
            Self(label: .other, name: kind, posture: posture)
        }

        switch kind {
        case "idleArms": // gesturing, fixing the hair, holding the phone
            return make { time in
                var body = base
                body.lean = 3 + 6 * wave(time, secondSpeed * 0.3)
                body.sideBend = 4 * wave(time, secondSpeed * 0.4)
                body.pelvis.x += 0.03 * wave(time, secondSpeed * 0.5)
                body.leftArm = .angles(raise: 50 + 50 * amount * wave(time, secondSpeed), side: 20, bend: 70 + 50 * wave(time, speed * 0.4))
                body.rightArm = .angles(raise: 40 + 60 * amount * wave(time, secondSpeed * 0.7), side: 15, bend: 60 - 50 * wave(time, speed * 0.3))
                return body
            }
        case "walkingInPlace", "walkingAcross", "highKnees":
            let isAcross = kind == "walkingAcross"
            let lift = kind == "highKnees" ? random.number(0.25...0.45) : random.number(0.06...0.2)
            let pace = isAcross ? random.number(0.4...1.2) : 0
            let stride = isAcross ? random.number(0.15...0.35) : 0.03
            let turnsAfter = random.number(2...5)
            return make { time in
                var body = base
                // Back and forth in front of the camera.
                let lap = (time + start).truncatingRemainder(dividingBy: 2 * turnsAfter)
                let x = pace * (lap < turnsAfter ? lap : 2 * turnsAfter - lap) - pace * turnsAfter / 2
                let step = wave(time, speed)
                body.pelvis = body.pelvis + Vector3(x: x, y: -0.02 - 0.015 * abs(step))
                body.lean = 5
                body.leftAnkle = body.leftAnkle + Vector3(x: x + stride * step, y: lift * max(0, wave(time + 0.25 / speed, speed)))
                body.rightAnkle = body.rightAnkle + Vector3(x: x - stride * step, y: lift * max(0, -wave(time + 0.25 / speed, speed)))
                body.leftArm = .angles(raise: -30 * step * amount, side: 5, bend: 20 + 50 * amount)
                body.rightArm = .angles(raise: 30 * step * amount, side: 5, bend: 20 + 50 * amount)
                return body
            }
        case "jumpingJacks":
            return make { time in
                var body = base
                let d = (1 + wave(time, speed)) / 2
                body.pelvis.y += 0.08 * abs(wave(time, speed)) - 0.06 * d
                body.leftAnkle = Vector3(y: body.leftAnkle.y + 0.06 * abs(wave(time, speed)), z: -0.08 - 0.35 * d)
                body.rightAnkle = Vector3(y: body.rightAnkle.y + 0.06 * abs(wave(time, speed)), z: 0.08 + 0.35 * d)
                let arm = BodyPosture.Arm.angles(raise: 0, side: 10 + 150 * d * amount, bend: 10)
                body.leftArm = arm
                body.rightArm = arm
                return body
            }
        case "toeTouch": // also deadlifts and good mornings: the hips fold, the knees hardly bend
            let knees = random.number(0...0.1)
            let deep = random.number(45...115)
            return make { time in
                let d = pace.depth(at: time)
                var body = base
                body.pelvis = body.pelvis + Vector3(x: -0.14 * d, y: -knees * d)
                body.lean = 4 + deep * d
                body.leftArm = .angles(raise: deep * d * 0.9, side: 5, bend: 8)
                body.rightArm = body.leftArm
                return body
            }
        case "sitting":
            // On a chair; in half of the cases sitting down and staying there.
            let seat = shape.shin + BodyShape.ankleHeight + random.number(-0.05...0.08)
            let sitsDownAt = random.chance(0.5) ? random.number(0...3) : -2
            return make { time in
                var body = base
                let d = min(1, max(0, (time - sitsDownAt) / 1.4))
                body.pelvis = Vector3(x: -shape.thigh * 0.95 * d, y: base.pelvis.y + (seat - base.pelvis.y) * d)
                body.lean = 5 + 35 * sin(.pi * d) + 4 * wave(time, secondSpeed * 0.2)
                body.leftArm = .angles(raise: 35 * d, side: 6, bend: 50 * d + 10 * wave(time, secondSpeed * 0.4))
                body.rightArm = .angles(raise: 30 * d + 25 * amount * wave(time, secondSpeed * 0.5), side: 6, bend: 60 * d)
                return body
            }
        case "sideBends":
            return make { time in
                var body = base
                body.sideBend = 35 * amount * wave(time, secondSpeed * 0.6)
                body.leftArm = .angles(raise: 0, side: 80 + 80 * wave(time, secondSpeed * 0.6), bend: 20)
                body.rightArm = .angles(raise: 0, side: 20, bend: 30)
                return body
            }
        case "armRaises": // curls, presses, lateral raises
            let side = random.number(0...80), alternating = random.chance(0.4), curls = random.chance(0.5)
            return make { time in
                var body = base
                let d = pace.depth(at: time), other = alternating ? 1 - d : d
                @Sendable func arm(_ d: Double) -> BodyPosture.Arm {
                    curls ? .angles(raise: 5, side: 6, bend: 10 + 130 * d) : .angles(raise: 160 * amount * d, side: side * d, bend: 15)
                }
                body.leftArm = arm(d)
                body.rightArm = arm(other)
                return body
            }
        case "plank": // the start pose of a push-up, held
            let wobble = random.number(0...0.06)
            let depth = random.chance(0.15) ? 0.9 : random.number(0...0.08)
            return plankBased(shape, &random, label: .other, name: kind) { time in
                max(0, depth + wobble * wave(time, secondSpeed * 0.4))
            }
        case "lying":
            let faceDown = random.chance(0.5)
            let kneeUp = random.chance(0.4) ? random.number(0.2...0.5) : 0
            return make { time in
                let h = 0.13
                var body = BodyPosture(
                    pelvis: Vector3(y: h), lean: faceDown ? 90 : -90,
                    leftAnkle: Vector3(x: faceDown ? -2 : 2 - kneeUp * 2.9, y: 0.08, z: -stance),
                    rightAnkle: Vector3(x: faceDown ? -2 : 2 - kneeUp * 2.9, y: 0.08, z: stance)
                )
                body.leftKneePole = Vector3(y: 1)
                body.rightKneePole = Vector3(y: 1)
                body.leftArm = .angles(raise: 10 + 8 * wave(time, secondSpeed * 0.3), side: 20, bend: 15)
                body.rightArm = .angles(raise: 10, side: 25, bend: 20 + 20 * amount * wave(time, secondSpeed * 0.2))
                return body
            }
        case "splitStance": // a stretch or a step that stays: a lunge without repetitions
            let gap = shape.leg * random.number(0.4...1.1)
            let low = random.number(0...0.8)
            let rightInFront = random.chance(0.5)
            return make { time in
                let reach = (shape.leg * shape.leg * 0.985 - gap * gap / 4).squareRoot()
                let bottom = 0.12 + shape.thigh * 0.95 - BodyShape.ankleHeight
                var body = base
                body.pelvis = Vector3(y: BodyShape.ankleHeight + reach + (bottom - reach) * low + 0.008 * wave(time, secondSpeed * 0.4))
                body.lean = 4 + 4 * wave(time, secondSpeed * 0.3)
                body.leftAnkle.x = rightInFront ? -gap / 2 : gap / 2
                body.rightAnkle.x = -body.leftAnkle.x
                return body
            }
        case "gettingDown": // from standing to the floor or back, as before and after push-ups
            let seconds = random.number(1.5...3.5), begin = random.number(0...2.5)
            let reversed = random.chance(0.4)
            let plank = plankBased(shape, &random, label: .other, name: kind) { _ in 0 }
            return make { time in
                let progress = min(1, max(0, (time.truncatingRemainder(dividingBy: 8) - begin) / seconds))
                let d = reversed ? 1 - progress : progress
                let down = plank.posture(0)
                // Through a crouch with the hands on the floor.
                let t = (1 - cos(.pi * d)) / 2
                var body = down
                let crouch = Vector3(x: 0.15, y: 0.5)
                func blend(_ a: Vector3, _ b: Vector3, _ c: Vector3) -> Vector3 {
                    t < 0.5 ? a + (b - a) * (t * 2) : b + (c - b) * (t * 2 - 1)
                }
                body.pelvis = blend(base.pelvis + Vector3(x: 0.6), crouch + Vector3(x: 0.4), down.pelvis)
                body.lean = t < 0.5 ? 3 + 80 * t * 2 : 83 + (down.lean - 83) * (t * 2 - 1)
                body.leftAnkle = blend(base.leftAnkle + Vector3(x: 0.6), base.leftAnkle + Vector3(x: 0.6), down.leftAnkle)
                body.rightAnkle = blend(base.rightAnkle + Vector3(x: 0.6), base.rightAnkle + Vector3(x: 0.6), down.rightAnkle)
                body.leftKneePole = Vector3(x: 1, y: -0.2)
                body.rightKneePole = Vector3(x: 1, y: -0.2)
                if t < 0.25 {
                    body.leftArm = .angles(raise: 60 * t * 4, side: 5, bend: 10)
                    body.rightArm = body.leftArm
                }
                return body
            }
        case "squatHold": // sitting in a squat without repetitions
            let low = random.number(0.5...1)
            return make { time in
                let d = low + 0.02 * wave(time, secondSpeed * 0.3)
                let shin = 28 * d * .pi / 180, thigh = 92 * d * .pi / 180
                var body = base
                body.pelvis = Vector3(
                    x: shape.shin * sin(shin) - shape.thigh * sin(thigh),
                    y: BodyShape.ankleHeight + shape.shin * cos(shin) + shape.thigh * cos(thigh)
                )
                body.lean = 35 * d
                body.leftArm = .angles(raise: 70 * amount, side: 5, bend: 20)
                body.rightArm = body.leftArm
                return body
            }
        case "calfRaises":
            return make { time in
                var body = base
                let rise = 0.09 * pace.depth(at: time)
                body.pelvis.y += rise
                body.leftAnkle.y += rise
                body.rightAnkle.y += rise
                return body
            }
        // The rest never occurs in training; see `SyntheticDataset.Split.otherKinds`.
        case "mountainClimbers":
            let plank = plankBased(shape, &random, label: .other, name: kind) { _ in 0 }
            return make { time in
                var body = plank.posture(0)
                let step = wave(time, speed)
                body.leftAnkle = body.leftAnkle + Vector3(x: 0.75, y: 0.08) * max(0, step)
                body.rightAnkle = body.rightAnkle + Vector3(x: 0.75, y: 0.08) * max(0, -step)
                return body
            }
        case "kneeling": // upright on both knees
            return make { time in
                var body = base
                body.pelvis = Vector3(y: shape.thigh + 0.05)
                body.lean = 8 + 10 * amount * wave(time, secondSpeed * 0.4)
                body.leftAnkle = Vector3(x: -shape.shin, y: 0.07, z: -stance)
                body.rightAnkle = Vector3(x: -shape.shin, y: 0.07, z: stance)
                body.leftArm = .angles(raise: 40 + 30 * wave(time, secondSpeed * 0.5), side: 10, bend: 40)
                return body
            }
        case "boxing":
            return make { time in
                var body = base
                let punch = wave(time, speed)
                body.pelvis.y -= 0.05 + 0.02 * abs(punch)
                body.lean = 12
                body.leftAnkle.x = 0.2
                body.rightAnkle.x = -0.2
                body.leftArm = .angles(raise: 45 + 45 * max(0, punch), side: 5, bend: 125 - 115 * max(0, punch))
                body.rightArm = .angles(raise: 45 + 45 * max(0, -punch), side: 5, bend: 125 - 115 * max(0, -punch))
                return body
            }
        case "gluteBridge": // on the back, knees up, hips rise and fall
            return make { time in
                let d = pace.depth(at: time)
                let h = 0.12 + 0.28 * d
                var body = base
                body.pelvis = Vector3(y: h)
                body.lean = -90 - asin(min(0.9, (h - 0.12) / shape.torso)) * 180 / .pi
                body.leftAnkle = Vector3(x: shape.leg * 0.55, y: 0.07, z: -stance)
                body.rightAnkle = Vector3(x: shape.leg * 0.55, y: 0.07, z: stance)
                body.leftKneePole = Vector3(y: 1)
                body.rightKneePole = Vector3(y: 1)
                body.leftArm = .angles(raise: -12, side: 12, bend: 5)
                body.rightArm = body.leftArm
                return body
            }
        case "jumpRope":
            return make { time in
                var body = base
                let hop = 0.09 * abs(wave(time, speed + 0.4))
                body.pelvis.y += hop - 0.02
                body.leftAnkle.y += hop
                body.rightAnkle.y += hop
                body.leftArm = .angles(raise: 10 + 6 * wave(time, 2), side: 20, bend: 70 + 8 * wave(time, 2))
                body.rightArm = body.leftArm
                return body
            }
        case "sideLunge": // a lunge to the side, which the app has no rules for
            let wide = random.number(0.35...0.55)
            return make { time in
                let d = pace.depth(at: time)
                var body = base
                body.leftAnkle.z = -wide
                body.rightAnkle.z = wide
                body.pelvis = Vector3(x: -0.2 * d, y: base.pelvis.y - 0.12 - 0.3 * d, z: wide * 0.8 * d)
                body.lean = 5 + 30 * d
                body.leftArm = .angles(raise: 60 * d, side: 5, bend: 60)
                body.rightArm = body.leftArm
                return body
            }
        case "seatedTwist": // sitting on the floor, the torso rocking
            return make { time in
                var body = base
                body.pelvis = Vector3(y: 0.12)
                body.lean = -35 + 18 * amount * wave(time, secondSpeed)
                body.leftAnkle = Vector3(x: shape.leg * 0.75, y: 0.1, z: -0.08)
                body.rightAnkle = Vector3(x: shape.leg * 0.75, y: 0.1, z: 0.08)
                body.leftKneePole = Vector3(y: 1)
                body.rightKneePole = Vector3(y: 1)
                body.leftArm = .angles(raise: 60 + 15 * wave(time, secondSpeed), side: 5, bend: 70)
                body.rightArm = body.leftArm
                return body
            }
        default: // standing, shifting the weight
            return make { time in
                var body = base
                body.lean = 3 + 3 * wave(time, secondSpeed * 0.2)
                body.pelvis = body.pelvis + Vector3(x: 0.015 * wave(time, secondSpeed * 0.3), z: 0.02 * wave(time, secondSpeed * 0.2))
                body.leftArm = .angles(raise: 5 + 4 * wave(time, secondSpeed * 0.3), side: 6, bend: 12)
                return body
            }
        }
    }
}
