// LockScreenCopy.swift
import SwiftUI
import SharedKit

/// Every string the Lock Screen widgets show or VoiceOver reads, from
/// `LockScreen.xcstrings`. All of it is a placeholder until Isaac approves it
/// (#129).
enum LockScreenCopy {
    private static let table = "LockScreen"

    // MARK: The widget gallery

    static var galleryName: Text {
        Text("Today", tableName: table, comment: "Widget gallery: the Lock Screen widget's name.")
    }

    static var galleryDescription: Text {
        Text("Today’s commits toward your goal, and your streak.", tableName: table,
             comment: "Widget gallery: what the Lock Screen widget shows.")
    }

    // MARK: Pieces

    static var appName: Text {
        Text("Shipped", tableName: table, comment: "Lock Screen widget: the app's name, above the count.")
    }

    static var dayOff: Text {
        Text("Day off", tableName: table, comment: "Lock Screen widget: today doesn't count.")
    }

    static var goalMet: Text {
        Text("Goal met", tableName: table, comment: "Lock Screen widget: today's goal is met.")
    }

    private static var finishSetup: Text {
        Text("Finish setting up", tableName: table,
             comment: "Lock Screen widget: Shipped isn't set up on this phone yet. Tapping opens it.")
    }

    private static var subscriptionEnded: Text {
        Text("Subscription ended", tableName: table,
             comment: "Lock Screen widget: the subscription ended, so apps stay unlocked.")
    }

    private static var openShipped: Text {
        Text("Open Shipped", tableName: table,
             comment: "Lock Screen widget: today's progress couldn't be read. Tapping opens Shipped.")
    }

    private static func count(_ counted: Int, of goal: Int) -> Text {
        Text("\(counted) of \(goal)", tableName: table,
             comment: "Lock Screen widget: today's commits of the goal, as in “3 of 5”.")
    }

    private static func toGo(_ remaining: Int) -> Text {
        Text("\(remaining) to go", tableName: table,
             comment: "Lock Screen widget: commits left before today's goal is met.")
    }

    /// The streak, or `nil` with no streak to show.
    private static func streak(_ model: WidgetModel) -> Text? {
        guard model.streak > 0 else { return nil }
        return Text("\(model.streak)-day streak", tableName: table,
                    comment: "Lock Screen widget: the current streak, in days.")
    }

    // MARK: Each size

    /// The rectangle's big line, and the smaller one under it.
    static func rectangular(_ model: WidgetModel?) -> (primary: Text, secondary: Text?) {
        guard let model else { return (openShipped, nil) }
        switch model.state {
        case .notSetUp:
            return (finishSetup, nil)
        case .subscriptionEnded:
            return (subscriptionEnded, nil)
        case .dayOff:
            return (dayOff, streak(model))
        case .counting(let counted, let goal):
            return (count(counted, of: goal), model.isGoalMet ? streak(model) ?? goalMet : toGo(model.remaining ?? 0))
        }
    }

    /// The inline widget's one line.
    static func inline(_ model: WidgetModel?) -> Text {
        guard let model else { return openShipped }
        switch model.state {
        case .notSetUp:
            return finishSetup
        case .subscriptionEnded:
            return subscriptionEnded
        case .dayOff:
            return dayOff
        case .counting(let counted, let goal):
            if model.isGoalMet {
                guard model.streak > 0 else { return goalMet }
                return Text("Goal met · \(model.streak)-day streak", tableName: table,
                            comment: "Lock Screen inline widget: today's goal is met, and the streak in days.")
            }
            return Text("\(counted) of \(goal) · \(model.remaining ?? 0) to go", tableName: table,
                        comment: "Lock Screen inline widget: today's commits of the goal, and how many are left.")
        }
    }

    /// What VoiceOver reads, in every size: one sentence.
    static func sentence(_ model: WidgetModel?) -> Text {
        guard let model else {
            return Text("Open Shipped to see today’s progress.", tableName: table,
                        comment: "VoiceOver, Lock Screen widget: today's progress couldn't be read.")
        }
        switch model.state {
        case .notSetUp:
            return Text("Finish setting up Shipped.", tableName: table,
                        comment: "VoiceOver, Lock Screen widget: Shipped isn't set up on this phone yet.")
        case .subscriptionEnded:
            return Text("Your Shipped subscription ended.", tableName: table,
                        comment: "VoiceOver, Lock Screen widget: the subscription ended.")
        case .dayOff:
            guard model.streak > 0 else {
                return Text("Day off today.", tableName: table,
                            comment: "VoiceOver, Lock Screen widget: today doesn't count, and there's no streak.")
            }
            return Text("Day off today, on a \(model.streak)-day streak.", tableName: table,
                        comment: "VoiceOver, Lock Screen widget: today doesn't count; the streak in days.")
        case .counting(let counted, let goal):
            if model.isGoalMet {
                guard model.streak > 0 else {
                    return Text("Goal met: \(counted) of \(goal) commits today.", tableName: table,
                                comment: "VoiceOver, Lock Screen widget: today's commits of the goal, met.")
                }
                return Text("Goal met: \(counted) of \(goal) commits today, on a \(model.streak)-day streak.",
                            tableName: table,
                            comment: "VoiceOver, Lock Screen widget: today's commits of the goal, met; the streak in days.")
            }
            return Text("\(counted) of \(goal) commits today, \(model.remaining ?? 0) to go.", tableName: table,
                        comment: "VoiceOver, Lock Screen widget: today's commits of the goal, and how many are left.")
        }
    }
}
