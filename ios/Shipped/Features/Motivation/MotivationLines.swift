// MotivationLines.swift
import SwiftUI

/// What a line is for: each line belongs to one kind, and the picker
/// chooses a kind for the moment, then a line from it.
enum MotivationKind: CaseIterable {
    // The first line, before the goal is met.
    /// The first day, nothing shipped yet.
    case firstDay
    /// One commit left.
    case oneToGo
    /// The day ends within three hours.
    case lastHours
    /// The day before didn't count, nothing shipped yet.
    case backFromDayOff
    /// Something shipped, more than one left.
    case underway
    /// Morning, nothing shipped yet.
    case morning
    /// Any other time before the goal: the board's "Go ship!".
    case ready

    // The first line, once the goal is met.
    /// The goal met on the first day.
    case firstDayMet
    /// The streak reached a milestone today.
    case milestone
    /// The count went past the goal.
    case aboveGoal
    /// Any other met day: the board's "Well done!".
    case met

    // The second line.
    /// Before the goal: how many commits are left (the board's).
    case remaining
    /// Before the goal, with the apps already open for another reason (the
    /// picks unreadable, a pass running): how many commits are left, without
    /// promising an unlock.
    case remainingWhileOpen
    /// Met, after three weeks in a row of rising: a note about recharging.
    case recharge
    /// Met, this week above the usual.
    case rising
    /// Met, this week at the usual pace.
    case steady
    /// Met, the running streak is the longest so far.
    case longestStreak
    /// Met, most of the week went to one repo.
    case repo
    /// Met, nothing more particular to say: the board's line about the apps.
    case afterGoal

}

/// Every line, by a stable ID that the approved list and the review table
/// on #125 name. Lines take turns within their kind in the order listed
/// here. All of them are drafts until Isaac approves them on #125; only
/// those in `MotivationApproval.shipping` ever show.
enum MotivationLineID: String, CaseIterable {
    // ready
    case goShip = "ready.goShip"
    case readyWhenYouAre = "ready.whenYouAre"
    case whatShipsToday = "ready.whatShipsToday"
    // morning
    case goodMorning = "morning.goodMorning"
    case newDay = "morning.newDay"
    // firstDay
    case dayOne = "firstDay.dayOne"
    case letsBegin = "firstDay.letsBegin"
    // backFromDayOff
    case welcomeBack = "backFromDayOff.welcomeBack"
    case backAtIt = "backFromDayOff.backAtIt"
    // underway
    case keepGoing = "underway.keepGoing"
    case goodStart = "underway.goodStart"
    case onYourWay = "underway.onYourWay"
    // oneToGo
    case oneToGo = "oneToGo.oneToGo"
    case almostThere = "oneToGo.almostThere"
    // lastHours
    case stillTime = "lastHours.stillTime"
    case oneMorePush = "lastHours.oneMorePush"

    // met
    case wellDone = "met.wellDone"
    case shipped = "met.shipped"
    case niceWork = "met.niceWork"
    case thatsTheDay = "met.thatsTheDay"
    // firstDayMet
    case firstDayDone = "firstDayMet.firstDayDone"
    case dayOneShipped = "firstDayMet.dayOneShipped"
    // milestone
    case daysInARow = "milestone.daysInARow"
    case thatsDays = "milestone.thatsDays"
    // aboveGoal
    case aboveAndBeyond = "aboveGoal.aboveAndBeyond"
    case stillShipping = "aboveGoal.stillShipping"

    // remaining
    case remaining = "remaining.moreCommits"
    // remainingWhileOpen
    case remainingToGoal = "remainingWhileOpen.toGoal"
    // afterGoal
    case appsOpen = "afterGoal.appsOpen"
    case enjoyTheRest = "afterGoal.enjoyTheRest"
    case restOfTheDay = "afterGoal.restOfTheDay"
    // recharge
    case restCounts = "recharge.restCounts"
    case easyDays = "recharge.easyDays"
    // rising
    case aboveUsual = "rising.aboveUsual"
    case paceUp = "rising.paceUp"
    // steady
    case usualPace = "steady.usualPace"
    case steadyWeek = "steady.steadyWeek"
    // longestStreak
    case longestYet = "longestStreak.longestYet"
    case newBest = "longestStreak.newBest"
    // repo
    case mostToRepo = "repo.mostToRepo"

    var kind: MotivationKind {
        switch self {
        case .goShip, .readyWhenYouAre, .whatShipsToday: return .ready
        case .goodMorning, .newDay: return .morning
        case .dayOne, .letsBegin: return .firstDay
        case .welcomeBack, .backAtIt: return .backFromDayOff
        case .keepGoing, .goodStart, .onYourWay: return .underway
        case .oneToGo, .almostThere: return .oneToGo
        case .stillTime, .oneMorePush: return .lastHours
        case .wellDone, .shipped, .niceWork, .thatsTheDay: return .met
        case .firstDayDone, .dayOneShipped: return .firstDayMet
        case .daysInARow, .thatsDays: return .milestone
        case .aboveAndBeyond, .stillShipping: return .aboveGoal
        case .remaining: return .remaining
        case .remainingToGoal: return .remainingWhileOpen
        case .appsOpen, .enjoyTheRest, .restOfTheDay: return .afterGoal
        case .restCounts, .easyDays: return .recharge
        case .aboveUsual, .paceUp: return .rising
        case .usualPace, .steadyWeek: return .steady
        case .longestYet, .newBest: return .longestStreak
        case .mostToRepo: return .repo
        }
    }

    /// The lines on the Today boards: approved with the boards.
    static let board: [MotivationLineID] = [.goShip, .remaining, .wellDone, .appsOpen]

    /// The kind's lines, in the order they take turns.
    static func pool(_ kind: MotivationKind) -> [MotivationLineID] {
        allCases.filter { $0.kind == kind }
    }

    func text(_ values: MotivationValues) -> Text {
        switch self {
        case .goShip:
            Text("Go ship!", tableName: "Motivation",
                 comment: "Today, first line, before the goal is met, when nothing more particular applies. From the board.")
        case .readyWhenYouAre:
            Text("Ready when you are.", tableName: "Motivation",
                 comment: "Today, first line, before the goal is met, in the afternoon or evening with nothing shipped yet.")
        case .whatShipsToday:
            Text("What ships today?", tableName: "Motivation",
                 comment: "Today, first line, before the goal is met, in the afternoon or evening with nothing shipped yet.")
        case .goodMorning:
            Text("Good morning.", tableName: "Motivation",
                 comment: "Today, first line, in the morning with nothing shipped yet.")
        case .newDay:
            Text("New day.", tableName: "Motivation",
                 comment: "Today, first line, in the morning with nothing shipped yet.")
        case .dayOne:
            Text("Day one.", tableName: "Motivation",
                 comment: "Today, first line, on the user's first day with nothing shipped yet.")
        case .letsBegin:
            Text("Let’s begin.", tableName: "Motivation",
                 comment: "Today, first line, on the user's first day with nothing shipped yet.")
        case .welcomeBack:
            Text("Welcome back.", tableName: "Motivation",
                 comment: "Today, first line, the day after a day off, with nothing shipped yet.")
        case .backAtIt:
            Text("Back at it.", tableName: "Motivation",
                 comment: "Today, first line, the day after a day off, with nothing shipped yet.")
        case .keepGoing:
            Text("Keep going.", tableName: "Motivation",
                 comment: "Today, first line, once something has shipped and more than one commit is left.")
        case .goodStart:
            Text("Good start.", tableName: "Motivation",
                 comment: "Today, first line, once something has shipped and more than one commit is left.")
        case .onYourWay:
            Text("On your way.", tableName: "Motivation",
                 comment: "Today, first line, once something has shipped and more than one commit is left.")
        case .oneToGo:
            Text("One to go.", tableName: "Motivation",
                 comment: "Today, first line, when one commit is left to the goal.")
        case .almostThere:
            Text("Almost there.", tableName: "Motivation",
                 comment: "Today, first line, when one commit is left to the goal.")
        case .stillTime:
            Text("There’s still time.", tableName: "Motivation",
                 comment: "Today, first line, before the goal is met, in the last three hours of the day.")
        case .oneMorePush:
            Text("One more push.", tableName: "Motivation",
                 comment: "Today, first line, before the goal is met, in the last three hours of the day.")
        case .wellDone:
            Text("Well done!", tableName: "Motivation",
                 comment: "Today, first line, once the goal is met, when nothing more particular applies. From the board.")
        case .shipped:
            Text("Shipped.", tableName: "Motivation",
                 comment: "Today, first line, once the goal is met, when nothing more particular applies.")
        case .niceWork:
            Text("Nice work.", tableName: "Motivation",
                 comment: "Today, first line, once the goal is met, when nothing more particular applies.")
        case .thatsTheDay:
            Text("That’s the day.", tableName: "Motivation",
                 comment: "Today, first line, once the goal is met, when nothing more particular applies.")
        case .firstDayDone:
            Text("First day done.", tableName: "Motivation",
                 comment: "Today, first line, once the goal is met on the user's first day.")
        case .dayOneShipped:
            Text("Day one, shipped.", tableName: "Motivation",
                 comment: "Today, first line, once the goal is met on the user's first day.")
        case .daysInARow:
            Text("\(values.streak) days in a row.", tableName: "Motivation",
                 comment: "Today, first line, on the day the streak reaches a milestone (7, 30, 100, 365 days): the streak in days.")
        case .thatsDays:
            Text("That’s \(values.streak) days.", tableName: "Motivation",
                 comment: "Today, first line, on the day the streak reaches a milestone (7, 30, 100, 365 days): the streak in days.")
        case .aboveAndBeyond:
            Text("Above and beyond.", tableName: "Motivation",
                 comment: "Today, first line, once the count has gone past the goal.")
        case .stillShipping:
            Text("Still shipping.", tableName: "Motivation",
                 comment: "Today, first line, once the count has gone past the goal.")
        case .remaining:
            Text("\(values.remaining) more commits and your apps unlock.", tableName: "Motivation",
                 comment: "Today, second line, before the goal is met: how many commits are left. From the board.")
        case .remainingToGoal:
            Text("\(values.remaining) more commits to your goal.", tableName: "Motivation",
                 comment: "Today, second line, before the goal is met, while the apps are already open for another reason (such as an emergency pass): how many commits are left.")
        case .appsOpen:
            Text("Your apps are open for the rest of the day.", tableName: "Motivation",
                 comment: "Today, second line, once the goal is met, when nothing more particular applies. From the board.")
        case .enjoyTheRest:
            Text("Enjoy the rest of your day.", tableName: "Motivation",
                 comment: "Today, second line, once the goal is met, when nothing more particular applies.")
        case .restOfTheDay:
            Text("The rest of the day is yours.", tableName: "Motivation",
                 comment: "Today, second line, once the goal is met, when nothing more particular applies.")
        case .restCounts:
            Text("Three strong weeks. Rest counts too.", tableName: "Motivation",
                 comment: "Today, second line, once the goal is met, after three weekly checks in a row above the usual pace: a light note about recharging.")
        case .easyDays:
            Text("A big run lately. Easy days help keep it going.", tableName: "Motivation",
                 comment: "Today, second line, once the goal is met, after three weekly checks in a row above the usual pace: a light note about recharging.")
        case .aboveUsual:
            Text("More than your usual this week.", tableName: "Motivation",
                 comment: "Today, second line, once the goal is met, when the last 7 days are above the user's 28-day average.")
        case .paceUp:
            Text("Your pace is up this week.", tableName: "Motivation",
                 comment: "Today, second line, once the goal is met, when the last 7 days are above the user's 28-day average.")
        case .usualPace:
            Text("Right on your usual pace.", tableName: "Motivation",
                 comment: "Today, second line, once the goal is met, when the last 7 days match the user's 28-day average.")
        case .steadyWeek:
            Text("A steady week.", tableName: "Motivation",
                 comment: "Today, second line, once the goal is met, when the last 7 days match the user's 28-day average.")
        case .longestYet:
            Text("Your longest streak yet.", tableName: "Motivation",
                 comment: "Today, second line, once the goal is met, when the running streak (3 days or more) is the longest so far.")
        case .newBest:
            Text("A new best streak.", tableName: "Motivation",
                 comment: "Today, second line, once the goal is met, when the running streak (3 days or more) is the longest so far.")
        case .mostToRepo:
            Text("Most of this week went to \(values.repo ?? "").", tableName: "Motivation",
                 comment: "Today, second line, once the goal is met, when most of the last 7 days' commits went to one repo: the repo, as 'mona/hello-world'.")
        }
    }
}
