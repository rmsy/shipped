# Today

Paths are from `ios/`.

## Cards on Today

Today has one slot under its header and shows one card at a time, the most
urgent (`TodayCardOffer.Urgency`: action, then attention, then notice; the
first listed wins a tie).
A feature with cards lists them in its own folder, in an extension of `TodayCardSources` (`static let problems: [Source]`): each a function from the model to its offer, or `nil`.
`TodayCardSources.all` in `Features/Today/TodayCardSlot.swift` gathers those lists, one line per feature, so a card ticket never edits that file.
A tie goes to the feature listed first there, then to the card listed first in its feature, so a new feature's line goes last unless its ticket says otherwise.
