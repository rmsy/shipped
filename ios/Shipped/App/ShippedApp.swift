// ShippedApp.swift
import SwiftUI

/// The app's entry point: Shipped, or an idle app while it hosts unit tests.
@main
enum Main {
    @MainActor
    static func main() {
        if UnitTestHost.isRunning {
            UnitTestHost.main()
        } else {
            ShippedApp.main()
        }
    }
}

struct ShippedApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let launch = LaunchOptions.current

    init() {
        // A launch on fixtures sends no analytics.
        if launch != .normal { Analytics.isEnabled = false }
    }

    var body: some Scene {
        WindowGroup {
            LaunchRoot(launch: launch, appState: appDelegate.appState)
        }
    }
}

/// Starts the app the way `LaunchOptions` asks.
private struct LaunchRoot: View {
    let launch: LaunchOptions
    let appState: AppState

    var body: some View {
        switch launch {
        #if DEBUG
        case .scene(let name, let fixture):
            SceneLauncher(scene: name, fixture: fixture)
        case .fixture(let name):
            FixtureRoot(fixture: name)
        case .sceneList:
            SceneList()
        #else
        case .scene, .fixture, .sceneList:
            LiveRoot(appState: appState)
        #endif
        case .normal:
            LiveRoot(appState: appState)
        }
    }
}

private struct LiveRoot: View {
    let appState: AppState
    @State private var flags = RemoteFlags.live()

    var body: some View {
        RootView()
            .environment(appState.liveModel())
            .environment(flags)
    }
}
