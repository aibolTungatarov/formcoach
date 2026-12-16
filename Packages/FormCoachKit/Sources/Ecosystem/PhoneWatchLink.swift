#if os(iOS)
import Foundation
import WatchConnectivity
import WorkoutLink

/// Sends the workout to the watch app.
@MainActor
public final class PhoneWatchLink: NSObject, WorkoutStateSink {
    private let session: WCSession
    private let health: HealthSync
    private var latest: WatchMessage?
    /// Called when the user presses a button on the watch.
    public var onCommand: ((WatchCommand) -> Void)?

    /// `nil` on devices that can't have a watch.
    public init?(health: HealthSync) {
        guard WCSession.isSupported() else { return nil }
        session = .default
        self.health = health
        super.init()
        session.delegate = self
        session.activate()
    }

    public func update(_ state: LiveWorkoutState?) {
        let isNewWorkout = latest?.state == nil && state != nil
        latest = WatchMessage(state: state)
        deliver()
        if isNewWorkout, canDeliver, !session.isReachable {
            Task { await health.startWatchApp() }
        }
    }

    private var canDeliver: Bool {
        session.activationState == .activated && session.isPaired && session.isWatchAppInstalled
    }

    private func deliver() {
        guard canDeliver, let latest else { return }
        // The context waits for a sleeping watch; the message is faster when the app is open.
        try? session.updateApplicationContext(latest.dictionary)
        if session.isReachable {
            session.sendMessage(latest.dictionary, replyHandler: nil) { _ in }
        }
    }
}

extension PhoneWatchLink: WCSessionDelegate {
    public nonisolated func session(
        _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?
    ) {
        Task { @MainActor in deliver() }
    }

    public nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let command = WatchCommand(dictionary: message) else { return }
        Task { @MainActor in onCommand?(command) }
    }

    public nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in deliver() }
    }

    public nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in deliver() }
    }

    public nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    public nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // The user switched to another watch.
        session.activate()
    }
}
#endif
