import FormEngine

public extension Exercise {
    /// Where to put the phone so the pose detector sees the important joints.
    var cameraHint: String {
        switch self {
        case .squat: String(localized: "Камера сбоку, 2–3 м, на уровне пояса")
        case .pushUp: String(localized: "Камера сбоку на полу, 2 м")
        case .lunge: String(localized: "Камера сбоку, 3 м, видно всё тело")
        }
    }

    /// Short description of what the coach checks.
    /// Named `shortDescription` to avoid clashing with `CustomStringConvertible.description`.
    var shortDescription: String {
        switch self {
        case .squat: String(localized: "Глубина, положение коленей и наклон спины")
        case .pushUp: String(localized: "Прямая линия корпуса и амплитуда в локтях")
        case .lunge: String(localized: "Угол в коленях и устойчивость корпуса")
        }
    }
}
