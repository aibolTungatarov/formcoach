import Foundation
import FormEngine
import Persistence

/// Mock data used by previews and by the placeholder screens until real data sources land.
public enum DemoData {

    // MARK: - Pose

    /// A plausible side-view squat. The person faces right (+x).
    /// - Parameter phase: 0...1 for one rep: 0 and 1 standing, 0.5 at the bottom. Values outside wrap.
    public static func squatFrame(phase: Double, timestamp: TimeInterval = 0) -> PoseFrame {
        let p = phase - phase.rounded(.down)
        // Smooth depth 0 -> 1 -> 0.
        let depth = (1 - cos(2 * Double.pi * p)) / 2

        let shin = 0.20, thigh = 0.20, torso = 0.25
        let upperArm = 0.13, forearm = 0.12

        let shinAngle = radians(25 * depth)          // shin tilts forward
        let thighAngle = radians(80 * depth)         // thigh rotates back towards horizontal
        let torsoAngle = radians(10 + 35 * depth)    // torso leans forward
        let armAngle = radians(20 + 70 * depth)      // arms rise forward for balance

        let ankle = (x: 0.55, y: 0.88)
        let knee = (x: ankle.x + sin(shinAngle) * shin, y: ankle.y - cos(shinAngle) * shin)
        let hip = (x: knee.x - sin(thighAngle) * thigh, y: knee.y - cos(thighAngle) * thigh)
        let shoulder = (x: hip.x + sin(torsoAngle) * torso, y: hip.y - cos(torsoAngle) * torso)
        let neck = (x: shoulder.x + sin(torsoAngle) * 0.02, y: shoulder.y - cos(torsoAngle) * 0.02)
        let head = (x: shoulder.x + sin(torsoAngle) * 0.08, y: shoulder.y - cos(torsoAngle) * 0.08)
        let elbow = (x: shoulder.x + sin(armAngle) * upperArm, y: shoulder.y + cos(armAngle) * upperArm)
        let wrist = (x: elbow.x + sin(armAngle) * forearm, y: elbow.y + cos(armAngle) * forearm)

        var joints: [Joint: JointPoint] = [:]
        func set(_ joint: Joint, _ point: (x: Double, y: Double), _ confidence: Double = 0.9) {
            joints[joint] = JointPoint(location: Point2D(x: point.x, y: point.y), confidence: confidence)
        }
        // The far side is slightly offset and less confident, like a real side-view detection.
        func pair(_ near: Joint, _ far: Joint, _ point: (x: Double, y: Double)) {
            set(near, point, 0.9)
            set(far, (x: point.x - 0.012, y: point.y - 0.004), 0.55)
        }

        set(.nose, (x: head.x + 0.03, y: head.y + 0.005))
        pair(.leftEye, .rightEye, (x: head.x + 0.022, y: head.y - 0.008))
        pair(.leftEar, .rightEar, (x: head.x - 0.005, y: head.y))
        set(.neck, neck)
        pair(.leftShoulder, .rightShoulder, shoulder)
        pair(.leftElbow, .rightElbow, elbow)
        pair(.leftWrist, .rightWrist, wrist)
        set(.root, hip)
        pair(.leftHip, .rightHip, hip)
        pair(.leftKnee, .rightKnee, knee)
        pair(.leftAnkle, .rightAnkle, ankle)

        return PoseFrame(timestamp: timestamp, joints: joints)
    }

    private static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }

    // MARK: - Reports

    public static func sampleReport(exercise: Exercise = .squat, repCount: Int = 8, duration: TimeInterval = 42) -> SetReport {
        SetReport(exercise: exercise, date: .now, duration: duration, reps: sampleReps(exercise: exercise, count: repCount))
    }

    /// Engine reps: every third one has a typical issue and the last one is too shallow.
    static func sampleReps(exercise: Exercise, count: Int) -> [FormEngine.RepResult] {
        guard count > 0 else { return [] }
        return (1...count).map { number in
            let issues: [FormIssue] = if number % 3 == 2 {
                [typicalIssue(for: exercise)]
            } else if number == count, count > 3 {
                [.insufficientDepth]
            } else {
                []
            }
            let start = Double(number - 1) * 2.6
            return FormEngine.RepResult(
                summary: RepSummary(index: number, startTime: start, endTime: start + 2.4, minMetric: 85),
                issues: issues
            )
        }
    }

    private static func typicalIssue(for exercise: Exercise) -> FormIssue {
        switch exercise {
        case .squat: .kneesCaveIn
        case .pushUp: .hipsSagging
        case .lunge: .torsoTooFarForward
        }
    }

    // MARK: - Progress

    /// Eight weeks of mock sets with one week off, newest first.
    static func sampleSets(endingAt now: Date = .now, calendar: Calendar = .current) -> [WorkoutSetSnapshot] {
        let repsPerSet = [12, 14, 10, 12, 0, 9, 8, 6]
        return repsPerSet.enumerated().flatMap { weeksAgo, count -> [WorkoutSetSnapshot] in
            guard count > 0, let date = calendar.date(byAdding: .weekOfYear, value: -weeksAgo, to: now) else { return [] }
            return Exercise.allCases.enumerated().map { offset, exercise in
                let reps = sampleReps(exercise: exercise, count: count + offset)
                return WorkoutSetSnapshot(
                    id: UUID(),
                    exerciseRawValue: exercise.rawValue,
                    date: date.addingTimeInterval(-300 * Double(offset)),
                    duration: Double(reps.count) * 2.6,
                    score: TechniqueScoring.score(reps: reps),
                    reps: reps.map {
                        WorkoutSetSnapshot.Rep(
                            index: $0.summary.index,
                            startTime: $0.summary.startTime,
                            duration: $0.summary.duration,
                            score: TechniqueScoring.score(rep: $0),
                            issueRawValues: $0.issues.map(\.rawValue)
                        )
                    }
                )
            }
        }
    }

    // MARK: - Chat

    public static let chatMessages: [ChatMessage] = [
        ChatMessage(id: 1, isFromUser: false, text: "Привет! Я твой ИИ-тренер. После каждого подхода я разберу технику и подскажу, что улучшить."),
        ChatMessage(id: 2, isFromUser: true, text: "Почему у меня колени уходят внутрь в приседе?"),
        ChatMessage(id: 3, isFromUser: false, text: "Чаще всего это слабые ягодичные мышцы или слишком узкая постановка стоп. Попробуй поставить стопы чуть шире плеч и думать о том, чтобы «раздвигать пол» стопами."),
        ChatMessage(id: 4, isFromUser: true, text: "Сколько подходов делать?"),
        ChatMessage(id: 5, isFromUser: false, text: "Для начала 3 подхода по 8–10 повторений с идеальной техникой. Когда оценка стабильно выше 85 — добавим нагрузку."),
    ]
}
