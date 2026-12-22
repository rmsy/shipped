// RecapWords.swift
import Foundation

/// What VoiceOver is told when the recap turns a page: the page's title and
/// the big line under it. The strings are the pages' own (`RecapPage`,
/// `AfterTheGoalPages`), under the same keys in `Recap.xcstrings`: change
/// them in both places.
enum RecapWords {
    /// `recapFinished` is whether the recap page has reached "Well done.";
    /// before that it has nothing new to say.
    static func words(for page: RecapSequence.Page, content: RecapContent, recapFinished: Bool) -> [String] {
        switch page {
        case .recap: return recapFinished ? wellDone(content) : []
        case .after(.streak(let page)): return streak(page)
        case .after(.finish(let page)): return finish(page)
        case .after(.week(let page)): return week(page)
        case .after(.milestone(let page)): return milestone(page)
        }
    }

    private static func wellDone(_ content: RecapContent) -> [String] {
        var words = [
            String(localized: "Well done.", table: "Recap", comment: "The recap's headline, once the commits have played."),
            String(localized: "\(content.total) commits today.", table: "Recap",
                   comment: "Under 'Well done.': today's count."),
        ]
        if let until = content.appsOpenUntil {
            words.append(String(localized: "Your apps are open until \(until, format: .dateTime.hour().minute()).",
                                table: "Recap",
                                comment: "Under 'Well done.', after the count: when the day ends and the apps lock again."))
        }
        return words
    }

    private static func streak(_ page: StreakPage) -> [String] {
        let unit = page.length == 1
            ? String(localized: "day in a row", table: "Recap",
                     comment: "Under the streak's big number when it is 1, without the number.")
            : String(localized: "days in a row", table: "Recap",
                     comment: "Under the streak's big number, without the number: 'days in a row' after '13'.")
        return [
            String(localized: "Goal met", table: "Recap", comment: "Title of the streak page after the recap."),
            "\(page.length.formatted()) \(unit)",
        ]
    }

    private static func finish(_ page: FinishPage) -> [String] {
        let early = page.earlierBy.formatted(.units(allowed: [.hours, .minutes], width: .wide))
        return [
            String(localized: "Faster than usual", table: "Recap",
                   comment: "Title of the page when today's goal was met earlier than usual."),
            String(localized: "\(early) early", table: "Recap",
                   comment: "How much earlier than usual today's goal was met, as '3 hours early'."),
        ]
    }

    private static func week(_ page: WeekPage) -> [String] {
        let unit = page.total == 1
            ? String(localized: "commit", table: "Recap", comment: "After a big count of 1, without the number.")
            : String(localized: "commits", table: "Recap",
                     comment: "After a big count, without the number: 'commits' after '37'.")
        return [
            String(localized: "This week so far", table: "Recap", comment: "Title of the week page after the recap."),
            "\(page.total.formatted()) \(unit)",
        ]
    }

    private static func milestone(_ page: MilestonePage) -> [String] {
        let days = String(localized: "\(page.daysToGo) days", table: "Recap",
                          comment: "How many days are left to the next streak milestone, as '17 days'.")
        let goal = String(localized: "to \(page.milestone) in a row.", table: "Recap",
                          comment: "Under '17 days': the milestone, as 'to 30 in a row.'.")
        return [
            String(localized: "Next stop", table: "Recap", comment: "Title of the page about the next streak milestone."),
            "\(days) \(goal)",
        ]
    }
}
