# Widgets

**Widgets** (#126 Lock Screen, #127 Home Screen) draw from `WidgetModel` (and `WidgetWeek` for This week) in `ios/Shared/Widgets/` and read the store only.
`WidgetRefresh` reloads them after a write that changes what they show, in whichever process wrote: `SharedStore.open()` installs it (#201), so a new writer needs no call of its own.
A widget tap opens `shipped://today` or `shipped://history`, which the app's `Router` opens as that tab.
