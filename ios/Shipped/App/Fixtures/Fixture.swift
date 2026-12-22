// Fixture.swift
// Debug builds only: previews, tests and the scene launcher.
#if DEBUG
import Foundation
import FamilyControls
import SharedKit

/// Named data for opening any screen without the rest of the app: the scene
/// launcher's `-fixture <name>`, previews and UI tests. Every fixture is on
/// Thursday, December 17, 2026 at 2:00 PM in the device's time zone, with
/// the day ending at 4:00 AM and Monday to Friday counting.
///
/// Each feature keeps its own fixtures in a `Fixture+<Feature>.swift` in its
/// folder: the name, the data, and the list `allCases` gathers. A ticket that
/// needs another state adds it to its own feature's file, never here, and any
/// screen may use it. `Fixture+Shell.swift` holds the ones from before the
/// features kept their own; nothing is added there.
struct Fixture: Hashable, Sendable, CaseIterable, CustomStringConvertible {
    /// The name `-fixture <name>` takes.
    let rawValue: String
    private let build: @Sendable (FixtureBuilder) -> AppSnapshot

    init(_ name: String, _ build: @escaping @Sendable (FixtureBuilder) -> AppSnapshot) {
        rawValue = name
        self.build = build
    }

    init?(rawValue: String) {
        guard let fixture = Self.allCases.first(where: { $0.rawValue == rawValue }) else { return nil }
        self = fixture
    }

    /// Every fixture: one line per feature, in alphabetical order.
    static let allCases: [Fixture] = [
        emergencyPassFixtures,
        problemsFixtures,
        recapFixtures,
        secondDeviceFixtures,
        shellFixtures,
        subscriptionFixtures,
    ].flatMap { $0 }

    var description: String { rawValue }

    static func == (lhs: Fixture, rhs: Fixture) -> Bool { lhs.rawValue == rhs.rawValue }

    func hash(into hasher: inout Hasher) {
        hasher.combine(rawValue)
    }

    static func now(in timeZone: TimeZone) -> Date {
        FixtureCalendar(timeZone: timeZone).date(daysBeforeToday: 0, hour: 14, minute: 0)
    }

    func snapshot(now: Date, timeZone: TimeZone) -> AppSnapshot {
        build(FixtureBuilder(calendar: FixtureCalendar(timeZone: timeZone), now: now))
    }
}

/// Days counted back from the fixtures' Thursday.
struct FixtureCalendar {
    let timeZone: TimeZone

    func date(daysBeforeToday: Int, hour: Int, minute: Int = 0) -> Date {
        day(daysBeforeToday: daysBeforeToday).time(minutesAfterMidnight: hour * 60 + minute, in: timeZone)
    }

    func day(daysBeforeToday: Int) -> DayKey {
        guard let key = DayKey(year: 2026, month: 12, day: 17)?.adding(days: -daysBeforeToday) else {
            preconditionFailure("A fixture day is out of range")
        }
        return key
    }
}

/// What a fixture's data is built with: the fixtures' clock, the shared
/// people and devices, and the usual set-up device and history. A feature's
/// `Fixture+<Feature>.swift` adds one method per fixture.
struct FixtureBuilder {
    let calendar: FixtureCalendar
    let now: Date

    static let thisDevice = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xD0, 0x01))
    static let otherDevice = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xD0, 0x02))
    static let mona: GitHubUserID = 1001
    static let monaAtWork: GitHubUserID = 1002

    private static let messages = [
        "Fix the date picker on small screens",
        "Add tests for the empty state",
        "Tidy up the README",
        "Handle a missing avatar",
        "Bump the linter",
        "Rename the settings model",
        "Cache the repo list",
    ]

    /// A device that finished setup, with one account, a goal of 5, an
    /// active yearly subscription and 14 repos listed.
    func setUp(goal: Int = 5, today: Int = 0, history: [DayRecord] = [],
               connectedBy: UUID = FixtureBuilder.thisDevice) -> AppSnapshot {
        var settings = UserSettings.initial
        settings.goal = Stamped(goal, changedAt: calendar.date(daysBeforeToday: 60, hour: 9))
        settings.notifications = Stamped(.bigMoments, changedAt: calendar.date(daysBeforeToday: 60, hour: 9))
        settings.accounts = [account(Self.mona, "mona", connectedBy: connectedBy)]

        var device = DeviceSetup(deviceID: Self.thisDevice, screenTimeAllowed: true)
        device.appSelection = try? JSONEncoder().encode(FamilyActivitySelection())
        device.notifyOnThisDevice = true

        var markers = DeviceMarkers()
        markers.lastCatchUpAt = now.addingTimeInterval(-5 * 60)
        markers.lastRegisteredAt = calendar.date(daysBeforeToday: 0, hour: 9)

        let todayRecord = DayRecord(
            day: calendar.day(daysBeforeToday: 0),
            commits: commits(daysBeforeToday: 0, count: today, account: Self.mona)
        )

        return AppSnapshot(
            settings: settings,
            days: history + [todayRecord],
            passUses: [],
            repoCatalog: repoCatalog(),
            subscription: SubscriptionState(
                status: .active,
                expiresAt: calendar.date(daysBeforeToday: -300, hour: 9),
                checkedAt: now
            ),
            plan: .yearly,
            device: device,
            deviceMarkers: markers,
            syncedMarkers: SyncedMarkers(),
            setupFinished: true
        )
    }

    /// Seven repos of mona's and seven of acme's, the org mona-at-acme
    /// works in, listed this morning at 9:41 AM.
    private func repoCatalog() -> RepoCatalog {
        let names = ["hello-world", "dotfiles", "site", "notes", "old-blog", "sketches", "advent-2025"]
            .map { "mona/\($0)" }
            + ["web", "api", "ios", "design-system", "infra", "docs", "legacy-portal"].map { "acme/\($0)" }
        return RepoCatalog(
            owners: [.init(login: "mona", isOrganization: false), .init(login: "acme", isOrganization: true)],
            repos: names.map { RepoCatalog.Repo(fullName: $0, isPrivate: $0.hasPrefix("acme/")) },
            updatedAt: calendar.date(daysBeforeToday: 0, hour: 9, minute: 41)
        )
    }

    /// The `days` days before today, oldest first. Counting days (Monday to
    /// Friday) meet a goal of 5, except those `missed` days ago, which ship
    /// 2; other days are days off with nothing shipped. `lapsed` days were
    /// in a lapsed subscription.
    func history(missed: Set<Int>, lapsed: ClosedRange<Int>? = nil, days: Int = 40) -> [DayRecord] {
        (1...days).reversed().map { ago in
            let counting = CountingDays.weekdays.days.contains(calendar.day(daysBeforeToday: ago).weekday)
            let kind: DayKind = lapsed?.contains(ago) == true ? .lapsed : (counting ? .counting : .dayOff)
            let shipped = kind == .counting ? (missed.contains(ago) ? 2 : 5 + ago % 3) : 0
            let dayCommits = commits(daysBeforeToday: ago, count: shipped, account: Self.mona)
            let closedAt = calendar.date(daysBeforeToday: ago - 1, hour: 4)
            return DayRecord(
                day: calendar.day(daysBeforeToday: ago),
                commits: dayCommits,
                goalMetAt: shipped >= 5 ? dayCommits[4].receivedAt : nil,
                recapSeenAt: shipped >= 5 ? dayCommits[4].receivedAt.addingTimeInterval(60) : nil,
                close: DayClose(goal: 5, counted: shipped, kind: kind, closedAt: closedAt)
            )
        }
    }

    /// `count` commits pushed to the default branch from 9:00 AM,
    /// `spacing` minutes apart.
    func commits(daysBeforeToday ago: Int, count: Int, account: GitHubUserID,
                 repo: String = "mona/hello-world", from first: Int = 0,
                 spacing: Double = 40) -> [CommitRecord] {
        (first..<first + count).map { index in
            let time = calendar.date(daysBeforeToday: ago, hour: 9).addingTimeInterval(Double(index) * spacing * 60)
            // Unique per day, account and index: 12 lower-case hex digits.
            guard let id = CommitID(rawValue: String(format: "%04lx%04lx%04lx", ago, account, index)) else {
                preconditionFailure("A fixture commit ID is malformed")
            }
            return CommitRecord(
                id: id,
                repo: repo,
                branch: "main",
                defaultBranch: "main",
                accounts: [account],
                receivedAt: time,
                landedAt: time,
                messageLine: Self.messages[index % Self.messages.count]
            )
        }
    }

    func account(_ id: GitHubUserID, _ login: String, connectedBy: UUID = FixtureBuilder.thisDevice) -> LinkedAccount {
        let linked = calendar.date(daysBeforeToday: 60, hour: 9)
        return LinkedAccount(id: id, login: login, linkedAt: linked, connectedBy: connectedBy, changedAt: linked)
    }
}
#endif
