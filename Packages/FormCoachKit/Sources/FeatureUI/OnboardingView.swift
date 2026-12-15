import SwiftUI

/// First-launch flow: three explanation pages and a setup page with goal and level.
public struct OnboardingView: View {
    @AppStorage(AppStorageKeys.trainingGoal) private var goal: TrainingGoal = .technique
    @AppStorage(AppStorageKeys.trainingLevel) private var level: TrainingLevel = .beginner
    @State private var page = 0

    private let onFinish: () -> Void
    private let lastPage = 3

    public init(onFinish: @escaping () -> Void = {}) {
        self.onFinish = onFinish
    }

    public var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                OnboardingStep(
                    symbol: "figure.strengthtraining.functional",
                    title: "ИИ-тренер в кармане",
                    text: "FormCoach смотрит на тебя через камеру, считает повторения и подсказывает, как исправить технику — прямо во время подхода."
                )
                .tag(0)

                OnboardingStep(
                    symbol: "camera.viewfinder",
                    title: "Поставь телефон правильно",
                    text: "Поставь телефон на пол в 2–3 м сбоку, чтобы в кадр попадало всё тело — от головы до стоп."
                )
                .tag(1)

                OnboardingStep(
                    symbol: "lock.shield",
                    title: "Приватность",
                    text: "Видео не покидает устройство. Распознавание позы и разбор техники работают локально на iPhone."
                )
                .tag(2)

                setupPage
                    .tag(3)
            }
            .pagedTabViewStyle()

            Button {
                if page < lastPage {
                    withAnimation { page += 1 }
                } else {
                    onFinish()
                }
            } label: {
                Text(page < lastPage ? "Далее" : "Начать")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .padding()
        }
    }

    private var setupPage: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Расскажи о себе")
                .font(.largeTitle.bold())

            VStack(alignment: .leading, spacing: 8) {
                Text("Цель")
                    .font(.headline)
                Picker("Цель", selection: $goal) {
                    ForEach(TrainingGoal.allCases) { goal in
                        Text(goal.title).tag(goal)
                    }
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Уровень")
                    .font(.headline)
                Picker("Уровень", selection: $level) {
                    ForEach(TrainingLevel.allCases) { level in
                        Text(level.title).tag(level)
                    }
                }
                .pickerStyle(.segmented)
            }

            Text("Это поможет тренеру подбирать подсказки и нагрузку. Изменить можно в любой момент.")
                .font(.footnote)
                .foregroundStyle(.secondary)

            Spacer()
        }
        .padding(24)
        .padding(.top, 32)
    }
}

private struct OnboardingStep: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: symbol)
                .font(.system(size: 72))
                .foregroundStyle(.tint)
                .frame(width: 140, height: 140)
                .glassEffect(.regular, in: .circle)
            Text(title)
                .font(.title.bold())
                .multilineTextAlignment(.center)
            Text(text)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
            Spacer()
        }
        .padding(.horizontal, 32)
    }
}

enum AppStorageKeys {
    static let hasCompletedOnboarding = "hasCompletedOnboarding"
    static let trainingGoal = "trainingGoal"
    static let trainingLevel = "trainingLevel"
}

#Preview {
    OnboardingView()
}
