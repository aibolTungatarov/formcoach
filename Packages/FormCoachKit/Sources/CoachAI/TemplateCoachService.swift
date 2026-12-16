import Foundation
import FormEngine

/// Deterministic review without a language model.
/// Used when no coach server is configured and as a fallback when it can't be reached.
public struct TemplateCoachService: CoachService {
    /// How many distinct issues to turn into tips.
    public var maxTips: Int

    public init(maxTips: Int = 3) {
        self.maxTips = maxTips
    }

    public func review(set: SetSummaryInput) async throws -> SetReview {
        makeReview(set)
    }

    /// Synchronous core, handy for tests and previews.
    public func makeReview(_ set: SetSummaryInput) -> SetReview {
        guard set.reps > 0 else { return Self.noRepsReview }
        let ranked = Self.rankIssues(set.issues)
        let repsText = CountText.reps(set.reps)

        let summary: String
        switch set.score {
        case 90...:
            summary = localized(
                ru: "Отличный подход: \(set.exercise.coachName), \(repsText), техника \(set.score) из 100.",
                en: "Great set: \(set.exercise.coachName), \(repsText), technique \(set.score) out of 100."
            )
        case 70..<90:
            summary = localized(
                ru: "Хороший подход: \(set.exercise.coachName), \(repsText), техника \(set.score) из 100. Есть что подправить.",
                en: "Good set: \(set.exercise.coachName), \(repsText), technique \(set.score) out of 100. A few things to fix."
            )
        case 50..<70:
            summary = localized(
                ru: "Подход засчитан: \(set.exercise.coachName), \(repsText), но техника \(set.score) из 100 — стоит поработать над ошибками.",
                en: "Set done: \(set.exercise.coachName), \(repsText), but technique is \(set.score) out of 100. Work on the mistakes below."
            )
        default:
            summary = localized(
                ru: "\(set.exercise.coachName.capitalizedFirst), \(repsText), техника \(set.score) из 100. Лучше снизить темп или нагрузку и сосредоточиться на движении.",
                en: "\(set.exercise.coachName.capitalizedFirst), \(repsText), technique \(set.score) out of 100. Slow down or do fewer reps and focus on the movement."
            )
        }

        let tips: [String]
        if ranked.isEmpty {
            tips = [localized(ru: "Сохраняй ту же технику и добавь одно-два повторения в следующем подходе.", en: "Keep the same technique and add one or two reps in the next set.")]
        } else {
            tips = ranked.prefix(maxTips).map { issue in
                let count = issue.count > 1
                    ? localized(
                        ru: " (в \(issue.count) \(Self.plural(issue.count, one: "повторении", few: "повторениях", many: "повторениях")))",
                        en: " (in \(CountText.reps(issue.count)))"
                    )
                    : ""
                let advice = TechniqueAdvice.tip(for: issue.text, exercise: set.exercise)
                return "\(issue.text.capitalizedFirst)\(count). \(advice)"
            }
        }

        let encouragement: String
        switch set.score {
        case 90...: encouragement = localized(ru: "Так держать!", en: "Keep it up!")
        case 70..<90: encouragement = localized(ru: "Ещё чуть-чуть — и будет идеально.", en: "Almost perfect.")
        default: encouragement = localized(ru: "Каждый подход делает технику лучше. Продолжай!", en: "Every set makes your technique better. Keep going!")
        }

        return SetReview(summary: summary, tips: tips, encouragement: encouragement, source: .template)
    }

    private static var noRepsReview: SetReview { SetReview(
        summary: localized(ru: "В этом подходе не засчитано ни одного повторения.", en: "No reps were counted in this set."),
        tips: [
            localized(ru: "Проверь, что камера стоит сбоку и видит всё тело — от головы до стоп.", en: "Check that the camera is at your side and sees your whole body, head to feet."),
            localized(ru: "Делай движение на полную амплитуду: неполные повторения не засчитываются.", en: "Use the full range of motion: partial reps are not counted."),
        ],
        encouragement: localized(ru: "Поправь камеру и попробуй ещё раз.", en: "Adjust the camera and try again."),
        source: .template
    ) }

    /// Distinct issues ordered by frequency, then by first appearance.
    static func rankIssues(_ issues: [String]) -> [(text: String, count: Int)] {
        var order: [String] = []
        var counts: [String: Int] = [:]
        for raw in issues {
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            if counts[text] == nil { order.append(text) }
            counts[text, default: 0] += 1
        }
        return order.enumerated()
            .sorted { lhs, rhs in
                let l = counts[lhs.element] ?? 0, r = counts[rhs.element] ?? 0
                return l != r ? l > r : lhs.offset < rhs.offset
            }
            .map { (text: $0.element, count: counts[$0.element] ?? 0) }
    }

    /// Russian plural form for `n`.
    static func plural(_ n: Int, one: String, few: String, many: String) -> String {
        RussianPlural.form(n, one: one, few: few, many: many)
    }
}
