# Counting

**Counting** (`ios/Shared/Counting/`, #95) is pure: callers pass the time zone and settings, and nothing there reads a clock or the store.
A commit is filed into the day it was first pushed and the day it landed (`DayLedger.filing`), and `DayProgress` counts it on one of them by its repo's branch rule.
An ended day answers from its `close`, so later setting changes never rewrite it, except a moved day end or time zone: the lock run files recent days again and works the closed day before out again (`DayRefiler`, #159).
A close also gains commits the Worker received before the day ended that arrived after it closed (`DayProgress.countingLate`, #565), which can turn a missed day into a met one; nothing else may raise a close, and nothing lowers one.
Whole-day arithmetic on `DayKey` (the day before or after, days between, the weekday, the start of a week) lives in `DayMath.swift` (#156), and turning a `DayKey` into a `Date` and back (`noon(in:)`, `time(minutesAfterMidnight:in:)`, `DayKey(containing:in:)`, `DayBoundary.clock(at:in:)`) in `DayBoundary.swift` (#252, #301); use them rather than a `Calendar`.
