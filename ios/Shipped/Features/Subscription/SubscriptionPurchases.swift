// SubscriptionPurchases.swift
import Foundation
import SharedKit

extension PaywallModel {
    /// The paywall's model for "Subscription ended" and the Subscription
    /// page: the same backend and plans, buying and restoring through the
    /// subscription service, which writes the state to the store and runs
    /// the lock decision. The screens follow the store from there, so a
    /// purchase, a restore or a payment Apple collects later all land the
    /// same way.
    ///
    /// On a fixture (debug builds) the service writes nothing, so the state
    /// goes into the fixture instead, as the store would hold it.
    static func forSubscription(_ app: AppModel) -> PaywallModel {
        PaywallModel(backend: current().backend, reminder: .current,
                     record: { [weak app] state in
                         Subscriptions.shared.record(state)
                         #if DEBUG
                         if let app { FixtureSubscription.record(state, in: app) }
                         #endif
                     },
                     remind: { await Subscriptions.shared.updateReminder().value })
    }
}

#if DEBUG
/// On a fixture, stands in for the subscription service, which runs only
/// on a normal launch: what a purchase or a restore reports goes into the
/// fixture, and under `-storeKit` so does each change StoreKit reports, as
/// a payment Apple collects during billing retry. UI tests rely on it.
@MainActor
enum FixtureSubscription {
    static func record(_ state: SubscriptionState, in app: AppModel) {
        guard let fixture = app.source as? FakeStore else { return }
        var snapshot = fixture.snapshot
        snapshot.subscription = state
        fixture.replace(snapshot)
    }

    /// Follows StoreKit's changes until cancelled, on a fixture launched
    /// with `-storeKit`; returns at once otherwise.
    static func follow(_ backend: PurchaseBackend, in app: AppModel) async {
        guard app.source is FakeStore, RevenueCatKey.usesStoreKitDirectly else { return }
        for await state in backend.stateChanges() {
            record(state, in: app)
        }
    }
}
#endif
