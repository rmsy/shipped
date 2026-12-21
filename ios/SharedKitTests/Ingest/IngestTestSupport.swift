// IngestTestSupport.swift
import XCTest
@testable import SharedKit

/// A store in a temporary folder, set up as a device with Isaac's account
/// linked, a goal of 2, the day ending at 4:00 AM in Chicago, apps picked,
/// onboarding finished and an active subscription. December 16, 2026 runs
/// from 10:00 UTC that day to 10:00 UTC on December 17 (see `Lock`).
class IngestTestCase: StoreTestCase {
    var store: SharedStore!
    var chicago: TimeZone!
    let shield = FakeShield()
    let scheduler = FakeScheduler()

    /// A link key made of one letter.
    func key(_ letter: Character) throws -> LinkKey {
        try XCTUnwrap(LinkKey(rawValue: String(repeating: letter, count: 43)))
    }

    override func setUpWithError() throws {
        try super.setUpWithError()
        store = try makeStore()
        chicago = try Counting.chicago()
        let settings = try Lock.settings()
        let subscription = try Lock.active()
        try store.write { transaction in
            try transaction.write(.settings, settings)
            try transaction.update(.deviceSetup) { device in
                device.screenTimeAllowed = true
                device.appSelection = Lock.picks
            }
            try transaction.write(.subscription, subscription)
        }
        try LockEnforcer.finishSetup(store: store, at: Counting.time("2026-11-01T00:00:00Z"))
    }

    /// Decides the lock at `time` with the fake shield, as registration
    /// and refresh do after an account's state changed.
    func lockDecider(at time: Date) -> @Sendable (SharedStore) -> Void {
        let shield = shield, scheduler = scheduler, zone: TimeZone = chicago
        return { store in
            _ = try? LockEnforcer.run(.settingsChanged, store: store, now: time, timeZone: zone, shield: shield,
                                      scheduler: scheduler)
        }
    }

    // MARK: Building what arrives

    /// A commit pushed straight to the default branch at `time`.
    func wire(_ number: Int, at time: String, accounts: [GitHubUserID] = [Counting.isaac],
              coAuthors: [GitHubUserID]? = [], weight: Int = 1, message: String? = nil) throws -> WireCommit {
        let at = try Counting.time(time)
        return WireCommit(id: try Counting.id(number), repo: "rmsy/shipped", branch: "main", defaultBranch: "main",
                          receivedAt: at, landedAt: at, weight: weight, accounts: accounts, coAuthors: coAuthors,
                          message: message)
    }

    /// A silent push's `userInfo` carrying `payload`.
    func userInfo(_ payload: PushPayload) throws -> [AnyHashable: Any] {
        let data = try ContractCoding.wireEncoder().encode(payload)
        let object = try JSONSerialization.jsonObject(with: data)
        return ["aps": ["content-available": 1], PushPayload.key: object]
    }

    /// Applies a push at `time`, deciding the lock with the fake shield.
    @discardableResult
    func push(_ payload: PushPayload, at time: String) throws -> PushApplier.Applied {
        try push(userInfo: userInfo(payload), at: time)
    }

    @discardableResult
    func push(userInfo: [AnyHashable: Any], at time: String) throws -> PushApplier.Applied {
        let now = try Counting.time(time)
        return try PushApplier.apply(userInfo: userInfo, store: store, now: now, timeZone: chicago) { store in
            _ = try LockEnforcer.run(.push, store: store, now: now, timeZone: self.chicago, shield: self.shield,
                                     scheduler: self.scheduler)
        }
    }

    /// Catches up at `time` from a log that answers `answer`, or throws
    /// `error`. Records each `since` asked for.
    @discardableResult
    func catchUp(at time: String, force: Bool = false, answer: LogResponse? = nil, error: Error? = nil,
                 keys: [GitHubUserID: LinkKey]? = nil, asked: Asked? = nil) async throws -> CatchUp.Outcome {
        let keys = try keys ?? [Counting.isaac: key("a")]
        let fallback = try LogResponse(asOf: Counting.time(time), commits: [], accounts: [isaacAccount])
        return try await CatchUp.run(force: force, store: store, keys: { keys }, now: Counting.time(time),
                                     timeZone: chicago) { since, presented in
            asked?.calls.append((since, presented))
            if let error { throw error }
            return answer ?? fallback
        }
    }

    var isaacAccount: WireAccount { WireAccount(id: Counting.isaac, login: "user406387", state: .active) }

    func log(_ commits: [WireCommit], asOf time: String, accounts: [WireAccount]? = nil) throws -> LogResponse {
        LogResponse(asOf: try Counting.time(time), commits: commits, accounts: accounts ?? [isaacAccount])
    }

    // MARK: Reading the result

    func record(_ day: String = "2026-12-16") throws -> DayRecord {
        try store.read(.day(Counting.day(day)))
    }

    func counted(_ day: String = "2026-12-16") throws -> Int {
        try DayProgress.counted(record(day), settings: store.read(.settings), timeZone: chicago)
    }

    func account(_ id: GitHubUserID = Counting.isaac) throws -> LinkedAccount? {
        try store.read(.settings).accounts.first { $0.id == id }
    }
}

/// The calls a fake log received.
final class Asked: @unchecked Sendable {
    var calls: [(since: Date?, keys: [LinkKey])] = []
}
