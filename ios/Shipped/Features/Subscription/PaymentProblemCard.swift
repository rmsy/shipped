// PaymentProblemCard.swift
import SwiftUI
import SharedKit

/// The payment problem card on Today: the renewal payment didn't go
/// through, Shipped keeps working through Apple's billing grace period, and
/// Update payment opens Apple's payment details. Shown once: either choice
/// puts it away for this payment problem, on every device. The Subscription
/// page keeps saying so for as long as it lasts.
struct PaymentProblemCard: View {
    let accessEndsAt: Date?

    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let text = SubscriptionText(timeZone: model.timeZone, now: model.now)
        ShippedCard {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    Text(verbatim: SubscriptionText.paymentProblemTitle)
                        .shippedFont(.emphasis)
                        .foregroundStyle(.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: text.paymentCardDetail(accessEndsAt: accessEndsAt))
                        .shippedFont(.message)
                        .foregroundStyle(.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                Hairline().padding(.top, Spacing.s)
                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.l))
                layout {
                    action(SubscriptionText.updatePayment, id: "subscription.card.updatePayment", primary: true) {
                        openURL(SubscriptionLinks.updatePayment)
                        putAway()
                    }
                    action(SubscriptionText.notNow, id: "subscription.card.notNow", primary: false) {
                        putAway()
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("subscription.card")
    }

    private func action(_ title: String, id: String, primary: Bool, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Text(verbatim: title)
                .underline(primary)
                .shippedFont(primary ? .button : .footnote)
                .foregroundStyle(primary ? Color.textPrimary : Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: Size.minimumHitTarget, minHeight: Size.minimumHitTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    /// Records the card as seen for this payment problem. If another
    /// process wrote the markers since they were read, reads them again and
    /// tries once more; a failure leaves the card up, to try again.
    private func putAway() {
        let key = PaymentProblemCard.dismissalKey(accessEndsAt: accessEndsAt, timeZone: model.timeZone)
        for _ in 0..<2 {
            var markers = model.syncedMarkers
            guard markers.dismissedMessages[key] == nil else { return }
            markers.dismissedMessages[key] = model.now
            do {
                try model.save(.syncedMarkers(markers))
                return
            } catch {
                model.reload()
            }
        }
    }
}

extension TodayCardSources {
    /// This feature's cards on Today.
    @MainActor static let subscription: [Source] = [
        PaymentProblemCard.offer,
    ]
}

extension PaymentProblemCard {
    /// Today's offer: the card while the subscription has a payment problem
    /// whose card hasn't been put away.
    @MainActor static func offer(_ model: AppModel) -> TodayCardOffer? {
        guard case .paymentProblem(let accessEndsAt) = SubscriptionStanding(model.subscription, now: model.now),
              model.syncedMarkers.dismissedMessages[dismissalKey(accessEndsAt: accessEndsAt, timeZone: model.timeZone)] == nil
        else { return nil }
        return TodayCardOffer(id: "subscription.paymentProblem", urgency: .attention) {
            PaymentProblemCard(accessEndsAt: accessEndsAt)
        }
    }

    /// One payment problem's key among the dismissed messages: by the day
    /// its grace period ends ("2026-12-26"), so a later payment problem
    /// shows its card again, while the same one read again a few minutes
    /// apart doesn't. With no end date from Apple, every such payment
    /// problem shares one key.
    static func dismissalKey(accessEndsAt: Date?, timeZone: TimeZone) -> String {
        let end = accessEndsAt.flatMap { DayKey(containing: $0, in: timeZone)?.rawValue } ?? "unknown"
        return "subscription.paymentProblem.\(end)"
    }
}

#if DEBUG
#Preview { PaymentProblemCard(accessEndsAt: Date().addingTimeInterval(9 * 86_400)).padding().onFixture(.paymentProblem) }
#endif
