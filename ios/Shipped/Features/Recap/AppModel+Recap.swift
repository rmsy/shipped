// AppModel+Recap.swift
import Foundation
import SharedKit

extension AppModel {
    /// Whether the recap plays for `opening`, by `RecapRules`. The
    /// goal-met notification (#121) asks with `.notification(day)` and
    /// shows `Route.recap` when this says so.
    func recapPlays(_ opening: RecapRules.Opening, shownToday: DayKey? = nil) -> Bool {
        RecapRules.shouldPlay(opening, today: today, isGoalMet: isGoalMet, shownToday: shownToday)
    }

    /// Today's recap; while today can't be worked out, only its count.
    var recapContent: RecapContent {
        guard let today else { return .unavailable(total: todayCount ?? 0) }
        return RecapContent.make(today: today, days: days, settings: settings, counted: todayCount,
                                 appsOpenUntil: todayInterval?.end, timeZone: timeZone,
                                 firstWeekday: Weekday(calendarWeekday: Calendar.current.firstWeekday) ?? .monday)
    }

    /// Records that today's recap was seen, on every device, unless it
    /// already was. A failed write is left: the recap then plays once more
    /// on another device or a later launch, which is harmless.
    func markRecapSeen() {
        guard let today, today.recapSeenAt == nil else { return }
        try? save(.recapSeen(today.day, at: source.now))
    }
}
