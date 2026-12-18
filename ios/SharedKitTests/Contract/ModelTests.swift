// ModelTests.swift
import XCTest
@testable import SharedKit

final class ModelTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_797_350_531)
    private let isaac: GitHubUserID = 406_387

    private func commit(_ id: String = "3f9a1c07be42") throws -> CommitRecord {
        CommitRecord(id: try XCTUnwrap(CommitID(rawValue: id)), repo: "rmsy/shipped",
                     branch: "fix/23", defaultBranch: "main", accounts: [isaac],
                     receivedAt: t0, landedAt: t0.addingTimeInterval(3600), weight: 3,
                     isSquash: true, messageLine: "Unshield on sign-out")
    }

    private func day() throws -> DayRecord {
        DayRecord(day: try XCTUnwrap(DayKey(rawValue: "2026-12-15")), commits: [try commit()],
                  goalMetAt: t0, recapSeenAt: nil,
                  close: DayClose(goal: 3, counted: 3, kind: .counting, closedAt: t0.addingTimeInterval(36_000)))
    }

    private func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
        let data = try ContractCoding.modelEncoder().encode(value)
        return try ContractCoding.decoder().decode(T.self, from: data)
    }

    private func object(_ data: Data) throws -> [String: JSONValue] {
        guard case .object(let fields) = try JSONDecoder().decode(JSONValue.self, from: data) else {
            throw XCTSkip("not an object")
        }
        return fields
    }

    // MARK: Round trips

    func testStoredModelsRoundTrip() throws {
        let device = UUID()
        XCTAssertEqual(try roundTrip(try day()), try day())
        let settings = UserSettings(
            goal: Stamped(5, changedAt: t0),
            countingDays: Stamped(try XCTUnwrap(CountingDays([.monday, .saturday])), changedAt: t0),
            repoBranchRules: ["rmsy/shipped": Stamped(.anyBranch, changedAt: t0),
                              "rmsy/old": Stamped(nil, changedAt: t0)],
            ownerSwitches: ["acme-co": Stamped(false, changedAt: t0)],
            repoSwitches: ["acme-co/site": Stamped(true, changedAt: t0)],
            accounts: [LinkedAccount(id: isaac, login: "rmsy", linkedAt: t0, removedAt: t0,
                                     connectedBy: device, changedAt: t0)],
            uncountedEmailsDismissed: ["dev@laptop.local": t0])
        XCTAssertEqual(try roundTrip(settings), settings)
        let pass = PassUse(week: try XCTUnwrap(DayKey(rawValue: "2026-12-14")), startedAt: t0,
                           endsAt: t0.addingTimeInterval(3600), usedOn: device)
        XCTAssertEqual(try roundTrip(pass), pass)
        let markers = SyncedMarkers(streakEndedSeen: Stamped(DayKey(rawValue: "2026-12-12"), changedAt: t0),
                                    lastReviewPromptAt: t0, dismissedMessages: ["outage-1": t0])
        XCTAssertEqual(try roundTrip(markers), markers)
        let catalog = RepoCatalog(owners: [.init(login: "rmsy", isOrganization: false)],
                                  repos: [.init(fullName: "rmsy/shipped", isPrivate: false)], updatedAt: t0)
        XCTAssertEqual(try roundTrip(catalog), catalog)
        var setup = DeviceSetup(deviceID: device, screenTimeAllowed: true, appSelection: Data([1, 2, 3]),
                                pushToken: "ab", pushEnvironment: .sandbox, notifyOnThisDevice: true)
        XCTAssertEqual(try roundTrip(setup), setup)
        setup.appSelection = nil
        XCTAssertEqual(try roundTrip(setup), setup)
        var deviceMarkers = DeviceMarkers()
        deviceMarkers.logAsOf = t0
        deviceMarkers.registrationError = .badLinkKey
        deviceMarkers.reportedState = DeviceStateRequest(deviceId: device, pushMode: .bigMoments, commitsLeft: 2)
        deviceMarkers.uncounted = UncountedNotice(account: isaac, count: 2, emails: ["a@b"])
        deviceMarkers.lastLock = LockOutcome(reason: .passRunning, until: t0)
        XCTAssertEqual(try roundTrip(deviceMarkers), deviceMarkers)
        let subscription = SubscriptionState(status: .gracePeriod, expiresAt: t0, gracePeriodEndsAt: t0,
                                             checkedAt: t0)
        XCTAssertEqual(try roundTrip(subscription), subscription)
    }

    func testCoAuthorsAreKeptAndLeftOutWhenNotKnown() throws {
        var commit = try commit()
        XCTAssertNil(try object(try ContractCoding.modelEncoder().encode(commit))["coAuthors"])
        XCTAssertNil(try roundTrip(commit).coAuthors)
        commit.coAuthors = []
        XCTAssertEqual(try roundTrip(commit), commit)
        commit.accounts = [isaac, 9_100_231]
        commit.coAuthors = [9_100_231]
        XCTAssertEqual(try roundTrip(commit), commit)
        XCTAssertEqual(try object(try ContractCoding.modelEncoder().encode(commit))["coAuthors"],
                       .array([.int(9_100_231)]))
    }

    func testAWireCommitWithoutCoAuthorsStillReads() throws {
        let json = #"{"id":"3f9a1c07be42","repo":"rmsy/shipped","branch":"main","defaultBranch":"main","#
            + #""receivedAt":1797350531,"weight":1,"squash":false,"accounts":[406387]}"#
        let commit = try ContractCoding.decoder().decode(WireCommit.self, from: Data(json.utf8))
        XCTAssertNil(commit.coAuthors)
    }

    func testDatesKeepTheirFractionInStoredModels() throws {
        let precise = Date(timeIntervalSince1970: 1_797_350_531.25)
        var record = try day()
        record.goalMetAt = precise
        XCTAssertEqual(try roundTrip(record).goalMetAt, precise)
    }

    // MARK: Unknown fields

    func testUnknownFieldsSurviveARoundTripAtEveryLevel() throws {
        var json = try object(try ContractCoding.modelEncoder().encode(try day()))
        json["future"] = .object(["nested": .array([.int(1), .bool(true), .double(1.5), .null])])
        guard case .array(var commits) = json["commits"], case .object(var first) = commits[0] else {
            return XCTFail("commits missing")
        }
        first["coAuthorHint"] = .string("from a newer app")
        commits[0] = .object(first)
        json["commits"] = .array(commits)
        guard case .object(var close) = json["close"] else { return XCTFail("close missing") }
        close["reason"] = .int(7)
        json["close"] = .object(close)

        let data = try JSONEncoder().encode(JSONValue.object(json))
        let decoded = try ContractCoding.decoder().decode(DayRecord.self, from: data)
        XCTAssertEqual(decoded.commits.first?.messageLine, "Unshield on sign-out")
        let reencoded = try ContractCoding.modelEncoder().encode(decoded)
        XCTAssertEqual(try JSONTree(reencoded), try JSONTree(data))
    }

    func testUnknownSettingsSurvive() throws {
        var json = try object(try ContractCoding.modelEncoder().encode(UserSettings.initial))
        json["vacationMode"] = .bool(true)
        let data = try JSONEncoder().encode(JSONValue.object(json))
        let decoded = try ContractCoding.decoder().decode(UserSettings.self, from: data)
        XCTAssertEqual(decoded.unknown.values["vacationMode"], .bool(true))
        XCTAssertEqual(try JSONTree(try ContractCoding.modelEncoder().encode(decoded)), try JSONTree(data))
    }

    func testMissingSettingsTakeTheirInitialValues() throws {
        let settings = try ContractCoding.decoder().decode(UserSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(settings, UserSettings.initial)
        XCTAssertEqual(settings.goal.value, 1)
        XCTAssertEqual(settings.dayEnd.value.minutesAfterMidnight, 4 * 60)
        XCTAssertEqual(settings.countingDays.value.days, [.monday, .tuesday, .wednesday, .thursday, .friday])
        XCTAssertEqual(settings.branchRule.value, .defaultBranchOnly)
        XCTAssertTrue(settings.coAuthored.value)
        XCTAssertEqual(settings.goal.changedAt, .distantPast)
    }

    // MARK: Validation

    func testCommitIDIsTwelveLowerCaseHexCharacters() {
        XCTAssertNotNil(CommitID(rawValue: "3f9a1c07be42"))
        XCTAssertNil(CommitID(rawValue: "3F9A1C07BE42"))
        XCTAssertNil(CommitID(rawValue: "3f9a1c07be4"))
        XCTAssertNil(CommitID(rawValue: "3f9a1c07be42d"))
        XCTAssertNil(CommitID(rawValue: "3f9a1c07be4g"))
        XCTAssertEqual(CommitID(sha: "3F9A1C07BE42d1e0c5f6a7b8c9d0e1f2a3b4c5d6")?.rawValue, "3f9a1c07be42")
        XCTAssertNil(CommitID(sha: "3f9a"))
    }

    func testDayKeyIsARealDate() {
        XCTAssertEqual(DayKey(year: 2026, month: 2, day: 3)?.rawValue, "2026-02-03")
        XCTAssertNotNil(DayKey(rawValue: "2028-02-29"))
        XCTAssertNil(DayKey(rawValue: "2026-02-29"))
        XCTAssertNil(DayKey(rawValue: "2026-13-01"))
        XCTAssertNil(DayKey(rawValue: "2026-1-01"))
        XCTAssertNil(DayKey(rawValue: "26-01-01x"))
        XCTAssertLessThan(DayKey(rawValue: "2026-12-09")!, DayKey(rawValue: "2026-12-10")!)
    }

    func testLinkKeyIs43Base64URLCharacters() {
        XCTAssertNotNil(LinkKey(rawValue: String(repeating: "a", count: 42) + "_"))
        XCTAssertNil(LinkKey(rawValue: String(repeating: "a", count: 42) + "="))
        XCTAssertNil(LinkKey(rawValue: String(repeating: "a", count: 44)))
    }

    func testOtherRulesAreEnforcedWhenDecoding() throws {
        let decoder = ContractCoding.decoder()
        XCTAssertThrowsError(try decoder.decode(CountingDays.self, from: Data("[]".utf8)))
        XCTAssertNil(CountingDays([]))
        XCTAssertThrowsError(try decoder.decode(DayEnd.self, from: Data("1440".utf8)))
        XCTAssertThrowsError(try decoder.decode(DayEnd.self, from: Data("-1".utf8)))
        XCTAssertNil(DayEnd(minutesAfterMidnight: 1440))
        XCTAssertThrowsError(try decoder.decode(UserSettings.self,
                                                from: Data(#"{"goal":{"value":0,"changedAt":0}}"#.utf8)))
        var json = try object(try ContractCoding.modelEncoder().encode(try commit()))
        json["weight"] = .int(0)
        XCTAssertThrowsError(try decoder.decode(CommitRecord.self, from: try JSONEncoder().encode(JSONValue.object(json))))
        XCTAssertThrowsError(try decoder.decode(CommitID.self, from: Data(#""ABC""#.utf8)))
    }

    func testADayCloseSaysWhichDayEndItWasCountedByAndReadsWithoutIt() throws {
        let basis = DayEndBasis(dayEnd: .fourAM, timeZone: "America/Chicago", changedAt: t0)
        let close = DayClose(goal: 3, counted: 3, kind: .counting, closedAt: t0, countedBy: basis)
        XCTAssertEqual(try roundTrip(close), close)
        // Written before the field existed: no key, and it reads as `nil`.
        var json = try object(try ContractCoding.modelEncoder().encode(close))
        json["countedBy"] = nil
        let old = try JSONEncoder().encode(JSONValue.object(json))
        let decoded = try ContractCoding.decoder().decode(DayClose.self, from: old)
        XCTAssertNil(decoded.countedBy)
        XCTAssertEqual(decoded.counted, 3)
        XCTAssertNil(try object(try ContractCoding.modelEncoder().encode(decoded))["countedBy"])
    }

    func testDayCloseMetOnlyOnACountingDay() {
        XCTAssertTrue(DayClose(goal: 3, counted: 3, kind: .counting, closedAt: t0).met)
        XCTAssertFalse(DayClose(goal: 3, counted: 2, kind: .counting, closedAt: t0).met)
        XCTAssertFalse(DayClose(goal: 3, counted: 5, kind: .dayOff, closedAt: t0).met)
        XCTAssertFalse(DayClose(goal: 3, counted: 5, kind: .lapsed, closedAt: t0).met)
    }

    func testOnlyGoalNotMetAndReconnectLock() {
        let locking = LockReason.allCases.filter(\.isLocked)
        XCTAssertEqual(Set(locking), [.goalNotMet, .reconnect])
    }

    // MARK: Wire

    func testWireTimesAreWholeSeconds() throws {
        let request = DeviceStateRequest(deviceId: UUID(), pushMode: .never,
                                         goalMetUntil: Date(timeIntervalSince1970: 1_797_350_531.9))
        let json = try object(try ContractCoding.wireEncoder().encode(request))
        XCTAssertEqual(json["goalMetUntil"], .int(1_797_350_531))
        XCTAssertNil(json["commitsLeft"], "an optional with no value is left out")
    }

    func testAPushOfAnUnknownVersionIsRefused() {
        let json = #"{"v":2,"commits":[],"more":false}"#
        XCTAssertThrowsError(try ContractCoding.decoder().decode(PushPayload.self, from: Data(json.utf8)))
    }

    func testAPushIsReadFromUserInfo() throws {
        let userInfo: [AnyHashable: Any] = [
            "aps": ["content-available": 1],
            "shipped": [
                "v": 1, "more": true,
                "commits": [[
                    "id": "3f9a1c07be42", "repo": "rmsy/shipped", "branch": "main", "defaultBranch": "main",
                    "receivedAt": 1_797_350_531, "landedAt": 1_797_350_531, "weight": 1, "squash": false,
                    "accounts": [406_387], "message": "Ship it",
                ]],
            ],
        ]
        let payload = try PushPayload.decode(fromUserInfo: userInfo)
        XCTAssertTrue(payload.more)
        XCTAssertEqual(payload.commits.first?.message, "Ship it")
        XCTAssertEqual(payload.commits.first?.landedAt, t0)
        XCTAssertThrowsError(try PushPayload.decode(fromUserInfo: ["aps": [:] as [String: Any]]))
        XCTAssertThrowsError(try PushPayload.decode(fromUserInfo: ["shipped": "oops"]))
        XCTAssertThrowsError(try PushPayload.decode(fromUserInfo: ["shipped": 1]))
    }

    func testARegisterResultWithAnUnknownStatusIsRefused() {
        let json = #"{"results":[{"status":"maybe"}]}"#
        XCTAssertThrowsError(try ContractCoding.decoder().decode(RegisterResponse.self, from: Data(json.utf8)))
    }
}
