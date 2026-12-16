// RecapRules.swift
import Foundation
import SharedKit

/// When the recap plays. Pure: the caller passes today's record, whether
/// today's goal is met, and the day this process last showed it.
///
/// - It plays once a day: the first time Shipped is in the foreground with
///   the tabs showing after the goal is met, whether on opening, on
///   returning, or as the goal is met while Shipped is open; and straight
///   away when Shipped is opened from that day's goal-met notification.
/// - Once seen or dismissed on any device it doesn't play again that day:
///   "recap seen" is part of the day's synced record.
/// - A recap missed before the day ends is not shown the next day: only
///   today's record is ever read.
/// - Tapping Today's met count replays it, as often as the user likes.
enum RecapRules {
    /// What asks for the recap.
    enum Opening: Equatable, Sendable {
        /// Shipped is in the foreground with the tabs showing.
        case foreground
        /// The goal-met notification for that day was tapped.
        case notification(DayKey)
        /// Today's met count was tapped.
        case replay
    }

    /// Whether the recap plays.
    ///
    /// - Parameters:
    ///   - today: Today's record, or `nil` while today can't be worked out.
    ///   - isGoalMet: Whether today's goal is met now, if known. A record
    ///     with `goalMetAt` counts as met too, so a goal raised after it
    ///     was met doesn't take the recap away.
    ///   - shownToday: The day this process last showed the recap, so a
    ///     dismissal whose "seen" write hasn't landed doesn't replay it.
    static func shouldPlay(_ opening: Opening, today: DayRecord?, isGoalMet: Bool?,
                           shownToday: DayKey? = nil) -> Bool {
        guard let today, isGoalMet == true || today.goalMetAt != nil else { return false }
        let unseen = today.recapSeenAt == nil && shownToday != today.day
        switch opening {
        case .replay:
            return true
        case .foreground:
            return unseen
        case .notification(let day):
            return day == today.day && unseen
        }
    }
}
