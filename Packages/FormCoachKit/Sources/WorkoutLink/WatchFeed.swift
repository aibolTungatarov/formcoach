import Foundation

/// One message from the phone to the watch, as a WatchConnectivity dictionary.
public struct WatchMessage: Equatable, Sendable {
    /// `nil` when no workout is going on.
    public var state: LiveWorkoutState?
    public var sentAt: Date

    private static let key = "workout"

    private struct Payload: Codable {
        var state: LiveWorkoutState?
        var sentAt: Date
    }

    public init(state: LiveWorkoutState?, sentAt: Date = .now) {
        self.state = state
        self.sentAt = sentAt
    }

    /// `nil` for a message this version can't read, e.g. with an exercise it doesn't know.
    public init?(dictionary: [String: Any]) {
        guard let data = dictionary[Self.key] as? Data,
              let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
        self.init(state: payload.state, sentAt: payload.sentAt)
    }

    public var dictionary: [String: Any] {
        guard let data = try? JSONEncoder().encode(Payload(state: state, sentAt: sentAt)) else { return [:] }
        return [Self.key: data]
    }
}

/// The watch's view of the workout. The same state arrives both as a message and as the
/// application context, in any order, so older messages are ignored.
public struct WatchFeed: Equatable, Sendable {
    /// Without news for this long the phone is considered gone: no set lasts that long.
    public static let staleInterval: TimeInterval = 15 * 60

    public private(set) var state: LiveWorkoutState?
    private var lastSentAt: Date?

    public init() {}

    /// Returns `false` when the message is out of date.
    @discardableResult
    public mutating func receive(_ message: WatchMessage, now: Date = .now) -> Bool {
        if let lastSentAt, message.sentAt <= lastSentAt { return false }
        lastSentAt = message.sentAt
        // The context survives app restarts, so it may describe a workout that ended long ago.
        state = now.timeIntervalSince(message.sentAt) < Self.staleInterval ? message.state : nil
        return true
    }

    /// Whether the watch should measure the heart rate now.
    public var needsHeartRate: Bool {
        switch state?.phase {
        case .preparing, .active, .paused, .resting: true
        case .finished, nil: false
        }
    }
}
