// FixtureTests.swift
import XCTest
import SharedKit
@testable import Shipped

@MainActor
final class FixtureTests: XCTestCase {
    private let zones = ["America/Chicago", "Pacific/Auckland", "UTC"].compactMap(TimeZone.init(identifier:))

    func testEveryFixtureIsOnThursdayDecember17() {
        for zone in zones {
            let now = Fixture.now(in: zone)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .weekday], from: now)
            XCTAssertEqual([parts.year, parts.month, parts.day, parts.hour, parts.weekday], [2026, 12, 17, 14, 5])
        }
    }

    func testEachDayIsTheDateOfItsTimes() {
        for zone in zones {
            let days = FixtureCalendar(timeZone: zone)
            for back in -2..<400 {
                for hour in [0, 12, 23] {
                    XCTAssertEqual(DayKey(containing: days.date(daysBeforeToday: back, hour: hour), in: zone),
                                   days.day(daysBeforeToday: back), "\(zone.identifier) \(back) \(hour)")
                }
            }
        }
    }

    func testNamesAreUniqueAndFindTheirFixture() {
        // The features' lists are gathered by hand, so nothing else stops
        // two fixtures sharing a name.
        let names = Fixture.allCases.map(\.rawValue)
        XCTAssertEqual(Set(names).count, names.count)
        XCTAssertEqual(Fixture(rawValue: "goalMet"), .goalMet)
        XCTAssertEqual("\(Fixture.goalMet)", "goalMet")
        XCTAssertNil(Fixture(rawValue: "noSuchFixture"))
    }

    func testDaysAreInOrderWithUniqueCommits() {
        for zone in zones {
            for fixture in Fixture.allCases {
                let snapshot = fixture.snapshot(now: Fixture.now(in: zone), timeZone: zone)
                let keys = snapshot.days.map(\.day)
                XCTAssertEqual(keys, keys.sorted(), "\(fixture)")
                XCTAssertEqual(Set(keys).count, keys.count, "\(fixture)")
                for day in snapshot.days {
                    let ids = day.commits.map(\.id)
                    XCTAssertEqual(Set(ids).count, ids.count, "\(fixture) \(day.day)")
                }
            }
        }
    }

    func testTodayIsTheLastDayAndStillOpen() throws {
        let snapshot = Fixture.threeOfFive.snapshot(now: Fixture.now(in: .current), timeZone: .current)
        let today = try XCTUnwrap(snapshot.days.last)
        XCTAssertEqual(today.day, DayKey(year: 2026, month: 12, day: 17))
        XCTAssertNil(today.close)
        XCTAssertEqual(today.commits.count, 3)
        XCTAssertTrue(snapshot.days.dropLast().allSatisfy { $0.close != nil })
    }

    func testStreakEndedMissedYesterday() throws {
        let snapshot = Fixture.streakEnded.snapshot(now: Fixture.now(in: .current), timeZone: .current)
        let yesterday = try XCTUnwrap(snapshot.days.dropLast().last?.close)
        XCTAssertEqual(yesterday.kind, .counting)
        XCTAssertFalse(yesterday.met)
    }

    func testDayOffDoesNotCountThursday() {
        let snapshot = Fixture.dayOff.snapshot(now: Fixture.now(in: .current), timeZone: .current)
        XCTAssertFalse(snapshot.settings.countingDays.value.days.contains(.thursday))
    }

    func testPassRunningIsRunningNow() throws {
        let now = Fixture.now(in: .current)
        let use = try XCTUnwrap(Fixture.passRunning.snapshot(now: now, timeZone: .current).passUses.first)
        XCTAssertLessThan(use.startedAt, now)
        XCTAssertGreaterThan(use.endsAt, now)
        XCTAssertEqual(use.endsAt.timeIntervalSince(use.startedAt), 60 * 60)
    }

    func testPassUsedWasUsedThisWeekAndHasEnded() throws {
        let now = Fixture.now(in: .current)
        let snapshot = Fixture.passUsed.snapshot(now: now, timeZone: .current)
        let pass = try PassRules.availability(uses: snapshot.passUses, now: now,
                                              dayEnd: snapshot.settings.dayEnd.value, timeZone: .current)
        guard case .used(let use, _) = pass else { return XCTFail("\(pass)") }
        XCTAssertLessThan(use.endsAt, now)
    }

    func testFixturesRoundTripThroughTheContract() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for fixture in Fixture.allCases {
            let snapshot = fixture.snapshot(now: Fixture.now(in: .current), timeZone: .current)
            let settings = try decoder.decode(UserSettings.self, from: encoder.encode(snapshot.settings))
            XCTAssertEqual(settings, snapshot.settings, "\(fixture)")
            let days = try decoder.decode([DayRecord].self, from: encoder.encode(snapshot.days))
            XCTAssertEqual(days, snapshot.days, "\(fixture)")
        }
    }
}

@MainActor
final class SceneRegistryTests: XCTestCase {
    func testNamesAreUnique() {
        let names = SceneRegistry.all.map(\.name)
        XCTAssertEqual(Set(names).count, names.count)
    }

    func testEverySceneHasAFixture() {
        for entry in SceneRegistry.all {
            XCTAssertFalse(entry.fixtures.isEmpty, entry.name)
        }
    }

    func testAFixtureIsOnlyAddedToASceneThatExists() {
        for set in SceneRegistry.sets {
            for scene in set.alsoOn.keys {
                XCTAssertNotNil(SceneRegistry.entry(named: scene), "No scene is named \(scene).")
            }
        }
    }

    func testASceneOpensFirstOnItsOwnFixture() {
        // The first fixture is the one `-scene today` opens on.
        XCTAssertEqual(SceneRegistry.entry(named: "today")?.fixtures.first, .firstDay)
    }

    func testEveryFixtureIsOpenedBySomeScene() {
        let used = Set(SceneRegistry.all.flatMap(\.fixtures))
        XCTAssertEqual(used, Set(Fixture.allCases))
    }

    func testEveryScreenCanBeOpenedAlone() {
        let screens: Set<String> = [
            "onboarding", "secondDevice", "today", "history", "you",
            "recap", "afterTheGoal", "share", "settings", "settingsGoal", "settingsDays", "settingsDayEnd",
            "settingsLockedApps", "accounts", "whatCounts", "notifications", "emergencyPass", "subscription",
            "paywall", "help", "reconnectGitHub", "gitHubNotConnected", "screenTimeOff", "cards", "motivation",
        ]
        let missing = screens.subtracting(SceneRegistry.all.map(\.name))
        XCTAssertTrue(missing.isEmpty, "\(missing)")
    }

    func testNamesSurviveTheManifest() {
        // The manifest joins them with "/", and launch arguments carry them.
        let names = SceneRegistry.all.map(\.name) + Fixture.allCases.map(\.rawValue)
        for name in names {
            XCTAssertTrue(!name.isEmpty && name.allSatisfy { $0.isLetter || $0.isNumber }, name)
        }
    }

    func testTheManifestListsEveryPair() {
        let pairs = SceneRegistry.all.reduce(0) { $0 + $1.fixtures.count }
        XCTAssertEqual(SceneRegistry.manifest.count, pairs)
        // A fixture a feature adds to a scene that already lists it would be there twice.
        XCTAssertEqual(Set(SceneRegistry.manifest).count, pairs)
        XCTAssertTrue(SceneRegistry.manifest.contains("today/threeOfFive"))
    }
}
