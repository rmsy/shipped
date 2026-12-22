# Lines on Today

Paths are from `ios/`.

The two lines under Today's count come from `Shipped/Features/Motivation/`
(#125). `MotivationPicker` chooses them from the moment (time of day,
progress, streak, trend, a day off, the first day) and the day, so every
device shows the same ones. The streak is the model's (`AppModel.streaks`),
so the line says what Today's header, You and Share say, lapsed days
included. Lines live in `Motivation.xcstrings` and are
listed by ID in `MotivationLineID`; quotes, with who said them and where, in
`Quotes.swift`.

Before the goal, the second line says how many commits are left and that the
apps unlock then. When the apps are already open for another reason (the lock's
last decision, `DeviceMarkers.lastLock`, says the picks are unreadable or a pass
is running), it says what's left without the apps instead (#410). Today works
that out (`LockOutcome.appsAlreadyOpen(at:)`) and passes it in; that line stands
in for a board line, so it always shows, like the board's.

Every line and quote is a draft until Isaac approves it on #125: only the IDs
in `MotivationApproval.shipping` ever show. A debug build launched with
`-MotivationShowsDrafts YES` shows the drafts too.
