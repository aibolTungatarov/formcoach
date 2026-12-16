import FormEngine
import Observation

/// Navigation that can be driven from outside the screens, by Siri and Shortcuts.
@MainActor
@Observable
public final class WorkoutRouter {
    public static let shared = WorkoutRouter()

    enum Tab: Hashable {
        case workout, progress, coach
    }

    var tab = Tab.workout
    /// The exercise whose workout screen is open, if any.
    var path: [Exercise] = []
    /// Whether the screen that recognizes the exercise is open.
    var isDetectingExercise = false
    /// Reps already counted in the open set; they would be lost if the screen were replaced.
    @ObservationIgnored var hasUnsavedReps = false

    init() {}

    /// Opens the workout screen. A set with reps in it is never thrown away: then the app just
    /// shows that set. During onboarding the workout opens once it is finished.
    public func startWorkout(_ exercise: Exercise) {
        tab = .workout
        isDetectingExercise = false
        guard !hasUnsavedReps, path != [exercise] else { return }
        path = [exercise]
    }
}
