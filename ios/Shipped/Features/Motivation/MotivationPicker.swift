// MotivationPicker.swift
import Foundation
import SharedKit

/// The two lines Today shows: a first line, and under it a line or a quote.
struct MotivationLines: Equatable {
    enum Detail: Equatable {
        case line(MotivationLineID)
        case quote(Quote.ID)
    }

    var headline: MotivationLineID
    /// `nil` before the goal when the count has reached it but the goal
    /// isn't met yet, so there is no number of commits left to give.
    var detail: Detail?
}

/// Which lines and quotes may show. Every line and quote is a draft until
/// Isaac approves it on #125; an approved ID moves into `shipping`.
struct MotivationApproval: Equatable {
    /// Always holds the board's lines, so every moment has a line to show.
    let lines: Set<MotivationLineID>
    let quotes: Set<Quote.ID>

    init(lines: Set<MotivationLineID>, quotes: Set<Quote.ID>) {
        self.lines = lines.union(MotivationLineID.board)
        self.quotes = quotes
    }

    /// What the app shows: the lines on the Today boards, and no quotes yet.
    static let shipping = MotivationApproval(lines: [], quotes: [])

    /// Every draft, for tests and for reviewing drafts in a debug build.
    static let everything = MotivationApproval(lines: Set(MotivationLineID.allCases),
                                               quotes: Set(Quotes.all.map(\.id)))

    /// `shipping`, or in a debug build launched with
    /// `-MotivationShowsDrafts YES`, `everything`.
    static var current: MotivationApproval {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "MotivationShowsDrafts") { return .everything }
        #endif
        return .shipping
    }
}

/// Chooses Today's lines for the moment. A pure function of the moment and
/// its day, so the same moment on the same day gives the same lines on
/// every device.
///
/// It first finds the kinds of line that are true now, most particular
/// first, and keeps those with an approved line. The first line comes from
/// the first of them. The second line, once the goal is met, takes turns
/// among them, quotes and the board's line about the apps included, by a
/// shuffle of the day's number. Within a kind, lines take turns by the
/// day's number itself, so a line comes back only after as many days as its
/// kind has lines, whichever kinds were shown in between: with 14 lines or
/// more in a kind, never within 14 days. A slowing week has no
/// kind of its own, so it only ever gets the neutral lines.
enum MotivationPicker {
    static func lines(for moment: MotivationMoment, approved: MotivationApproval = .shipping) -> MotivationLines {
        let number = dayNumber(moment.day)
        return MotivationLines(
            headline: headline(moment, day: number, approved: approved),
            detail: detail(moment, day: number, approved: approved)
        )
    }

    /// The board's lines, for when the day isn't known.
    static func board(count: Int, goal: Int, isGoalMet: Bool) -> MotivationLines {
        if isGoalMet { return MotivationLines(headline: .wellDone, detail: .line(.appsOpen)) }
        return MotivationLines(headline: .goShip, detail: goal > count ? .line(.remaining) : nil)
    }

    // MARK: - The first line

    /// The kinds of first line true for the moment, most particular first.
    /// The last is always the board's.
    static func headlineKinds(_ moment: MotivationMoment) -> [MotivationKind] {
        var kinds: [MotivationKind] = []
        if moment.isGoalMet {
            if moment.isFirstDay { kinds.append(.firstDayMet) }
            if moment.milestone != nil { kinds.append(.milestone) }
            if moment.count > moment.goal { kinds.append(.aboveGoal) }
            kinds.append(.met)
        } else {
            let nothingYet = moment.count == 0
            if nothingYet, moment.isFirstDay { kinds.append(.firstDay) }
            if moment.remaining == 1 { kinds.append(.oneToGo) }
            if moment.isLastHours { kinds.append(.lastHours) }
            if nothingYet, moment.isBackFromDayOff { kinds.append(.backFromDayOff) }
            if !nothingYet, moment.remaining > 0 { kinds.append(.underway) }
            if nothingYet, moment.timeOfDay == .morning { kinds.append(.morning) }
            kinds.append(.ready)
        }
        return kinds
    }

    private static func headline(_ moment: MotivationMoment, day: Int, approved: MotivationApproval) -> MotivationLineID {
        for kind in headlineKinds(moment) {
            let pool = MotivationLineID.pool(kind).filter { approved.lines.contains($0) }
            if let line = turn(of: pool, day: day) { return line }
        }
        // Not reached: the last kind is the board's, which is always approved.
        return board(count: moment.count, goal: moment.goal, isGoalMet: moment.isGoalMet).headline
    }

    // MARK: - The second line

    /// What the second line can be once the goal is met.
    enum DetailKind: Hashable {
        case line(MotivationKind)
        case quote
    }

    /// The kinds of second line true once the goal is met, in the order
    /// they take turns. The last is always the board's.
    static func detailKinds(_ moment: MotivationMoment) -> [DetailKind] {
        var kinds: [DetailKind] = []
        switch moment.trend {
        case .rising: kinds.append(.line(moment.isSustainedRun ? .recharge : .rising))
        case .steady: kinds.append(.line(.steady))
        case .slowing, nil: break
        }
        if moment.isLongestStreak { kinds.append(.line(.longestStreak)) }
        if moment.topRepo != nil { kinds.append(.line(.repo)) }
        kinds.append(.quote)
        kinds.append(.line(.afterGoal))
        return kinds
    }

    private static func detail(_ moment: MotivationMoment, day: Int,
                               approved: MotivationApproval) -> MotivationLines.Detail? {
        guard moment.isGoalMet else {
            return moment.remaining > 0 ? .line(.remaining) : nil
        }
        var pools: [[MotivationLines.Detail]] = []
        for kind in detailKinds(moment) {
            let pool: [MotivationLines.Detail]
            switch kind {
            case .line(let kind):
                pool = MotivationLineID.pool(kind).filter { approved.lines.contains($0) }.map { .line($0) }
            case .quote:
                pool = Quotes.all.map(\.id).filter { approved.quotes.contains($0) }.map { .quote($0) }
            }
            if !pool.isEmpty { pools.append(pool) }
        }
        // The kind by a shuffle of the day, so every line of a kind gets
        // its days whatever the number of kinds; the line within it by the
        // day itself, so a line never comes back sooner than its pool allows.
        // Never empty: the last kind is the board's, which is always approved.
        guard !pools.isEmpty else { return nil }
        let pool = pools[modulo(shuffle(day), pools.count)]
        return turn(of: pool, day: day)
    }

    // MARK: - Taking turns

    /// The pool's line for `day`: each line in order, one day each.
    static func turn<Line>(of pool: [Line], day: Int) -> Line? {
        pool.isEmpty ? nil : pool[modulo(day, pool.count)]
    }

    /// Days since January 1, 1970. A day key names a date, not a moment,
    /// so no time zone is involved. (SharedKit's `DayKey.dayNumber` does the
    /// same but isn't public yet: #206.)
    static func dayNumber(_ day: DayKey) -> Int {
        guard let date = gregorian.date(from: DateComponents(year: day.year, month: day.month, day: day.day)) else {
            return 0
        }
        return Int((date.timeIntervalSince1970 / 86_400).rounded())
    }

    private static let gregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private static func modulo(_ value: Int, _ divisor: Int) -> Int {
        let remainder = value % divisor
        return remainder < 0 ? remainder + divisor : remainder
    }

    /// The day's number mixed into a well-spread value (SplitMix64's
    /// finalizer). Fixed, unlike `Hasher`, so every device and launch agrees.
    static func shuffle(_ day: Int) -> Int {
        var mixed = UInt64(bitPattern: Int64(day)) &+ 0x9E37_79B9_7F4A_7C15
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        mixed ^= mixed >> 31
        return Int(mixed >> 1)
    }
}
