import FormEngine
import SwiftUI

/// Shown before the set is counted: whether the athlete is in the picture and in position,
/// then the countdown. Large, because it is read from a few meters away.
struct StartGuideView: View {
    let state: SetStarter.State
    let exercise: Exercise
    let setNumber: Int
    let startNow: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            if case .countdown(let seconds) = state {
                Text("\(seconds)")
                    .font(.system(size: 180, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                    .accessibilityLabel("Старт через \(seconds)")
                Spacer()
            }
            VStack(spacing: 12) {
                Text("Подход \(setNumber)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Label(title, systemImage: symbolName)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                if case .notInFrame(let visible, let required) = state {
                    visibilityIndicator(visible: visible, required: required)
                    Label(exercise.cameraHint, systemImage: "camera.viewfinder")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(20)
            .glassEffect(.regular, in: .rect(cornerRadius: 28))

            Button(action: startNow) {
                Label("Начать сразу", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glass)
            .controlSize(.large)
            .font(.headline)
        }
        .foregroundStyle(.white)
        .padding()
        .background {
            // The frame the athlete has to be in; its color is readable from afar.
            RoundedRectangle(cornerRadius: 40)
                .strokeBorder(tint, lineWidth: 6)
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        .animation(reduceMotion ? nil : .snappy, value: state)
        // Text above this size would cover the camera picture.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func visibilityIndicator(visible: Int, required: Int) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                ForEach(0..<required, id: \.self) { index in
                    Capsule()
                        .fill(index < visible ? AnyShapeStyle(.green) : AnyShapeStyle(.white.opacity(0.25)))
                        .frame(height: 6)
                }
            }
            Text("Видно точек тела: \(visible) из \(required)")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        switch state {
        case .notInFrame: FormIssue.bodyNotVisible.cue
        case .notInStartPose: exercise.startPoseHint
        case .countdown, .started: String(localized: "Приготовься")
        }
    }

    private var symbolName: String {
        switch state {
        case .notInFrame: "person.crop.rectangle"
        case .notInStartPose: "figure.stand"
        case .countdown, .started: "checkmark.circle.fill"
        }
    }

    private var tint: Color {
        switch state {
        case .notInFrame: .red
        case .notInStartPose: .orange
        case .countdown, .started: .green
        }
    }
}

#Preview {
    StartGuideView(
        state: .notInFrame(visibleJoints: 2, requiredJoints: 4), exercise: .squat, setNumber: 1, startNow: {}
    )
    .background(.black)
}
