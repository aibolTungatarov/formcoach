import SwiftUI
import FormEngine
import PoseKit
import Persistence
import SwiftData

/// Full-screen workout: camera preview, skeleton overlay, rep counter, set timer and controls.
public struct WorkoutView: View {
    private let exercise: Exercise
    @State private var session: LiveWorkoutSession
    @State private var feedback = WorkoutFeedback()
    @State private var report: SetReport?
    @State private var rest = RestTimer(startedAt: .now, duration: 0)
    @AppStorage(AppStorageKeys.voiceCues) private var isVoiceOn = true
    @State private var isEmptySetAlertPresented = false
    /// The finished set that could not be saved, while the user decides what to do with it.
    @State private var unsavedSet: FinishedSet?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    public init(exercise: Exercise) {
        self.exercise = exercise
        _session = State(initialValue: LiveWorkoutSession(exercise: exercise))
    }

    public var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            switch session.phase {
            case .cameraDenied:
                CameraDeniedView()
            case .failed:
                ContentUnavailableView {
                    Label("Не удалось запустить камеру", systemImage: "video.slash")
                } actions: {
                    Button("Повторить") { session.start() }
                        .buttonStyle(.glassProminent)
                }
            case .idle, .starting, .running, .stopped:
                WorkoutPicture(session: session)
                    .ignoresSafeArea()
                WorkoutHUD(session: session, finish: finish)
            case .positioning:
                WorkoutPicture(session: session)
                    .ignoresSafeArea()
                StartGuideView(
                    state: session.startState,
                    exercise: exercise,
                    setNumber: session.setNumber,
                    startNow: session.startCounting
                )
            }
        }
        .environment(\.colorScheme, .dark)
        .navigationTitle(exercise.displayName)
        .inlineNavigationTitle()
        .darkNavigationBar()
        .hiddenTabBar()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(
                    isVoiceOn ? "Выключить голос" : "Включить голос",
                    systemImage: isVoiceOn ? "speaker.wave.2.fill" : "speaker.slash.fill"
                ) {
                    isVoiceOn.toggle()
                    if !isVoiceOn { feedback.silence() }
                }
            }
            if session.cameraState != nil {
                ToolbarItem(placement: .primaryAction) {
                    Button("Сменить камеру", systemImage: "arrow.triangle.2.circlepath.camera") {
                        session.switchCamera()
                    }
                }
            }
        }
        .navigationDestination(item: $report) { report in
            SetReportView(report: report)
                .safeAreaInset(edge: .bottom) {
                    RestBar(
                        timer: $rest,
                        nextSet: session.setNumber + 1,
                        onOver: {
                            feedback.restIsOver(nextSet: session.setNumber + 1)
                            setScreenAlwaysOn(false)
                        },
                        // Returning to this screen starts the set.
                        onNext: { self.report = nil }
                    )
                    .showsRestOutsideApp(session: session, score: report.score, rest: rest) { self.report = nil }
                    .onAppear { setScreenAlwaysOn(true) }
                    // After a return to the workout, the workout itself keeps the screen on.
                    .onDisappear { if self.report != nil { setScreenAlwaysOn(false) } }
                }
        }
        .alert("Нет засчитанных повторений", isPresented: $isEmptySetAlertPresented) {
            Button("Продолжить подход", role: .cancel) { session.resume() }
            Button("Выйти", role: .destructive) { dismiss() }
        } message: {
            Text("Встань в кадр целиком и сделай хотя бы одно полное повторение — тогда появится разбор.")
        }
        .alert(
            "Не удалось сохранить подход",
            isPresented: Binding(get: { unsavedSet != nil }, set: { if !$0 { unsavedSet = nil } }),
            presenting: unsavedSet
        ) { set in
            Button("Повторить") { save(set) }
            Button("Показать без сохранения", role: .cancel) { report = set.unsavedReport }
        } message: { _ in
            Text("Проверь, есть ли на iPhone свободное место.")
        }
        .showsWorkoutOutsideApp(session: session, report: report, finish: finish)
        // Coming back from the report starts a new set.
        .onAppear {
            feedback.follow(session)
            session.start(number: (try? WorkoutRecorder.upcomingSetNumber(in: modelContext)) ?? 1)
            setScreenAlwaysOn(true)
        }
        .onDisappear {
            session.stop()
            // The report counts down the rest, so the screen stays on there.
            if report == nil {
                feedback.silence()
                setScreenAlwaysOn(false)
            }
        }
        .onChange(of: scenePhase) {
            // The user may be returning from Settings.
            if scenePhase == .active, session.phase == .cameraDenied { session.start() }
        }
    }

    private func finish() {
        guard session.repCount > 0 else {
            // A report without reps would only say "0 из 100".
            session.pause()
            isEmptySetAlertPresented = true
            return
        }
        session.stop()
        rest = RestTimer(startedAt: .now, duration: FeedbackSettings(defaults: .standard).restDuration)
        save(FinishedSet(
            exercise: exercise,
            startedAt: session.startedAt ?? .now,
            duration: session.elapsed,
            reps: session.completedReps
        ))
    }

    private func save(_ set: FinishedSet) {
        do {
            report = try set.save(in: modelContext)
        } catch {
            // The alert's own dismissal clears `unsavedSet`, so a retry must set it afterwards.
            Task { unsavedSet = set }
        }
    }

    /// The phone stands a few meters away during a set, so nobody can keep it awake by touch.
    private func setScreenAlwaysOn(_ isOn: Bool) {
        #if os(iOS)
        UIApplication.shared.isIdleTimerDisabled = isOn
        #endif
    }
}

// MARK: - Picture

/// Camera preview with the skeleton. Both fill the same bounds, so they line up.
private struct WorkoutPicture: View {
    let session: LiveWorkoutSession

    var body: some View {
        ZStack {
            #if os(iOS)
            if let camera = session.camera, let state = session.cameraState {
                CameraPreview(camera: camera, position: state.position)
            }
            #endif
            SkeletonOverlay(
                frame: session.frame,
                problemJoints: session.problemJoints,
                imageAspectRatio: session.imageAspectRatio
            )
            .opacity(session.isPaused ? 0.35 : 1)
        }
    }
}

// MARK: - Controls

private struct WorkoutHUD: View {
    let session: LiveWorkoutSession
    let finish: () -> Void
    @AppStorage(AppStorageKeys.voiceCues) private var isVoiceOn = true
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 16) {
            topBar
            if let notice = cameraNotice {
                banner(notice, systemImage: "video.slash.fill", tint: .gray)
            } else if session.cameraState?.isThrottled == true, session.currentIssue == nil {
                banner(
                    String(localized: "iPhone нагрелся, техника проверяется реже"),
                    systemImage: "thermometer.high", tint: .gray
                )
            } else if let issue = session.currentIssue {
                banner(issue.cue, systemImage: issue.symbolName, tint: issue.tint)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
            Spacer()
            if verticalSizeClass == .compact {
                HStack(spacing: 16) {
                    repCounter(size: 48)
                    controls
                }
            } else {
                repCounter(size: 96)
                controls
            }
        }
        .padding()
        .animation(.snappy, value: session.currentIssue)
        // Text above this size would cover the camera picture.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .onChange(of: session.currentIssue) { _, issue in
            // With voice cues on, the coach already says it.
            guard let issue, !isVoiceOn else { return }
            AccessibilityNotification.Announcement(issue.cue).post()
        }
    }

    private var topBar: some View {
        HStack {
            // Large text would not fit beside the timer, and the start guide has already shown it.
            if !typeSize.isAccessibilitySize {
                Label(session.exercise.cameraHint, systemImage: "camera.viewfinder")
                    .font(.caption)
                    .lineLimit(2)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .glassEffect()
            }
            Spacer()
            if session.isDemo {
                Text("Демо")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .glassEffect(.regular.tint(Color.orange.opacity(0.5)))
            }
            ElapsedTimeLabel(session: session)
        }
        .foregroundStyle(.white)
    }

    /// Explains why the picture is frozen, if it is.
    private var cameraNotice: String? {
        switch session.cameraState?.interruption {
        case .inUseByAnotherApp: String(localized: "Камера занята другим приложением")
        case .overheated: String(localized: "iPhone перегрелся, камера приостановлена")
        case .other: String(localized: "Камера приостановлена")
        case nil: nil
        }
    }

    private func banner(_ text: String, systemImage: String, tint: Color) -> some View {
        Label(text, systemImage: systemImage)
            .font(.title3.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .glassEffect(.regular.tint(tint.opacity(0.6)), in: .rect(cornerRadius: 16))
    }

    private func repCounter(size: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text("\(session.repCount)")
                .font(.system(size: size, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .snappy, value: session.repCount)
            Text(session.isPaused ? "пауза" : "\(CountText.repsNoun(session.repCount)) · подход \(session.setNumber)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 32)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .accessibilityElement(children: .combine)
        // VoiceOver asks for the value again by itself while it keeps changing.
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var controls: some View {
        // Side by side if the labels fit on one line, otherwise one below the other.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { controlButtons }
            VStack(spacing: 12) { controlButtons }
        }
        .controlSize(.large)
        .font(.headline)
        .disabled(session.phase != .running)
    }

    @ViewBuilder
    private var controlButtons: some View {
        Button {
            session.togglePause()
        } label: {
            Label(
                session.isPaused ? "Продолжить" : "Пауза",
                systemImage: session.isPaused ? "play.fill" : "pause.fill"
            )
            .lineLimit(1)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glass)

        Button(action: finish) {
            Label("Завершить", systemImage: "flag.checkered")
                .lineLimit(1)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.glassProminent)
    }
}

/// A separate view, so that the time, which changes with every frame, redraws nothing else.
private struct ElapsedTimeLabel: View {
    let session: LiveWorkoutSession

    var body: some View {
        Label(
            Duration.seconds(session.elapsed).formatted(.time(pattern: .minuteSecond(padMinuteToLength: 1))),
            systemImage: "timer"
        )
        .font(.headline.monospacedDigit())
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassEffect()
    }
}

// MARK: - Camera access

/// Shown instead of the workout when the user has not allowed camera access.
private struct CameraDeniedView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        ContentUnavailableView {
            Label("Нет доступа к камере", systemImage: "video.slash")
        } description: {
            Text("FormCoach видит твою позу через камеру и по ней проверяет технику. Видео не покидает iPhone. Разреши доступ в Настройках.")
        } actions: {
            #if os(iOS)
            Button("Открыть Настройки") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .buttonStyle(.glassProminent)
            #endif
        }
    }
}

extension FormIssue {
    fileprivate var symbolName: String {
        self == .bodyNotVisible ? "figure.stand" : "exclamationmark.triangle.fill"
    }

    fileprivate var tint: Color {
        switch severity {
        case .info: .blue
        case .warning: .orange
        case .critical: .red
        }
    }
}

#Preview {
    NavigationStack {
        WorkoutView(exercise: .squat)
    }
}
