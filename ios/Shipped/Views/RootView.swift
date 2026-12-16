import SwiftUI
import UIKit
import SharedKit

struct RootView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var splashShown = false

    var body: some View {
        // The 0.1 palette choice went with its model (#86); #87 replaces
        // the palettes and #88 this screen.
        let palette = Palette.forKind(.green)
        let theme = Theme.resolve(colorScheme: systemColorScheme, appearance: .auto)

        Group {
            if appState.isSignedIn, appState.userLogin != nil {
                ZStack {
                    MainTabView()
                        .environment(\.palette, palette)
                        .environment(\.theme, theme)
                        .tint(palette.accent)
                    if !splashShown {
                        SplashView(
                            palette: palette,
                            theme: theme,
                            isDark: resolvedIsDark,
                            onDone: { splashShown = true }
                        )
                        .transition(.opacity)
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: .replaySplash)) { _ in
                    splashShown = false
                }
                .onChange(of: scenePhase) { phase in
                    guard phase == .active else { return }
                    Task { await catchUp() }
                }
            } else {
                SignInView()
                    .environment(\.palette, palette)
                    .environment(\.theme, theme)
                    .tint(palette.accent)
            }
        }
        .onAppear { applySegmentedTint(palette.accent) }
    }

    private var resolvedIsDark: Bool { systemColorScheme == .dark }

    /// UISegmentedControl doesn't read `.tint` for its selected-segment
    /// background on iOS 16, so push the palette accent through the global
    /// appearance proxy. Called from the root so palette switches re-apply.
    private func applySegmentedTint(_ accent: Color) {
        let ui = UIColor(accent)
        UISegmentedControl.appearance().selectedSegmentTintColor = ui
        UISegmentedControl.appearance().setTitleTextAttributes(
            [.foregroundColor: UIColor.white],
            for: .selected
        )
    }

    @MainActor
    private func catchUp() async {
        // Quiet: background refresh and the Re-check button retry.
        try? await CatchUp.run()
        _ = try? LockEnforcer.run(.appOpen)
        appState.refreshFromStorage()
    }
}

struct MainTabView: View {
    var body: some View {
        TabView {
            DashboardView()
                .tabItem { Label("Today", systemImage: "scope") }
            AppPickerView()
                .tabItem { Label("Apps", systemImage: "square.grid.2x2.fill") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
        }
    }
}

extension Notification.Name {
    static let replaySplash = Notification.Name("shipped.replaySplash")
}
