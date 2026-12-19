// MotivationMoment.swift
import Foundation
import SharedKit

/// What the lines on Today are picked from: the moment, as plain values.
/// `make` works it out from the day records and the model's streaks, so the
/// picker is tested on values alone.
struct MotivationMoment: Equatable {
    enum TimeOfDay: Equatable {
        /// 4 AM to noon.
        case morning
        /// Noon to 5 PM.
        case afternoon
        /// 5 PM to 4 AM.
        case evening
    }

    var day: DayKey
    var timeOfDay: TimeOfDay
    /// Whether the day ends within `lastHours`.
    var isLastHours: Bool
    var count: Int
    var goal: Int
    var isGoalMet: Bool
    /// The running streak in days, as `AppModel.streak` gives it: today
    /// included once it adds to the streak.
    var streak: Int
    /// Whether today is in the running streak: its goal is met and the
    /// subscription hasn't ended (`AppModel.todayAddsToStreak`).
    var isTodayInStreak: Bool
    /// Whether the running streak is longer than every streak before it.
    var isLongestStreak: Bool
    /// This week against the user's 28-day baseline (`Stats.trend`); `nil`
    /// with too few days yet, or no counting day this week.
    var trend: Stats.Direction?
    /// Rising at each of the last three weekly checks (`Stats.isSustainedRun`).
    var isSustainedRun: Bool
    /// No day before today has a record: the user's first day.
    var isFirstDay: Bool
    /// The day before today didn't count.
    var isBackFromDayOff: Bool
    /// The repo most of the last 7 days went to, when they went to more
    /// than one and one leads.
    var topRepo: String?
    /// Whether the apps are open now for a reason other than the goal (the
    /// picks unreadable, a pass running), so meeting it opens nothing. Today
    /// works it out from the lock's last decision.
    var appsAlreadyOpen = false

    /// Commits left to the goal; 0 once the count reaches it.
    var remaining: Int { max(goal - count, 0) }

    /// The milestone the streak reached today, if it did.
    var milestone: Int? {
        isTodayInStreak && Streaks.milestones.contains(streak) ? streak : nil
    }

    /// The values the lines' words fill in.
    var values: MotivationValues {
        MotivationValues(remaining: remaining, streak: streak, repo: topRepo)
    }

    /// How close to the day's end "the last hours" start.
    static let lastHours: TimeInterval = 3 * 60 * 60
    /// The shortest streak worth calling the longest.
    static let longestStreakFloor = 3
    /// How many days, today included, the top repo looks back over.
    static let repoWindow = 7
}

/// The values a line's words fill in.
struct MotivationValues: Equatable {
    var remaining: Int
    var streak: Int
    var repo: String? = nil
}

extension MotivationMoment {
    /// The moment on `interval`'s day at `now`. Pure: everything is passed
    /// in, and records after today are ignored. `streaks` is the model's
    /// (`AppModel.streaks`), so the line says the same streak as the header,
    /// You and Share, lapsed rule included.
    static func make(
        interval: DayInterval,
        now: Date,
        timeZone: TimeZone,
        count: Int,
        goal: Int,
        isGoalMet: Bool,
        days: [DayRecord],
        settings: UserSettings,
        streaks: StreakSummary,
        appsAlreadyOpen: Bool
    ) -> MotivationMoment {
        let today = interval.day
        let days = days.filter { $0.day <= today }
        let countingDays = settings.countingDays.value
        let isFirstDay = !days.contains { $0.day < today }

        return MotivationMoment(
            day: today,
            timeOfDay: timeOfDay(now, in: timeZone),
            isLastHours: interval.end.timeIntervalSince(now) <= lastHours,
            count: count,
            goal: goal,
            isGoalMet: isGoalMet,
            streak: streaks.current?.length ?? 0,
            isTodayInStreak: streaks.current?.last == today,
            isLongestStreak: isLongest(streaks.current, days: days, countingDays: countingDays),
            trend: trend(days: days, today: today),
            isSustainedRun: Stats.isSustainedRun(days: days, today: today),
            isFirstDay: isFirstDay,
            isBackFromDayOff: !isFirstDay && wasDayOff(before: today, days: days, countingDays: countingDays),
            topRepo: topRepo(days: days, today: today, settings: settings, timeZone: timeZone),
            appsAlreadyOpen: appsAlreadyOpen
        )
    }

    /// Whether `current` is longer than every streak before it, and at
    /// least `longestStreakFloor` days: matching the old best isn't enough.
    private static func isLongest(_ current: Streak?, days: [DayRecord], countingDays: CountingDays) -> Bool {
        guard let current, current.length >= longestStreakFloor else { return false }
        let before = Streaks.summary(days: days.filter { $0.day < current.first }, today: current.first,
                                     todayMet: false, countingDays: countingDays, endedSeen: nil)
        return current.length > before.longest?.length ?? 0
    }

    static func timeOfDay(_ now: Date, in timeZone: TimeZone) -> TimeOfDay {
        let hour = DayBoundary.clock(at: now, in: timeZone).map { Int($0.seconds) / 3600 } ?? 0
        switch hour {
        case 4..<12: return .morning
        case 12..<17: return .afternoon
        default: return .evening
        }
    }

    private static func trend(days: [DayRecord], today: DayKey) -> Stats.Direction? {
        guard case .trend(let found) = Stats.trend(days: days, today: today) else { return nil }
        return found.direction
    }

    /// Whether the day before `today` didn't count: by its close if it has
    /// one, otherwise by the counting days now.
    private static func wasDayOff(before today: DayKey, days: [DayRecord], countingDays: CountingDays) -> Bool {
        guard let yesterday = today.adding(days: -1) else { return false }
        if let close = days.last(where: { $0.day == yesterday })?.close {
            return close.kind == .dayOff
        }
        return !countingDays.days.contains(yesterday.weekday)
    }

    /// The repo with the most counted commits over the last `repoWindow`
    /// days, today included, when commits went to two repos or more and
    /// one has strictly the most. Repo names match case-insensitively.
    static func topRepo(days: [DayRecord], today: DayKey, settings: UserSettings, timeZone: TimeZone) -> String? {
        guard let start = today.adding(days: -(repoWindow - 1)) else { return nil }
        var totals: [String: (name: String, commits: Int)] = [:]
        for record in days where record.day >= start && record.day <= today {
            let counted = (try? DayProgress.countedCommits(record, settings: settings, timeZone: timeZone)) ?? []
            for commit in counted {
                let key = commit.commit.repo.lowercased()
                totals[key, default: (commit.commit.repo, 0)].commits += commit.weight
            }
        }
        let ranked = totals.values.sorted { $0.commits > $1.commits }
        guard ranked.count >= 2, ranked[0].commits > ranked[1].commits else { return nil }
        return ranked[0].name
    }
}
