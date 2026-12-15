import SwiftUI
import SwiftData
import Persistence

/// Onboarding on first launch, then the main tabs. Needs a `ModelContainer` in the environment;
/// `AppRootView` provides it.
public struct RootView: View {
    @AppStorage(AppStorageKeys.hasCompletedOnboarding) private var hasCompletedOnboarding = false

    public init() {}

    public var body: some View {
        Group {
            if hasCompletedOnboarding {
                MainTabView()
                    .transition(.opacity)
            } else {
                OnboardingView {
                    withAnimation { hasCompletedOnboarding = true }
                }
                .transition(.opacity)
            }
        }
    }
}

struct MainTabView: View {
    var body: some View {
        TabView {
            Tab("Тренировка", systemImage: "figure.strengthtraining.traditional") {
                ExercisePickerView()
            }
            Tab("Прогресс", systemImage: "chart.bar.xaxis") {
                ProgressScreen()
            }
            Tab("Тренер", systemImage: "bubble.left.and.bubble.right") {
                CoachChatPlaceholderView()
            }
        }
    }
}

#Preview("Root") {
    RootView()
        .modelContainer(for: PersistenceController.modelTypes, inMemory: true)
}

#Preview("Tabs") {
    MainTabView()
        .modelContainer(for: PersistenceController.modelTypes, inMemory: true)
}
