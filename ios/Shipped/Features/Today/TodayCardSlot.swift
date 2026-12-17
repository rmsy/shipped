// TodayCardSlot.swift
import SwiftUI
import SharedKit

/// A card asking for the slot at the top of Today.
struct TodayCardOffer: Identifiable {
    /// How much the card needs the user, least first.
    enum Urgency: Comparable {
        /// News: GitHub having problems, a message for every user.
        case notice
        /// Something the user should see, while Shipped still works:
        /// commits that didn't count, a payment problem, a registration that
        /// keeps failing.
        case attention
        /// Shipped can't keep its side of the deal until the user acts: the
        /// picked apps can't be read.
        case action
    }

    /// Stable for as long as the card stands for the same thing.
    let id: String
    let urgency: Urgency
    let card: AnyView

    init<Card: View>(id: String, urgency: Urgency, @ViewBuilder card: () -> Card) {
        self.id = id
        self.urgency = urgency
        self.card = AnyView(card())
    }
}

/// Where Today's cards come from. Each feature with a card on Today adds one
/// line here: a function from the model and Remote Config to its offer, or
/// `nil` when it has nothing to show.
enum TodayCardSources {
    @MainActor static let all: [@MainActor (AppModel, RemoteFlags) -> TodayCardOffer?] = [
        { model, _ in ProblemCards.appsUnreadable(model) },
        { model, _ in ProblemCards.registrationFailing(model) },
        { model, _ in PaymentProblemCard.offer(model) },
        UncountedCardRule.offer,
        OutageBanner.offer,
        MessageBanner.offer,
    ]
}

/// The stacking rule: one card at a time, the most urgent; between equally
/// urgent cards, the one listed first.
enum TodayCardStack {
    static func top(of offers: [TodayCardOffer]) -> TodayCardOffer? {
        // `max(by:)` keeps the first of equals.
        offers.max { $0.urgency < $1.urgency }
    }
}

/// The slot at the top of Today: the card the stacking rule picks, or
/// nothing.
struct TodayCardSlot: View {
    @Environment(AppModel.self) private var model
    @Environment(RemoteFlags.self) private var flags

    var body: some View {
        if let offer = TodayCardStack.top(of: TodayCardSources.all.compactMap { $0(model, flags) }) {
            offer.card
                .id(offer.id)
                .shippedTransition(.rise)
        }
    }
}
