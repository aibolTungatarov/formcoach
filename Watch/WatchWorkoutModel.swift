import Foundation
import Observation
import WatchConnectivity
import WorkoutLink

/// Receives the set from the phone and measures the heart rate while it goes on.
@MainActor
@Observable
final class WatchWorkoutModel: NSObject {
    private(set) var feed = WatchFeed()
    private(set) var isPhoneReachable = false
    let heartRate = HeartRateMonitor()

    /// Call once, at launch.
    func activate() {
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// The system expects a workout session soon after such a launch; the state follows.
    func workoutWasLaunchedFromPhone() {
        heartRate.start()
    }

    /// A button press. Without the phone nearby it is dropped, and the buttons are disabled.
    func send(_ command: WatchCommand) {
        guard WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(command.dictionary, replyHandler: nil) { _ in }
    }

    private func updateReachability() {
        isPhoneReachable = WCSession.default.isReachable
    }

    private func receive(_ message: WatchMessage?) {
        guard let message, feed.receive(message) else { return }
        if feed.needsHeartRate { heartRate.start() } else { heartRate.stop() }
    }
}

extension WatchWorkoutModel: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?
    ) {
        // What was sent while the app was closed.
        let message = WatchMessage(dictionary: session.receivedApplicationContext)
        Task { @MainActor in
            updateReachability()
            receive(message)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in updateReachability() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let message = WatchMessage(dictionary: applicationContext)
        Task { @MainActor in receive(message) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let message = WatchMessage(dictionary: message)
        Task { @MainActor in receive(message) }
    }
}
