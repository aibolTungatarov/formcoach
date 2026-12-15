import SwiftUI
import FormEngine

/// List of supported exercises; tapping one opens the workout screen.
public struct ExercisePickerView: View {
    public init() {}

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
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
                WorkoutView(exercise: exercise)
            }
        }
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
