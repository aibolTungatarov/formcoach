import Foundation
import FormEngine

/// Chat answers without a language model: known topics by word stems, progress from real history.
struct TemplateChatResponder: Sendable {
    static let historyLimit = 50

    /// Throws only `CancellationError`.
    func answer(
        to question: String,
        profile: CoachProfile,
        history: any WorkoutHistoryProviding
    ) async throws -> CoachAnswer {
        let topic = CoachTopic(question: question)
        var text: String
        var suggestions: [String] = []

        switch topic {
        case .pain:
            text = CoachSafety.painAnswer
        case .progress(let exercise):
            text = try await progressText(exercise, history: history)
        case .plan:
            text = "Составлю план на неделю под твою цель и уровень и учту сохранённые подходы. Нажми «План на неделю»."
        case .volume:
            text = volumeText(profile)
        case .knees:
            text = """
                Колени обычно уходят внутрь из-за узкой стойки или спешки. Поставь стопы чуть шире плеч, \
                носки слегка наружу. Направляй колени в сторону носков, будто раздвигаешь пол стопами. \
                Если не выходит — приседай медленнее и не так глубоко, пока колени не встанут на место.
                """
        case .depth:
            text = """
                Цель — бёдра параллельно полу. Отводи таз назад, пятки не отрывай, спину держи ровной. \
                Чтобы привыкнуть к глубине, приседай до стула и каждую неделю бери опору чуть ниже. \
                Если спина округляется, остановись чуть выше этой точки.
                """
        case .back:
            text = """
                Держи спину ровной: смотри вперёд, грудь выше, пресс напряжён. В приседе небольшой наклон \
                корпуса — это нормально, но поясница не должна округляться. Если корпус падает вперёд, \
                вытяни руки перед собой и опускайся медленнее.
                """
        case .squats:
            text = """
                Стопы чуть шире плеч, носки слегка наружу. Начни движение тазом назад, опускайся до \
                параллели бёдер с полом, колени направляй к носкам. Пятки прижаты, грудь выше. \
                Вниз — две-три секунды, вверх — уверенно.
                """
            suggestions = ["Почему колени уходят внутрь?", "Как приседать глубже?"]
        case .pushUps:
            text = """
                В отжиманиях тело — прямая линия от головы до пяток. Если таз провисает, напряги пресс \
                и ягодицы; если поднимается, опусти его на одну линию с плечами. Опускайся до прямого \
                угла в локтях. Тяжело держать корпус — отжимайся от скамьи или с колен.
                """
        case .lunges:
            text = """
                Сделай шаг такой длины, чтобы внизу оба колена были согнуты примерно под прямым углом. \
                Переднее колено держи над стопой, корпус — вертикально. Опускайся плавно, заднее колено \
                почти касается пола. Если шатает, поставь стопы на ширину таза, а не в одну линию.
                """
        case .camera:
            text = """
                Поставь телефон сбоку, в двух-трёх метрах, чтобы в кадре было всё тело от головы до стоп. \
                Для отжиманий ставь его на пол. Нужны хороший свет и один человек в кадре.
                """
        case .greeting:
            text = "Привет! Спроси про технику приседаний, отжиманий или выпадов, про нагрузку или свой прогресс."
            suggestions = CoachAnswer.starterQuestions
        case .thanks:
            text = "Пожалуйста! Хорошей тренировки."
        case .unknown:
            text = """
                На этот вопрос у меня нет готового ответа. Я разбираюсь в технике приседаний, отжиманий \
                и выпадов, в подходах и повторениях и могу показать твой прогресс.
                """
            suggestions = CoachAnswer.starterQuestions
        }
        return CoachAnswer(
            text: text,
            source: .template,
            suggestions: suggestions,
            offersPlan: topic.offersPlan,
            isFinal: true
        )
    }

    private func progressText(_ exercise: Exercise?, history: any WorkoutHistoryProviding) async throws -> String {
        let entries: [WorkoutHistoryEntry]
        do {
            entries = try await history.latest(Self.historyLimit, exercise: exercise)
            try Task.checkCancellation()
        } catch {
            try rethrowIfCancelled(error)
            return "Не получилось прочитать историю тренировок. Попробуй ещё раз чуть позже."
        }
        let report = WorkoutHistoryReport(entries: entries)
        guard let newest = report.entries.first, let oldest = report.entries.last else {
            let subject = exercise.map { " в упражнении «\($0.coachName)»" } ?? ""
            return "Сохранённых подходов\(subject) пока нет. Сделай первый подход с камерой, и я смогу показать твой прогресс."
        }
        let first = WorkoutHistoryReport.dateText(oldest.date), last = WorkoutHistoryReport.dateText(newest.date)
        let period = first == last ? last : "\(first) — \(last)"
        let summary = report.summaryText.replacingOccurrences(of: "\n", with: "\n\n")
        return "Вот что сохранено за \(period):\n\n\(summary)"
    }

    private func volumeText(_ profile: CoachProfile) -> String {
        let plan = TemplatePlanGenerator().makePlan(for: profile)
        let items = plan.days.flatMap(\.exercises)
        let sets = items.map(\.sets).max() ?? 0
        let low = items.map(\.reps).min() ?? 0, high = items.map(\.reps).max() ?? 0
        let reps = low == high ? RussianText.reps(high) : "\(low)–\(high) повторений"
        let days = plan.days.count
        let times = TemplateCoachService.plural(days, one: "раз", few: "раза", many: "раз")
        return """
            Для твоей цели и уровня подойдёт \(RussianText.sets(sets)) по \(reps) каждого упражнения, \
            \(days) \(times) в неделю. Останавливай подход, когда техника начинает портиться. \
            Когда оценка стабильно выше 90, добавь одно-два повторения.
            """
    }
}

extension CoachTopic {
    var offersPlan: Bool { self == .plan || self == .volume }
}
