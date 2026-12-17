// LockScreenWidget.swift
import SwiftUI
import WidgetKit
import SharedKit

/// Today's progress and the streak on the Lock Screen: a ring, a few lines,
/// or one line above the clock (#126). It reads the shared store only, and
/// tapping it opens Today.
struct LockScreenWidget: Widget {
    static let kind = "LockScreenToday"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: LockScreenProvider()) { entry in
            LockScreenView(entry: entry)
        }
        .configurationDisplayName(WidgetCopy.today)
        .description(LockScreenCopy.galleryDescription)
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// One moment of the widget's timeline.
struct LockScreenEntry: TimelineEntry {
    let date: Date
    /// `nil` when the store couldn't be read.
    let model: WidgetModel?
}

/// Builds the timeline from the shared store by the rule every widget
/// follows (`WidgetTimeline`).
struct LockScreenProvider: TimelineProvider {
    func placeholder(in context: Context) -> LockScreenEntry {
        .example(at: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (LockScreenEntry) -> Void) {
        // The gallery shows an example rather than the user's own day.
        guard !context.isPreview else {
            completion(.example(at: .now))
            return
        }
        completion(WidgetTimeline.current(at: .now, entry: Self.entry, unreadable: Self.unreadable))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LockScreenEntry>) -> Void) {
        completion(WidgetTimeline.timeline(from: .now, entry: Self.entry, unreadable: Self.unreadable))
    }

    private static func entry(_ model: WidgetModelEntry, input: WidgetInput) -> LockScreenEntry {
        LockScreenEntry(date: model.date, model: model.model)
    }

    private static func unreadable(at date: Date) -> LockScreenEntry {
        LockScreenEntry(date: date, model: nil)
    }
}

extension LockScreenEntry {
    /// 3 of 5 on a 12-day streak: the gallery's example and the placeholder.
    static func example(at date: Date) -> LockScreenEntry {
        preview(.counting(counted: 3, goal: 5), streak: 12, at: date)
    }

    /// An entry showing `state`, for the gallery and previews.
    static func preview(_ state: WidgetModel.State, streak: Int = 0, at date: Date = .now) -> LockScreenEntry {
        var met = false
        if case .counting(let counted, let goal) = state { met = counted >= goal }
        let model = DayKey(year: 2026, month: 12, day: 17).map { day in
            WidgetModel(state: state, isGoalMet: met, streak: streak, day: day,
                        dayEnds: date.addingTimeInterval(12 * 60 * 60))
        }
        return LockScreenEntry(date: date, model: model)
    }
}
