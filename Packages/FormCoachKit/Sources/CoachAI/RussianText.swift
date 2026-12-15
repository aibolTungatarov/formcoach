import Foundation

/// Counted nouns used in coach texts.
enum RussianText {
    static func reps(_ n: Int) -> String {
        "\(n) \(TemplateCoachService.plural(n, one: "повторение", few: "повторения", many: "повторений"))"
    }

    static func sets(_ n: Int) -> String {
        "\(n) \(TemplateCoachService.plural(n, one: "подход", few: "подхода", many: "подходов"))"
    }

    static func points(_ n: Int) -> String {
        "\(n) \(TemplateCoachService.plural(n, one: "балл", few: "балла", many: "баллов"))"
    }

    static func times(_ n: Int) -> String {
        "\(n) \(TemplateCoachService.plural(n, one: "раз", few: "раза", many: "раз"))"
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Shortens to `limit` characters, ending with an ellipsis when cut.
    func truncated(to limit: Int) -> String {
        count <= limit ? self : String(prefix(max(limit - 1, 0))).trimmed + "…"
    }
}
