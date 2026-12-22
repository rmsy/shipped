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
/// A screen ticket that needs another state adds a case here.
enum Fixture: String, CaseIterable, Sendable {
    /// A new install: nothing set up, no data. Onboarding.
    case notSetUp
    /// Set up this morning, nothing shipped yet, no history.
    case firstDay
    /// 3 of 5 commits today, a 13-day streak.
    case threeOfFive
    /// 5 of 5 today, the recap not seen yet.
    case goalMet
    /// 7 of 5 today: past the goal, still counting.
    case sevenOfFive
    /// 3 of 5 today, and every day since January 1 on record: a 9-day
    /// streak, a best of 31 and 1,470 commits this year.
    case yearOfHistory
    /// A goal of 1, met by one commit that came through the Worker's log,
    /// so it has no message. The recap not seen yet.
    case goalMetOneCommit
    /// 30 commits today in three repos, the goal met at 9:32 AM, about two
    /// hours earlier than usual. The recap not seen yet.
    case goalMetThirty
    /// Set up this morning, a goal of 3 met, no history: the short recap.
    case goalMetFirstDay
    /// 5 of 5 today, the recap already seen on another device.
    case goalMetSeen
    /// Thursday isn't a counting day.
    case dayOff
    /// Yesterday missed the goal; the end of the streak not seen yet.
    case streakEnded
    /// Two linked accounts, today's commits from both. Two of the 14 repos
    /// are switched off.
    case twoAccounts
    /// 5 of 5 today, with two of the 14 repos switched off: two commits in
    /// acme/api, one mona only co-authored, and two on a branch of
    /// mona/dotfiles, whose own rule is "Any branch".
    case whatCountsMet
    /// Every org and account switched off, so today's commits don't count.
    case nothingCounts
    /// Two linked accounts, and a repo list last updated yesterday at
    /// 6:12 PM.
    case repoListOld
    /// The emergency pass started 20 minutes ago.
    case passRunning
    /// This week's emergency pass was used on Tuesday at 3:12 PM.
    case passUsed
    /// The subscription ended three days ago.
    case subscriptionEnded
    /// 3 of 5 today; a renewal payment failed, and Apple's billing grace
    /// period keeps Shipped working until December 26.
    case paymentProblem
    /// The grace period ran out a week ago and Apple still retries the
    /// payment: ended, with a lapsed week behind today.
    case billingRetry
    /// 3 of 5 today, with lifetime access (an active subscription with no
    /// end), as TestFlight testers have.
    case lifetime
    /// Data from iCloud, nothing set up on this device.
    case secondDevice
    /// The only account needs reconnecting.
    case reconnectGitHub
    /// Two linked accounts, as in `twoAccounts`; the second needs
    /// reconnecting.
    case accountToReconnect
    /// The only account was removed.
    case gitHubNotConnected
    /// The GitHub App is installed for the only account nowhere.
    case appNotInstalled
    /// Screen Time access turned off after setup.
    case screenTimeOff
    /// The picked apps can't be read back, as on a restored phone.
    case appsUnreadable
    /// Registering this device with the Worker keeps failing.
    case registrationFailing
    /// Set up two days ago: two days of history, one missed, and today.
    case threeDays
    /// 1 of 5 today; a push at 12:30 PM brought word that 2 more commits
    /// didn't count, made with an email that isn't on the GitHub account.
    case commitsDidntCount

    static func now(in timeZone: TimeZone) -> Date {
        FixtureCalendar(timeZone: timeZone).date(daysBeforeToday: 0, hour: 14, minute: 0)
    }

    func snapshot(now: Date, timeZone: TimeZone) -> AppSnapshot {
        let builder = FixtureBuilder(calendar: FixtureCalendar(timeZone: timeZone), now: now)
        return builder.snapshot(for: self)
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

private struct FixtureBuilder {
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

    func snapshot(for fixture: Fixture) -> AppSnapshot {
        switch fixture {
        case .notSetUp:
            var snapshot = AppSnapshot.empty
            snapshot.device = DeviceSetup(deviceID: Self.thisDevice)
            return snapshot

        case .firstDay:
            var snapshot = setUp(goal: 3)
            snapshot.settings.goal = Stamped(3, changedAt: calendar.date(daysBeforeToday: 0, hour: 9))
            return snapshot

        case .threeOfFive:
            return setUp(today: 3, history: history(missed: [14]))

        case .goalMet:
            var snapshot = setUp(today: 5, history: history(missed: [14]))
            snapshot.days[snapshot.days.count - 1].goalMetAt = calendar.date(daysBeforeToday: 0, hour: 13, minute: 40)
            return snapshot

        case .sevenOfFive:
            var snapshot = setUp(today: 7, history: history(missed: [14]))
            snapshot.days[snapshot.days.count - 1].goalMetAt = calendar.date(daysBeforeToday: 0, hour: 11, minute: 40)
            return snapshot

        case .yearOfHistory:
            return setUp(today: 3, history: history(missed: [14, 58, 104, 148, 192, 237, 281, 325], days: 350))

        case .goalMetOneCommit:
            var snapshot = setUp(goal: 1, today: 1, history: history(missed: [14]))
            let today = snapshot.days.count - 1
            snapshot.days[today].commits[0].messageLine = nil
            snapshot.days[today].goalMetAt = snapshot.days[today].commits[0].receivedAt
            return snapshot

        case .goalMetThirty:
            var snapshot = setUp(history: history(missed: [14]))
            let today = snapshot.days.count - 1
            let commits = commits(daysBeforeToday: 0, count: 18, account: Self.mona, spacing: 8)
                + commits(daysBeforeToday: 0, count: 8, account: Self.mona, repo: "mona/dotfiles", from: 18,
                          spacing: 8)
                + commits(daysBeforeToday: 0, count: 4, account: Self.mona, repo: "mona/site", from: 26, spacing: 8)
            snapshot.days[today].commits = commits.sorted { $0.id < $1.id }
            snapshot.days[today].goalMetAt = calendar.date(daysBeforeToday: 0, hour: 9, minute: 32)
            return snapshot

        case .goalMetFirstDay:
            var snapshot = setUp(goal: 3, today: 3)
            snapshot.settings.goal = Stamped(3, changedAt: calendar.date(daysBeforeToday: 0, hour: 9))
            let today = snapshot.days.count - 1
            snapshot.days[today].goalMetAt = snapshot.days[today].commits[2].receivedAt
            return snapshot

        case .goalMetSeen:
            var snapshot = setUp(today: 5, history: history(missed: [14]))
            let today = snapshot.days.count - 1
            snapshot.days[today].goalMetAt = calendar.date(daysBeforeToday: 0, hour: 13, minute: 40)
            snapshot.days[today].recapSeenAt = calendar.date(daysBeforeToday: 0, hour: 13, minute: 45)
            return snapshot

        case .dayOff:
            var snapshot = setUp(today: 0, history: history(missed: [14]))
            snapshot.settings.countingDays = Stamped(
                CountingDays([.monday, .tuesday, .wednesday, .friday]) ?? .weekdays,
                changedAt: calendar.date(daysBeforeToday: 30, hour: 9)
            )
            return snapshot

        case .streakEnded:
            return setUp(today: 0, history: history(missed: [1]))

        case .twoAccounts:
            var snapshot = setUp(today: 3, history: history(missed: [14]))
            snapshot.settings.accounts.append(account(Self.monaAtWork, "mona-at-acme"))
            let switched = calendar.date(daysBeforeToday: 30, hour: 9)
            for repo in ["mona/old-blog", "acme/legacy-portal"] {
                snapshot.settings.repoSwitches[repo] = Stamped(false, changedAt: switched)
            }
            let today = snapshot.days.count - 1
            snapshot.days[today].commits = commits(daysBeforeToday: 0, count: 2, account: Self.mona)
                + commits(daysBeforeToday: 0, count: 2, account: Self.monaAtWork, repo: "acme/web", from: 2)
            return snapshot

        case .whatCountsMet:
            var snapshot = setUp(history: history(missed: [14]))
            let switched = calendar.date(daysBeforeToday: 30, hour: 9)
            for repo in ["mona/old-blog", "acme/legacy-portal"] {
                snapshot.settings.repoSwitches[repo] = Stamped(false, changedAt: switched)
            }
            snapshot.settings.repoBranchRules["mona/dotfiles"] = Stamped(.anyBranch, changedAt: switched)
            var coAuthored = commits(daysBeforeToday: 0, count: 1, account: Self.mona, from: 2)
            coAuthored[0].coAuthors = [Self.mona]
            var onABranch = commits(daysBeforeToday: 0, count: 2, account: Self.mona, repo: "mona/dotfiles", from: 3)
            for index in onABranch.indices {
                onABranch[index].branch = "new-prompt"
                onABranch[index].landedAt = nil
            }
            let today = snapshot.days.count - 1
            snapshot.days[today].commits = commits(daysBeforeToday: 0, count: 2, account: Self.mona, repo: "acme/api")
                + coAuthored + onABranch
            snapshot.days[today].goalMetAt = onABranch[1].receivedAt
            return snapshot

        case .nothingCounts:
            var snapshot = setUp(today: 3, history: history(missed: [14]))
            let switched = calendar.date(daysBeforeToday: 0, hour: 8)
            for owner in ["mona", "acme"] {
                snapshot.settings.ownerSwitches[owner] = Stamped(false, changedAt: switched)
            }
            return snapshot

        case .repoListOld:
            var snapshot = self.snapshot(for: .twoAccounts)
            snapshot.repoCatalog.updatedAt = calendar.date(daysBeforeToday: 1, hour: 18, minute: 12)
            return snapshot

        case .passRunning:
            var snapshot = setUp(today: 1, history: history(missed: [14]))
            let started = now.addingTimeInterval(-20 * 60)
            snapshot.passUses = [PassUse(
                week: calendar.day(daysBeforeToday: 3),
                startedAt: started,
                endsAt: started.addingTimeInterval(60 * 60),
                usedOn: Self.thisDevice
            )]
            return snapshot

        case .passUsed:
            var snapshot = setUp(today: 1, history: history(missed: [14]))
            let started = calendar.date(daysBeforeToday: 2, hour: 15, minute: 12)
            snapshot.passUses = [PassUse(
                week: calendar.day(daysBeforeToday: 3),
                startedAt: started,
                endsAt: started.addingTimeInterval(PassRules.duration),
                usedOn: Self.thisDevice
            )]
            return snapshot

        case .subscriptionEnded:
            var snapshot = setUp(today: 0, history: history(missed: [], lapsed: 1...3))
            snapshot.subscription = SubscriptionState(
                status: .expired,
                expiresAt: calendar.date(daysBeforeToday: 3, hour: 9),
                checkedAt: now
            )
            return snapshot

        case .paymentProblem:
            var snapshot = setUp(today: 3, history: history(missed: [14]))
            let graceEnds = calendar.date(daysBeforeToday: -9, hour: 9)
            snapshot.subscription = SubscriptionState(
                status: .gracePeriod, expiresAt: graceEnds, gracePeriodEndsAt: graceEnds, checkedAt: now
            )
            return snapshot

        case .billingRetry:
            var snapshot = setUp(today: 0, history: history(missed: [], lapsed: 1...7))
            let graceEnded = calendar.date(daysBeforeToday: 7, hour: 9)
            snapshot.subscription = SubscriptionState(
                status: .billingRetry, expiresAt: graceEnded, gracePeriodEndsAt: graceEnded, checkedAt: now
            )
            return snapshot

        case .lifetime:
            var snapshot = setUp(today: 3, history: history(missed: [14]))
            snapshot.subscription = SubscriptionState(status: .active, expiresAt: nil, checkedAt: now)
            snapshot.plan = .lifetime
            return snapshot

        case .secondDevice:
            var snapshot = setUp(today: 3, history: history(missed: [14]), connectedBy: Self.otherDevice)
            snapshot.device = DeviceSetup(deviceID: Self.thisDevice)
            snapshot.setupFinished = false
            return snapshot

        case .reconnectGitHub:
            var snapshot = setUp(today: 3, history: history(missed: [14]))
            snapshot.settings.accounts[0].state = .needsReconnect
            return snapshot

        case .accountToReconnect:
            var snapshot = snapshot(for: .twoAccounts)
            snapshot.settings.accounts[1].state = .needsReconnect
            return snapshot

        case .gitHubNotConnected:
            var snapshot = setUp(today: 0, history: history(missed: [14]))
            snapshot.settings.accounts[0].removedAt = calendar.date(daysBeforeToday: 1, hour: 18)
            return snapshot

        case .appNotInstalled:
            var snapshot = setUp(today: 0, history: history(missed: [14]))
            snapshot.settings.accounts[0].state = .appNotInstalled
            return snapshot

        case .screenTimeOff:
            var snapshot = setUp(today: 3, history: history(missed: [14]))
            snapshot.device?.screenTimeAllowed = false
            return snapshot

        case .appsUnreadable:
            var snapshot = setUp(today: 3, history: history(missed: [14]))
            snapshot.deviceMarkers.lastLock = LockOutcome(reason: .appsUnreadable)
            return snapshot

        case .registrationFailing:
            var snapshot = setUp(today: 3, history: history(missed: [14]))
            snapshot.deviceMarkers.registrationError = .githubUnreachable
            return snapshot

        case .threeDays:
            return setUp(today: 1, history: history(missed: [1], days: 2))

        case .commitsDidntCount:
            var snapshot = setUp(today: 1, history: history(missed: [14]))
            snapshot.deviceMarkers.uncounted = UncountedNotice(account: Self.mona, count: 2,
                                                               emails: ["me@old-laptop.local"])
            snapshot.deviceMarkers.uncountedReceivedAt = calendar.date(daysBeforeToday: 0, hour: 12, minute: 30)
            return snapshot
        }
    }

    /// A device that finished setup, with one account, a goal of 5, an
    /// active yearly subscription and 14 repos listed.
    private func setUp(goal: Int = 5, today: Int = 0, history: [DayRecord] = [],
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
    private func history(missed: Set<Int>, lapsed: ClosedRange<Int>? = nil, days: Int = 40) -> [DayRecord] {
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
    private func commits(daysBeforeToday ago: Int, count: Int, account: GitHubUserID,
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

    private func account(_ id: GitHubUserID, _ login: String, connectedBy: UUID = FixtureBuilder.thisDevice) -> LinkedAccount {
        let linked = calendar.date(daysBeforeToday: 60, hour: 9)
        return LinkedAccount(id: id, login: login, linkedAt: linked, connectedBy: connectedBy, changedAt: linked)
    }
}
#endif
