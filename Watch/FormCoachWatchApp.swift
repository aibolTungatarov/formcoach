import HealthKit
import SwiftUI
import WatchKit

@main
struct FormCoachWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchAppDelegate

    var body: some Scene {
        WindowGroup {
            WatchWorkoutView(model: delegate.model)
        }
    }
}

@MainActor
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    let model = WatchWorkoutModel()

    func applicationDidFinishLaunching() {
        model.activate()
    }

    /// The phone started a workout and opened this app.
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        model.workoutWasLaunchedFromPhone()
    }
}
