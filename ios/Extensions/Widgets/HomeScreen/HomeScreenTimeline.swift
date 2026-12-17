import SwiftUI
import WidgetKit
import SharedKit

/// One moment of a Home Screen widget's timeline.
struct HomeScreenEntry: TimelineEntry {
    let date: Date
    /// `nil` when the store couldn't be read.
    let model: WidgetModel?
    /// The week holding the entry's day; `nil` when the store couldn't be
    /// read.
    let week: WidgetWeek?
    /// Whether the medium Today widget hides the commit messages: its
    /// setting, on to start.
    var hidesLines = true
}

/// Builds every Home Screen widget's timeline from the shared store, by the
/// rule every widget follows (`WidgetTimeline`).
enum HomeScreenTimeline {
    static func timeline(from now: Date, hidesLines: Bool) -> Timeline<HomeScreenEntry> {
        WidgetTimeline.timeline(from: now, entry: { try entry($0, input: $1, hidesLines: hidesLines) },
                                unreadable: { unreadable(at: $0, hidesLines: hidesLines) })
    }

    /// The gallery shows an example rather than the user's own day.
    static func snapshot(isPreview: Bool, hidesLines: Bool) -> HomeScreenEntry {
        guard !isPreview else { return .example(at: .now, hidesLines: hidesLines) }
        return WidgetTimeline.current(at: .now, entry: { try entry($0, input: $1, hidesLines: hidesLines) },
                                      unreadable: { unreadable(at: $0, hidesLines: hidesLines) })
    }

    private static func unreadable(at date: Date, hidesLines: Bool) -> HomeScreenEntry {
        HomeScreenEntry(date: date, model: nil, week: nil, hidesLines: hidesLines)
    }

    /// `model`'s entry, with the week holding its day, starting on the
    /// locale's first weekday as History's weeks do.
    private static func entry(_ model: WidgetModelEntry, input: WidgetInput,
                              hidesLines: Bool) throws -> HomeScreenEntry {
        let firstWeekday = Weekday(calendarWeekday: Calendar.current.firstWeekday) ?? .monday
        let week = try WidgetWeek.make(input, today: model.model, timeZone: .current, firstWeekday: firstWeekday)
        return HomeScreenEntry(date: model.date, model: model.model, week: week, hidesLines: hidesLines)
    }
}

/// The small Today, Streak and This week widgets' timelines.
struct HomeScreenProvider: TimelineProvider {
    func placeholder(in context: Context) -> HomeScreenEntry {
        .example(at: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (HomeScreenEntry) -> Void) {
        completion(HomeScreenTimeline.snapshot(isPreview: context.isPreview, hidesLines: true))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HomeScreenEntry>) -> Void) {
        completion(HomeScreenTimeline.timeline(from: .now, hidesLines: true))
    }
}

extension HomeScreenEntry {
    /// The board's example: 3 of 5 on a 13-day streak, the week so far
    /// Monday to Thursday, and three commits. The gallery's example and
    /// the placeholder.
    static func example(at date: Date, hidesLines: Bool = true) -> HomeScreenEntry {
        preview(.counting(counted: 3, goal: 5), streak: 13, at: date, hidesLines: hidesLines)
    }

    /// An entry showing `state`, for the gallery and previews. Its week is
    /// the board's, Monday first, with today's bar showing `state`.
    static func preview(_ state: WidgetModel.State, streak: Int = 0, lines: Bool = true, at date: Date = .now,
                        hidesLines: Bool = true) -> HomeScreenEntry {
        guard let today = DayKey(year: 2026, month: 12, day: 17), let monday = today.adding(days: -3) else {
            return HomeScreenEntry(date: date, model: nil, week: nil, hidesLines: hidesLines)
        }
        var met = false
        var counted = 0
        switch state {
        case .counting(let count, let goal):
            met = count >= goal
            counted = count
        case .dayOff(let count):
            counted = count
        case .notSetUp, .subscriptionEnded:
            break
        }
        // The board's three commits, newest first, ten minutes apart; only
        // as many as today has.
        let examples = ["Fix shield copy", "Verify installation IDs", "Add the practice run"]
        let recent = examples.prefix(counted).enumerated().map { index, line in
            WidgetCommit(line: lines ? line : nil, countedAt: date.addingTimeInterval(Double(-600 * (index + 1))))
        }
        let model = WidgetModel(state: state, isGoalMet: met, streak: streak, day: today,
                                dayEnds: date.addingTimeInterval(12 * 60 * 60), recent: recent)
        let todayKind: WidgetWeek.Day.Kind
        if case .dayOff = state {
            todayKind = .dayOff(counted: counted)
        } else {
            todayKind = .counting(counted: counted, goal: 5)
        }
        let past: [WidgetWeek.Day.Kind] = [.counting(counted: 6, goal: 5), .counting(counted: 4, goal: 5),
                                           .counting(counted: 7, goal: 5), todayKind]
        let days = (0..<7).compactMap { offset -> WidgetWeek.Day? in
            guard let day = monday.adding(days: offset) else { return nil }
            return WidgetWeek.Day(day: day, kind: offset < past.count ? past[offset] : .upcoming, isToday: day == today)
        }
        return HomeScreenEntry(date: date, model: model, week: WidgetWeek(days: days), hidesLines: hidesLines)
    }
}
