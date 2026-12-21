// CloudSync.swift
import CloudKit
import Foundation
import Observation
import os
import SharedKit
import UIKit
#if targetEnvironment(simulator)
import MachO
#endif

/// Syncs the store's synced side (days, settings, linked accounts, pass
/// use, dismissals and markers) with the user's own iCloud: the CloudKit
/// private database of `iCloud.me.isaacmoore.shipped`, through Apple's sync
/// engine. Shipped's server never sees it.
///
/// - Runs in the app only: on launch, when CloudKit pushes a change (the
///   engine subscribes and listens by itself), when the app comes to the
///   front, and after every change to the store's synced side, from this
///   process or an extension's. Extensions never talk to CloudKit.
/// - Records and merge rules are SharedKit's (`SyncReplica`, `Merge`): one
///   record per day, setting, account, pass use and dismissal, and a merge
///   never lowers a count.
/// - After a merge changes a setting or today's record, the lock decision
///   runs, so a commit counted on the iPad unlocks the iPhone.
/// - iCloud off, restricted or full: the device works from its own store,
///   `CloudSyncStatusModel` says so for Settings (#118), and what changed
///   meanwhile goes up when iCloud is back (`SyncLedger`).
/// - A different iCloud account than last time: nothing syncs either way
///   until the user chooses (#106, `mergeIntoCurrentAccount`).
actor CloudSync {
    static let shared = CloudSync()

    static let containerID = "iCloud.me.isaacmoore.shipped"
    static let zoneID = CKRecordZone.ID(zoneName: "Shipped")

    private let log = Logger(subsystem: "me.isaacmoore.shipped", category: "CloudSync")
    private let stateFile: CloudSyncStateFile
    private var state: CloudSyncState
    private var container: CKContainer?
    private var engine: CKSyncEngine?
    private var replica: SyncReplica?
    private var status: CloudSyncStatus = .starting
    private var started = false
    private var refetched = false
    /// Whether iCloud has answered once this launch (`noteAnswered`).
    private var answered = false
    private var observers: [NSObjectProtocol] = []

    init(stateFile: CloudSyncStateFile = .standard) {
        self.stateFile = stateFile
        state = stateFile.load()
    }

    // MARK: Where sync may run

    /// Whether sync may run in this process. Only `start` checks it: every
    /// other way in acts only once sync has started, so no caller has to.
    static let mayRunHere = mayRun(launch: .current,
                                   environment: ProcessInfo.processInfo.environment,
                                   hasEntitlement: CloudKitEntitlement.isPresent(containerID: containerID))

    /// Sync runs only on a normal launch of the app with the iCloud
    /// entitlement. Not on a fixture or scene launch, whose data isn't the
    /// user's; not under tests, where the sync state file is still the
    /// device's own; and not in a simulator build without the entitlement
    /// (CI's unsigned builds), where CloudKit would stop the app.
    static func mayRun(launch: LaunchOptions, environment: [String: String], hasEntitlement: Bool) -> Bool {
        launch == .normal && environment["XCTestConfigurationFilePath"] == nil && hasEntitlement
    }

    // MARK: Starting

    /// Starts sync, once per launch, where it may run (`mayRunHere`).
    nonisolated func start() {
        guard Self.mayRunHere else { return }
        Task { await self.begin() }
    }

    private func begin() {
        guard !started else { return }
        started = true
        container = CKContainer(identifier: Self.containerID)
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: SharedStore.didChange, object: nil, queue: nil) { notification in
                guard let change = SharedStore.Change(notification) else { return }
                Task { await self.storeChanged(change) }
            },
            center.addObserver(forName: .CKAccountChanged, object: nil, queue: nil) { _ in
                Task { await self.checkAccount() }
            },
            center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: nil) { _ in
                Task { await self.becameActive() }
            },
        ]
        Task { await checkAccount() }
    }

    /// Syncs this device's history into the iCloud account it is signed in
    /// to now, though Shipped last synced with another one. For #106, once
    /// the user chooses to. The status is `.differentAccount` only once sync
    /// has started.
    func mergeIntoCurrentAccount() async {
        guard status == .differentAccount else { return }
        state.user = nil
        await checkAccount()
    }

    /// Syncs again after the user deleted Shipped's data from iCloud: this
    /// device's data goes up again. For Settings (#118), once the user
    /// chooses to. Does nothing unless sync has started, so a fixture or a
    /// test never resets the device's real sync state.
    func resumeAfterICloudDeletion() async {
        guard started, state.deletedInICloud else { return }
        state.deletedInICloud = false
        state.ledger.reset()
        state.systemFields = [:]
        state.engineState = nil
        saveState()
        await checkAccount()
    }

    // MARK: The account

    /// Asks iCloud which account is signed in, and starts or stops sync.
    private func checkAccount() async {
        guard let container else { return }
        let availability: CloudAccount.Availability
        do {
            switch try await container.accountStatus() {
            case .available:
                availability = .available(user: try await container.userRecordID().recordName)
            case .noAccount:
                availability = .noAccount
            case .restricted:
                availability = .restricted
            case .temporarilyUnavailable:
                availability = .temporarilyUnavailable
            case .couldNotDetermine:
                availability = .couldNotDetermine
            @unknown default:
                availability = .couldNotDetermine
            }
        } catch {
            log.error("account status: \(String(describing: error), privacy: .public)")
            availability = .couldNotDetermine
        }
        switch CloudAccount.decide(availability, lastUser: state.user) {
        case .sync(let user):
            run(as: user)
        case .workAlone(.unavailable) where engine != nil:
            // A running engine waits out a passing outage by itself.
            break
        case .workAlone(let reason):
            stop()
            setStatus(reason)
        }
    }

    /// Starts the engine for `user`, if it isn't running, and queues what
    /// changed here since iCloud last had it.
    private func run(as user: String) {
        guard let container, let replica = openReplica() else { return }
        if engine == nil {
            if state.user != user {
                // A first sync, or one the user chose to merge into another
                // account: nothing is known about what iCloud holds.
                state = CloudSyncState(user: user)
            }
            guard !state.deletedInICloud else {
                setStatus(.deletedInICloud)
                return
            }
            let configuration = CKSyncEngine.Configuration(database: container.privateCloudDatabase,
                                                           stateSerialization: state.engineState,
                                                           delegate: self)
            let engine = CKSyncEngine(configuration)
            let firstSync = state.engineState == nil
            if firstSync {
                engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
            }
            self.engine = engine
            saveState()
            // A device that synced with this account before has its data
            // already; only a first sync has anything to wait for.
            if firstSync {
                Task { await firstFetch(engine) }
            } else {
                noteAnswered()
            }
        }
        if status != .full { setStatus(.on) }
        queue(try? replica.allRecords())
    }

    /// On a first sync, asks the engine to fetch what iCloud holds now,
    /// rather than when it gets to it, so a new device waiting before
    /// onboarding (#106) hears back soon. The fetch's end
    /// (`.didFetchChanges`, after its records are merged) is the answer;
    /// one that fails leaves the wait to its limit, while the engine
    /// tries again by itself.
    private func firstFetch(_ engine: CKSyncEngine) async {
        do {
            try await engine.fetchChanges()
        } catch {
            log.error("first fetch: \(String(describing: error), privacy: .public)")
        }
    }

    /// iCloud has answered for the first time this launch: with what it
    /// holds, or with a reason this device works alone.
    private func noteAnswered() {
        guard !answered else { return }
        answered = true
        Task { @MainActor in CloudSyncStatusModel.shared.hasAnswered = true }
    }

    /// Stops the engine. What it knows stays saved, so the same account
    /// picks up where it left off.
    private func stop() {
        guard let engine else { return }
        self.engine = nil
        // Not awaited: this may run inside the engine's own event.
        Task { await engine.cancelOperations() }
    }

    private func openReplica() -> SyncReplica? {
        if let replica { return replica }
        do {
            let replica = SyncReplica(store: try SharedStore.open())
            self.replica = replica
            return replica
        } catch {
            log.error("store: \(String(describing: error), privacy: .public)")
            setStatus(.unavailable)
            return nil
        }
    }

    // MARK: Local changes

    private func storeChanged(_ change: SharedStore.Change) {
        guard engine != nil, let replica else { return }
        queue(try? replica.records(for: change))
    }

    private func becameActive() async {
        guard let engine, let replica else {
            // iCloud couldn't be reached at the last check: try again.
            if started, status == .unavailable || status == .starting { await checkAccount() }
            return
        }
        // Storage may have been freed, or an extension wrote older days.
        queue(try? replica.allRecords())
        try? await engine.fetchChanges()
    }

    /// Queues the records whose value here isn't what iCloud last held.
    private func queue(_ records: [SyncRecord]?) {
        guard let engine, let records else { return }
        let names = state.ledger.needsSending(records)
        guard !names.isEmpty else { return }
        engine.state.add(pendingRecordZoneChanges: names.map { .saveRecord(Self.recordID($0)) })
    }

    // MARK: Status

    private func setStatus(_ status: CloudSyncStatus) {
        switch status {
        case .signedOut, .restricted, .unavailable, .differentAccount, .deletedInICloud:
            // An answer too: nothing is coming from iCloud for now.
            noteAnswered()
        case .starting, .on, .full:
            break
        }
        guard status != self.status else { return }
        self.status = status
        Task { @MainActor in CloudSyncStatusModel.shared.status = status }
    }

    // MARK: State

    private func saveState() {
        do {
            try stateFile.save(state)
        } catch {
            log.error("saving state: \(String(describing: error), privacy: .public)")
        }
    }

    static func recordID(_ name: SyncRecordName) -> CKRecord.ID {
        CKRecord.ID(recordName: name.rawValue, zoneID: zoneID)
    }
}

// MARK: - The engine

extension CloudSync: CKSyncEngineDelegate {
    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        // A stopped engine's last events are dropped.
        guard syncEngine === engine else { return }
        switch event {
        case .stateUpdate(let update):
            state.engineState = update.stateSerialization
            saveState()
        case .accountChange(let change):
            await accountChanged(change)
        case .fetchedDatabaseChanges(let changes):
            for deletion in changes.deletions where deletion.zoneID == Self.zoneID {
                zoneDeleted(deletion.reason, engine: syncEngine)
            }
        case .fetchedRecordZoneChanges(let changes):
            fetched(changes)
        case .sentDatabaseChanges(let sent):
            if sent.failedZoneSaves.contains(where: { $0.error.code == .quotaExceeded }) { setStatus(.full) }
        case .sentRecordZoneChanges(let sent):
            self.sent(sent, engine: syncEngine)
        case .didFetchChanges:
            // What iCloud held is merged: iCloud has answered.
            noteAnswered()
        case .willFetchChanges, .willFetchRecordZoneChanges, .didFetchRecordZoneChanges,
             .willSendChanges, .didSendChanges:
            break
        @unknown default:
            break
        }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext,
                                   syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: pending) { id in
            await self.recordToSend(id, engine: syncEngine)
        }
    }

    /// The CloudKit record for a pending save, from the store as it is now.
    private func recordToSend(_ id: CKRecord.ID, engine: CKSyncEngine) -> CKRecord? {
        guard let name = SyncRecordName(rawValue: id.recordName),
              let record = try? replica?.record(named: name) else {
            // Gone, or from a newer version here: nothing to send.
            engine.state.remove(pendingRecordZoneChanges: [.saveRecord(id)])
            return nil
        }
        return CloudRecords.ckRecord(record, zoneID: Self.zoneID, systemFields: state.systemFields[id.recordName])
    }

    private func accountChanged(_ change: CKSyncEngine.Event.AccountChange) async {
        switch change.changeType {
        case .signIn(let user):
            if state.user == nil || state.user == user.recordName {
                run(as: user.recordName)
            } else {
                stop()
                setStatus(.differentAccount)
            }
        case .switchAccounts:
            stop()
            setStatus(.differentAccount)
        case .signOut:
            stop()
            setStatus(.signedOut)
        @unknown default:
            await checkAccount()
        }
    }

    /// Shipped's zone is gone. If the user deleted Shipped's data in
    /// iCloud's settings, sync stops on this device, keeping its own data,
    /// until the user turns it back on (`resumeAfterICloudDeletion`).
    /// Otherwise (encrypted data reset, or a deletion Shipped never makes)
    /// this device's data is the copy left, so it goes up again.
    private func zoneDeleted(_ reason: CKDatabase.DatabaseChange.Deletion.Reason, engine: CKSyncEngine) {
        switch reason {
        case .purged:
            state.deletedInICloud = true
            state.ledger.reset()
            state.systemFields = [:]
            state.engineState = nil
            saveState()
            stop()
            setStatus(.deletedInICloud)
        case .deleted, .encryptedDataReset:
            uploadEverything(engine: engine)
        @unknown default:
            uploadEverything(engine: engine)
        }
    }

    /// Nothing is known about what iCloud holds: the zone is saved again and
    /// every record goes up, merging with whatever is there.
    private func uploadEverything(engine: CKSyncEngine) {
        state.ledger.reset()
        state.systemFields = [:]
        saveState()
        engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: Self.zoneID))])
        queue(try? replica?.allRecords())
    }

    private func fetched(_ changes: CKSyncEngine.Event.FetchedRecordZoneChanges) {
        let records = changes.modifications.map(\.record).filter { $0.recordID.zoneID == Self.zoneID }
        merge(records)
        // Shipped never deletes a record: a deleted one goes up again.
        for deletion in changes.deletions {
            guard let name = SyncRecordName(rawValue: deletion.recordID.recordName) else { continue }
            state.ledger.forget(name)
            state.systemFields[name.rawValue] = nil
            if let record = try? replica?.record(named: name) { queue([record]) }
        }
        saveState()
    }

    /// Merges records from iCloud into the store, then runs the lock
    /// decision if a setting or today's record changed.
    private func merge(_ ckRecords: [CKRecord]) {
        guard let replica, !ckRecords.isEmpty else { return }
        // A record this version doesn't know is left alone in iCloud.
        let pairs = ckRecords.compactMap { ckRecord in CloudRecords.syncRecord(ckRecord).map { ($0, ckRecord) } }
        let outcome: SyncMergeOutcome
        do {
            outcome = try replica.merge(pairs.map(\.0))
        } catch {
            log.error("merge: \(String(describing: error), privacy: .public)")
            captureError(error, while: "merging records from iCloud")
            refetchEverything()
            return
        }
        for (record, ckRecord) in pairs {
            // System fields are kept only for a record this version could
            // merge, so a save over anything else always conflicts.
            let merged = outcome.merged[record.name] != nil
            state.systemFields[record.name.rawValue] = merged ? CloudRecords.systemFields(ckRecord) : nil
        }
        for (name, record) in outcome.merged where !outcome.toSend.contains(name) {
            state.ledger.noteSynced(record)
        }
        for name in outcome.toSend {
            state.ledger.forget(name)
        }
        engine?.state.add(pendingRecordZoneChanges: outcome.toSend.map { .saveRecord(Self.recordID($0)) })
        decideLock(after: outcome)
    }

    private func sent(_ sent: CKSyncEngine.Event.SentRecordZoneChanges, engine: CKSyncEngine) {
        for ckRecord in sent.savedRecords {
            state.systemFields[ckRecord.recordID.recordName] = CloudRecords.systemFields(ckRecord)
            if let record = CloudRecords.syncRecord(ckRecord) { state.ledger.noteSynced(record) }
        }
        if !sent.savedRecords.isEmpty, status == .full { setStatus(.on) }

        var retry: [CKSyncEngine.PendingRecordZoneChange] = []
        var conflicts: [CKRecord] = []
        var zoneMissing = false
        for failure in sent.failedRecordSaves {
            let id = failure.record.recordID
            switch failure.error.code {
            case .serverRecordChanged:
                // Merged below; what this device has more of is queued again.
                if let server = failure.error.serverRecord {
                    conflicts.append(server)
                } else {
                    state.systemFields[id.recordName] = nil
                    retry.append(.saveRecord(id))
                }
            case .zoneNotFound:
                // The zone went before a fetch said so: everything goes up.
                zoneMissing = true
            case .unknownItem:
                state.systemFields[id.recordName] = nil
                retry.append(.saveRecord(id))
            case .batchRequestFailed:
                retry.append(.saveRecord(id))
            case .quotaExceeded:
                // Waits until storage is freed: the next launch, or the next
                // time the app comes to the front, queues it again.
                setStatus(.full)
            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .notAuthenticated,
                 .requestRateLimited, .accountTemporarilyUnavailable, .operationCancelled:
                // The engine retries these by itself.
                break
            default:
                let error = String(describing: failure.error)
                log.error("saving \(id.recordName, privacy: .public): \(error, privacy: .public)")
                captureError(failure.error, while: "saving a record to iCloud")
            }
        }
        merge(conflicts)
        engine.state.add(pendingRecordZoneChanges: retry)
        if zoneMissing { uploadEverything(engine: engine) }
        saveState()
    }

    /// A fetched batch couldn't be merged, and the engine has moved past it:
    /// start the engine again from nothing, so every record is fetched and
    /// merged again. Once a launch, so a lasting failure doesn't loop.
    private func refetchEverything() {
        guard !refetched, let user = state.user else { return }
        refetched = true
        stop()
        state.engineState = nil
        state.systemFields = [:]
        saveState()
        run(as: user)
    }

    /// Runs the lock decision when a merge changed what it reads: a setting,
    /// a pass use (a pass started on another device unlocks this one), or
    /// today's record.
    private func decideLock(after outcome: SyncMergeOutcome) {
        let settingsChanged = outcome.settingsChanged || outcome.passUsesChanged
        var todayChanged = false
        if !outcome.daysChanged.isEmpty, let settings = try? replica?.store.read(.settings),
           let today = try? DayBoundary.day(containing: Date(), dayEnd: settings.dayEnd.value, timeZone: .current) {
            todayChanged = outcome.daysChanged.contains(today.day)
        }
        guard settingsChanged || todayChanged else { return }
        // Quiet when it fails: every other entry point decides again.
        _ = try? LockEnforcer.run(settingsChanged ? .settingsChanged : .push)
    }
}

// MARK: - Records

/// Sync records as CloudKit records. The payload is an encrypted field, so
/// commit message lines and repo names are end-to-end encrypted where the
/// user's iCloud allows it; the format is a plain field.
enum CloudRecords {
    static let payloadKey = "payload"
    static let formatKey = "format"

    /// The CloudKit record to save, on top of the last known system fields
    /// (its change tag) when there are any.
    static func ckRecord(_ record: SyncRecord, zoneID: CKRecordZone.ID, systemFields: Data?) -> CKRecord {
        let id = CKRecord.ID(recordName: record.name.rawValue, zoneID: zoneID)
        let known = systemFields.flatMap(Self.record(fromSystemFields:))
        let ckRecord = known.flatMap { $0.recordID == id && $0.recordType == record.name.kind.recordType ? $0 : nil }
            ?? CKRecord(recordType: record.name.kind.recordType, recordID: id)
        ckRecord.encryptedValues[payloadKey] = record.payload
        ckRecord[formatKey] = record.format
        return ckRecord
    }

    /// The sync record a CloudKit record holds, or `nil` for one this
    /// version doesn't know.
    static func syncRecord(_ ckRecord: CKRecord) -> SyncRecord? {
        guard let name = SyncRecordName(rawValue: ckRecord.recordID.recordName),
              ckRecord.recordType == name.kind.recordType,
              let format = (ckRecord[formatKey] as? NSNumber)?.intValue,
              let payload = ckRecord.encryptedValues[payloadKey] as? Data else { return nil }
        return SyncRecord(name: name, format: format, payload: payload)
    }

    static func systemFields(_ ckRecord: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        ckRecord.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    static func record(fromSystemFields data: Data) -> CKRecord? {
        guard let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        defer { coder.finishDecoding() }
        return CKRecord(coder: coder)
    }
}

// MARK: - Saved state

/// What sync keeps between launches, in the app's own container: the
/// engine's state, the account it synced with, what iCloud was last known
/// to hold, and each record's system fields.
struct CloudSyncState: Codable {
    /// The iCloud user record name Shipped syncs with. Kept in the app's
    /// defaults as well, so losing the file can't send this device's
    /// history into another account.
    var user: String?
    var engineState: CKSyncEngine.State.Serialization?
    /// The user deleted Shipped's data in iCloud's settings: nothing syncs
    /// until they turn it back on.
    var deletedInICloud = false
    var ledger = SyncLedger()
    /// Encoded `CKRecord` system fields, by record name.
    var systemFields: [String: Data] = [:]

    init(user: String? = nil) {
        self.user = user
    }
}

/// Where `CloudSyncState` lives: a file in the app's own container, and the
/// account in its defaults.
struct CloudSyncStateFile: @unchecked Sendable {
    static let userKey = "cloudSync.user"

    let url: URL
    let defaults: UserDefaults

    static let standard = CloudSyncStateFile(
        url: URL.applicationSupportDirectory.appending(path: "CloudSync/state.json"),
        defaults: .standard
    )

    /// The saved state. If the file is missing or can't be read, a fresh
    /// state for the same account: one full merge with iCloud, nothing lost.
    func load() -> CloudSyncState {
        var state = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(CloudSyncState.self, from: $0) }
            ?? CloudSyncState()
        state.user = defaults.string(forKey: Self.userKey) ?? state.user
        return state
    }

    func save(_ state: CloudSyncState) throws {
        defaults.set(state.user, forKey: Self.userKey)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: url, options: .atomic)
    }
}

// MARK: - Status for screens

/// iCloud sync's status, for Settings (#118) and the second device's screens
/// (#106).
@MainActor
@Observable
final class CloudSyncStatusModel {
    static let shared = CloudSyncStatusModel()

    fileprivate(set) var status: CloudSyncStatus = .starting
    /// Whether iCloud has answered once this launch: its data fetched and
    /// merged into the store, or a status that says this device works
    /// alone. Never set where sync doesn't run (`CloudSync.mayRunHere`).
    fileprivate(set) var hasAnswered = false
}

// MARK: - Entitlement

/// Whether the app can use CloudKit. A device build is always signed with
/// it. A simulator build carries its entitlements in a section of the app's
/// binary, which CI's unsigned builds leave out; creating a container
/// without the entitlement would stop the app.
enum CloudKitEntitlement {
    static func isPresent(containerID: String) -> Bool {
        #if targetEnvironment(simulator)
        guard let header = _dyld_get_image_header(0) else { return false }
        var size: UInt = 0
        let bytes = header.withMemoryRebound(to: mach_header_64.self, capacity: 1) {
            getsectiondata($0, "__TEXT", "__entitlements", &size)
        }
        guard let bytes, size > 0 else { return false }
        let text = String(decoding: UnsafeBufferPointer(start: bytes, count: Int(size)), as: UTF8.self)
        return text.contains(containerID)
        #else
        return true
        #endif
    }
}
