# Today

Paths are from `ios/`.

Once the goal is met, the fill covers the screen and `FillStage` sets the
status bar for it (`.statusBar(on: .light)`, #412), while Today's tab is
picked and nothing is pushed over it (Today's view lingers in the window
after a switch or a push). Before that, and after the day rolls over, the
status bar is the system's.

## Cards on Today

Today has one slot under its header and shows one card at a time, the most
urgent (`TodayCardOffer.Urgency`: action, then attention, then notice; the
first listed wins a tie). A feature with a card adds one line to
`TodayCardSources.all` in `Features/Today/TodayCardSlot.swift`: a function
from the model and Remote Config (`RemoteFlags`) to its offer, or `nil`.
The cards themselves live with their feature; the first ones are in
[Features/Cards](../Cards/README.md).
