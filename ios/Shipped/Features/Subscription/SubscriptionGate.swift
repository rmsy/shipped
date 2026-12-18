// SubscriptionGate.swift
import SwiftUI
import SharedKit

/// Shows "Subscription ended" in place of the tabs while the subscription
/// has ended, by the lock's rule (`SubscriptionStanding`). Nothing locks
/// then, so it comes before a problem screen, which is about locking. Once
/// the subscription works again (a purchase, a restore, or a payment Apple
/// collects during billing retry), the tabs come back on Today. The
/// subscription service has run the lock decision by then: it does on
/// every change it writes.
private struct SubscriptionGate: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router

    private var isEnded: Bool { SubscriptionStanding(model.subscription, now: model.now).isEnded }

    func body(content: Content) -> some View {
        Group {
            if isEnded {
                SubscriptionEndedScreen().testMarker("root.subscriptionEnded")
            } else {
                content
            }
        }
        .onChange(of: isEnded) { wasEnded, isEnded in
            guard wasEnded, !isEnded else { return }
            router.paths[.today] = []
            router.tab = .today
        }
    }
}

extension View {
    /// Shows "Subscription ended" in place of this view while the
    /// subscription has ended. The shell puts it on the tabs.
    func showsSubscriptionEnded() -> some View {
        modifier(SubscriptionGate())
    }
}
