import SwiftUI

/// App root: onboarding on first launch, then the main tabs.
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
}

#Preview("Tabs") {
    MainTabView()
}
