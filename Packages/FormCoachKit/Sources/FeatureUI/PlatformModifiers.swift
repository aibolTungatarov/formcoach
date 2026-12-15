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
}
