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

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TrainingProfilePickers()
                        .padding(.vertical, 8)
                } footer: {
                    Text("Цель и уровень помогают тренеру подбирать подсказки и нагрузку.")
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
