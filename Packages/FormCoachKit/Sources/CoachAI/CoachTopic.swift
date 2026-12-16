import FormEngine

/// What a chat question is about, as far as word stems can tell.
///
/// Russian and English are always both recognized, whatever the interface language is.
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
        } else if text.has("калори", "похуд", "диет", "питани", "белк", "жир", "штанг", "гантел", "подтяг", "планк", "пресс",
                          "calor", "diet", "nutrition", "protein", "barbell", "dumbbell", "plank", "pullup")
                    || text.hasWord("вес", "веса", "весом", "сон", "сна", "бег", "бегать",
                                    "weight", "fat", "abs", "sleep", "run", "running", "pull", "chin") {
            // An exercise may be named too ("сколько калорий сжигают приседания"), but advice about it
            // would not answer the question.
            self = .unknown
        } else if text.has("прогресс", "статистик", "истори", "динамик", "успех", "результат", "progress", "statistic", "history", "results")
                    || (text.has("последн", "прошл", "last", "latest", "previous", "recent")
                        && text.has("трениров", "подход", "workout", "training", "session", "set")) {
            self = .progress(exercise)
        } else if text.has("план", "программ", "расписани", "график", "plan", "program", "schedule", "routine") {
            self = .plan
        } else if Self.asksAboutVolume(text) {
            self = .volume
        } else if exercise == .pushUp {
            self = .pushUps
        } else if exercise == .lunge {
            self = .lunges
        } else if text.has("колен", "knee") {
            self = .knees
        } else if text.has("глуб", "амплитуд", "deep", "depth")
                    || (exercise == .squat && text.hasWord("ниже", "низко", "low", "lower")) {
            self = .depth
        } else if exercise == nil, text.has("провис", "sag") || text.hasWord("таз", "таза", "тазом", "hips") {
            self = .pushUps
        } else if text.has("спин", "корпус", "поясниц", "наклон", "осанк", "spine", "torso", "chest", "posture", "lean")
                    || text.hasWord("back") {
            self = .back
        } else if exercise == .squat {
            self = .squats
        } else if text.has("камер", "телефон", "снима", "camera", "phone", "film") {
            self = .camera
        } else if text.has("спасиб", "благодар", "thank") {
            self = .thanks
        } else if text.has("привет", "здравств") || text.hasWord("hello", "hi", "hey") {
            self = .greeting
        } else {
            self = .unknown
        }
    }

    private static func exercise(in text: StemMatcher) -> Exercise? {
        if text.has("отжим", "отжат", "pushup") || text.hasWord("push") { return .pushUp }
        if text.has("выпад", "lung") { return .lunge }
        if text.has("присед", "присяд", "squat") { return .squat }
        return nil
    }

    private static func mentionsPain(_ text: StemMatcher) -> Bool {
        // "боль" also begins "больше" and "большой".
        text.has("боль", except: ["больш"])
            || text.hasWord("боли", "болям", "болями", "болях", "болей", "ноет", "ноют", "тошнит", "сводит", "свело", "потянул", "потянула",
                            "ache", "aches", "aching", "sore", "soreness", "numb", "numbness", "hurt", "hurts", "hurting",
                            "strain", "strained", "pulled", "popped", "popping")
            || text.has(
                "болит", "болят", "болел", "болез", "заболе", "разболе", "побалив",
                "травм", "растяжени", "вывих", "ушиб", "перелом", "хруст", "онеме", "немее",
                "опух", "отек", "судорог", "головокруж", "кружит", "обморок", "задыха",
                "pain", "injur", "sprain", "dizz", "swell", "swollen", "cramp", "faint", "nausea", "breathless"
            )
    }

    private static func asksAboutVolume(_ text: StemMatcher) -> Bool {
        // "подходит" and "повтори" are different words.
        if text.has("подход", except: ["подходит", "подходящ"]) || text.has("повторе", "нагрузк", "отдыха") || text.hasWord("reps", "repetitions", "sets", "rest") {
            return true
        }
        guard text.has("сколько", "часто", "many", "often", "much") else { return false }
        return text.hasWord("раз") || text.has("дела", "трениров", "занима", "отжим", "присед", "выпад",
                                            "train", "workout", "exercis", "push", "squat", "lung")
    }
}
