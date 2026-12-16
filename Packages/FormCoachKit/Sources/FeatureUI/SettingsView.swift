import SwiftUI

/// Goal and level pickers, shared by onboarding and settings. Stored in `UserDefaults`.
struct TrainingProfilePickers: View {
    @AppStorage(AppStorageKeys.trainingGoal) private var goal: TrainingGoal = .technique
    @AppStorage(AppStorageKeys.trainingLevel) private var level: TrainingLevel = .beginner

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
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
        }
    }
}

/// Lets the user change what they chose during onboarding.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppStorageKeys.voiceCues) private var isVoiceOn = true
    @AppStorage(AppStorageKeys.countsRepsAloud) private var countsRepsAloud = true
    @AppStorage(AppStorageKeys.haptics) private var isHapticsOn = true
    @AppStorage(AppStorageKeys.restDuration) private var restDuration = FeedbackSettings().restDuration

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TrainingProfilePickers()
                        .padding(.vertical, 8)
                } footer: {
                    Text("Цель и уровень помогают тренеру подбирать подсказки и нагрузку.")
                }

                Section {
                    Toggle("Голосовые подсказки", isOn: $isVoiceOn)
                    Toggle("Считать повторения вслух", isOn: $countsRepsAloud)
                        .disabled(!isVoiceOn)
                    Toggle("Вибрация", isOn: $isHapticsOn)
                } header: {
                    Text("Во время подхода")
                } footer: {
                    Text(SpeechCueSpeaker.isAvailable
                        ? "Музыка становится тише, пока тренер говорит."
                        : "На этом устройстве нет голоса для языка приложения. Добавь его в Настройках iPhone: «Универсальный доступ» → «Устный контент» → «Голоса».")
                }

                Section("Между подходами") {
                    Picker("Отдых", selection: $restDuration) {
                        ForEach(FeedbackSettings.restDurations, id: \.self) { duration in
                            Text(Duration.seconds(duration).formatted(.time(pattern: .minuteSecond(padMinuteToLength: 1))))
                                .tag(duration)
                        }
                    }
                }

                HealthSettingsSection()
            }
            .navigationTitle("Настройки")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

#Preview {
    SettingsView()
}
