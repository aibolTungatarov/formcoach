import FormEngine

/// What a chat question is about, as far as word stems can tell.
enum CoachTopic: Equatable, Sendable {
    case pain
    case progress(Exercise?)
    case plan
    case volume
    case knees
    case depth
    case back
    case squats
    case pushUps
    case lunges
    case camera
    case greeting
    case thanks
    /// Not recognized, or about something the app has no knowledge of.
    case unknown

    /// Checks run from the most to the least important; safety always comes first.
    init(question: String) {
        let text = StemMatcher(question)
        let exercise = Self.exercise(in: text)

        if Self.mentionsPain(text) {
            self = .pain
        } else if text.has("калори", "похуд", "диет", "питани", "белк", "жир", "штанг", "гантел", "подтяг", "планк", "пресс")
                    || text.hasWord("вес", "веса", "весом", "сон", "сна", "бег", "бегать") {
            // An exercise may be named too ("сколько калорий сжигают приседания"), but advice about it
            // would not answer the question.
            self = .unknown
        } else if text.has("прогресс", "статистик", "истори", "динамик", "успех", "результат")
                    || (text.has("последн", "прошл") && text.has("трениров", "подход")) {
            self = .progress(exercise)
        } else if text.has("план", "программ", "расписани", "график") {
            self = .plan
        } else if Self.asksAboutVolume(text) {
            self = .volume
        } else if exercise == .pushUp {
            self = .pushUps
        } else if exercise == .lunge {
            self = .lunges
        } else if text.has("колен") {
            self = .knees
        } else if text.has("глуб", "амплитуд") || (exercise == .squat && text.hasWord("ниже", "низко")) {
            self = .depth
        } else if exercise == nil, text.has("провис") || text.hasWord("таз", "таза", "тазом") {
            self = .pushUps
        } else if text.has("спин", "корпус", "поясниц", "наклон", "осанк") {
            self = .back
        } else if exercise == .squat {
            self = .squats
        } else if text.has("камер", "телефон", "снима") {
            self = .camera
        } else if text.has("спасиб", "благодар") {
            self = .thanks
        } else if text.has("привет", "здравств") {
            self = .greeting
        } else {
            self = .unknown
        }
    }

    private static func exercise(in text: StemMatcher) -> Exercise? {
        if text.has("отжим", "отжат") { return .pushUp }
        if text.has("выпад") { return .lunge }
        if text.has("присед", "присяд") { return .squat }
        return nil
    }

    private static func mentionsPain(_ text: StemMatcher) -> Bool {
        // "боль" also begins "больше" and "большой".
        text.has("боль", except: ["больш"])
            || text.hasWord("боли", "болям", "болями", "болях", "болей", "ноет", "ноют", "тошнит", "сводит", "свело", "потянул", "потянула")
            || text.has(
                "болит", "болят", "болел", "болез", "заболе", "разболе", "побалив",
                "травм", "растяжени", "вывих", "ушиб", "перелом", "хруст", "онеме", "немее",
                "опух", "отек", "судорог", "головокруж", "кружит", "обморок", "задыха"
            )
    }

    private static func asksAboutVolume(_ text: StemMatcher) -> Bool {
        // "подходит" and "повтори" are different words.
        if text.has("подход", except: ["подходит", "подходящ"]) || text.has("повторе", "нагрузк", "отдыха") {
            return true
        }
        guard text.has("сколько", "часто") else { return false }
        return text.hasWord("раз") || text.has("дела", "трениров", "занима", "отжим", "присед", "выпад")
    }
}
