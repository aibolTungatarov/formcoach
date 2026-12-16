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
            text = localized(ru: "Составлю план на неделю под твою цель и уровень и учту сохранённые подходы. Нажми «План на неделю».", en: "I'll make a weekly plan for your goal and level, based on your saved sets. Tap “Weekly plan”.")
        case .volume:
            text = volumeText(profile)
        case .knees:
            text = localized(ru: """
                Колени обычно уходят внутрь из-за узкой стойки или спешки. Поставь стопы чуть шире плеч, \
                носки слегка наружу. Направляй колени в сторону носков, будто раздвигаешь пол стопами. \
                Если не выходит — приседай медленнее и не так глубоко, пока колени не встанут на место.
                """, en: """
                Knees usually cave in because the stance is too narrow or the rep is rushed. Place your feet slightly \
                wider than your shoulders, toes turned out a little. Point your knees towards your toes, as if \
                spreading the floor with your feet. If that doesn't work yet, squat slower and not as deep until \
                your knees stay in place.
                """)
        case .depth:
            text = localized(ru: """
                Цель — бёдра параллельно полу. Отводи таз назад, пятки не отрывай, спину держи ровной. \
                Чтобы привыкнуть к глубине, приседай до стула и каждую неделю бери опору чуть ниже. \
                Если спина округляется, остановись чуть выше этой точки.
                """, en: """
                The goal is thighs parallel to the floor. Push your hips back, keep your heels down and your back \
                straight. To get used to the depth, squat to a chair and use a slightly lower one every week. \
                If your back rounds, stop just above that point.
                """)
        case .back:
            text = localized(ru: """
                Держи спину ровной: смотри вперёд, грудь выше, пресс напряжён. В приседе небольшой наклон \
                корпуса — это нормально, но поясница не должна округляться. Если корпус падает вперёд, \
                вытяни руки перед собой и опускайся медленнее.
                """, en: """
                Keep your back straight: look ahead, chest up, abs braced. Leaning forward a little in a squat is \
                normal, but your lower back must not round. If your torso falls forward, stretch your arms out in \
                front of you and go down slower.
                """)
        case .squats:
            text = localized(ru: """
                Стопы чуть шире плеч, носки слегка наружу. Начни движение тазом назад, опускайся до \
                параллели бёдер с полом, колени направляй к носкам. Пятки прижаты, грудь выше. \
                Вниз — две-три секунды, вверх — уверенно.
                """, en: """
                Feet slightly wider than your shoulders, toes turned out a little. Start by pushing your hips back, \
                go down until your thighs are parallel to the floor and point your knees towards your toes. Heels \
                down, chest up. Two or three seconds down, strong on the way up.
                """)
            suggestions = [localized(ru: "Почему колени уходят внутрь?", en: "Why do my knees cave in?"), localized(ru: "Как приседать глубже?", en: "How do I squat deeper?")]
        case .pushUps:
            text = localized(ru: """
                В отжиманиях тело — прямая линия от головы до пяток. Если таз провисает, напряги пресс \
                и ягодицы; если поднимается, опусти его на одну линию с плечами. Опускайся до прямого \
                угла в локтях. Тяжело держать корпус — отжимайся от скамьи или с колен.
                """, en: """
                In a push-up your body is a straight line from head to heels. If your hips sag, brace your abs and \
                glutes; if they rise, bring them down in line with your shoulders. Go down until your elbows are at \
                a right angle. If holding your body straight is hard, do push-ups from a bench or your knees.
                """)
        case .lunges:
            text = localized(ru: """
                Сделай шаг такой длины, чтобы внизу оба колена были согнуты примерно под прямым углом. \
                Переднее колено держи над стопой, корпус — вертикально. Опускайся плавно, заднее колено \
                почти касается пола. Если шатает, поставь стопы на ширину таза, а не в одну линию.
                """, en: """
                Take a step long enough for both knees to bend to about a right angle at the bottom. Keep your front \
                knee over your foot and your torso upright. Go down smoothly until your back knee almost touches \
                the floor. If you wobble, place your feet hip-width apart instead of on one line.
                """)
        case .camera:
            text = localized(ru: """
                Поставь телефон сбоку, в двух-трёх метрах, чтобы в кадре было всё тело от головы до стоп. \
                Для отжиманий ставь его на пол. Нужны хороший свет и один человек в кадре.
                """, en: """
                Put the phone at your side, two or three meters away, so that your whole body is in the frame, head \
                to feet. For push-ups, put it on the floor. You need good light and only one person in the frame.
                """)
        case .greeting:
            text = localized(ru: "Привет! Спроси про технику приседаний, отжиманий или выпадов, про нагрузку или свой прогресс.", en: "Hi! Ask about squat, push-up or lunge technique, how much to train, or your progress.")
            suggestions = CoachAnswer.starterQuestions
        case .thanks:
            text = localized(ru: "Пожалуйста! Хорошей тренировки.", en: "You're welcome! Have a good workout.")
        case .unknown:
            text = localized(ru: """
                На этот вопрос у меня нет готового ответа. Я разбираюсь в технике приседаний, отжиманий \
                и выпадов, в подходах и повторениях и могу показать твой прогресс.
                """, en: """
                I don't have a ready answer to that. I know about squat, push-up and lunge technique, sets and reps, \
                and I can show your progress.
                """)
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
            return localized(ru: "Не получилось прочитать историю тренировок. Попробуй ещё раз чуть позже.", en: "Couldn't read the workout history. Try again a little later.")
        }
        let report = WorkoutHistoryReport(entries: entries)
        guard let newest = report.entries.first, let oldest = report.entries.last else {
            return localized(
                ru: "Сохранённых подходов\(exercise.map { " в упражнении «\($0.coachName)»" } ?? "") пока нет. "
                    + "Сделай первый подход с камерой, и я смогу показать твой прогресс.",
                en: "No saved sets\(exercise.map { " of \($0.coachName)" } ?? "") yet. "
                    + "Do your first set with the camera and I can show your progress."
            )
        }
        let first = WorkoutHistoryReport.dateText(oldest.date), last = WorkoutHistoryReport.dateText(newest.date)
        let period = first == last ? last : "\(first) — \(last)"
        let summary = report.summaryText.replacingOccurrences(of: "\n", with: "\n\n")
        return "\(localized(ru: "Вот что сохранено за", en: "Saved for")) \(period):\n\n\(summary)"
    }

    private func volumeText(_ profile: CoachProfile) -> String {
        let plan = TemplatePlanGenerator().makePlan(for: profile)
        let items = plan.days.flatMap(\.exercises)
        let sets = items.map(\.sets).max() ?? 0
        let low = items.map(\.reps).min() ?? 0, high = items.map(\.reps).max() ?? 0
        let reps = low == high ? CountText.reps(high) : "\(low)–\(high) \(localized(ru: "повторений", en: "reps"))"
        let times = CountText.times(plan.days.count)
        return localized(ru: """
            Для твоей цели и уровня подойдёт \(CountText.sets(sets)) по \(reps) каждого упражнения, \
            \(times) в неделю. Останавливай подход, когда техника начинает портиться. \
            Когда оценка стабильно выше 90, добавь одно-два повторения.
            """, en: """
            For your goal and level, do \(CountText.sets(sets)) of \(reps) of each exercise, \(times) a week. \
            Stop the set when your technique starts to slip. Once your score stays above 90, add one or two reps.
            """)
    }
}

extension CoachTopic {
    var offersPlan: Bool { self == .plan || self == .volume }
}
