// PassActivityAttributes.swift
#if canImport(ActivityKit)
import ActivityKit
import Foundation

/// The emergency pass's Live Activity: the app starts it on the device that
/// used the pass, and the `Widgets` extension draws it
/// (`PassLiveActivity`). Everything it shows follows from when the pass
/// started and ends, so it never needs an update: the countdown and the bar
/// are timers the system draws.
public struct PassActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable, Sendable {
        public var startedAt: Date
        public var endsAt: Date

        public init(startedAt: Date, endsAt: Date) {
            self.startedAt = startedAt
            self.endsAt = endsAt
        }

        public init(_ use: PassUse) {
            self.init(startedAt: use.startedAt, endsAt: use.endsAt)
        }

        /// From start to end, for the timers. Never empty, so a pass whose
        /// times came in reversed can't crash a view.
        public var interval: ClosedRange<Date> { startedAt...max(startedAt, endsAt) }
    }

    public init() {}
}
#endif
