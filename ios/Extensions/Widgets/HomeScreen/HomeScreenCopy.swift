import SwiftUI
import SharedKit

/// Every string the Home Screen widgets show or VoiceOver reads, from
/// `HomeScreen.xcstrings`. All of it is a placeholder until Isaac approves it
/// (#129).
enum HomeScreenCopy {
    private static let table = "HomeScreen"

    // MARK: Names, in the gallery and on the widgets

    static var today: Text {
        Text("Today", tableName: table, comment: "Home Screen widget: the Today widget's name, in the gallery and on the widget.")
    }

    static var todaysCommits: Text {
        Text("Today’s commits", tableName: table,
             comment: "Widget gallery: the medium Today widget's name, with the latest commits.")
    }

    static var streak: Text {
        Text("Streak", tableName: table, comment: "Home Screen widget: the Streak widget's name, in the gallery and on the widget.")
    }

    static var thisWeek: Text {
        Text("This week", tableName: table,
             comment: "Home Screen widget: the This week widget's name, in the gallery and on the widget.")
    }

    static var todayDescription: Text {
        Text("Today’s commits toward your goal.", tableName: table,
             comment: "Widget gallery: what the small Today widget shows.")
    }

    static var todaysCommitsDescription: Text {
        Text("Today’s count and your latest commits.", tableName: table,
             comment: "Widget gallery: what the medium Today widget shows.")
    }

    static var streakDescription: Text {
        Text("Your streak, in days.", tableName: table, comment: "Widget gallery: what the Streak widget shows.")
    }

    static var thisWeekDescription: Text {
        Text("Each day’s commits this week.", tableName: table,
             comment: "Widget gallery: what the This week widget shows.")
    }

    // MARK: Pieces

    static var goalMet: Text {
        Text("Goal met", tableName: table, comment: "Home Screen widget: today's goal is met.")
    }

    static var dayOff: Text {
        Text("Day off", tableName: table, comment: "Home Screen widget: today doesn't count.")
    }

    static var goShip: Text {
        Text("Go ship!", tableName: table, comment: "Medium Today widget: no commits yet today, where the latest would be.")
    }

    /// Under the small Today widget's count: "of 5".
    static func of(_ goal: Int) -> Text {
        Text("of \(goal)", tableName: table,
             comment: "Small Today widget, under today's count: '3' of 5. The number is the goal.")
    }

    /// Under the streak's number: "day" or "days".
    static func days(_ streak: Int) -> Text {
        // The number is drawn above this, not in it, and a plural variation
        // must contain its number, so this is two strings, as Xcode advises.
        if streak == 1 {
            return Text("day", tableName: table, comment: "Streak widget, under a streak of 1: '1' day.")
        }
        return Text("days", tableName: table, comment: "Streak widget, under a streak other than 1: '13' days.")
    }

    /// The medium Today widget's last line: what's left, or how the day
    /// stands.
    static func status(_ model: WidgetModel) -> Text? {
        switch model.state {
        case .counting:
            guard !model.isGoalMet else { return goalMet }
            return Text("\(model.remaining ?? 0) more to unlock", tableName: table,
                        comment: "Medium Today widget: commits left before today's goal is met and apps unlock.")
        case .dayOff:
            return dayOff
        case .notSetUp, .subscriptionEnded:
            return nil
        }
    }

    /// What a widget says instead of the numbers: setup isn't finished,
    /// the subscription ended or the store couldn't be read. `nil` when it
    /// shows the numbers.
    static func message(_ model: WidgetModel?) -> Text? {
        guard let model else {
            return Text("Open Shipped", tableName: table,
                        comment: "Home Screen widget: today's progress couldn't be read. Tapping opens Shipped.")
        }
        switch model.state {
        case .notSetUp:
            return Text("Finish setting up", tableName: table,
                        comment: "Home Screen widget: Shipped isn't set up on this phone yet. Tapping opens it.")
        case .subscriptionEnded:
            return Text("Subscription ended", tableName: table,
                        comment: "Home Screen widget: the subscription ended, so apps stay unlocked.")
        case .counting, .dayOff:
            return nil
        }
    }

    // MARK: VoiceOver: one or two sentences a widget

    /// Today's progress, or what the widget says instead.
    static func todaySentence(_ model: WidgetModel?) -> Text {
        if let message = messageSentence(model) { return message }
        guard let model else { return Text(verbatim: "") }
        switch model.state {
        case .counting(let counted, let goal):
            if model.isGoalMet {
                return Text("Goal met: \(counted) of \(goal) commits today.", tableName: table,
                            comment: "VoiceOver, Home Screen widget: today's commits of the goal, met.")
            }
            return Text("\(counted) of \(goal) commits today, \(model.remaining ?? 0) to go.", tableName: table,
                        comment: "VoiceOver, Home Screen widget: today's commits of the goal, and how many are left.")
        case .dayOff(let counted):
            guard counted > 0 else {
                return Text("Day off today.", tableName: table,
                            comment: "VoiceOver, Home Screen widget: today doesn't count, and nothing is counted yet.")
            }
            return Text("Day off today, with \(counted) commits.", tableName: table,
                        comment: "VoiceOver, Home Screen widget: today doesn't count; today's commits all the same.")
        case .notSetUp, .subscriptionEnded:
            return Text(verbatim: "")
        }
    }

    /// The medium Today widget: today's progress, then the latest commit's
    /// message unless the widget hides them.
    static func todaysCommitsSentence(_ model: WidgetModel?, hidesLines: Bool) -> Text {
        let today = todaySentence(model)
        // Only a state with progress has commits.
        guard !hidesLines, let line = model?.recent.first?.line else { return today }
        return today + Text(verbatim: " ")
            + Text("Latest: \(line).", tableName: table,
                   comment: "VoiceOver, medium Today widget: the first line of the latest commit's message.")
    }

    static func streakSentence(_ model: WidgetModel?) -> Text {
        if let message = messageSentence(model) { return message }
        guard let model, model.streak > 0 else {
            return Text("No streak yet.", tableName: table, comment: "VoiceOver, Streak widget: there's no streak.")
        }
        return Text("\(model.streak)-day streak.", tableName: table,
                    comment: "VoiceOver, Streak widget: the current streak, in days.")
    }

    /// The days met so far this week, then today's progress.
    static func weekSentence(_ model: WidgetModel?, week: WidgetWeek?) -> Text {
        if let message = messageSentence(model) { return message }
        guard let week else { return todaySentence(model) }
        let soFar = week.countingDaysSoFar
        let days = soFar == 0
            ? Text("No counting days yet this week.", tableName: table,
                   comment: "VoiceOver, This week widget: no day that counts has ended this week.")
            : Text("Goal met on \(week.metDays) of \(soFar) days this week.", tableName: table,
                   comment: "VoiceOver, This week widget: the counting days so far whose goal was met.")
        return days + Text(verbatim: " ") + todaySentence(model)
    }

    /// The sentence for `message(_:)`, or `nil` when the widget shows the
    /// numbers.
    private static func messageSentence(_ model: WidgetModel?) -> Text? {
        guard let model else {
            return Text("Open Shipped to see today’s progress.", tableName: table,
                        comment: "VoiceOver, Home Screen widget: today's progress couldn't be read.")
        }
        switch model.state {
        case .notSetUp:
            return Text("Finish setting up Shipped.", tableName: table,
                        comment: "VoiceOver, Home Screen widget: Shipped isn't set up on this phone yet.")
        case .subscriptionEnded:
            return Text("Your Shipped subscription ended.", tableName: table,
                        comment: "VoiceOver, Home Screen widget: the subscription ended.")
        case .counting, .dayOff:
            return nil
        }
    }
}
