// FirstScreen.swift
import Foundation
import SharedKit

/// What the app shows at its root. Decided here and nowhere else.
enum FirstScreen: String, Equatable, Sendable {
    /// A new user: the onboarding flow (#108).
    case onboarding
    /// The user's data is in iCloud but this device isn't set up: welcome
    /// back and finish setup (#106).
    case secondDevice
    /// The three tabs.
    case tabs

    /// - Setup finished on this device: the tabs.
    /// - Otherwise, an account another device connected (iCloud brought it
    ///   here): the second-device flow. A reinstall counts, since it makes
    ///   a new device ID.
    /// - Otherwise: onboarding.
    static func decide(_ snapshot: AppSnapshot) -> FirstScreen {
        if snapshot.setupFinished { return .tabs }
        let thisDevice = snapshot.device?.deviceID
        let fromElsewhere = snapshot.activeAccounts.contains { account in
            account.connectedBy == nil || account.connectedBy != thisDevice
        }
        return fromElsewhere ? .secondDevice : .onboarding
    }

    /// The next root while `current` shows. A flow in progress stays until
    /// it calls `AppModel.finishSetup()`, so writing its results along the
    /// way never cuts it short; it can still give way to the other flow,
    /// as when iCloud's data arrives during onboarding.
    static func next(after current: FirstScreen, _ snapshot: AppSnapshot) -> FirstScreen {
        let decided = decide(snapshot)
        if current != .tabs, decided == .tabs { return current }
        return decided
    }
}

/// What shows in place of the tabs, if anything: "Subscription ended"
/// (#124), or a problem screen (#123). The order is decided here and
/// nowhere else; `RootView` switches on it.
enum InPlaceOfTabs: Hashable, Sendable {
    case subscriptionEnded
    case problem(Problem)

    /// Only once setup is finished, as the tabs are.
    /// - "Subscription ended" first, while the subscription has ended by the
    ///   lock's rule (`SubscriptionStanding`): nothing locks then, so no
    ///   problem with locking matters. It also stays while `buying`, as
    ///   through a purchase and the trial reminder's step after it, though
    ///   the purchase already counts.
    /// - Then a problem, in `Problem.current`'s order.
    static func current(_ snapshot: AppSnapshot, now: Date, buying: Bool = false) -> InPlaceOfTabs? {
        guard snapshot.setupFinished else { return nil }
        if buying || SubscriptionStanding(snapshot.subscription, now: now).isEnded { return .subscriptionEnded }
        return Problem.current(snapshot).map(InPlaceOfTabs.problem)
    }
}

/// When Shipped can't do its job, the screen that says so (#123). Shown in
/// place of the tabs (`InPlaceOfTabs`), and gone by itself once the cause is.
enum Problem: String, CaseIterable, Hashable, Sendable {
    /// Screen Time access was turned off after setup.
    case screenTimeOff
    /// No linked account (or all were removed), or the GitHub App is
    /// installed for none of them.
    case gitHubNotConnected
    /// Every linked account needs reconnecting.
    case reconnectGitHub

    /// The problem to show, most fundamental first: without Screen Time
    /// nothing locks, and without an account nothing counts. Only once
    /// setup is finished; the flows deal with these themselves.
    static func current(_ snapshot: AppSnapshot) -> Problem? {
        guard snapshot.setupFinished else { return nil }
        if snapshot.device?.screenTimeAllowed != true { return .screenTimeOff }
        let accounts = LinkedAccounts.installed(snapshot.settings)
        if accounts.isEmpty { return .gitHubNotConnected }
        if accounts.allSatisfy({ $0.state == .needsReconnect }) { return .reconnectGitHub }
        return nil
    }
}
