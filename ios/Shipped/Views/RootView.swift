import SwiftUI
import UIKit
import SharedKit

struct RootView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.colorScheme) private var systemColorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var splashShown = false

    var body: some View {
        let palette = Palette.forKind(appState.preferences.palette)
        let theme = Theme.resolve(colorScheme: systemColorScheme, appearance: appState.preferences.appearance)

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
                    let boundary = GitHubClient.mostRecentResetBoundary(
                        resetMinutesPastMidnight: appState.storage.resetTimeOfDayMinutes
                    )
                    guard appState.storage.dailyProgress.date != boundary else { return }
                    Task { await reconcileOnNewDay() }
                }
            } else {
                SignInView()
                    .environment(\.palette, palette)
                    .environment(\.theme, theme)
                    .tint(palette.accent)
            }
        }
        .preferredColorScheme(preferredScheme)
        .onAppear { applySegmentedTint(palette.accent) }
        .onChange(of: appState.preferences.palette) { _ in
            applySegmentedTint(Palette.forKind(appState.preferences.palette).accent)
        }
    }

    private var preferredScheme: ColorScheme? {
        switch appState.preferences.appearance {
        case .auto: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }

    private var resolvedIsDark: Bool {
        switch appState.preferences.appearance {
        case .auto: return systemColorScheme == .dark
        case .light: return false
        case .dark: return true
        }
    }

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
    private func reconcileOnNewDay() async {
        do {
            _ = try await Reconciler.reconcile(
                tokenManager: appState.tokenManager,
                storage: appState.storage,
                shieldSyncer: ShieldController()
            )
            appState.refreshFromStorage()
        } catch {
            // Swallow: BGAppRefresh and the manual Re-check button are the
            // visible recovery paths if the silent foreground retry fails.
        }
    }
}

struct MainTabView: View {
    var body: some View {
        TabView {
            DashboardView()
                .tabItem { Label("Today", systemImage: "scope") }
            GoalEditorView()
                .tabItem { Label("Goal", systemImage: "flag.fill") }
            FilterEditorView()
                .tabItem { Label("Filters", systemImage: "line.3.horizontal.decrease.circle.fill") }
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
