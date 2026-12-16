// SyncReplica.swift
import Foundation

/// The synced side of this device's store, as sync records: what to send,
/// and where a record from another device merges in. It knows nothing of
/// CloudKit, so it runs and is tested anywhere; only the app's `CloudSync`
/// moves records to and from iCloud.
///
/// Values never set (a setting at its initial value, a day with nothing in
/// it) have no record, so a new device doesn't send defaults over real
/// changes. A file from a newer version of the app is left out and left
/// alone.
public struct SyncReplica: Sendable {
    public let store: SharedStore

    /// How many of the latest days to look at after another process wrote:
    /// extensions only add to or close the latest days.
    static let recentDays = 8

    public init(store: SharedStore) {
        self.store = store
    }

    // MARK: Reading

    /// Every record the store holds.
    public func allRecords() throws -> [SyncRecord] {
        try records(days: store.dayKeys(), others: true)
    }

    /// The records a store change may have touched. A change from another
    /// process names only its domain, so it gives the latest days and every
    /// other record.
    public func records(for change: SharedStore.Change) throws -> [SyncRecord] {
        guard change.domains.contains(.synced) else { return [] }
        switch change.origin {
        case .thisProcess:
            let others = change.mayInclude(.settings) || change.mayInclude(.passUses)
                || change.mayInclude(.syncedMarkers) || change.mayInclude(.repoCatalog)
            return try records(days: change.days.sorted(), others: others)
        case .otherProcess:
            return try records(days: Array(store.dayKeys().suffix(Self.recentDays)), others: true)
        }
    }

    /// The record with this name as the store holds it now, or `nil` when it
    /// holds nothing for it.
    public func record(named name: SyncRecordName) throws -> SyncRecord? {
        if name.kind == .day {
            guard let key = name.key, let day = DayKey(rawValue: key) else { return nil }
            return try records(days: [day], others: false).first
        }
        return try records(days: [], others: true).first { $0.name == name }
    }

    private func records(days: [DayKey], others: Bool) throws -> [SyncRecord] {
        var result: [SyncRecord] = []
        for day in days {
            guard let record = try readable(.day(day)), record != DayRecord(day: day) else { continue }
            result.append(try .make(.day(day), record))
        }
        guard others else { return result }
        if let settings = try readable(.settings) {
            result += try settingRecords(settings)
            for account in settings.accounts {
                result.append(try .make(.account(account.id), account))
            }
            for (email, at) in settings.uncountedEmailsDismissed {
                result.append(try .make(.dismissal(.email, email), Dismissal(kind: .email, id: email, at: at)))
            }
        }
        for use in try readable(.passUses) ?? [] {
            result.append(try .make(.passUse(week: use.week), use))
        }
        if let markers = try readable(.syncedMarkers) {
            result += try markerRecords(markers)
        }
        if let catalog = try readable(.repoCatalog), catalog != RepoCatalog() {
            result.append(try .make(.repoCatalog, catalog))
        }
        return result
    }

    private func settingRecords(_ settings: UserSettings) throws -> [SyncRecord] {
        var result: [SyncRecord] = []
        func add<V: Codable & Equatable & Sendable>(_ setting: SyncedSetting, _ value: Stamped<V>) throws {
            if value.changedAt != .distantPast { result.append(try .make(.setting(setting), value)) }
        }
        func add<V: Codable & Equatable & Sendable>(_ setting: SyncedSetting, _ entries: [String: Stamped<V>]) throws {
            if !entries.isEmpty { result.append(try .make(.setting(setting), entries)) }
        }
        for setting in SyncedSetting.allCases {
            switch setting {
            case .goal: try add(setting, settings.goal)
            case .dayEnd: try add(setting, settings.dayEnd)
            case .countingDays: try add(setting, settings.countingDays)
            case .branchRule: try add(setting, settings.branchRule)
            case .coAuthored: try add(setting, settings.coAuthored)
            case .notifications: try add(setting, settings.notifications)
            case .uncountedCardOff: try add(setting, settings.uncountedCardOff)
            case .repoBranchRules: try add(setting, settings.repoBranchRules)
            case .ownerSwitches: try add(setting, settings.ownerSwitches)
            case .repoSwitches: try add(setting, settings.repoSwitches)
            }
        }
        return result
    }

    private func markerRecords(_ markers: SyncedMarkers) throws -> [SyncRecord] {
        var result: [SyncRecord] = []
        for marker in SyncedMarker.allCases {
            switch marker {
            case .streakEndedSeen where markers.streakEndedSeen.changedAt != .distantPast:
                result.append(try .make(.marker(marker), markers.streakEndedSeen))
            case .startFresh where markers.startFresh.changedAt != .distantPast:
                result.append(try .make(.marker(marker), markers.startFresh))
            case .lastReviewPrompt where markers.lastReviewPromptAt != nil:
                result.append(try .make(.marker(marker), OptionalTime(at: markers.lastReviewPromptAt)))
            default:
                break
            }
        }
        for (id, at) in markers.dismissedMessages {
            result.append(try .make(.dismissal(.message, id), Dismissal(kind: .message, id: id, at: at)))
        }
        return result
    }

    /// The value, or `nil` for a file from a newer version of the app.
    private func readable<Value>(_ key: StoreKey<Value>) throws -> Value? {
        do {
            return try store.read(key)
        } catch SharedStoreError.newerFormat {
            return nil
        }
    }

    // MARK: Merging

    /// Merges records from iCloud into the store, in one write, by `Merge`'s
    /// rules. A record from a newer version of the app, one this version
    /// can't read, or one whose file here is from a newer version is left
    /// as it is.
    @discardableResult
    public func merge(_ remote: [SyncRecord]) throws -> SyncMergeOutcome {
        try store.write { transaction in
            var merger = Merger(transaction: transaction)
            for record in remote {
                merger.merge(record)
            }
            try merger.save()
            return merger.outcome
        }
    }
}

/// What merging records from iCloud did.
public struct SyncMergeOutcome: Equatable, Sendable {
    /// Each merged record as the store now holds it.
    public var merged: [SyncRecordName: SyncRecord] = [:]
    /// Records this device holds more of than iCloud: they go back up.
    public var toSend: Set<SyncRecordName> = []
    /// Records from a newer version of the app, kept as they are.
    public var newer: Set<SyncRecordName> = []
    /// Records this version can't read or merge, left alone.
    public var unreadable: Set<SyncRecordName> = []
    /// Days whose record changed here.
    public var daysChanged: Set<DayKey> = []
    /// Whether a setting or linked account changed here.
    public var settingsChanged = false
    /// Whether a pass use arrived: a pass started on another device unlocks
    /// this one too.
    public var passUsesChanged = false

    /// Whether the store changed.
    public var changedStore: Bool { !daysChanged.isEmpty || settingsChanged || passUsesChanged || otherChanged }
    var otherChanged = false
}

/// Merges records into one store transaction.
private struct Merger {
    let transaction: StoreTransaction
    var outcome = SyncMergeOutcome()

    private var settings: Loaded<UserSettings>?
    private var passUses: Loaded<[PassUse]>?
    private var markers: Loaded<SyncedMarkers>?
    private var catalog: Loaded<RepoCatalog>?

    /// A value read once for the whole merge, and written once at the end.
    struct Loaded<Value: Equatable> {
        let original: Value
        var value: Value
        var changed: Bool { value != original }
    }

    init(transaction: StoreTransaction) {
        self.transaction = transaction
    }

    mutating func merge(_ record: SyncRecord) {
        guard record.isReadable else {
            outcome.newer.insert(record.name)
            return
        }
        do {
            guard let merged = try mergeReadable(record) else {
                outcome.unreadable.insert(record.name)
                return
            }
            outcome.merged[record.name] = merged
            if merged.payload != record.payload, try !sameValue(merged, record) {
                outcome.toSend.insert(record.name)
            }
        } catch SharedStoreError.newerFormat {
            outcome.newer.insert(record.name)
        } catch {
            outcome.unreadable.insert(record.name)
        }
    }

    /// The merged record, or `nil` for one this version doesn't know.
    private mutating func mergeReadable(_ record: SyncRecord) throws -> SyncRecord? {
        let name = record.name
        switch name.kind {
        case .day:
            guard let key = name.key, let day = DayKey(rawValue: key) else { return nil }
            let remote = try record.value(DayRecord.self)
            guard remote.day == day else { return nil }
            let local = try transaction.read(.day(day))
            let merged = try Merge.days(local, remote)
            if merged != local {
                try transaction.write(.day(day), merged)
                outcome.daysChanged.insert(day)
            }
            return try .make(name, merged)

        case .setting:
            guard let key = name.key, let setting = SyncedSetting(rawValue: key) else { return nil }
            return try mergeSetting(setting, record)

        case .account:
            let remote = try record.value(LinkedAccount.self)
            guard name == .account(remote.id) else { return nil }
            // Merged in place, so the user's order of accounts stays.
            var settings = try loadSettings()
            let account: LinkedAccount
            if let index = settings.value.accounts.firstIndex(where: { $0.id == remote.id }) {
                account = Merge.account(settings.value.accounts[index], remote)
                settings.value.accounts[index] = account
            } else {
                account = remote
                settings.value.accounts.append(remote)
            }
            self.settings = settings
            return try .make(name, account)

        case .passUse:
            let remote = try record.value(PassUse.self)
            guard name == .passUse(week: remote.week) else { return nil }
            var uses = try load(.passUses, \.passUses)
            uses.value = Merge.passUses(uses.value, [remote])
            passUses = uses
            guard let use = uses.value.first(where: { $0.week == remote.week }) else { return nil }
            return try .make(name, use)

        case .dismissal:
            let remote = try record.value(Dismissal.self)
            guard name == .dismissal(remote.kind, remote.id) else { return nil }
            let at: Date
            switch remote.kind {
            case .email:
                var settings = try loadSettings()
                let entries = Merge.earliestEntries(settings.value.uncountedEmailsDismissed, [remote.id: remote.at])
                settings.value.uncountedEmailsDismissed = entries
                self.settings = settings
                at = entries[remote.id] ?? remote.at
            case .message:
                var markers = try load(.syncedMarkers, \.markers)
                let entries = Merge.earliestEntries(markers.value.dismissedMessages, [remote.id: remote.at])
                markers.value.dismissedMessages = entries
                self.markers = markers
                at = entries[remote.id] ?? remote.at
            }
            return try .make(name, Dismissal(kind: remote.kind, id: remote.id, at: at))

        case .marker:
            guard let key = name.key, let marker = SyncedMarker(rawValue: key) else { return nil }
            var markers = try load(.syncedMarkers, \.markers)
            defer { self.markers = markers }
            switch marker {
            case .streakEndedSeen:
                let merged = Merge.stamped(markers.value.streakEndedSeen, try record.value(Stamped<DayKey?>.self))
                markers.value.streakEndedSeen = merged
                return try .make(name, merged)
            case .startFresh:
                let merged = Merge.stamped(markers.value.startFresh, try record.value(Stamped<DayKey?>.self))
                markers.value.startFresh = merged
                return try .make(name, merged)
            case .lastReviewPrompt:
                let remote = try record.value(OptionalTime.self)
                let merged = Merge.latest(markers.value.lastReviewPromptAt, remote.at)
                markers.value.lastReviewPromptAt = merged
                return try .make(name, OptionalTime(at: merged))
            }

        case .repoCatalog:
            guard name == .repoCatalog else { return nil }
            var catalog = try load(.repoCatalog, \.catalog)
            catalog.value = Merge.repoCatalog(catalog.value, try record.value(RepoCatalog.self))
            self.catalog = catalog
            return try .make(name, catalog.value)
        }
    }

    private mutating func mergeSetting(_ setting: SyncedSetting, _ record: SyncRecord) throws -> SyncRecord {
        var settings = try loadSettings()
        defer { self.settings = settings }
        typealias Settings = UserSettings
        func stamped<V: Codable & Equatable & Sendable>(_ path: WritableKeyPath<Settings, Stamped<V>>) throws
            -> SyncRecord {
            let merged = Merge.stamped(settings.value[keyPath: path], try record.value(Stamped<V>.self))
            settings.value[keyPath: path] = merged
            return try .make(record.name, merged)
        }
        func entries<V: Codable & Equatable & Sendable>(_ path: WritableKeyPath<Settings, [String: Stamped<V>]>) throws
            -> SyncRecord {
            let remote = try record.value([String: Stamped<V>].self)
            let merged = Merge.stampedEntries(settings.value[keyPath: path], remote)
            settings.value[keyPath: path] = merged
            return try .make(record.name, merged)
        }
        switch setting {
        case .goal:
            let remote = try record.value(Stamped<Int>.self)
            guard CommitGoal.range.contains(remote.value) else { throw SyncRecordError.invalid(record.name) }
            return try stamped(\.goal)
        case .dayEnd: return try stamped(\.dayEnd)
        case .countingDays: return try stamped(\.countingDays)
        case .branchRule: return try stamped(\.branchRule)
        case .coAuthored: return try stamped(\.coAuthored)
        case .notifications: return try stamped(\.notifications)
        case .uncountedCardOff: return try stamped(\.uncountedCardOff)
        case .repoBranchRules: return try entries(\.repoBranchRules)
        case .ownerSwitches: return try entries(\.ownerSwitches)
        case .repoSwitches: return try entries(\.repoSwitches)
        }
    }

    /// Whether two records hold the same value, though their JSON differs
    /// (another device's encoder may order or round differently).
    private func sameValue(_ a: SyncRecord, _ b: SyncRecord) throws -> Bool {
        let decoder = ContractCoding.decoder()
        return try decoder.decode(JSONValue.self, from: a.payload) == decoder.decode(JSONValue.self, from: b.payload)
    }

    private mutating func loadSettings() throws -> Loaded<UserSettings> {
        try load(.settings, \.settings)
    }

    private mutating func load<Value>(_ key: StoreKey<Value>,
                                      _ path: WritableKeyPath<Merger, Loaded<Value>?>) throws -> Loaded<Value> {
        if let loaded = self[keyPath: path] { return loaded }
        let value = try transaction.read(key)
        let loaded = Loaded(original: value, value: value)
        self[keyPath: path] = loaded
        return loaded
    }

    /// Writes what changed.
    mutating func save() throws {
        if let settings, settings.changed {
            try transaction.write(.settings, settings.value)
            outcome.settingsChanged = true
        }
        if let passUses, passUses.changed {
            try transaction.write(.passUses, passUses.value)
            outcome.passUsesChanged = true
        }
        if let markers, markers.changed {
            try transaction.write(.syncedMarkers, markers.value)
            outcome.otherChanged = true
        }
        if let catalog, catalog.changed {
            try transaction.write(.repoCatalog, catalog.value)
            outcome.otherChanged = true
        }
    }
}

/// A record that decoded but broke a rule of its value.
enum SyncRecordError: Error, Equatable {
    case invalid(SyncRecordName)
}
