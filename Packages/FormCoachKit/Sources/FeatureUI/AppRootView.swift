import SwiftUI
import SwiftData
import Persistence

extension EnvironmentValues {
    /// `true` when the user chose to continue without the on-disk history.
    @Entry var isStoreTemporary = false
}

/// Owns the opened store. A store that can't be opened is never deleted or replaced:
/// the user can retry or train with a temporary in-memory store.
@MainActor
@Observable
final class StoreLoader {
    enum State {
        case ready(ModelContainer, isTemporary: Bool)
        case failed
    }

    private(set) var state: State
    private let open: (_ inMemory: Bool) throws -> ModelContainer

    init(open: @escaping (_ inMemory: Bool) throws -> ModelContainer = PersistenceController.makeContainer(inMemory:)) {
        self.open = open
        state = Self.load(open, inMemory: false)
    }

    func retry() { state = Self.load(open, inMemory: false) }

    func continueWithoutHistory() { state = Self.load(open, inMemory: true) }

    private static func load(_ open: (Bool) throws -> ModelContainer, inMemory: Bool) -> State {
        do {
            return .ready(try open(inMemory), isTemporary: inMemory)
        } catch {
            return .failed
        }
    }
}

/// Entry point for the app target: opens the store, then shows `RootView`.
public struct AppRootView: View {
    @State private var loader = StoreLoader()

    public init() {}

    public var body: some View {
        switch loader.state {
        case .ready(let container, let isTemporary):
            RootView()
                .environment(\.isStoreTemporary, isTemporary)
                .environment(WorkoutEcosystem.shared)
                .environment(\.workoutHistory, StoredWorkoutHistory(container: container))
                .modelContainer(container)
        case .failed:
            StoreFailureView(
                onRetry: { loader.retry() },
                onContinue: { loader.continueWithoutHistory() }
            )
        }
    }
}

struct StoreFailureView: View {
    let onRetry: () -> Void
    let onContinue: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("Не удалось открыть историю", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            Text("Данные на устройстве не удалены. Проверь, есть ли свободное место, и попробуй снова. Можно продолжить без истории: новые подходы не сохранятся после закрытия приложения.")
        } actions: {
            Button("Повторить", action: onRetry)
                .buttonStyle(.glassProminent)
            Button("Продолжить без истории", action: onContinue)
                .buttonStyle(.glass)
        }
    }
}

#Preview("Store failure") {
    StoreFailureView(onRetry: {}, onContinue: {})
}
