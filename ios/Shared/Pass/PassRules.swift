// PassRules.swift
import Foundation

/// Where this week's emergency pass stands.
public enum PassAvailability: Equatable, Sendable {
    /// This week's pass hasn't been used.
    case available
    /// A pass is running, until `use.endsAt`.
    case running(PassUse)
    /// This week's pass was used and has ended; the next comes at `nextAt`.
    case used(PassUse, nextAt: Date)
}

/// The emergency pass's rules. One pass a week; the week starts on Monday at
/// the day end; a pass lasts one hour from the moment it is used. Two uses
/// in the same week (two devices offline) are one: the earlier start wins,
/// whole, so the user gets one hour, not two.
///
/// Pure: the clock, the day end and the time zone are passed in. A pass
/// only opens apps; it never touches a day's record, so the day still needs
/// its goal met and the streak is not protected.
public enum PassRules {
    /// How long a pass lasts.
    public static let duration: TimeInterval = 60 * 60

    /// The pass week `time` falls in, named by its Monday. A time before
    /// Monday's day end (3:30 AM with the day ending at 4:00) belongs to
    /// the week that is ending.
    public static func week(containing time: Date, dayEnd: DayEnd, timeZone: TimeZone) throws -> DayKey {
        let day = try DayBoundary.day(containing: time, dayEnd: dayEnd, timeZone: timeZone).day
        guard let monday = day.weekStart(firstWeekday: .monday) else { throw DayOutOfRange() }
        return monday
    }

    /// When the pass week named by `week`, a Monday, starts: that Monday at
    /// the day end, in `timeZone`.
    public static func start(ofWeek week: DayKey, dayEnd: DayEnd, timeZone: TimeZone) throws -> Date {
        try DayBoundary.interval(of: week, dayEnd: dayEnd, timeZone: timeZone).start
    }

    /// The uses with one per week: of two in the same week, the one that
    /// started first, whole. Oldest first. The same whatever order the uses
    /// come in, so iCloud sync keeps it as it is (`Merge.passUses`).
    public static func merged(_ uses: [PassUse]) -> [PassUse] {
        var byWeek: [DayKey: PassUse] = [:]
        for use in uses {
            byWeek[use.week] = byWeek[use.week].map { earlier($0, use) } ?? use
        }
        return byWeek.values.sorted { $0.week < $1.week }
    }

    /// The pass running at `now`, or `nil`: of two in one week, only the
    /// earlier one's hour. Two weeks' passes can only overlap when two
    /// devices used them offline either side of the reset: then the one
    /// that ends last is running. The lock reads this.
    public static func running(uses: [PassUse], at now: Date) -> PassUse? {
        merged(uses).filter { $0.startedAt <= now && now < $0.endsAt }.max { $0.endsAt < $1.endsAt }
    }

    /// Where the pass stands at `now`. A running pass wins (`running`), even
    /// one from the week before that runs past Monday's reset; then this
    /// week's use; otherwise the pass is available.
    public static func availability(uses: [PassUse], now: Date, dayEnd: DayEnd,
                                    timeZone: TimeZone) throws -> PassAvailability {
        if let running = running(uses: uses, at: now) { return .running(running) }
        let week = try week(containing: now, dayEnd: dayEnd, timeZone: timeZone)
        guard let used = merged(uses).first(where: { $0.week == week }) else { return .available }
        guard let nextWeek = week.adding(days: 7) else { throw DayOutOfRange() }
        return .used(used, nextAt: try start(ofWeek: nextWeek, dayEnd: dayEnd, timeZone: timeZone))
    }

    /// The use of a pass at `now` on the device `deviceID`, or `nil` if the
    /// pass isn't available then.
    public static func use(at now: Date, uses: [PassUse], dayEnd: DayEnd, timeZone: TimeZone,
                           deviceID: UUID?) throws -> PassUse? {
        guard try availability(uses: uses, now: now, dayEnd: dayEnd, timeZone: timeZone) == .available else {
            return nil
        }
        return PassUse(week: try week(containing: now, dayEnd: dayEnd, timeZone: timeZone), startedAt: now,
                       endsAt: now.addingTimeInterval(duration), usedOn: deviceID)
    }

    /// Of two uses in the same week, the one that started first; then the
    /// one that ends first, then the device. Two that still tie (they differ
    /// only in fields a newer version wrote) settle as sync's other ties do
    /// (`Merge.tieBreak`, the larger by stored JSON), so the pick is the
    /// same whichever comes first and two devices keep the same use.
    private static func earlier(_ a: PassUse, _ b: PassUse) -> PassUse {
        let (ka, kb) = ((a.startedAt, a.endsAt, a.usedOn?.uuidString ?? ""),
                        (b.startedAt, b.endsAt, b.usedOn?.uuidString ?? ""))
        return ka == kb ? Merge.tieBreak(a, b) : ka < kb ? a : b
    }
}
