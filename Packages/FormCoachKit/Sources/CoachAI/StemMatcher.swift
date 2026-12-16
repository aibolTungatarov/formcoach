import Foundation

/// Finds Russian words by their stems, so that one stem covers all grammatical forms.
struct StemMatcher: Sendable {
    let words: [String]

    init(_ text: String) {
        words = text.lowercased()
            .replacingOccurrences(of: "ё", with: "е")
            .split { !$0.isLetter }
            .map(String.init)
    }

    /// `true` if any word starts with one of `stems` and with none of `exceptions`.
    func has(_ stems: String..., except exceptions: [String] = []) -> Bool {
        words.contains { word in
            stems.contains { word.hasPrefix($0) } && !exceptions.contains { word.hasPrefix($0) }
        }
    }

    /// `true` if any word is exactly one of `candidates`. For short words whose stem is ambiguous.
    func hasWord(_ candidates: String...) -> Bool {
        words.contains { candidates.contains($0) }
    }
}
