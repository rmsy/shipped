import SwiftUI
import SharedKit

/// What the Lock Screen and Home Screen widgets both say, from
/// `Widgets.xcstrings`, so a string is approved and translated once. Each
/// family keeps only its own strings (`LockScreenCopy`, `HomeScreenCopy`).
/// All of it is a placeholder until Isaac approves it (#129).
enum WidgetCopy {
    private static let table = "Widgets"

    // MARK: Pieces

    /// The Today widget's name, in the gallery and on the Home Screen widget.
    static var today: Text {
        Text("Today", tableName: table,
             comment: "Lock Screen and Home Screen widgets: the Today widget's name, in the gallery and on the widget.")
    }

    static var goalMet: Text {
        Text("Goal met", tableName: table, comment: "Lock Screen and Home Screen widgets: today's goal is met.")
    }

    static var dayOff: Text {
        Text("Day off", tableName: table, comment: "Lock Screen and Home Screen widgets: today doesn't count.")
    }

    static var openShipped: Text {
        Text("Open Shipped", tableName: table,
             comment: "Lock Screen and Home Screen widgets: today's progress couldn't be read. Tapping opens Shipped.")
    }

    static var finishSetup: Text {
        Text("Finish setting up", tableName: table,
             comment: "Lock Screen and Home Screen widgets: Shipped isn't set up on this phone yet. Tapping opens it.")
    }

    static var subscriptionEnded: Text {
        Text("Subscription ended", tableName: table,
             comment: "Lock Screen and Home Screen widgets: the subscription ended, so apps stay unlocked.")
    }

    /// What a widget says instead of its numbers, and what VoiceOver reads
    /// for it: the store couldn't be read, setup isn't finished or the
    /// subscription ended. `nil` when it shows the numbers.
    static func message(_ model: WidgetModel?) -> (label: Text, sentence: Text)? {
        guard let model else { return (openShipped, unreadableSentence) }
        switch model.state {
        case .notSetUp:
            return (finishSetup, notSetUpSentence)
        case .subscriptionEnded:
            return (subscriptionEnded, subscriptionEndedSentence)
        case .counting, .dayOff:
            return nil
        }
    }

    // MARK: VoiceOver

    static var unreadableSentence: Text {
        Text("Open Shipped to see today’s progress.", tableName: table,
             comment: "VoiceOver, Lock Screen and Home Screen widgets: today's progress couldn't be read.")
    }

    static var notSetUpSentence: Text {
        Text("Finish setting up Shipped.", tableName: table,
             comment: "VoiceOver, Lock Screen and Home Screen widgets: Shipped isn't set up on this phone yet.")
    }

    static var subscriptionEndedSentence: Text {
        Text("Your Shipped subscription ended.", tableName: table,
             comment: "VoiceOver, Lock Screen and Home Screen widgets: the subscription ended.")
    }

    /// A day off, with no streak or commits to add.
    static var dayOffSentence: Text {
        Text("Day off today.", tableName: table,
             comment: "VoiceOver, Lock Screen and Home Screen widgets: today doesn't count, and there's nothing to add.")
    }

    /// Today's commits of the goal: met, or how many are left. `counted`
    /// and `goal` are `model`'s, from its counting state.
    static func progressSentence(_ model: WidgetModel, counted: Int, goal: Int) -> Text {
        if model.isGoalMet {
            return Text("Goal met: \(counted) of \(goal) commits today.", tableName: table,
                        comment: "VoiceOver, Lock Screen and Home Screen widgets: today's commits of the goal, met.")
        }
        return Text("\(counted) of \(goal) commits today, \(model.remaining ?? 0) to go.", tableName: table,
                    comment: "VoiceOver, Lock Screen and Home Screen widgets: today's commits of the goal, and how many are left.")
    }
}
