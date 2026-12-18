# Today

Paths are from `ios/`.

## Cards on Today

Today has one slot under its header and shows one card at a time, the most
urgent (`TodayCardOffer.Urgency`: action, then attention, then notice; the
first listed wins a tie). A feature with a card adds one line to
`TodayCardSources.all` in `Features/Today/TodayCardSlot.swift`: a function
from the model and Remote Config (`RemoteFlags`) to its offer, or `nil`.
The cards themselves live with their feature; the first ones are in
[Features/Cards](../Cards/README.md).
