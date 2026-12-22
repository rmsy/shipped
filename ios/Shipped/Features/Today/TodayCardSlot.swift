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

/// Where Today's cards come from. A feature with cards on Today lists them
/// in its own folder, in an extension of this type: each a function from the
/// model to its offer, or `nil` when it has nothing to show. A card ticket
/// changes that list, never this file; a feature's first card adds its one
/// line to `all`. The commits-that-didn't-count card and the outage banner
/// come with #122.
enum TodayCardSources {
    typealias Source = @MainActor (AppModel) -> TodayCardOffer?

    /// One line per feature, in the order ties go: a new feature's line goes
    /// last unless its ticket says otherwise.
    @MainActor static let all: [Source] = [
        problems,
        subscription,
    ].flatMap { $0 }
}

/// The stacking rule: one card at a time, the most urgent; between equally
/// urgent cards, the one listed first: by its feature in
/// `TodayCardSources.all`, then within its feature's list.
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

    var body: some View {
        if let offer = TodayCardStack.top(of: TodayCardSources.all.compactMap { $0(model) }) {
            offer.card
                .id(offer.id)
                .shippedTransition(.rise)
        }
    }
}
