// NoticeBanners.swift
import SwiftUI
import SharedKit

extension OutageBanner {
    /// Today's offer: the banner while `github_outage` is on.
    @MainActor
    static func offer(_ model: AppModel, _ flags: RemoteFlags) -> TodayCardOffer? {
        guard let shown = Self.wording(on: flags[.gitHubOutage], config: flags[.gitHubOutageText],
                                       languages: Locale.preferredLanguages) else { return nil }
        return TodayCardOffer(id: "outage", urgency: .notice) {
            OutageBannerCard(wording: shown)
        }
    }
}

extension MessageBanner {
    /// Today's offer: the message while `message` holds one that wasn't
    /// dismissed.
    @MainActor
    static func offer(_ model: AppModel, _ flags: RemoteFlags) -> TodayCardOffer? {
        guard let message = Self.parse(flags[.message], languages: Locale.preferredLanguages),
              model.syncedMarkers.dismissedMessages[message.dismissalKey] == nil else { return nil }
        return TodayCardOffer(id: message.dismissalKey, urgency: .notice) {
            MessageBannerCard(message: message)
        }
    }
}

/// "GitHub is having problems", from the GitHub outage board. It only
/// tells: the lock goes on as normal.
struct OutageBannerCard: View {
    let wording: OutageBanner.Wording

    var body: some View {
        MessageCard(
            Text("GitHub is having problems", tableName: "Cards",
                 comment: "Today's banner while GitHub has an outage: its title."),
            message: message
        )
        .accessibilityIdentifier("cards.outage")
    }

    private var message: Text {
        switch wording {
        case .standard:
            return Text("New commits may take a while to show up. They’ll count once GitHub is back.",
                        tableName: "Cards", comment: "Today's banner while GitHub has an outage: what it means for commits.")
        case .custom(let text):
            return Text(verbatim: text)
        }
    }
}

/// A message for every user: a title, its text, an optional link, and
/// "Dismiss". Not drawn on the boards; built to match the cards that are.
struct MessageBannerCard: View {
    let message: MessageBanner

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ShippedCard {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: message.title)
                    .shippedFont(.emphasis)
                    .foregroundStyle(.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: message.text)
                    .shippedFont(.message)
                    .foregroundStyle(.textSecondary)
                    .padding(.top, Spacing.xs)
                if let link = message.link {
                    Link(destination: link) {
                        linkTitle
                            .shippedFont(.button)
                            .underline()
                            .foregroundStyle(.textPrimary)
                            .frame(minHeight: Size.minimumHitTarget, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("cards.message.link")
                    .padding(.top, Spacing.xxs)
                }
                CardActions {
                    CardActionButton(id: "cards.message.dismiss", action: dismiss) {
                        Text("Dismiss", tableName: "Cards",
                             comment: "A message for every user on Today: hides it for good, on every device.")
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("cards.message")
    }

    private var linkTitle: Text {
        if let title = message.linkTitle { return Text(verbatim: title) }
        return Text("Learn more", tableName: "Cards",
                    comment: "A message for every user on Today: its link, when the message doesn't name it.")
    }

    /// Marks the message dismissed. If another process changed the markers
    /// since they were read, reads them again and tries once more.
    private func dismiss() {
        withShippedAnimation(Motion.rise, reduceMotion: reduceMotion) {
            for _ in 0..<2 {
                var markers = model.syncedMarkers
                markers.dismissedMessages[message.dismissalKey] = model.source.now
                do {
                    try model.save(.syncedMarkers(markers))
                    return
                } catch {
                    model.reload()
                }
            }
        }
    }
}

#if DEBUG
#Preview("Outage and a message") {
    TodayCards().onFixture(.threeOfFive)
}
#endif
