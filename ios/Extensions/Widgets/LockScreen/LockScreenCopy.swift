// LockScreenCopy.swift
import SwiftUI
import SharedKit

/// The strings only the Lock Screen widgets show or VoiceOver reads, from
/// `LockScreen.xcstrings`; what they say alike with the Home Screen widgets
/// is in `WidgetCopy`. All of it is a placeholder until Isaac approves it
/// (#129).
enum LockScreenCopy {
    private static let table = "LockScreen"

    // MARK: The widget gallery

    static var galleryDescription: Text {
        Text("Today’s commits toward your goal, and your streak.", tableName: table,
             comment: "Widget gallery: what the Lock Screen widget shows.")
    }

    // MARK: Pieces

    static var appName: Text {
        Text("Shipped", tableName: table, comment: "Lock Screen widget: the app's name, above the count.")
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
        guard let model else { return (WidgetCopy.openShipped, nil) }
        switch model.state {
        case .notSetUp:
            return (WidgetCopy.finishSetup, nil)
        case .subscriptionEnded:
            return (WidgetCopy.subscriptionEnded, nil)
        case .dayOff:
            return (WidgetCopy.dayOff, streak(model))
        case .counting(let counted, let goal):
            let under = model.isGoalMet ? streak(model) ?? WidgetCopy.goalMet : toGo(model.remaining ?? 0)
            return (count(counted, of: goal), under)
        }
    }

    /// The inline widget's one line.
    static func inline(_ model: WidgetModel?) -> Text {
        guard let model else { return WidgetCopy.openShipped }
        switch model.state {
        case .notSetUp:
            return WidgetCopy.finishSetup
        case .subscriptionEnded:
            return WidgetCopy.subscriptionEnded
        case .dayOff:
            return WidgetCopy.dayOff
        case .counting(let counted, let goal):
            if model.isGoalMet {
                guard model.streak > 0 else { return WidgetCopy.goalMet }
                return Text("Goal met · \(model.streak)-day streak", tableName: table,
                            comment: "Lock Screen inline widget: today's goal is met, and the streak in days.")
            }
            return Text("\(counted) of \(goal) · \(model.remaining ?? 0) to go", tableName: table,
                        comment: "Lock Screen inline widget: today's commits of the goal, and how many are left.")
        }
    }

    /// What VoiceOver reads, in every size: one sentence.
    static func sentence(_ model: WidgetModel?) -> Text {
        guard let model else { return WidgetCopy.unreadableSentence }
        switch model.state {
        case .notSetUp:
            return WidgetCopy.notSetUpSentence
        case .subscriptionEnded:
            return WidgetCopy.subscriptionEndedSentence
        case .dayOff:
            guard model.streak > 0 else { return WidgetCopy.dayOffSentence }
            return Text("Day off today, on a \(model.streak)-day streak.", tableName: table,
                        comment: "VoiceOver, Lock Screen widget: today doesn't count; the streak in days.")
        case .counting(let counted, let goal):
            guard model.isGoalMet, model.streak > 0 else {
                return WidgetCopy.progressSentence(model, counted: counted, goal: goal)
            }
            return Text("Goal met: \(counted) of \(goal) commits today, on a \(model.streak)-day streak.",
                        tableName: table,
                        comment: "VoiceOver, Lock Screen widget: today's commits of the goal, met; the streak in days.")
        }
    }
}
