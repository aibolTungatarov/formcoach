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
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Beside an icon, very large text would break into single syllables.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        layout {
            ExerciseIcon(symbolName: exercise.symbolName, size: 56, textStyle: .title)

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
                .accessibilityHidden(true)
        }
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 20))
        .contentShape(.rect(cornerRadius: 20))
    }
}

/// Exercise symbol on a tinted tile that grows together with the text.
struct ExerciseIcon: View {
    let symbolName: String
    @ScaledMetric private var size: CGFloat

    init(symbolName: String, size: CGFloat, textStyle: Font.TextStyle) {
        self.symbolName = symbolName
        _size = ScaledMetric(wrappedValue: size, relativeTo: textStyle)
    }

    var body: some View {
        Image(systemName: symbolName)
            .resizable()
            .scaledToFit()
            .padding(size * 0.18)
            .foregroundStyle(.tint)
            .frame(width: size, height: size)
            .background(Color.accentColor.opacity(0.15), in: .rect(cornerRadius: size / 4))
            .accessibilityHidden(true)
    }
}

#Preview {
    ExercisePickerView()
}
