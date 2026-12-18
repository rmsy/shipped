// SubscriptionGate.swift
import SwiftUI
import SharedKit

/// Shows "Subscription ended" in place of the tabs while the subscription
/// has ended, by the lock's rule (`SubscriptionStanding`). Nothing locks
/// then, so it comes before a problem screen, which is about locking, and
/// it closes whatever was presented over the tabs. Once the subscription
/// works again (a purchase, a restore, or a payment Apple collects during
/// billing retry), the tabs come back on Today. The subscription service
/// has run the lock decision by then: it does on every change it writes.
///
/// The screen stays while it is buying or asking for the trial reminder,
/// though the purchase it made already counts, so the reminder's step
/// isn't cut short.
private struct SubscriptionGate: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @State private var isBuying = false

    func body(content: Content) -> some View {
        let showsEnded = isBuying || SubscriptionStanding(model.subscription, now: model.now).isEnded
        Group {
            if showsEnded {
                SubscriptionEndedScreen(isBuying: $isBuying).testMarker("root.subscriptionEnded")
            } else {
                content
            }
        }
        .onChange(of: showsEnded) { _, showsEnded in
            closePresented()
            guard !showsEnded else { return }
            router.paths[.today] = []
            router.tab = .today
        }
    }

    /// Closes every route presented over the root, and what was pushed in
    /// them.
    private func closePresented() {
        while !router.layers.isEmpty { router.dismiss() }
    }
}

extension View {
    /// Shows "Subscription ended" in place of this view while the
    /// subscription has ended. The shell puts it on the tabs.
    func showsSubscriptionEnded() -> some View {
        modifier(SubscriptionGate())
    }
}
