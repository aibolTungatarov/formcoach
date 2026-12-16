import FormEngine

/// Concrete cues for the issues FormEngine detects. Issues arrive as titles in the app's language,
/// so they are recognized by word stems rather than by exact text.
enum TechniqueAdvice {
    static func tip(for issue: String, exercise: Exercise) -> String {
        let text = StemMatcher(issue)
        if text.has("глубин", "глубок", "глубж", "амплитуд", "недосед", "depth", "shallow", "deep") {
            return switch exercise {
            case .squat: localized(ru: "Опускайся, пока бёдра не станут параллельны полу.", en: "Go down until your thighs are parallel to the floor.")
            case .pushUp: localized(ru: "Опускай грудь ниже, до прямого угла в локтях.", en: "Lower your chest until your elbows are at a right angle.")
            case .lunge: localized(ru: "Опускай заднее колено почти до пола.", en: "Lower your back knee almost to the floor.")
            }
        }
        if text.has("таз", "бедр", "поясниц", "провис", "прогиб", "hip", "sag") {
            return text.has("высок", "поднят", "вверх", "задран", "high")
                ? localized(ru: "Опусти таз, чтобы тело вытянулось в прямую линию.", en: "Lower your hips so your body forms a straight line.")
                : localized(ru: "Напряги пресс и ягодицы, держи тело прямой линией.", en: "Brace your abs and glutes and keep your body in a straight line.")
        }
        if text.has("колен", "knee") {
            return exercise == .lunge
                ? localized(ru: "Сделай шаг длиннее и держи переднее колено над стопой.", en: "Take a longer step and keep your front knee over your foot.")
                : localized(ru: "Направляй колени в сторону носков, будто раздвигаешь пол стопами.", en: "Point your knees towards your toes, as if spreading the floor with your feet.")
        }
        if text.has("корпус", "спин", "наклон", "груд", "торс", "torso", "chest", "lean") {
            return localized(ru: "Смотри вперёд, держи грудь выше и напряги пресс.", en: "Look ahead, keep your chest up and brace your abs.")
        }
        return localized(ru: "Замедли движение и следи за этим в каждом повторении.", en: "Slow down and watch for this in every rep.")
    }
}
