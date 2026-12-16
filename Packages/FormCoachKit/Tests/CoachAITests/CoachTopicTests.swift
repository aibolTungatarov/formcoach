import FormEngine
import Testing
@testable import CoachAI

@Suite struct CoachTopicTests {
    @Test(arguments: [
        ("Почему у меня колени уходят внутрь в приседе?", CoachTopic.knees),
        ("Как приседать глубже?", .depth),
        ("не хватает глубины", .depth),
        ("Круглая спина, что делать", .back),
        ("Сильно наклоняю корпус вперед", .back),
        ("Как держать корпус в отжиманиях?", .pushUps),
        ("Таз провисает", .pushUps),
        ("КАК ПРАВИЛЬНО ДЕЛАТЬ ВЫПАДЫ", .lunges),
        ("Куда смотрит колено в выпаде?", .lunges),
        ("Научи приседать", .squats),
        ("Сколько подходов делать?", .volume),
        ("Сколько раз отжиматься", .volume),
        ("Как часто тренироваться?", .volume),
        ("Составь план на неделю", .plan),
        ("Нужна программа тренировок", .plan),
        ("Какой у меня прогресс?", .progress(nil)),
        ("Покажи статистику по отжиманиям", .progress(.pushUp)),
        ("Как прошла моя последняя тренировка?", .progress(nil)),
        ("Куда поставить телефон?", .camera),
        ("Спасибо!", .thanks),
        ("Привет", .greeting),
    ])
    func recognizesTopics(question: String, topic: CoachTopic) {
        #expect(CoachTopic(question: question) == topic)
    }

    @Test(arguments: [
        "У меня болит колено", "Боль в спине при приседаниях", "Больно отжиматься", "Колени болят, какой план?",
        "Что-то хрустнуло в плече", "Травмировал спину", "Голова кружится после подхода", "чувствую боли в пояснице",
        "Какой у меня прогресс, если ноет плечо?",
    ])
    func painWinsOverEverything(question: String) {
        #expect(CoachTopic(question: question) == .pain)
    }

    @Test(arguments: [
        "Как сделать больше повторений?", "Хочу большой результат", "Более глубокий присед", "Делать ли растяжку?",
    ])
    func similarWordsAreNotPain(question: String) {
        #expect(CoachTopic(question: question) != .pain)
    }

    @Test(arguments: [
        "", "???", "Какая завтра погода?", "Сколько калорий сжигают приседания?", "Как делать планку?",
        "Мне подходит этот цвет?", "asdf",
    ])
    func unknownStaysUnknown(question: String) {
        #expect(CoachTopic(question: question) == .unknown)
    }

    /// Every suggested question must lead to a real answer.
    @Test func suggestionsAreAnswerable() async throws {
        var questions = CoachAnswer.starterQuestions
        for question in ["Привет", "Научи приседать", "Какая погода?"] {
            questions += try await TemplateChatResponder()
                .answer(to: question, profile: CoachProfile(), history: EmptyWorkoutHistory()).suggestions
        }
        for question in questions {
            #expect(CoachTopic(question: question) != .unknown, "\(question)")
        }
    }
}
