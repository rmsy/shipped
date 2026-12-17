// UncountedCardRule.swift
import Foundation
import SharedKit

/// What the "commits didn't count" card says, when Today shows it.
struct UncountedCardContent: Equatable {
    /// How many commits didn't count, as the Worker reported; `nil` when
    /// the notice also named an email the user dismissed, since it doesn't
    /// say how many each email made.
    let count: Int?
    /// The emails not dismissed yet, as they arrived.
    let emails: [String]
}

/// When Today shows "commits didn't count". Pure: the caller passes the
/// notice, the settings and the days.
///
/// The card shows the latest notice from the Worker (`DeviceMarkers`) while
/// all of these hold:
/// - the card isn't turned off ("Don't show again", synced);
/// - the account that pushed is still linked;
/// - one of its emails isn't dismissed ("Not my email", synced);
/// - no commit from that account has arrived since.
///
/// A commit reaches the phone only when its author matched a linked
/// account, and the Worker sends a new notice with any push that still has
/// commits that didn't match. So a commit from that account after the
/// notice is the phone's sign that the email now counts. Its time is the
/// Worker's and the notice's the phone's, so it must be later by
/// `clockMargin`: commits in the push that brought the notice never clear
/// it, even on a phone whose clock runs a little slow.
enum UncountedCardRule {
    static let clockMargin: TimeInterval = 5 * 60

    static func content(notice: UncountedNotice?, receivedAt: Date?, settings: UserSettings,
                        days: [DayRecord]) -> UncountedCardContent? {
        guard let notice, notice.count > 0, !settings.uncountedCardOff.value else { return nil }
        guard settings.accounts.contains(where: { $0.id == notice.account && $0.removedAt == nil }) else {
            return nil
        }
        let dismissed = Set(settings.uncountedEmailsDismissed.keys.map(normalized))
        var seen = Set<String>()
        let emails = notice.emails.filter { email in
            let key = normalized(email)
            return !key.isEmpty && !dismissed.contains(key) && seen.insert(key).inserted
        }
        guard !emails.isEmpty else { return nil }
        if let receivedAt, arrived(from: notice.account, after: receivedAt.addingTimeInterval(clockMargin), in: days) {
            return nil
        }
        let someDismissed = notice.emails.contains { dismissed.contains(normalized($0)) }
        return UncountedCardContent(count: someDismissed ? nil : notice.count, emails: emails)
    }

    /// "Not my email" on `emails`, at `now`: each is dismissed for good.
    static func dismiss(_ emails: [String], in settings: inout UserSettings, at now: Date) {
        for email in emails {
            settings.uncountedEmailsDismissed[normalized(email)] = now
        }
    }

    /// "Don't show again", at `now`.
    static func turnOff(in settings: inout UserSettings, at now: Date) {
        settings.uncountedCardOff = Stamped(true, changedAt: now)
    }

    /// Emails compare without case or surrounding spaces, as GitHub matches
    /// them.
    static func normalized(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func arrived(from account: GitHubUserID, after time: Date, in days: [DayRecord]) -> Bool {
        days.contains { day in
            day.commits.contains { $0.receivedAt > time && $0.accounts.contains(account) }
        }
    }
}
