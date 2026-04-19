// StateMutatorTests.swift
import XCTest
@testable import SharedKit

/// Unit tests for `StateMutator`. A recording `ShieldSyncing` mock asserts
/// the "write-then-sync" invariant: every mutation method must persist the
/// new value before invoking `sync` exactly once, so a ShieldController
/// invocation can never observe stale storage.
final class StateMutatorTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suiteName = "StateMutatorTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    private func makeMutator(recorder: RecordingShieldSyncer) -> (StateMutator, AppGroupStorage) {
        let storage = AppGroupStorage(defaults: defaults)
        return (StateMutator(storage: storage, shieldSyncer: recorder), storage)
    }

    // MARK: - setGoal

    func testSetGoalPersistsAndSyncs() {
        let recorder = RecordingShieldSyncer()
        let (mutator, storage) = makeMutator(recorder: recorder)

        let goal = Goal(commits: 3, combiner: .all)
        mutator.setGoal(goal)

        XCTAssertEqual(storage.goal, goal)
        XCTAssertEqual(recorder.calls.count, 1)
        // Storage was written *before* sync was invoked.
        XCTAssertEqual(recorder.calls.first?.observedGoal, goal)
    }

    // MARK: - setFilter

    func testSetFilterPersistsAndSyncs() {
        let recorder = RecordingShieldSyncer()
        let (mutator, storage) = makeMutator(recorder: recorder)

        let filter = Filter(
            includeOrgs: ["acme"],
            excludeOrgs: [],
            includeRepos: [],
            excludeRepos: ["acme/archived"]
        )
        mutator.setFilter(filter)

        XCTAssertEqual(storage.filter, filter)
        XCTAssertEqual(recorder.calls.count, 1)
        XCTAssertEqual(recorder.calls.first?.observedFilter, filter)
    }

    // MARK: - setShieldedAppsSelection

    func testSetShieldedAppsSelectionPersistsAndSyncs() {
        let recorder = RecordingShieldSyncer()
        let (mutator, storage) = makeMutator(recorder: recorder)

        let data = Data([0xde, 0xad, 0xbe, 0xef])
        mutator.setShieldedAppsSelection(data)

        XCTAssertEqual(storage.shieldedAppsSelection, data)
        XCTAssertEqual(recorder.calls.count, 1)
        XCTAssertEqual(recorder.calls.first?.observedSelection, data)
    }

    // MARK: - setFilterV2

    func testSetFilterV2PersistsBothShapesAndSyncs() {
        let recorder = RecordingShieldSyncer()
        let (mutator, storage) = makeMutator(recorder: recorder)

        let v2 = FilterV2(
            defaultScope: .none,
            repos: [RepoRule(name: "a/b", state: .count)]
        )
        mutator.setFilterV2(v2)

        XCTAssertEqual(storage.filterV2, v2, "v2 shape is persisted for the UI")
        XCTAssertEqual(storage.filter, v2.toLegacy(),
                       "legacy shape is derived and persisted for FilterEvaluator")
        XCTAssertEqual(recorder.calls.count, 1)
        XCTAssertEqual(recorder.calls.first?.observedFilter, v2.toLegacy())
    }

    // MARK: - setUserPreferences

    func testSetUserPreferencesPersistsWithoutShieldSync() {
        let recorder = RecordingShieldSyncer()
        let (mutator, storage) = makeMutator(recorder: recorder)

        let prefs = UserPreferences(palette: .sunset, appearance: .dark)
        mutator.setUserPreferences(prefs)

        XCTAssertEqual(storage.userPreferences, prefs)
        XCTAssertTrue(recorder.calls.isEmpty,
                      "preferences are presentational — no shield sync")
    }

    // MARK: - Multiple calls

    func testMultipleMutationsEachSyncExactlyOnce() {
        let recorder = RecordingShieldSyncer()
        let (mutator, _) = makeMutator(recorder: recorder)

        mutator.setGoal(Goal(commits: 1, combiner: .all))
        mutator.setFilter(Filter())
        mutator.setShieldedAppsSelection(Data([1, 2, 3]))
        mutator.setFilterV2(FilterV2(defaultScope: .all))

        XCTAssertEqual(recorder.calls.count, 4)
    }
}

// MARK: - Mocks

/// Captures what each `sync` call observed at the moment it fired. Because
/// `StateMutator` writes storage first, the recorder reading through the
/// same `AppGroupStorage` sees the *new* values — which proves the ordering.
private final class RecordingShieldSyncer: ShieldSyncing, @unchecked Sendable {
    struct Call {
        let observedGoal: Goal
        let observedFilter: Filter
        let observedSelection: Data?
    }

    private(set) var calls: [Call] = []

    func sync(storage: AppGroupStorage) -> Bool {
        calls.append(Call(
            observedGoal: storage.goal,
            observedFilter: storage.filter,
            observedSelection: storage.shieldedAppsSelection
        ))
        return GoalEvaluator.isMet(goal: storage.goal, progress: storage.dailyProgress)
    }
}
