// RootView.swift
import SwiftUI
import SharedKit

/// The app's root: onboarding, the second-device flow, or the three tabs,
/// as `AppModel.screen` decides; a problem screen in place of the tabs while
/// one applies, and "Subscription ended" in place of both while the
/// subscription has ended (#124). A widget's link opens its tab
/// (`Router.open(_:screen:problem:subscriptionEnded:)`).
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(RemoteFlags.self) private var flags
    @Environment(\.scenePhase) private var scenePhase
    @State private var router = Router()

    var body: some View {
        content
            .checksScreenTimeAccess()
            .routePresentations(router)
            .environment(router)
            .task { await model.watchChanges() }
            .onOpenURL { url in
                router.open(url, screen: model.screen, problem: model.problem,
                            subscriptionEnded: SubscriptionStanding(model.subscription, now: model.now).isEnded)
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                guard phase == .active else { return }
                Task {
                    async let caughtUp: Void = model.refresh()
                    async let fetched: Void = flags.refresh()
                    _ = await (caughtUp, fetched)
                }
            }
    }

    @ViewBuilder private var content: some View {
        switch model.screen {
        case .onboarding:
            // A new device first waits a little for iCloud (#106).
            ICloudWait { OnboardingFlow().testMarker("root.onboarding") }
        case .secondDevice:
            SecondDeviceFlow().testMarker("root.secondDevice")
        case .tabs:
            Group {
                if let problem = model.problem {
                    ProblemScreen(problem: problem).testMarker("root.problem")
                } else {
                    MainTabs()
                }
            }
            .showsSubscriptionEnded()
        }
    }
}

/// Today, History and You, each with its own navigation stack, as a
/// standard tab bar (HIG: tab bars).
struct MainTabs: View {
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                RouteStack(path: router.path(for: tab)) { root(of: tab) }
                    .tabItem { Label { tab.title } icon: { Image(systemName: tab.systemImage) } }
                    .tag(tab)
            }
        }
        .tint(ShippedColor.brandText.color)
        .onChange(of: router.tab, initial: true) { _, tab in
            Analytics.log(.tabShown(tab))
        }
        .playsRecap()
    }

    @ViewBuilder private func root(of tab: AppTab) -> some View {
        switch tab {
        case .today: TodayScreen()
        case .history: HistoryScreen()
        case .you: YouScreen()
        }
    }
}
