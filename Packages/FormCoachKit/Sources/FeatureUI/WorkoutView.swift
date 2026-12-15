import SwiftUI
import FormEngine

/// Drives the workout screen with a looping demo squat until the real camera pipeline lands.
@MainActor
@Observable
final class DemoWorkoutSession {
    static let repDuration: TimeInterval = 2.6

    private(set) var isPaused = false
    private var accumulated: TimeInterval = 0
    private var runningSince: Date? = .now

    func elapsed(at date: Date) -> TimeInterval {
        accumulated + (runningSince.map { max(0, date.timeIntervalSince($0)) } ?? 0)
    }

    func togglePause() {
        if isPaused { resume() } else { pause() }
    }

    func pause() {
        guard let start = runningSince else { return }
        accumulated += Date.now.timeIntervalSince(start)
        runningSince = nil
        isPaused = true
    }

    func resume() {
        guard runningSince == nil else { return }
        runningSince = .now
        isPaused = false
    }

    struct Snapshot {
        var frame: PoseFrame
        var reps: Int
        var problems: Set<Joint>
    }

    static func snapshot(elapsed: TimeInterval) -> Snapshot {
        let reps = Int(elapsed / repDuration)
        let phase = elapsed.truncatingRemainder(dividingBy: repDuration) / repDuration
        // Every third rep the "knees cave in" near the bottom, to show problem highlighting.
        let nearBottom = abs(phase - 0.5) < 0.2
        let problems: Set<Joint> = (reps % 3 == 1 && nearBottom) ? [.leftKnee, .rightKnee] : []
        return Snapshot(
            frame: DemoData.squatFrame(phase: phase, timestamp: elapsed),
            reps: reps,
            problems: problems
        )
    }
}

/// Full-screen workout: camera (placeholder), skeleton overlay, rep counter, set timer and controls.
public struct WorkoutView: View {
    private let exercise: Exercise
    @State private var session = DemoWorkoutSession()
    @State private var report: SetReport?

    public init(exercise: Exercise) {
        self.exercise = exercise
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: session.isPaused)) { context in
            let elapsed = session.elapsed(at: context.date)
            let snapshot = DemoWorkoutSession.snapshot(elapsed: elapsed)

            ZStack {
                cameraPlaceholder

                SkeletonOverlay(frame: snapshot.frame, problemJoints: snapshot.problems)
                    .ignoresSafeArea()

                VStack(spacing: 16) {
                    topBar(elapsed: elapsed)
                    if !snapshot.problems.isEmpty {
                        problemBanner
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    Spacer()
                    repCounter(snapshot.reps)
                    controls(reps: snapshot.reps, elapsed: elapsed)
                }
                .padding()
                .animation(.snappy, value: snapshot.problems.isEmpty)
            }
        }
        .environment(\.colorScheme, .dark)
        .navigationTitle(exercise.displayName)
        .inlineNavigationTitle()
        .hiddenTabBar()
        .navigationDestination(item: $report) { report in
            SetReportView(report: report)
        }
    }

    // MARK: - Pieces

    private var cameraPlaceholder: some View {
        ZStack {
            Color.black
            VStack(spacing: 8) {
                Image(systemName: "camera")
                    .font(.largeTitle)
                Text("Камера появится на этапе 1")
                    .font(.callout)
            }
            .foregroundStyle(.white.opacity(0.35))
            .offset(y: -120)
        }
        .ignoresSafeArea()
    }

    private func topBar(elapsed: TimeInterval) -> some View {
        HStack {
            Label(exercise.cameraHint, systemImage: "camera.viewfinder")
                .font(.caption)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .glassEffect()
            Spacer()
            Label(Self.format(elapsed), systemImage: "timer")
                .font(.headline.monospacedDigit())
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glassEffect()
        }
        .foregroundStyle(.white)
    }

    private var problemBanner: some View {
        Label("Колени заваливаются внутрь — разведи их по линии носков", systemImage: "exclamationmark.triangle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassEffect(.regular.tint(Color.red.opacity(0.6)), in: .rect(cornerRadius: 16))
    }

    private func repCounter(_ reps: Int) -> some View {
        VStack(spacing: 0) {
            Text("\(reps)")
                .font(.system(size: 96, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(.snappy, value: reps)
            Text("повторений")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 32)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
    }

    private func controls(reps: Int, elapsed: TimeInterval) -> some View {
        HStack(spacing: 16) {
            Button {
                session.togglePause()
            } label: {
                Label(
                    session.isPaused ? "Продолжить" : "Пауза",
                    systemImage: session.isPaused ? "play.fill" : "pause.fill"
                )
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)

            Button {
                session.pause()
                report = DemoData.sampleReport(exercise: exercise, repCount: reps, duration: elapsed)
            } label: {
                Label("Завершить", systemImage: "flag.checkered")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
        }
        .controlSize(.large)
        .font(.headline)
    }

    static func format(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }
}

#Preview {
    NavigationStack {
        WorkoutView(exercise: .squat)
    }
}
