// SharedStore.swift
import Foundation

/// The one store the app, its extensions and background tasks share, in the
/// app group: day records, settings (linked accounts among them), pass use,
/// the subscription state, and this device's setup and markers.
///
/// - Reads take no lock: every file is replaced whole by an atomic rename.
/// - Every write is a read-change-write under a lock that holds across
///   processes (`write`, `update`), so two processes changing the same day
///   both keep their change.
/// - A write of several files lands whole or not at all, even if the process
///   is killed partway.
/// - Day records are add-only: a write can add commits or raise a weight,
///   never drop a commit or lower a weight.
/// - Each change is announced with `didChange`, in the process that wrote
///   and in every other process with the store open, and runs the after-write
///   hooks in the process that wrote.
/// - A file from a newer version of the app is left untouched and reported.
///   A corrupt one is set aside, a fresh one started, and that is reported.
///   Reports wait in the store until the app takes them (`takeProblems`).
///
/// Open it once per process with `open()`; it is safe from any thread.
public final class SharedStore: @unchecked Sendable {
    public static let appGroup = "group.me.isaacmoore.shipped"

    /// The file format this version reads and writes.
    public static let format = 1

    /// Posted after a change, with the store as the object and a
    /// `Change` in the user info (read it with `Change(_:)`). For a
    /// change in this process it is posted on the thread that wrote; for one
    /// from another process, on the main thread.
    public static let didChange = Notification.Name("me.isaacmoore.shipped.SharedStore.didChange")

    /// The most problems kept before the app takes them.
    static let problemsKept = 50

    public let directory: URL
    /// Changed only by tests, to stop a save partway (`beforeStep`).
    var files: StoreFiles
    let lock: FileLock
    private let clock: @Sendable () -> Date
    private let state: Locked<State>
    private var crossProcess: CrossProcessSignal?
    /// Marks the thread running a write, with its transaction.
    private let writingKey: String

    private struct State {
        var afterWriteHooks: [@Sendable (Change) -> Void] = []
        /// The change counts this process last saw, per domain.
        var seenCounts: [StoreDomain: UInt64]
        /// Newer-format files this process already reported, by path and
        /// format, so reading one often doesn't report it each time.
        var reportedNewer: Set<String> = []

        /// Takes in `counts`, and returns the domains that moved past what
        /// this process had seen: changes made by another process.
        mutating func catchUp(to counts: [StoreDomain: UInt64]) -> Set<StoreDomain> {
            let moved = Set(StoreDomain.allCases.filter { counts[$0, default: 0] > seenCounts[$0, default: 0] })
            for domain in moved { seenCounts[domain] = counts[domain] }
            return moved
        }
    }

    // MARK: Opening

    /// Opens the store in the app group. Every call in a process returns the
    /// same store, which reloads the widgets after a write that changes what
    /// they show (`WidgetRefresh`), so no process that writes has to
    /// remember to.
    public static func open(appGroup: String = SharedStore.appGroup) throws -> SharedStore {
        #if canImport(Darwin)
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            throw SharedStoreError.noAppGroup(appGroup)
        }
        let store = try open(directory: container.appendingPathComponent("Store", isDirectory: true))
        WidgetRefresh.install(on: store)
        return store
        #else
        throw SharedStoreError.noAppGroup(appGroup)
        #endif
    }

    /// Opens the store in a folder. Every call in a process with the same
    /// folder returns the same store.
    public static func open(directory: URL) throws -> SharedStore {
        let directory = try canonical(directory)
        return try openStores.withLock { stores in
            if let store = stores[directory.path] { return store }
            let store = try SharedStore(canonical: directory, clock: { Date() })
            stores[directory.path] = store
            return store
        }
    }

    private static let openStores = Locked<[String: SharedStore]>([:])

    /// A store of its own, not shared with other callers in this process.
    /// Tests use it to stand in for a second process.
    convenience init(directory: URL, clock: @escaping @Sendable () -> Date = { Date() }) throws {
        try self.init(canonical: Self.canonical(directory), clock: clock)
    }

    private init(canonical directory: URL, clock: @escaping @Sendable () -> Date) throws {
        self.directory = directory
        self.clock = clock
        files = StoreFiles(root: directory)
        lock = FileLock(url: directory.appendingPathComponent("store.lock"))
        writingKey = "SharedStore.writing:\(directory.path)"
        try files.prepare()
        state = Locked(State(seenCounts: lock.readCounts()))
        crossProcess = CrossProcessSignal(directory: directory) { [weak self] in self?.otherProcessWrote() }
        try saveDeviceSetupIfMissing()
    }

    /// The folder, made if missing, with symlinks resolved, so every
    /// process names it, and its Darwin notification, the same way.
    private static func canonical(_ directory: URL) throws -> URL {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: StoreFiles.protection)
        } catch {
            throw SharedStoreError.io("can't create \(directory.path): \(error)")
        }
        return directory.standardizedFileURL.resolvingSymlinksInPath()
    }

    /// Saves this device's setup, with a new device ID, the first time any
    /// process opens the store.
    private func saveDeviceSetupIfMissing() throws {
        guard case .missing = try files.load(StoreKey<DeviceSetup>.deviceSetup) else { return }
        try write { transaction in
            if try !transaction.isOnDisk(.deviceSetup) {
                try transaction.write(.deviceSetup, DeviceSetup(deviceID: UUID()))
            }
        }
    }

    // MARK: Reading

    /// Reads a value. A value never written reads as its initial value.
    /// Throws `newerFormat` for a file from a newer version of the app.
    /// Inside a `write` on this thread, it reads through that write.
    public func read<Value>(_ key: StoreKey<Value>) throws -> Value {
        if let transaction = currentTransaction { return try transaction.read(key) }
        switch try files.load(key) {
        case .value(let value):
            return value
        case .missing:
            return key.initial()
        case .newer(let format) where hasReportedNewer(key.path, format: format):
            throw SharedStoreError.newerFormat(file: key.path, format: format)
        case .newer, .corrupt:
            // Reporting it, and setting a corrupt file aside, needs the lock.
            return try write { try $0.read(key) }
        }
    }

    /// The days with a record, oldest first.
    public func dayKeys() throws -> [DayKey] {
        try files.dayKeys()
    }

    /// The records of the days in `range` that have one, oldest first.
    public func days(in range: ClosedRange<DayKey>) throws -> [DayRecord] {
        try dayKeys().filter(range.contains).map { try read(.day($0)) }
    }

    // MARK: Writing

    /// Runs `body` holding the lock, then saves what it wrote. Reads inside
    /// it, through the transaction or the store, see the latest values on
    /// disk and this write's own changes. If `body` throws, its writes are
    /// not saved. Keep it short, with no network: every other writer, in
    /// every process, waits for it.
    @discardableResult
    public func write<R>(_ body: (StoreTransaction) throws -> R) throws -> R {
        guard currentTransaction == nil else { throw SharedStoreError.nestedWrite }
        var finishedSave = false
        defer {
            // The process that made it was killed before it could say so, and
            // which files it wrote isn't known. `missed` tells this process.
            if finishedSave { passOn(Change(origin: .otherProcess, domains: Set(StoreDomain.allCases))) }
        }
        let (outcome, change, missed) = try lock.withLock { counts in
            if files.hasPendingSave {
                try files.finishSave()
                finishedSave = true
                _ = try counts.bump(Set(StoreDomain.allCases))
            }
            let transaction = StoreTransaction(store: self)
            Thread.current.threadDictionary[writingKey] = transaction
            defer { Thread.current.threadDictionary[writingKey] = nil }
            let outcome = Result { try body(transaction) }
            if case .failure = outcome { transaction.discardWrites() }
            // Problems are kept even when the write fails.
            try? transaction.saveProblems()
            let (change, missed) = try commit(transaction, counts: counts)
            return (outcome, change, missed)
        }
        if !missed.isEmpty {
            // Another process's change is announced on the main thread.
            let change = Change(origin: .otherProcess, domains: missed)
            DispatchQueue.main.async { self.post(change) }
        }
        if let change { announce(change) }
        return try outcome.get()
    }

    /// Reads a value, changes it and saves it, holding the lock.
    @discardableResult
    public func update<Value, R>(_ key: StoreKey<Value>, _ change: (inout Value) throws -> R) throws -> R {
        try write { try $0.update(key, change) }
    }

    private var currentTransaction: StoreTransaction? {
        Thread.current.threadDictionary[writingKey] as? StoreTransaction
    }

    /// Saves a transaction's writes and counts the change. Returns the
    /// change, and the domains another process changed that this one hadn't
    /// seen yet.
    private func commit(_ transaction: StoreTransaction,
                        counts: FileLock.Counts) throws -> (Change?, Set<StoreDomain>) {
        guard !transaction.staged.isEmpty else {
            return (nil, state.withLock { $0.catchUp(to: counts.read()) })
        }
        try files.save(transaction.staged.mapValues(\.data))
        let staged = transaction.staged.values
        let domains = Set(staged.map(\.domain))
        let (before, after) = try counts.bump(domains)
        // Saved by now: what this can't move into place, the next write does.
        if files.hasPendingSave { try? files.finishSave() }
        let missed = state.withLock { state in
            let missed = state.catchUp(to: before)
            for domain in domains { state.seenCounts[domain] = after[domain] }
            return missed
        }
        let change = Change(origin: .thisProcess, domains: domains, days: Set(staged.compactMap(\.day)),
                                 paths: Set(transaction.staged.keys))
        return (change, missed)
    }

    // MARK: Changes

    /// Adds a hook that runs after every write this process makes, on the
    /// thread that wrote, once the lock is released. Widgets reload from
    /// here (#126), so it runs in extensions too.
    public func addAfterWriteHook(_ hook: @escaping @Sendable (Change) -> Void) {
        state.withLock { $0.afterWriteHooks.append(hook) }
    }

    private func announce(_ change: Change) {
        post(change)
        passOn(change)
    }

    /// Tells the other processes and runs the after-write hooks.
    private func passOn(_ change: Change) {
        crossProcess?.post()
        for hook in state.withLock({ $0.afterWriteHooks }) { hook(change) }
    }

    private func post(_ change: Change) {
        NotificationCenter.default.post(name: Self.didChange, object: self,
                                        userInfo: [Change.userInfoKey: change])
    }

    /// Another process signalled a write: announce the domains whose count
    /// moved past what this process has seen.
    private func otherProcessWrote() {
        let counts = lock.readCounts()
        let moved = state.withLock { $0.catchUp(to: counts) }
        if !moved.isEmpty { post(Change(origin: .otherProcess, domains: moved)) }
    }

    // MARK: Problems

    /// Takes the problems waiting to be reported, from every process, and
    /// clears them. A change that `mayIncludeProblems` may have added some.
    public func takeProblems() throws -> [StoreProblem] {
        guard try !read(.problems).isEmpty else { return [] }
        return try write { transaction in
            let problems = try transaction.read(.problems)
            try transaction.write(.problems, [])
            return problems
        }
    }

    var now: Date { clock() }

    private func hasReportedNewer(_ path: String, format: Int) -> Bool {
        state.withLock { $0.reportedNewer.contains("\(path)#\(format)") }
    }

    /// Notes that a newer-format file was found. Returns whether it is the
    /// first time in this process.
    func noteNewer(_ path: String, format: Int) -> Bool {
        state.withLock { $0.reportedNewer.insert("\(path)#\(format)").inserted }
    }
}

extension SharedStore {
    /// A store change: what `SharedStore.didChange` carries.
    public struct Change: Equatable, Sendable {
        public enum Origin: Sendable {
            case thisProcess
            case otherProcess
        }

        public let origin: Origin
        public let domains: Set<StoreDomain>
        /// The days written. Known only for a change in this process.
        public var days: Set<DayKey> = []
        /// The files written. Known only for a change in this process.
        var paths: Set<String> = []

        static let userInfoKey = "change"

        /// Whether `key` may have changed. A change from another process says
        /// only which domains it touched.
        public func mayInclude<Value>(_ key: StoreKey<Value>) -> Bool {
            origin == .otherProcess ? domains.contains(key.domain) : paths.contains(key.path)
        }

        /// Whether problems may have been added for `SharedStore.takeProblems`.
        public var mayIncludeProblems: Bool { mayInclude(StoreKey<[StoreProblem]>.problems) }
    }
}

extension SharedStore.Change {
    /// The change a `didChange` notification carries.
    public init?(_ notification: Notification) {
        guard let change = notification.userInfo?[Self.userInfoKey] as? SharedStore.Change else { return nil }
        self = change
    }
}

/// The reads and writes of one `SharedStore.write`, made holding the lock.
public final class StoreTransaction {
    struct Staged {
        let domain: StoreDomain
        let day: DayKey?
        let data: Data
        let value: Any
    }

    private unowned let store: SharedStore
    private(set) var staged: [String: Staged] = [:]
    /// Fresh files in place of corrupt ones: saved even if the write fails.
    private var freshStarts: [String: Staged] = [:]
    /// Each value as it was on disk when the transaction first read it, and
    /// whether a file held it.
    private var originals: [String: (value: Any, onDisk: Bool)] = [:]
    /// Problems found during the transaction, saved when it ends.
    private(set) var problems: [StoreProblem] = []

    init(store: SharedStore) {
        self.store = store
    }

    /// Reads a value: this transaction's own write if it made one, or else
    /// the value on disk.
    public func read<Value>(_ key: StoreKey<Value>) throws -> Value {
        if let staged = staged[key.path], let value = staged.value as? Value { return value }
        return try original(key).value
    }

    /// Writes a value, saved when the transaction ends. Throws, and the
    /// whole transaction saves nothing, if the write breaks the key's rule
    /// (a day's commits are add-only) or the file on disk is from a newer
    /// version of the app.
    public func write<Value>(_ key: StoreKey<Value>, _ value: Value) throws {
        let original = try original(key)
        try key.check?(original.value, value)
        if value == original.value {
            staged[key.path] = freshStarts[key.path]
            return
        }
        staged[key.path] = try staging(key, value)
    }

    /// Reads a value, changes it and writes it.
    @discardableResult
    public func update<Value, R>(_ key: StoreKey<Value>, _ change: (inout Value) throws -> R) throws -> R {
        var value = try read(key)
        let result = try change(&value)
        try write(key, value)
        return result
    }

    /// Whether a file holds the value.
    func isOnDisk<Value>(_ key: StoreKey<Value>) throws -> Bool {
        try original(key).onDisk
    }

    /// Drops the writes, keeping fresh files that replace corrupt ones.
    func discardWrites() {
        staged = freshStarts
    }

    /// Adds the problems found to the store's list.
    func saveProblems() throws {
        guard !problems.isEmpty else { return }
        let found = problems
        try update(.problems) { saved in
            saved = Array((saved + found).suffix(SharedStore.problemsKept))
        }
    }

    private func staging<Value>(_ key: StoreKey<Value>, _ value: Value) throws -> Staged {
        Staged(domain: key.domain, day: key.day, data: try store.files.encode(value), value: value)
    }

    private func original<Value>(_ key: StoreKey<Value>) throws -> (value: Value, onDisk: Bool) {
        if let original = originals[key.path], let value = original.value as? Value {
            return (value, original.onDisk)
        }
        let original: (value: Value, onDisk: Bool)
        let now = store.now
        switch try store.files.load(key) {
        case .value(let value):
            original = (value, true)
        case .missing:
            original = (key.initial(), false)
        case .newer(let format):
            if store.noteNewer(key.path, format: format) {
                problems.append(StoreProblem(kind: .newerFormat, file: key.path, format: format, foundAt: now))
            }
            throw SharedStoreError.newerFormat(file: key.path, format: format)
        case .corrupt(let detail):
            let aside = try store.files.setAside(key.path, at: now)
            problems.append(StoreProblem(kind: .corrupt, file: key.path, setAsideAs: aside, detail: detail,
                                         foundAt: now))
            original = (key.initial(), false)
            freshStarts[key.path] = try staging(key, original.value)
            staged[key.path] = freshStarts[key.path]
        }
        originals[key.path] = (original.value, original.onDisk)
        return original
    }
}

/// A value behind a lock.
final class Locked<Value>: @unchecked Sendable {
    private var value: Value
    private let lock = NSLock()

    init(_ value: Value) {
        self.value = value
    }

    func withLock<R>(_ body: (inout Value) throws -> R) rethrows -> R {
        lock.lock()
        defer { lock.unlock() }
        return try body(&value)
    }
}
