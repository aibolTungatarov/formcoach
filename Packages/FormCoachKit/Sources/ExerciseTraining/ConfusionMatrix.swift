import ExerciseML
import Foundation

/// Counts of predictions by true label.
public struct ConfusionMatrix: Sendable, Equatable {
    private var counts: [ExerciseLabel: [ExerciseLabel: Int]] = [:]

    public init() {}

    public mutating func add(actual: ExerciseLabel, predicted: ExerciseLabel) {
        counts[actual, default: [:]][predicted, default: 0] += 1
    }

    public func count(actual: ExerciseLabel, predicted: ExerciseLabel) -> Int {
        counts[actual]?[predicted] ?? 0
    }

    public var total: Int { counts.values.reduce(0) { $0 + $1.values.reduce(0, +) } }

    public var accuracy: Double? {
        share(ExerciseLabel.allCases.reduce(0) { $0 + count(actual: $1, predicted: $1) }, of: total)
    }

    /// Share of the windows with this label that were recognized.
    public func recall(_ label: ExerciseLabel) -> Double? {
        share(count(actual: label, predicted: label), of: counts[label]?.values.reduce(0, +) ?? 0)
    }

    /// Share of the windows given this label that really have it.
    public func precision(_ label: ExerciseLabel) -> Double? {
        share(
            count(actual: label, predicted: label),
            of: ExerciseLabel.allCases.reduce(0) { $0 + count(actual: $1, predicted: label) }
        )
    }

    private func share(_ part: Int, of whole: Int) -> Double? {
        whole == 0 ? nil : Double(part) / Double(whole)
    }

    /// Rows are the true labels, columns the predicted ones.
    public var markdown: String {
        func percent(_ value: Double?) -> String { value.map { String(format: "%.1f%%", $0 * 100) } ?? "–" }
        let labels = ExerciseLabel.allCases
        var lines = [
            "| actual \\ predicted | " + labels.map(\.rawValue).joined(separator: " | ") + " | recall |",
            "|---|" + String(repeating: "---:|", count: labels.count + 1),
        ]
        for actual in labels {
            let cells = labels.map { String(count(actual: actual, predicted: $0)) }
            lines.append("| **\(actual.rawValue)** | " + cells.joined(separator: " | ") + " | \(percent(recall(actual))) |")
        }
        lines.append("| precision | " + labels.map { percent(precision($0)) }.joined(separator: " | ") + " | |")
        return lines.joined(separator: "\n")
    }
}
