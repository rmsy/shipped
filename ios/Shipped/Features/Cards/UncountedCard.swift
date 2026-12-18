// UncountedCard.swift
import SwiftUI
import SharedKit

extension UncountedCardRule {
    /// Today's offer: the card while `content` says it shows.
    @MainActor
    static func offer(_ model: AppModel, _ flags: RemoteFlags) -> TodayCardOffer? {
        let markers = model.deviceMarkers
        guard let shown = Self.content(notice: markers.uncounted, receivedAt: markers.uncountedReceivedAt,
                                       settings: model.settings, days: model.days) else { return nil }
        return TodayCardOffer(id: "uncounted", urgency: .attention) {
            UncountedCard(content: shown)
        }
    }
}

/// "2 commits didn't count", from the Commits not counting (email) board:
/// which email, a link to GitHub's email settings, "Not my email" and
/// "Don't show again". Both choices are settings, so they sync.
struct UncountedCard: View {
    let content: UncountedCardContent

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    /// GitHub's page for adding an email to the account.
    static let emailSettings = URL(string: "https://github.com/settings/emails")

    var body: some View {
        ShippedCard {
            VStack(alignment: .leading, spacing: 0) {
                title
                    .shippedFont(.emphasis)
                    .foregroundStyle(.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("cards.uncounted.title")
                explanation
                    .shippedFont(.message)
                    .foregroundStyle(.textSecondary)
                    .padding(.top, Spacing.xs)
                if let settings = Self.emailSettings {
                    CardLink(destination: settings, id: "cards.uncounted.openSettings") {
                        Text("Open GitHub email settings", tableName: "Cards",
                             comment: "Commits didn't count card: the link to the page on GitHub where the user adds an email to their account.")
                    }
                }
                CardActions {
                    CardActionButton(id: "cards.uncounted.notMine", action: notMine) {
                        if content.emails.count == 1 {
                            Text("Not my email", tableName: "Cards",
                                 comment: "Commits didn't count card: hides the card for the email it names, for good.")
                        } else {
                            Text("Not my emails", tableName: "Cards",
                                 comment: "Commits didn't count card, naming two or three emails: hides it for those emails, for good.")
                        }
                    }
                    CardActionButton(id: "cards.uncounted.off", action: turnOff) {
                        Text("Don’t show again", tableName: "Cards",
                             comment: "Commits didn't count card: turns the card off for good.")
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cards.uncounted")
    }

    private var title: Text {
        if let count = content.count {
            return Text("\(count) commits didn’t count", tableName: "Cards",
                        comment: "Today's card when pushed commits were made with an email that isn't on the user's GitHub account: its title.")
        }
        return Text("Some commits didn’t count", tableName: "Cards",
                    comment: "Commits didn't count card's title when it can't say how many: some were made with an email the user already said isn't theirs.")
    }

    private var explanation: Text {
        // A run's own font, at the message style's size: `.bold()` alone
        // loses to the weight `shippedFont` sets on the whole text.
        let size = ShippedTextStyle.message.pointSize(at: UIContentSizeCategory(typeSize))
        let emails = Text(content.emails.formatted(.list(type: .and))).font(.system(size: size, weight: .bold))
        if content.emails.count == 1 {
            return Text("You pushed them, but they were made with an email that isn’t on your GitHub account: \(emails). Add it on GitHub and they’ll count.",
                        tableName: "Cards",
                        comment: "Commits didn't count card: why, with the email in bold. The email is filled in.")
        }
        return Text("You pushed them, but they were made with emails that aren’t on your GitHub account: \(emails). Add them on GitHub and they’ll count.",
                    tableName: "Cards",
                    comment: "Commits didn't count card: why, with two or three emails in bold, as a list. The list is filled in.")
    }

    private func notMine() {
        let emails = content.emails
        save { settings, now in UncountedCardRule.dismiss(emails, in: &settings, at: now) }
    }

    private func turnOff() {
        save { settings, now in UncountedCardRule.turnOff(in: &settings, at: now) }
    }

    private func save(_ change: (inout UserSettings, Date) -> Void) {
        withShippedAnimation(Motion.rise, reduceMotion: reduceMotion) {
            // Quiet when it can't save: the card stays, to tap again.
            _ = try? model.saveRetrying {
                var settings = model.settings
                change(&settings, model.source.now)
                return .settings(settings)
            }
        }
    }
}

#if DEBUG
#Preview("Commits didn't count") {
    TodayCards().onFixture(.commitsDidntCount)
}
#endif
