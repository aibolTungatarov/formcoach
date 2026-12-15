import Foundation
import FormEngine

/// Deterministic Russian review without a language model.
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
        let repsText = RussianText.reps(set.reps)

        let summary: String
        switch set.score {
        case 90...:
            summary = "Отличный подход: \(set.exercise.coachName), \(repsText), техника \(set.score) из 100."
        case 70..<90:
            summary = "Хороший подход: \(set.exercise.coachName), \(repsText), техника \(set.score) из 100. Есть что подправить."
        case 50..<70:
            summary = "Подход засчитан: \(set.exercise.coachName), \(repsText), но техника \(set.score) из 100 — стоит поработать над ошибками."
        default:
            summary = "\(set.exercise.coachName.capitalizedFirst), \(repsText), техника \(set.score) из 100. Лучше снизить темп или нагрузку и сосредоточиться на движении."
        }

        let tips: [String]
        if ranked.isEmpty {
            tips = ["Сохраняй ту же технику и добавь одно-два повторения в следующем подходе."]
        } else {
            tips = ranked.prefix(maxTips).map { issue in
                let count = issue.count > 1
                    ? " (в \(issue.count) \(Self.plural(issue.count, one: "повторении", few: "повторениях", many: "повторениях")))"
                    : ""
                let advice = TechniqueAdvice.tip(for: issue.text, exercise: set.exercise)
                return "\(issue.text.capitalizedFirst)\(count). \(advice)"
            }
        }

        let encouragement: String
        switch set.score {
        case 90...: encouragement = "Так держать!"
        case 70..<90: encouragement = "Ещё чуть-чуть — и будет идеально."
        default: encouragement = "Каждый подход делает технику лучше. Продолжай!"
        }

        return SetReview(summary: summary, tips: tips, encouragement: encouragement, source: .template)
    }

    private static let noRepsReview = SetReview(
        summary: "В этом подходе не засчитано ни одного повторения.",
        tips: [
            "Проверь, что камера стоит сбоку и видит всё тело — от головы до стоп.",
            "Делай движение на полную амплитуду: неполные повторения не засчитываются.",
        ],
        encouragement: "Поправь камеру и попробуй ещё раз.",
        source: .template
    )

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
        let n = abs(n)
        let mod100 = n % 100, mod10 = n % 10
        if (11...14).contains(mod100) { return many }
        switch mod10 {
        case 1: return one
        case 2...4: return few
        default: return many
        }
    }
}
