extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Shortens to `limit` characters, ending with an ellipsis when cut.
    func truncated(to limit: Int) -> String {
        count <= limit ? self : String(prefix(max(limit - 1, 0))).trimmed + "…"
    }
}
