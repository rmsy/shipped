// DeviceRegistrationTests.swift
import XCTest
@testable import SharedKit

/// Registering this device with the Worker: when it is due, what it sends,
/// and how each answer is kept.
final class DeviceRegistrationTests: IngestTestCase {
    private var keys: FakeLinkKeys!
    private var sent: Calls<RegisterRequest>!
    private var unregistered: Calls<String>!
    private var state = RegistrationState()
    /// The Worker this build talks to.
    private var worker = BackendEnvironment.production
    /// What the fake Worker answers next, or throws.
    private var answer: Result<RegisterResponse, Error> = .success(RegisterResponse(results: []))
    private var deviceID: UUID!

    override func setUpWithError() throws {
        try super.setUpWithError()
        keys = FakeLinkKeys([Counting.isaac: try key("a")])
        sent = Calls()
        unregistered = Calls()
        answer = .success(RegisterResponse(results: [.linked(isaacAccount)]))
        deviceID = try store.update(.deviceSetup) { device in
            device.pushToken = "aaaa"
            return device.deviceID
        }
    }

    private func registration(at now: Date) -> DeviceRegistration {
        let answer = answer
        return DeviceRegistration(register: { [sent] request in
            sent?.record(request)
            return try answer.get()
        }, unregister: { [unregistered] token in
            unregistered?.record(token)
            if case .failure(let error) = answer { throw error }
        }, worker: worker, keys: keys, store: store, decideLock: lockDecider(at: now))
    }

    @discardableResult
    private func run(_ trigger: DeviceRegistration.Trigger = .changed, at time: String,
                     environment: PushEnvironment = .sandbox) async throws -> DeviceRegistration.Outcome {
        let now = try Counting.time(time)
        return await registration(at: now).run(trigger, environment: environment, state: &state, now: now)
    }

    // MARK: Sending

    func testRegistersThePushTokenEnvironmentAndKeys() async throws {
        let outcome = try await run(at: "2026-12-16T12:00:00Z")

        XCTAssertEqual(outcome, .registered)
        XCTAssertEqual(sent.requests, [RegisterRequest(deviceId: deviceID, pushToken: "aaaa", environment: .sandbox,
                                                       linkKeys: [try key("a")])])
        let markers = try store.read(.deviceMarkers)
        XCTAssertEqual(markers.lastRegisteredAt, try Counting.time("2026-12-16T12:00:00Z"))
        XCTAssertNil(markers.registrationError)
        XCTAssertEqual(try store.read(.deviceSetup).pushEnvironment, .sandbox)
    }

    func testWaitsForAPushToken() async throws {
        try store.update(.deviceSetup) { $0.pushToken = nil }
        let outcome = try await run(at: "2026-12-16T12:00:00Z")
        XCTAssertEqual(outcome, .notReady)
        XCTAssertTrue(sent.requests.isEmpty)
    }

    func testTheSameRegistrationIsNotSentTwice() async throws {
        try await run(at: "2026-12-16T12:00:00Z")
        let again = try await run(at: "2026-12-16T12:05:00Z")
        XCTAssertEqual(again, .upToDate)
        XCTAssertEqual(sent.requests.count, 1)
    }

    func testAChangedPushTokenRegistersAgain() async throws {
        try await run(at: "2026-12-16T12:00:00Z")
        try store.update(.deviceSetup) { $0.pushToken = "bbbb" }

        let outcome = try await run(at: "2026-12-16T12:05:00Z")

        XCTAssertEqual(outcome, .registered)
        XCTAssertEqual(sent.requests.map(\.pushToken), ["aaaa", "bbbb"])
    }

    func testAChangedEnvironmentOrNewKeyRegistersAgain() async throws {
        try await run(at: "2026-12-16T12:00:00Z")
        try await run(at: "2026-12-16T12:01:00Z", environment: .production)
        try keys.save(try key("b"), for: Counting.isaac)
        try await run(at: "2026-12-16T12:02:00Z", environment: .production)

        XCTAssertEqual(sent.requests.map(\.environment), [.sandbox, .production, .production])
        XCTAssertEqual(sent.requests.last?.linkKeys, [try key("b")])
    }

    func testAppOpenRegistersAgainOnceADay() async throws {
        try await run(.appOpen, at: "2026-12-16T12:00:00Z")
        let outcome1 = try await run(.appOpen, at: "2026-12-17T11:00:00Z")
        XCTAssertEqual(outcome1, .upToDate)
        let outcome2 = try await run(.retry, at: "2026-12-17T13:00:00Z")
        XCTAssertEqual(outcome2, .upToDate, "only app open renews")
        let outcome3 = try await run(.appOpen, at: "2026-12-17T12:00:00Z")
        XCTAssertEqual(outcome3, .registered)
        XCTAssertEqual(sent.requests.count, 2)
    }

    func testOnlyLinkedAccountsKeysAreSent() async throws {
        let removedAt = try Counting.time("2026-12-10T00:00:00Z")
        let settings = try Lock.settings(accounts: [Counting.account(Counting.isaac), Counting.account(Counting.work, removedAt: removedAt)])
        try store.update(.settings) { $0 = settings }
        try keys.save(try key("w"), for: Counting.work)

        try await run(at: "2026-12-16T12:00:00Z")

        XCTAssertEqual(sent.requests.first?.linkKeys, [try key("a")])
    }

    // MARK: Answers

    func testARefusedKeyMarksItsAccountOnThisDevice() async throws {
        let work = WireAccount(id: Counting.work, login: "work", state: .active)
        let settings = try Lock.settings(accounts: [Counting.account(Counting.isaac), Counting.account(Counting.work)])
        try store.update(.settings) { $0 = settings }
        try keys.save(try key("w"), for: Counting.work)
        answer = .success(RegisterResponse(results: [.refused(.badLinkKey), .linked(work)]))

        try await run(at: "2026-12-16T12:00:00Z")

        XCTAssertEqual(state.refused, [Counting.isaac: .badLinkKey])
        XCTAssertEqual(try account()?.state, .active, "an unknown key is this device's matter")
        XCTAssertEqual(try account(Counting.work)?.login, "work", "the Worker's username is kept")
        let now = try Counting.time("2026-12-16T12:00:00Z")
        XCTAssertEqual(DeviceRegistration.needingReauthorization(try store.read(.settings), state: state, now: now),
                       [Counting.isaac])
    }

    func testAKeyRefusedAsNeedingReconnectMarksTheAccount() async throws {
        answer = .success(RegisterResponse(results: [.refused(.needsReconnect)]))

        try await run(at: "2026-12-16T12:00:00Z")

        XCTAssertEqual(try account()?.state, .needsReconnect)
        XCTAssertEqual(state.refused, [Counting.isaac: .needsReconnect])
        XCTAssertEqual(try DeviceRegistration.needingReauthorization(store.read(.settings), state: state,
                                                                    now: Counting.time("2026-12-16T12:00:00Z")),
                       [], "reconnecting, not reauthorizing, fixes it")
    }

    func testAKeyRefusedAsAppNotInstalledMarksTheAccount() async throws {
        answer = .success(RegisterResponse(results: [.refused(.appNotInstalled)]))

        try await run(at: "2026-12-16T12:00:00Z")

        XCTAssertEqual(try account()?.state, .appNotInstalled)
        XCTAssertEqual(state.refused, [Counting.isaac: .appNotInstalled])
        XCTAssertEqual(try store.read(.deviceMarkers).lastLock?.reason, .notSetUp, "the lock decided again")
        XCTAssertEqual(try DeviceRegistration.needingReauthorization(store.read(.settings), state: state,
                                                                    now: Counting.time("2026-12-16T12:00:00Z")),
                       [], "connecting GitHub, not reauthorizing, fixes it")
    }

    func testAnAccountConnectedAgainAfterTheAppWasInstalledNowhereRegistersAgain() async throws {
        answer = .success(RegisterResponse(results: [.refused(.appNotInstalled)]))
        try await run(at: "2026-12-16T12:00:00Z")

        try store.update(.settings) { $0.accounts[0].state = .active }
        answer = .success(RegisterResponse(results: [.linked(isaacAccount)]))
        let outcome = try await run(at: "2026-12-16T12:02:00Z")

        XCTAssertEqual(outcome, .registered)
        XCTAssertEqual(sent.requests.count, 2)
        XCTAssertEqual(state.refused, [:])
    }

    func testAnAccountReconnectedWithTheSameKeyRegistersAgain() async throws {
        answer = .success(RegisterResponse(results: [.refused(.needsReconnect)]))
        try await run(at: "2026-12-16T12:00:00Z")
        let unchanged = try await run(at: "2026-12-16T12:01:00Z")
        XCTAssertEqual(unchanged, .upToDate)

        // Reconnected, here or on another device: the key stays the same.
        try store.update(.settings) { $0.accounts[0].state = .active }
        answer = .success(RegisterResponse(results: [.linked(isaacAccount)]))
        let outcome = try await run(at: "2026-12-16T12:02:00Z")

        XCTAssertEqual(outcome, .registered)
        XCTAssertEqual(sent.requests.count, 2)
        XCTAssertEqual(state.refused, [:])
    }

    func testANetworkFailureIsTriedAgainWithBackoff() async throws {
        answer = .failure(WorkerError.unreachable)

        let failed = try await run(at: "2026-12-16T12:00:00Z")

        XCTAssertEqual(failed, .failed(.unreachable))
        XCTAssertEqual(state.failures, 1)
        XCTAssertEqual(state.retryAt, try Counting.time("2026-12-16T12:00:30Z"))
        let outcome4 = try await run(.retry, at: "2026-12-16T12:00:10Z")
        XCTAssertEqual(outcome4, .waiting(until: try Counting.time("2026-12-16T12:00:30Z")))

        let outcome5 = try await run(.retry, at: "2026-12-16T12:00:30Z")
        XCTAssertEqual(outcome5, .failed(.unreachable))
        XCTAssertEqual(state.failures, 2)
        XCTAssertEqual(state.retryAt, try Counting.time("2026-12-16T12:01:30Z"), "doubled")

        answer = .success(RegisterResponse(results: [.linked(isaacAccount)]))
        let outcome6 = try await run(.retry, at: "2026-12-16T12:01:30Z")
        XCTAssertEqual(outcome6, .registered)
        XCTAssertEqual(state.failures, 0)
        XCTAssertNil(state.failure)
        XCTAssertNil(state.retryAt)
        XCTAssertEqual(sent.requests.count, 3)
    }

    func testARefusalIsKeptInTheMarkersAndHonoursRetryAfter() async throws {
        answer = .failure(WorkerError.worker(ErrorBody(code: .rateLimited, retryAfter: 600), status: 429))

        try await run(at: "2026-12-16T12:00:00Z")

        XCTAssertEqual(state.failure, .refused(.rateLimited))
        XCTAssertEqual(state.retryAt, try Counting.time("2026-12-16T12:10:00Z"))
        XCTAssertEqual(try store.read(.deviceMarkers).registrationError, .rateLimited)
        // Even a change waits when the Worker asked to.
        try store.update(.deviceSetup) { $0.pushToken = "bbbb" }
        let outcome7 = try await run(.changed, at: "2026-12-16T12:01:00Z")
        XCTAssertEqual(outcome7, .waiting(until: try Counting.time("2026-12-16T12:10:00Z")))
    }

    func testAChangeDuringAnOutageIsTriedAtOnce() async throws {
        answer = .failure(WorkerError.unreachable)
        try await run(at: "2026-12-16T12:00:00Z")
        try store.update(.deviceSetup) { $0.pushToken = "bbbb" }

        try await run(.changed, at: "2026-12-16T12:00:05Z")

        XCTAssertEqual(sent.requests.map(\.pushToken), ["aaaa", "bbbb"])
    }

    // MARK: The user asking

    func testTheUserAskingRegistersBeforeTheRetryTime() async throws {
        answer = .failure(WorkerError.unreachable)
        try await run(at: "2026-12-16T12:00:00Z")
        answer = .success(RegisterResponse(results: [.linked(isaacAccount)]))

        let outcome = try await run(.userAsked, at: "2026-12-16T12:00:10Z")

        XCTAssertEqual(outcome, .registered)
        XCTAssertEqual(sent.requests.count, 2)
        XCTAssertNil(state.retryAt)
    }

    func testTheUserAskingSendsNothingWhenUpToDate() async throws {
        try await run(at: "2026-12-16T12:00:00Z")

        let outcome = try await run(.userAsked, at: "2026-12-16T12:00:10Z")

        XCTAssertEqual(outcome, .upToDate, "a second tap after the first one worked")
        XCTAssertEqual(sent.requests.count, 1)
    }

    func testTheUserAskingWaitsForTheWorkersRetryAfterWithAnyError() async throws {
        answer = .failure(WorkerError.worker(ErrorBody(code: .internal, retryAfter: 10), status: 503))
        try await run(at: "2026-12-16T12:00:00Z")
        XCTAssertEqual(state.waitAskedUntil, try Counting.time("2026-12-16T12:00:10Z"))
        XCTAssertEqual(state.retryAt, try Counting.time("2026-12-16T12:00:30Z"), "the backoff is longer")
        answer = .success(RegisterResponse(results: [.linked(isaacAccount)]))

        let waiting = try await run(.userAsked, at: "2026-12-16T12:00:05Z")
        XCTAssertEqual(waiting, .waiting(until: try Counting.time("2026-12-16T12:00:30Z")))
        XCTAssertEqual(sent.requests.count, 1)

        // The Worker's wait is over, though the backoff isn't.
        let outcome = try await run(.userAsked, at: "2026-12-16T12:00:10Z")
        XCTAssertEqual(outcome, .registered)
        XCTAssertNil(state.waitAskedUntil)
    }

    func testAChangeWaitsForTheWorkersRetryAfterWithAnyError() async throws {
        answer = .failure(WorkerError.worker(ErrorBody(code: .githubUnreachable, retryAfter: 120), status: 503))
        try await run(at: "2026-12-16T12:00:00Z")
        try store.update(.deviceSetup) { $0.pushToken = "bbbb" }

        let outcome = try await run(.changed, at: "2026-12-16T12:01:00Z")

        XCTAssertEqual(outcome, .waiting(until: try Counting.time("2026-12-16T12:02:00Z")))
        XCTAssertEqual(sent.requests.count, 1)
    }

    func testARateLimitWithNoRetryAfterWaitsForTheRetryTime() async throws {
        answer = .failure(WorkerError.worker(ErrorBody(code: .rateLimited), status: 429))
        try await run(at: "2026-12-16T12:00:00Z")
        XCTAssertEqual(state.waitAskedUntil, try Counting.time("2026-12-16T12:00:30Z"))
        try store.update(.deviceSetup) { $0.pushToken = "bbbb" }
        answer = .success(RegisterResponse(results: [.linked(isaacAccount)]))

        let changed = try await run(.changed, at: "2026-12-16T12:00:10Z")
        let asked = try await run(.userAsked, at: "2026-12-16T12:00:10Z")

        XCTAssertEqual(changed, .waiting(until: try Counting.time("2026-12-16T12:00:30Z")))
        XCTAssertEqual(asked, .waiting(until: try Counting.time("2026-12-16T12:00:30Z")))
        XCTAssertEqual(sent.requests.count, 1)
    }

    func testAChangeHeldByTheWorkersWaitIsSentWhenItEnds() async throws {
        answer = .failure(WorkerError.worker(ErrorBody(code: .internal, retryAfter: 10), status: 503))
        try await run(at: "2026-12-16T12:00:00Z")
        try store.update(.deviceSetup) { $0.pushToken = "bbbb" }
        try await run(.changed, at: "2026-12-16T12:00:05Z")
        answer = .success(RegisterResponse(results: [.linked(isaacAccount)]))

        let wake = try XCTUnwrap(DeviceRegistration.nextWake(state, now: try Counting.time("2026-12-16T12:00:05Z")))
        XCTAssertEqual(wake.at, try Counting.time("2026-12-16T12:00:10Z"), "before the retry time at 12:00:30")
        XCTAssertEqual(wake.trigger, .changed)
        let outcome = try await run(wake.trigger, at: "2026-12-16T12:00:10Z")

        XCTAssertEqual(outcome, .registered)
        XCTAssertEqual(sent.requests.map(\.pushToken), ["aaaa", "bbbb"])
    }

    func testTheNextWakeIsTheEarliestOfTheRetryAndAMissingKey() throws {
        var state = RegistrationState()
        let now = try Counting.time("2026-12-16T12:00:00Z")
        XCTAssertNil(DeviceRegistration.nextWake(state, now: now))

        state.retryAt = try Counting.time("2026-12-16T12:10:00Z")
        state.keyMissingSince = [Counting.isaac: try Counting.time("2026-12-16T11:58:00Z")]
        let wake = try XCTUnwrap(DeviceRegistration.nextWake(state, now: now))
        XCTAssertEqual(wake.at, try Counting.time("2026-12-16T12:03:00Z"))
        XCTAssertEqual(wake.trigger, .retry)

        state.keyMissingSince = [:]
        state.waitAskedUntil = try Counting.time("2026-12-16T11:59:00Z")
        let past = try XCTUnwrap(DeviceRegistration.nextWake(state, now: now))
        XCTAssertEqual(past.at, try Counting.time("2026-12-16T12:10:00Z"), "a wait that has ended")
        XCTAssertEqual(past.trigger, .retry)
    }

    func testTheUserAskingComesFirstWhileARunIsBusy() {
        let triggers: [DeviceRegistration.Trigger] = [.appOpen, .retry, .changed, .userAsked]
        XCTAssertEqual(triggers.map(\.precedence), [0, 0, 1, 2])
    }

    func testBackoffDoublesUpToAnHour() {
        XCTAssertEqual(DeviceRegistration.backoff(failures: 1, retryAfter: nil), 30)
        XCTAssertEqual(DeviceRegistration.backoff(failures: 2, retryAfter: nil), 60)
        XCTAssertEqual(DeviceRegistration.backoff(failures: 7, retryAfter: nil), 1_920)
        XCTAssertEqual(DeviceRegistration.backoff(failures: 50, retryAfter: nil), 3_600)
        XCTAssertEqual(DeviceRegistration.backoff(failures: 1, retryAfter: 7_200), 7_200)
    }

    // MARK: Another Worker

    func testMovingToAnotherWorkerRegistersAgainAtOnce() async throws {
        try await run(at: "2026-12-16T12:00:00Z")

        worker = .staging
        let moved = try await run(.appOpen, at: "2026-12-16T12:05:00Z")
        XCTAssertEqual(moved, .registered)
        XCTAssertEqual(state.worker, .staging)
        let again = try await run(at: "2026-12-16T12:06:00Z")
        XCTAssertEqual(again, .upToDate)

        worker = .production
        let back = try await run(.appOpen, at: "2026-12-16T12:10:00Z")
        XCTAssertEqual(back, .registered)
        XCTAssertEqual(sent.requests.count, 3)
        XCTAssertTrue(unregistered.requests.isEmpty)
    }

    func testMovingToAnotherWorkerForgetsWhatTheOtherAnswered() async throws {
        answer = .failure(WorkerError.worker(ErrorBody(code: .rateLimited, retryAfter: 600), status: 429))
        try await run(at: "2026-12-16T12:00:00Z")
        state.refused = [Counting.isaac: .badLinkKey]
        let asOf = try Counting.time("2026-12-16T12:00:00Z")
        try store.update(.deviceMarkers) { markers in
            markers.lastCatchUpAt = asOf
            markers.logAsOf = asOf
            markers.reportedState = DeviceStateRequest(deviceId: self.deviceID, pushMode: .never)
            markers.uncountedReceivedAt = asOf
        }

        // No key for this Worker yet, so nothing is sent to it.
        worker = .staging
        try keys.delete(for: Counting.isaac)
        let outcome = try await run(at: "2026-12-16T12:01:00Z")

        XCTAssertEqual(outcome, .upToDate, "the other Worker's wait doesn't hold this one's calls")
        XCTAssertTrue(unregistered.requests.isEmpty, "this Worker never knew the device")
        var fresh = RegistrationState()
        fresh.worker = .staging
        fresh.keyMissingSince = [Counting.isaac: try Counting.time("2026-12-16T12:01:00Z")]
        XCTAssertEqual(state, fresh)
        let markers = try store.read(.deviceMarkers)
        XCTAssertNil(markers.logAsOf, "this Worker is asked for its whole log")
        XCTAssertNil(markers.lastCatchUpAt)
        XCTAssertNil(markers.lastRegisteredAt)
        XCTAssertNil(markers.registrationError)
        XCTAssertNil(markers.reportedState)
        XCTAssertEqual(markers.uncountedReceivedAt, asOf, "what isn't a Worker's answer stays")
    }

    /// The app starts over at launch, so the first catch-up already asks the
    /// new Worker for its whole log, and the registration after it keeps
    /// what that catch-up saved.
    func testStartingOverAtLaunchKeepsTheCatchUpBesideTheRegistration() async throws {
        try await run(at: "2026-12-16T12:00:00Z")
        try store.update(.deviceMarkers) { $0.logAsOf = try Counting.time("2026-12-16T12:00:00Z") }

        worker = .staging
        XCTAssertTrue(DeviceRegistration.startOver(&state, with: worker, store: store))
        XCTAssertNil(try store.read(.deviceMarkers).logAsOf)
        let asOf = try Counting.time("2026-12-16T12:05:00Z")
        try store.update(.deviceMarkers) { $0.logAsOf = asOf }
        let outcome = try await run(.appOpen, at: "2026-12-16T12:05:01Z")

        XCTAssertEqual(outcome, .registered)
        XCTAssertEqual(try store.read(.deviceMarkers).logAsOf, asOf)
    }

    /// A state kept before it named its Worker, which was production.
    func testAStateWithNoWorkerIsProductions() async throws {
        try await run(at: "2026-12-16T12:00:00Z")
        var kept = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        XCTAssertEqual(kept.removeValue(forKey: "worker") as? String, "production")
        state = try JSONDecoder().decode(RegistrationState.self, from: JSONSerialization.data(withJSONObject: kept))
        XCTAssertNil(state.worker)

        let outcome = try await run(at: "2026-12-16T12:05:00Z")

        XCTAssertEqual(outcome, .upToDate, "an update of the app doesn't register again")
        XCTAssertEqual(state.worker, .production)
        XCTAssertNotNil(try store.read(.deviceMarkers).lastRegisteredAt)
    }

    // MARK: No keys

    func testTheLastKeyGoneTakesTheDeviceOff() async throws {
        try await run(at: "2026-12-16T12:00:00Z")
        try keys.delete(for: Counting.isaac)

        let outcome = try await run(at: "2026-12-16T12:05:00Z")

        XCTAssertEqual(outcome, .unregistered)
        XCTAssertEqual(unregistered.requests, ["aaaa"])
        let outcome8 = try await run(at: "2026-12-16T12:06:00Z")
        XCTAssertEqual(outcome8, .upToDate)
        XCTAssertEqual(unregistered.requests.count, 1)
    }

    func testADeviceNeverRegisteredWithNoKeysSendsNothing() async throws {
        try keys.delete(for: Counting.isaac)
        let outcome9 = try await run(at: "2026-12-16T12:00:00Z")
        XCTAssertEqual(outcome9, .upToDate)
        XCTAssertTrue(sent.requests.isEmpty)
        XCTAssertTrue(unregistered.requests.isEmpty)
    }

    func testAKeyThatHasNotArrivedIsOfferedForReauthorizingAfterAShortWait() async throws {
        try keys.delete(for: Counting.isaac)

        try await run(at: "2026-12-16T12:00:00Z")
        let settings = try store.read(.settings)
        XCTAssertEqual(state.keyMissingSince, [Counting.isaac: try Counting.time("2026-12-16T12:00:00Z")])
        XCTAssertEqual(DeviceRegistration.needingReauthorization(settings, state: state,
                                                                 now: try Counting.time("2026-12-16T12:04:59Z")), [])
        XCTAssertEqual(DeviceRegistration.needingReauthorization(settings, state: state,
                                                                 now: try Counting.time("2026-12-16T12:05:00Z")),
                       [Counting.isaac])

        // The key arrives through iCloud Keychain.
        try keys.save(try key("a"), for: Counting.isaac)
        try await run(at: "2026-12-16T12:06:00Z")
        XCTAssertEqual(state.keyMissingSince, [:])
        XCTAssertEqual(sent.requests.count, 1)
    }
}
