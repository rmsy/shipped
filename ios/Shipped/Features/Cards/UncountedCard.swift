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

    /// GitHub's page for adding an email to the account.
    static let emailSettings = URL(string: "https://github.com/settings/emails")

    var body: some View {
        ShippedCard {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(content.count) commits didn’t count", tableName: "Cards",
                     comment: "Today's card when pushed commits were made with an email that isn't on the user's GitHub account: its title.")
                    .shippedFont(.emphasis)
                    .foregroundStyle(.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("cards.uncounted.title")
                explanation
                    .shippedFont(.message)
                    .foregroundStyle(.textSecondary)
                    .padding(.top, Spacing.xs)
                if let settings = Self.emailSettings {
                    Link(destination: settings) {
                        Text("Open GitHub email settings", tableName: "Cards",
                             comment: "Commits didn't count card: the link to the page on GitHub where the user adds an email to their account.")
                            .shippedFont(.button)
                            .underline()
                            .foregroundStyle(.textPrimary)
                            .frame(minHeight: Size.minimumHitTarget, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("cards.uncounted.openSettings")
                    .padding(.top, Spacing.xxs)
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

    private var explanation: Text {
        let emails = Text(content.emails.formatted(.list(type: .and))).bold()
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

    /// Saves the change to the settings. If another process changed them
    /// since they were read, reads them again and tries once more.
    private func save(_ change: (inout UserSettings, Date) -> Void) {
        withShippedAnimation(Motion.rise, reduceMotion: reduceMotion) {
            for _ in 0..<2 {
                var settings = model.settings
                change(&settings, model.source.now)
                do {
                    try model.save(.settings(settings))
                    return
                } catch {
                    model.reload()
                }
            }
        }
    }
}

/// The row of quiet choices along a card's foot, under a hairline, as on
/// the Commits not counting board. Stacked at accessibility text sizes.
struct CardActions<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.l))
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(.hairline)
                .frame(height: 1)
                .accessibilityHidden(true)
            layout { content }
                .padding(.top, Spacing.xxs)
        }
        .padding(.top, Spacing.s)
    }
}

/// One of `CardActions`' choices: a quiet text button at least 44 points
/// tall.
struct CardActionButton<Label: View>: View {
    let id: String
    let action: () -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button(action: action) {
            label
                .shippedFont(.footnote)
                .foregroundStyle(.textSecondary)
                .frame(minWidth: Size.minimumHitTarget, minHeight: Size.minimumHitTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

#if DEBUG
#Preview("Commits didn't count") {
    TodayCards().onFixture(.commitsDidntCount)
}
#endif
