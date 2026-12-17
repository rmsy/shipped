// PracticeModel.swift
// What the practice ship (onboarding steps 1 to 4, #109) remembers while it
// runs: the pick from step 1 and whether day two's last commit shipped.
// Held in memory only. Nothing here reaches the store, analytics or the
// network, and a relaunch starts the practice over with its defaults.
import Observation
import SwiftUI

/// What a new user picks on step 1. It only decorates the practice: it is
/// not the apps the real lock uses, and it isn't kept.
enum PracticeDistraction: String, CaseIterable, Identifiable, Sendable {
    case socialFeeds
    case videos
    case groupChats
    case games

    var id: String { rawValue }

    /// The silhouette the dots form while it is picked.
    var symbol: DotSymbol {
        switch self {
        case .socialFeeds: return .heart
        case .videos: return .video
        case .groupChats: return .chat
        case .games: return .game
        }
    }

    var name: Text {
        switch self {
        case .socialFeeds:
            return Text("Social feeds", tableName: "Practice",
                        comment: "Onboarding step 1: a choice of what distracts you.")
        case .videos:
            return Text("Videos", tableName: "Practice",
                        comment: "Onboarding step 1: a choice of what distracts you.")
        case .groupChats:
            return Text("Group chats", tableName: "Practice",
                        comment: "Onboarding step 1: a choice of what distracts you.")
        case .games:
            return Text("Games", tableName: "Practice",
                        comment: "Onboarding step 1: a choice of what distracts you.")
        }
    }

    /// Step 2's headline, before the practice commits.
    var lockedHeadline: Text {
        switch self {
        case .socialFeeds:
            return Text("Social feeds\nare locked.", tableName: "Practice",
                        comment: "Practice lock (onboarding step 2): the headline when Social feeds was picked.")
        case .videos:
            return Text("Videos\nare locked.", tableName: "Practice",
                        comment: "Practice lock (onboarding step 2): the headline when Videos was picked.")
        case .groupChats:
            return Text("Group chats\nare locked.", tableName: "Practice",
                        comment: "Practice lock (onboarding step 2): the headline when Group chats was picked.")
        case .games:
            return Text("Games\nare locked.", tableName: "Practice",
                        comment: "Practice lock (onboarding step 2): the headline when Games was picked.")
        }
    }

    /// Step 3's headline, once three practice commits opened them.
    var openHeadline: Text {
        switch self {
        case .socialFeeds:
            return Text("Social feeds\nare open.", tableName: "Practice",
                        comment: "Practice unlock (onboarding step 3): the headline when Social feeds was picked.")
        case .videos:
            return Text("Videos\nare open.", tableName: "Practice",
                        comment: "Practice unlock (onboarding step 3): the headline when Videos was picked.")
        case .groupChats:
            return Text("Group chats\nare open.", tableName: "Practice",
                        comment: "Practice unlock (onboarding step 3): the headline when Group chats was picked.")
        case .games:
            return Text("Games\nare open.", tableName: "Practice",
                        comment: "Practice unlock (onboarding step 3): the headline when Games was picked.")
        }
    }
}

/// One pretend day's commits toward the practice goal of three. Pure.
struct PracticeDay: Equatable, Sendable {
    /// The practice's goal, as in the prototype.
    static let goal = 3
    /// How many days the practice runs: day two ends on this streak.
    static let streak = 2

    private(set) var commits: Int

    init(commits: Int = 0) {
        self.commits = min(max(0, commits), Self.goal)
    }

    var isMet: Bool { commits >= Self.goal }

    /// How full the lock is: 0 locked, 1 open.
    var fill: Double { Double(commits) / Double(Self.goal) }

    var remaining: Int { Self.goal - commits }

    /// Ships one practice commit. False once the goal is met, so a late
    /// tap on a page on its way out counts nothing.
    @discardableResult
    mutating func ship() -> Bool {
        guard !isMet else { return false }
        commits += 1
        return true
    }

    /// The line under the count.
    var hint: PracticeHint {
        switch remaining {
        case Self.goal: return .start
        case 2: return .twoMore
        case 1: return .oneMore
        default: return .open
        }
    }
}

/// The line under the practice count, from the prototype.
enum PracticeHint: Equatable, Sendable {
    /// Nothing shipped yet.
    case start
    case twoMore
    case oneMore
    /// The goal is met.
    case open

    var text: Text {
        switch self {
        case .start:
            return Text("Try shipping three commits.", tableName: "Practice",
                        comment: "Practice lock (onboarding step 2): under '0 of 3 commits', before any tap.")
        case .twoMore:
            return Text("Two more to unlock them.", tableName: "Practice",
                        comment: "Practice lock: under the count after one practice commit; 'them' is what was picked.")
        case .oneMore:
            return Text("One more to unlock them.", tableName: "Practice",
                        comment: "Practice lock and day two: under the count with one practice commit to go.")
        case .open:
            return Text("They’ll lock again tomorrow.", tableName: "Practice",
                        comment: "Practice unlock (onboarding step 3): under '3 of 3 commits'.")
        }
    }
}

/// The practice's memory between its steps. Each step's page is made new
/// when it shows, so what must outlast a page lives here.
@MainActor
@Observable
final class PracticeModel {
    /// The one practice of this launch.
    static let shared = PracticeModel()

    /// Step 1's pick, which steps 2 and 3 name.
    var distraction: PracticeDistraction
    /// Day two's last commit shipped, so its page shows the streak. Back
    /// from the step after returns to the streak, as in the prototype;
    /// arriving from step 3 starts day two over.
    var dayTwoShipped: Bool

    init(distraction: PracticeDistraction = .socialFeeds, dayTwoShipped: Bool = false) {
        self.distraction = distraction
        self.dayTwoShipped = dayTwoShipped
    }
}
