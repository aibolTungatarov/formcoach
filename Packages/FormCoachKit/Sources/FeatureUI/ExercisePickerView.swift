import SwiftUI
import FormEngine

/// List of supported exercises; tapping one opens the workout screen.
public struct ExercisePickerView: View {
    @State private var router = WorkoutRouter.shared

    public init() {}

    public var body: some View {
        NavigationStack(path: $router.path) {
            ScrollView {
                VStack(spacing: 16) {
                    ExerciseDetectionCard { router.isDetectingExercise = true }
                    ForEach(Exercise.allCases) { exercise in
                        NavigationLink(value: exercise) {
                            ExerciseCard(exercise: exercise)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding()
            }
            .navigationTitle("Тренировка")
            .navigationDestination(for: Exercise.self) { exercise in
                // Siri can replace one exercise with another; the new one needs its own session.
                WorkoutView(exercise: exercise)
                    .id(exercise)
            }
        }
        .detectsExercise(with: router)
    }
}

struct ExerciseCard: View {
    let exercise: Exercise

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: exercise.symbolName)
                .font(.title)
                .foregroundStyle(.tint)
                .frame(width: 56, height: 56)
                .background(Color.accentColor.opacity(0.15), in: .rect(cornerRadius: 14))

            VStack(alignment: .leading, spacing: 6) {
                Text(exercise.displayName)
                    .font(.headline)
                Text(exercise.shortDescription)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Label(exercise.cameraHint, systemImage: "camera.viewfinder")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .padding(.top, 4)
        }
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 20))
        .contentShape(.rect(cornerRadius: 20))
    }
}

#Preview {
    ExercisePickerView()
}
