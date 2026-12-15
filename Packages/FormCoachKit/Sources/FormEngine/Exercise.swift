import Foundation

/// Exercises supported by the MVP.
public enum Exercise: String, CaseIterable, Sendable, Codable, Identifiable {
    case squat, pushUp, lunge

    public var id: String { rawValue }
}
