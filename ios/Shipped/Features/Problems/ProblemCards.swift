// ProblemCards.swift
import SwiftUI
import SharedKit

/// The two problems that take a card on Today rather than a screen, since
/// Shipped still works around them. Neither is drawn on the boards, so
/// both are built like the other cards: a title, a line and one action.
enum ProblemCards {
    /// The picked apps can't be read, as on a phone restored from a
    /// backup: the apps are unlocked, and Pick apps opens Settings' Locked
    /// apps page. Goes once the lock reads the new picks.
    @MainActor static func appsUnreadable(_ model: AppModel) -> TodayCardOffer? {
        guard model.deviceMarkers.lastLock?.reason == .appsUnreadable else { return nil }
        let id = "problem.appsUnreadable"
        return TodayCardOffer(id: id, urgency: .action) { AppsUnreadableCardView(id: id) }
    }

    /// Registering this device for its commits keeps failing: a quiet
    /// card with Try again. Goes once a registration works.
    @MainActor static func registrationFailing(_ model: AppModel) -> TodayCardOffer? {
        guard model.registrationFailures >= repeatedFailures else { return nil }
        let id = "problem.registration"
        return TodayCardOffer(id: id, urgency: .attention) { RegistrationCardView(id: id) }
    }

    /// Failures in a row before the registration card shows: with the
    /// retries' backoff (30 seconds, then 1 and 2 minutes), about three and
    /// a half minutes of trying.
    static let repeatedFailures = 3
}

extension TodayCardSources {
    /// This feature's cards on Today.
    @MainActor static let problems: [Source] = [
        ProblemCards.appsUnreadable,
        ProblemCards.registrationFailing,
    ]
}

private struct AppsUnreadableCardView: View {
    let id: String
    @Environment(Router.self) private var router

    var body: some View {
        ProblemCard(
            id: id,
            title: Text("Pick your apps again", tableName: "Problems",
                        comment: "Card on Today when the picked apps can't be read, as on a restored phone: the title."),
            message: Text("Your apps are unlocked until you do.", tableName: "Problems",
                          comment: "Card on Today when the picked apps can't be read: the line under the title."),
            action: Text("Pick apps", tableName: "Problems",
                         comment: "Card on Today when the picked apps can't be read: opens the Locked apps page.")
        ) {
            router.show(.settingsPage(.lockedApps))
        }
    }
}

private struct RegistrationCardView: View {
    let id: String
    @Environment(AppModel.self) private var model
    @State private var trying = false

    var body: some View {
        ProblemCard(
            id: id,
            title: Text("New commits may be late", tableName: "Problems",
                        comment: "Card on Today when registering this phone for commits keeps failing: the title."),
            message: Text("Shipped will keep trying.", tableName: "Problems",
                          comment: "Card on Today when registering this phone keeps failing: the line under the title."),
            action: trying
                ? Text("Trying…", tableName: "Problems",
                       comment: "Card on Today when registering this phone keeps failing: while it tries again.")
                : Text("Try again", tableName: "Problems",
                       comment: "Card on Today when registering this phone keeps failing: tries again now."),
            enabled: !trying
        ) {
            trying = true
            Task {
                // A success takes the card away; a failure leaves it, to
                // try again.
                await model.problemFixes.tryRegistrationAgain()
                trying = false
            }
        }
    }
}

/// A card with a title, a line and one action under a hairline, as the
/// other cards on Today.
private struct ProblemCard: View {
    let id: String
    let title: Text
    let message: Text
    let action: Text
    var enabled = true
    let perform: () -> Void

    var body: some View {
        ShippedCard {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    title
                        .shippedFont(.emphasis)
                        .foregroundStyle(.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    message
                        .shippedFont(.message)
                        .foregroundStyle(.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                Hairline().padding(.top, Spacing.s)
                Button(action: perform) {
                    action
                        .underline()
                        .shippedFont(.button)
                        .foregroundStyle(.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minWidth: Size.minimumHitTarget, minHeight: Size.minimumHitTarget, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
                .accessibilityIdentifier("\(id).action")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(id)
    }
}

#if DEBUG
#Preview("Apps unreadable") {
    TodayCardSlot().padding(Spacing.screen).onFixture(.appsUnreadable)
}
#Preview("Registration failing") {
    TodayCardSlot().padding(Spacing.screen).onFixture(.registrationFailing)
}
#endif
