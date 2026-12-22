// RootView.swift
import SwiftUI
import SharedKit

/// The app's root: onboarding, the second-device flow, or the three tabs,
/// as `AppModel.screen` decides, with "Subscription ended" or a problem
/// screen in their place as `InPlaceOfTabs` decides. A widget's link opens
/// its tab (`Router.open(_:screen:inPlaceOfTabs:)`).
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(RemoteFlags.self) private var flags
    @Environment(\.scenePhase) private var scenePhase
    @State private var router = Router()
    /// "Subscription ended" is buying, or showing the trial reminder's step
    /// after a purchase: it stays until that's done.
    @State private var isBuying = false

    var body: some View {
        content
            .routePresentations(router)
            .environment(router)
            .task { await model.watchChanges() }
            .onOpenURL { url in
                router.open(url, screen: model.screen, inPlaceOfTabs: inPlaceOfTabs)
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
            let shown = inPlaceOfTabs
            Group {
                switch shown {
                case .subscriptionEnded?:
                    SubscriptionEndedScreen(isBuying: $isBuying).testMarker("root.subscriptionEnded")
                case .problem(let problem)?:
                    ProblemScreen(problem: problem).testMarker("root.problem")
                case nil:
                    MainTabs()
                }
            }
            // Nothing presented over the tabs stays under "Subscription
            // ended", and once the subscription works again the tabs come
            // back on Today. The subscription service has run the lock
            // decision by then: it does on every change it writes.
            .onChange(of: shown == .subscriptionEnded) {
                router.reset(to: .today)
            }
        }
    }

    private var inPlaceOfTabs: InPlaceOfTabs? {
        InPlaceOfTabs.current(model.snapshot, now: model.now, buying: isBuying)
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
