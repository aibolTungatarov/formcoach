import FormEngine

/// Concrete cues for the issues FormEngine detects. Issues arrive as Russian titles,
/// so they are recognized by word stems rather than by exact text.
enum TechniqueAdvice {
    static func tip(for issue: String, exercise: Exercise) -> String {
        let text = StemMatcher(issue)
        if text.has("глубин", "глубок", "глубж", "амплитуд", "недосед") {
            return switch exercise {
            case .squat: "Опускайся, пока бёдра не станут параллельны полу."
            case .pushUp: "Опускай грудь ниже, до прямого угла в локтях."
            case .lunge: "Опускай заднее колено почти до пола."
            }
        }
        if text.has("таз", "бедр", "поясниц", "провис", "прогиб") {
            return text.has("высок", "поднят", "вверх", "задран")
                ? "Опусти таз, чтобы тело вытянулось в прямую линию."
                : "Напряги пресс и ягодицы, держи тело прямой линией."
        }
        if text.has("колен") {
            return exercise == .lunge
                ? "Сделай шаг длиннее и держи переднее колено над стопой."
                : "Направляй колени в сторону носков, будто раздвигаешь пол стопами."
        }
        if text.has("корпус", "спин", "наклон", "груд", "торс") {
            return "Смотри вперёд, держи грудь выше и напряги пресс."
        }
        return "Замедли движение и следи за этим в каждом повторении."
    }
}
