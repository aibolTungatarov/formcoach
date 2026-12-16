import Ecosystem
import Persistence
import SwiftData
import SwiftUI

/// Switch for saving workouts to Health. Absent on devices without Health.
struct HealthSettingsSection: View {
    @Environment(WorkoutEcosystem.self) private var ecosystem: WorkoutEcosystem?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if let health = ecosystem?.health, health.status != .unavailable {
            Section {
                Toggle("Сохранять в «Здоровье»", isOn: Binding(
                    get: { health.status == .on || health.status == .denied },
                    set: { isOn in
                        if isOn { Task { await health.enable() } } else { health.disable() }
                    }
                ))
            } footer: {
                footer(health)
            }
            // The user may be returning from the Health app.
            .onChange(of: scenePhase) { health.refresh() }
        }
    }

    private func footer(_ health: HealthSync) -> Text {
        if health.status == .denied {
            Text("Нет доступа. Разреши FormCoach записывать тренировки: «Здоровье» → профиль → «Приложения».")
        } else if health.hasFailed {
            Text("Последнюю тренировку не удалось сохранить в «Здоровье».")
        } else {
            Text("Тренировка и примерные калории. Вес из «Здоровья» нужен только для расчёта калорий и не покидает iPhone.")
        }
    }
}

/// Asks once, after a set, when it is clear what would be saved.
struct HealthOfferCard: View {
    let setID: UUID
    @Environment(WorkoutEcosystem.self) private var ecosystem: WorkoutEcosystem?
    @Environment(\.modelContext) private var modelContext
    @Environment(\.isStoreTemporary) private var isStoreTemporary

    var body: some View {
        if let health = ecosystem?.health, health.status == .undecided, !isStoreTemporary {
            VStack(alignment: .leading, spacing: 12) {
                Label("Сохранять тренировки в «Здоровье»?", systemImage: "heart.text.square")
                    .font(.headline)
                Text("Туда попадут время тренировки и примерные калории. Изменить решение можно в настройках.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Сохранять") {
                        let session = try? WorkoutRepository(context: modelContext).session(containingSet: setID)
                        Task { await health.enable(saving: session) }
                    }
                    .buttonStyle(.glassProminent)
                    Button("Не сейчас") { withAnimation { health.disable() } }
                        .buttonStyle(.glass)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(.background.secondary, in: .rect(cornerRadius: 20))
        }
    }
}
