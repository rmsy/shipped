import Foundation
import WidgetKit
import SharedKit

/// The timeline rule every widget follows, Lock Screen and Home Screen
/// alike: one entry for now, one for when today ends and one for when a
/// running emergency pass ends, then ask again within the hour. A write that
/// changes what the widgets show reloads them sooner (`WidgetRefresh`). When
/// the store can't be read, one entry with no model, and another try soon.
enum WidgetTimeline {
    /// How soon to try again after the store couldn't be read.
    private static let retryAfter: TimeInterval = 15 * 60
    /// The longest a timeline lasts, in case a writer didn't reload the
    /// widgets: an hour keeps well inside WidgetKit's daily budget.
    private static let refreshAtLeastEvery: TimeInterval = 60 * 60

    /// The timeline from `now`. `entry` turns each moment of the day's model
    /// into the widget's entry, with the input it was made from;
    /// `unreadable` is the entry, with no model, for when the store can't
    /// be read.
    static func timeline<Entry: TimelineEntry>(
        from now: Date,
        entry: (WidgetModelEntry, WidgetInput) throws -> Entry,
        unreadable: (Date) -> Entry
    ) -> Timeline<Entry> {
        do {
            let input = try WidgetInput.read(from: SharedStore.open())
            let entries = try WidgetModel.timeline(input, from: now, timeZone: .current).map { try entry($0, input) }
            // The entry for when today ends turns the day over on time even
            // inside the hour.
            return Timeline(entries: entries, policy: .after(now.addingTimeInterval(refreshAtLeastEvery)))
        } catch {
            return Timeline(entries: [unreadable(now)], policy: .after(now.addingTimeInterval(retryAfter)))
        }
    }

    /// The entry for now alone, from the store: what a snapshot shows
    /// outside the gallery.
    static func current<Entry: TimelineEntry>(
        at now: Date,
        entry: (WidgetModelEntry, WidgetInput) throws -> Entry,
        unreadable: (Date) -> Entry
    ) -> Entry {
        do {
            let input = try WidgetInput.read(from: SharedStore.open())
            let model = try WidgetModel.make(input, at: now, timeZone: .current)
            return try entry(WidgetModelEntry(date: now, model: model), input)
        } catch {
            return unreadable(now)
        }
    }
}
