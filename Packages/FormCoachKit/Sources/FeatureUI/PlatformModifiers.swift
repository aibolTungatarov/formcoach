import SwiftUI

/// Small wrappers around iOS-only modifiers so FeatureUI also builds for macOS (`swift build`).
extension View {
    @ViewBuilder
    func hiddenTabBar() -> some View {
        #if os(iOS)
        self.toolbarVisibility(.hidden, for: .tabBar)
        #else
        self
        #endif
    }

    @ViewBuilder
    func inlineNavigationTitle() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    @ViewBuilder
    func pagedTabViewStyle() -> some View {
        #if os(iOS)
        self
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .always))
        #else
        self
        #endif
    }

    /// Light title, buttons and status bar for a screen with a dark background.
    /// Only this screen is affected, unlike with `preferredColorScheme`.
    @ViewBuilder
    func darkNavigationBar() -> some View {
        #if os(iOS)
        self.toolbarColorScheme(.dark, for: .navigationBar)
        #else
        self
        #endif
    }
}
