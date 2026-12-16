import FormEngine
import PoseKit
import SwiftUI

/// Camera screen that recognizes the exercise by the athlete's movement.
struct ExerciseDetectionView: View {
    let onSelect: (Exercise) -> Void
    let onCancel: () -> Void
    @State private var session = ExerciseDetectionSession()

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch session.phase {
            case .cameraDenied, .failed:
                problem
            case .starting, .watching, .recognized, .finished:
                picture
                    .ignoresSafeArea()
                VStack(spacing: 16) {
                    Spacer()
                    status
                    manualChoice
                }
                .padding()
            }
        }
        .foregroundStyle(.white)
        .overlay(alignment: .top) { topBar }
        .environment(\.colorScheme, .dark)
        .animation(.snappy, value: session.phase)
        .onAppear {
            session.onSelect = onSelect
            session.start()
            setScreenAlwaysOn(true)
        }
        .onDisappear { session.stop() }
    }

    private func cancel() {
        // After a selection the screen stays on: the workout takes over.
        setScreenAlwaysOn(false)
        onCancel()
    }

    private func setScreenAlwaysOn(_ isOn: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = isOn
        #endif
    }

    private var picture: some View {
        ZStack {
            #if os(iOS)
            if let camera = session.camera, let state = session.cameraState {
                CameraPreview(camera: camera, position: state.position)
            }
            #endif
            SkeletonOverlay(frame: session.frame, imageAspectRatio: session.imageAspectRatio)
        }
    }

    private var topBar: some View {
        HStack {
            Button("Закрыть", systemImage: "xmark", action: cancel)
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .controlSize(.large)
            Spacer()
            if session.isDemo {
                Text("Демо")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .glassEffect(.regular.tint(Color.orange.opacity(0.5)))
            }
        }
        .padding()
    }

    private var status: some View {
        VStack(spacing: 12) {
            if case .recognized(let exercise, let secondsLeft) = session.phase {
                Image(systemName: exercise.symbolName)
                    .font(.system(size: 56))
                Text(exercise.displayName)
                    .font(.largeTitle.bold())
                Text("Открою через \(secondsLeft)")
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Button("Не то, смотри ещё") { session.retry() }
                    .buttonStyle(.glass)
                    .controlSize(.large)
            } else {
                Label(
                    session.isBodyVisible ? "Делай упражнение — я узнаю его" : "Встань в кадр целиком, боком к камере",
                    systemImage: session.isBodyVisible ? "sparkle.magnifyingglass" : "person.crop.rectangle"
                )
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                ProgressView(value: session.progress)
                    .tint(.green)
                    .accessibilityHidden(true)
                Text("Хватит двух-трёх повторений")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .accessibilityElement(children: .contain)
    }

    private var manualChoice: some View {
        VStack(spacing: 8) {
            Text("Или выбери сам")
                .font(.footnote)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(Exercise.allCases) { exercise in
                    Button { session.select(exercise) } label: {
                        Text(exercise.displayName)
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)
                }
            }
            .controlSize(.large)
        }
    }

    /// The exercise can still be chosen by hand.
    private var problem: some View {
        VStack(spacing: 24) {
            ContentUnavailableView(
                session.phase == .cameraDenied ? "Нет доступа к камере" : "Не получилось распознать упражнение",
                systemImage: "video.slash",
                description: Text("Выбери упражнение сам.")
            )
            manualChoice
        }
        .padding()
    }
}

// MARK: - Entry point

/// Opens the detection from the exercise list.
struct ExerciseDetectionCard: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: "sparkle.magnifyingglass")
                    .font(.title)
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Определить упражнение")
                        .font(.headline)
                    Text("Начни двигаться — камера сама поймёт, что ты делаешь")
                        .font(.subheadline)
                        .opacity(0.85)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(.white)
            .padding()
            .background(Color.accentColor.gradient, in: .rect(cornerRadius: 20))
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// Presents the detection over the exercise list while `router.isDetectingExercise` is set.
    func detectsExercise(with router: WorkoutRouter) -> some View {
        modifier(ExerciseDetectionPresenter(router: router))
    }
}

private struct ExerciseDetectionPresenter: ViewModifier {
    @Bindable var router: WorkoutRouter

    func body(content: Content) -> some View {
        #if os(iOS)
        content.fullScreenCover(isPresented: $router.isDetectingExercise) { detection }
        #else
        content.sheet(isPresented: $router.isDetectingExercise) { detection }
        #endif
    }

    private var detection: some View {
        ExerciseDetectionView(
            onSelect: { router.startWorkout($0) },
            onCancel: { router.isDetectingExercise = false }
        )
    }
}

#Preview {
    ExerciseDetectionView(onSelect: { _ in }, onCancel: {})
}
