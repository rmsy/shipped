// SceneSet+Subscription.swift
// Debug builds only. This feature's scenes; `SceneRegistry.sets` lists them.
#if DEBUG
import SwiftUI

extension SceneSet {
    @MainActor static let subscription = SceneSet(scenes: [
        SceneEntry("subscription", ticket: 124, fixtures: [.threeOfFive, .paymentProblem, .lifetime, .subscriptionEnded]) {
            SubscriptionScreen()
        },
        SceneEntry("subscriptionEnded", ticket: 124, fixtures: [.subscriptionEnded, .billingRetry],
                   inNavigationStack: false) { SubscriptionEndedScreen() },
    ], alsoOn: [
        "today": [.paymentProblem],
    ])
}
#endif
