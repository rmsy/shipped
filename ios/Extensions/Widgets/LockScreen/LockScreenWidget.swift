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
        .configurationDisplayName(LockScreenCopy.galleryName)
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

/// Builds the timeline from the shared store: one entry for now and one for
/// when today ends, then asks again within the hour. A write that changes
/// what the widget shows reloads it sooner (`WidgetRefresh`).
struct LockScreenProvider: TimelineProvider {
    /// How soon to try again after the store couldn't be read.
    private static let retryAfter: TimeInterval = 15 * 60
    /// The longest a timeline lasts, in case a writer didn't reload the
    /// widgets: an hour keeps well inside WidgetKit's daily budget.
    private static let refreshAtLeastEvery: TimeInterval = 60 * 60

    func placeholder(in context: Context) -> LockScreenEntry {
        .example(at: .now)
    }

    func getSnapshot(in context: Context, completion: @escaping (LockScreenEntry) -> Void) {
        // The gallery shows an example rather than the user's own day.
        if context.isPreview {
            completion(.example(at: .now))
            return
        }
        let now = Date.now
        let model = try? WidgetModel.make(WidgetInput.read(from: SharedStore.open()), at: now, timeZone: .current)
        completion(LockScreenEntry(date: now, model: model))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LockScreenEntry>) -> Void) {
        let now = Date.now
        let entries = Self.entries(from: now)
        // The entry for when today ends turns the day over on time even
        // inside the hour.
        let wait = entries[0].model == nil ? Self.retryAfter : Self.refreshAtLeastEvery
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(wait))))
    }

    /// Never empty: when the store can't be read, one entry with no model.
    private static func entries(from now: Date) -> [LockScreenEntry] {
        do {
            let input = try WidgetInput.read(from: SharedStore.open())
            let entries = try WidgetModel.timeline(input, from: now, timeZone: .current)
            return entries.map { LockScreenEntry(date: $0.date, model: $0.model) }
        } catch {
            return [LockScreenEntry(date: now, model: nil)]
        }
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
