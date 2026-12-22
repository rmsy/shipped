// StoreFiles.swift
import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// What reading one file of the store found.
enum Loaded<Value> {
    case value(Value)
    case missing
    /// The file is there but can't be read as this kind of value.
    case corrupt(String)
    /// The file is from a newer version of the app, with this format.
    case newer(Int)
}

/// The store's files: each value is a JSON file `{"format": 1, "value": …}`
/// in its domain's folder, replaced whole by an atomic rename, so a reader
/// without the lock never sees half a file.
struct StoreFiles {
    let root: URL
    /// Runs before each step that changes the disk. A test throws from it to
    /// stop there, as a killed process does.
    var beforeStep: @Sendable () throws -> Void = {}

    private struct Envelope<Value: Codable>: Codable {
        let format: Int
        let value: Value

        init(value: Value) {
            format = SharedStore.format
            self.value = value
        }

        /// Reads the format first, and stops at one this version doesn't
        /// know before touching the value.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            format = try container.decode(Int.self, forKey: .format)
            guard format <= SharedStore.format else { throw Newer(format: format) }
            guard format >= 1 else { throw DecodingError.invalid("format \(format)", in: decoder) }
            value = try container.decode(Value.self, forKey: .value)
        }
    }

    private struct Newer: Error {
        let format: Int
    }

    func url(_ path: String) -> URL { root.appendingPathComponent(path) }

    /// Makes the store's folders, protected until first unlock.
    func prepare() throws {
        try makeFolders(in: root)
    }

    private func makeFolders(in parent: URL) throws {
        for path in [StoreDomain.device.rawValue, DayFiles.path] {
            let folder = parent.appendingPathComponent(path)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                        attributes: Self.protection)
            } catch {
                throw SharedStoreError.io("can't create \(folder.path): \(error)")
            }
        }
    }

    /// Reads one value.
    func load<Value>(_ key: StoreKey<Value>) throws -> Loaded<Value> {
        guard let data = try data(key.path) else { return .missing }
        do {
            return .value(try ContractCoding.decoder().decode(Envelope<Value>.self, from: data).value)
        } catch let newer as Newer {
            return .newer(newer.format)
        } catch {
            return .corrupt(String(describing: error))
        }
    }

    /// The file's contents, or `nil` if there is none. The pending save comes
    /// first: a file no longer there has landed, so this needs no lock.
    private func data(_ path: String) throws -> Data? {
        for path in (hasPendingSave ? ["\(Self.pending)/\(path)"] : []) + [path] {
            do {
                return try Data(contentsOf: url(path))
            } catch {
                guard Self.isMissing(error) else { throw SharedStoreError.io("can't read \(path): \(error)") }
            }
        }
        return nil
    }

    func encode<Value: Codable>(_ value: Value) throws -> Data {
        try ContractCoding.modelEncoder().encode(Envelope(value: value))
    }

    /// Replaces a file whole: written beside it, then renamed over it.
    func write(_ data: Data, to path: String) throws {
        try beforeStep()
        do {
            try data.write(to: url(path), options: Self.writeOptions)
        } catch {
            throw SharedStoreError.io("can't write \(path): \(error)")
        }
    }

    /// Where a save of several files is written before any of it counts.
    private static let staging = "staging"
    /// A whole save, on its way into place. The files still in this folder are the store's
    /// current ones, and reads look here first.
    private static let pending = "pending"

    /// Replaces several files, all of them or none even if the process is
    /// killed partway: written to `staging`, then made the pending save by
    /// one rename, from when every read sees them. `finishSave` moves them
    /// into place. Needs the lock, and no save pending.
    func save(_ files: [String: Data]) throws {
        if files.count == 1, let (path, data) = files.first { return try write(data, to: path) }
        // What a process killed before the rename left.
        try remove(Self.staging)
        try makeFolders(in: url(Self.staging))
        for (path, data) in files {
            try write(data, to: "\(Self.staging)/\(path)")
        }
        try move(Self.staging, to: Self.pending)
    }

    /// Whether a save is pending: one being made now, or one a killed
    /// process left.
    var hasPendingSave: Bool { FileManager.default.fileExists(atPath: url(Self.pending).path) }

    /// Moves what is left of the pending save into place, and removes its
    /// folder (if that fails, the next write tries again). Needs the lock.
    func finishSave() throws {
        let left: [String]
        do {
            left = try FileManager.default.subpathsOfDirectory(atPath: url(Self.pending).path)
        } catch {
            throw SharedStoreError.io("can't list the pending save: \(error)")
        }
        for path in left where path.hasSuffix(".json") {
            try move("\(Self.pending)/\(path)", to: path)
        }
        try? remove(Self.pending)
    }

    /// Renames a folder, or a file over the one already there.
    private func move(_ path: String, to newPath: String) throws {
        try beforeStep()
        guard rename(url(path).path, url(newPath).path) == 0 else {
            throw SharedStoreError.io("can't move \(path) to \(newPath): errno \(errno)")
        }
    }

    private func remove(_ path: String) throws {
        try beforeStep()
        do {
            try FileManager.default.removeItem(at: url(path))
        } catch {
            if Self.isMissing(error) { return }
            throw SharedStoreError.io("can't remove \(path): \(error)")
        }
    }

    /// Moves an unreadable file out of the way, keeping it for a look later.
    /// Returns its new path inside the store.
    func setAside(_ path: String, at date: Date) throws -> String {
        let stamp = Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
        var aside = "\(path).corrupt-\(stamp)"
        var attempt = 1
        while FileManager.default.fileExists(atPath: url(aside).path) {
            attempt += 1
            aside = "\(path).corrupt-\(stamp)-\(attempt)"
        }
        do {
            try FileManager.default.moveItem(at: url(path), to: url(aside))
        } catch {
            throw SharedStoreError.io("can't set aside \(path): \(error)")
        }
        return aside
    }

    /// The days with a record on disk, oldest first.
    func dayKeys() throws -> [DayKey] {
        let pending = hasPendingSave ? try fileNames(in: "\(Self.pending)/\(DayFiles.path)") : []
        return Set((pending + (try fileNames(in: DayFiles.path))).compactMap(DayFiles.day)).sorted()
    }

    private func fileNames(in folder: String) throws -> [String] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: url(folder).path)
        } catch {
            if Self.isMissing(error) { return [] }
            throw SharedStoreError.io("can't list \(folder): \(error)")
        }
    }

    private static func isMissing(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain {
            return error.code == NSFileReadNoSuchFileError || error.code == NSFileNoSuchFileError
        }
        return error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT)
    }

    // Extensions must read the store while the phone is locked, after the
    // first unlock since it started.
    #if os(iOS)
    static let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
    static let protection: [FileAttributeKey: Any]? = [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
    #else
    static let writeOptions: Data.WritingOptions = [.atomic]
    static let protection: [FileAttributeKey: Any]? = nil
    #endif
}

/// The lock that keeps writers apart, in this process and across processes:
/// an exclusive `flock` on a file in the store's folder. The same file holds
/// a change count per domain, which tells another process's change from
/// this one's.
struct FileLock {
    let url: URL

    /// Runs `body` holding the lock. Keep it short: iOS ends an app that is
    /// suspended holding a lock on a file in a shared container.
    func withLock<R>(_ body: (Counts) throws -> R) throws -> R {
        let fd = open(url.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw SharedStoreError.io("can't open the lock: errno \(errno)") }
        defer { close(fd) }
        while flock(fd, LOCK_EX) != 0 {
            guard errno == EINTR else { throw SharedStoreError.io("can't lock: errno \(errno)") }
        }
        defer { flock(fd, LOCK_UN) }
        return try body(Counts(fd: fd))
    }

    /// The change counts, read without the lock. A torn read only makes
    /// the caller announce a change that may not be new.
    func readCounts() -> [StoreDomain: UInt64] {
        let fd = open(url.path, O_RDONLY | O_CLOEXEC)
        guard fd >= 0 else { return [:] }
        defer { close(fd) }
        return Counts(fd: fd).read()
    }

    /// The change counts in the lock file: one line, "synced device".
    struct Counts {
        let fd: Int32

        func read() -> [StoreDomain: UInt64] {
            var buffer = [UInt8](repeating: 0, count: 64)
            let count = buffer.withUnsafeMutableBytes { pread(fd, $0.baseAddress, $0.count, 0) }
            guard count > 0 else { return [:] }
            let numbers = String(decoding: buffer[0..<count], as: UTF8.self)
                .split(whereSeparator: { $0 == " " || $0 == "\n" })
                .compactMap { UInt64($0) }
            guard numbers.count == StoreDomain.allCases.count else { return [:] }
            return Dictionary(uniqueKeysWithValues: zip(StoreDomain.allCases, numbers))
        }

        /// Adds one to each domain's count. Returns the counts before and after.
        func bump(_ domains: Set<StoreDomain>) throws -> (before: [StoreDomain: UInt64], after: [StoreDomain: UInt64]) {
            let before = read()
            var after = before
            for domain in domains { after[domain, default: 0] &+= 1 }
            let line = StoreDomain.allCases.map { String(after[$0, default: 0]) }.joined(separator: " ") + "\n"
            let bytes = Array(line.utf8)
            let written = bytes.withUnsafeBytes { pwrite(fd, $0.baseAddress, $0.count, 0) }
            guard written == bytes.count, ftruncate(fd, off_t(bytes.count)) == 0 else {
                throw SharedStoreError.io("can't write the change count: errno \(errno)")
            }
            return (before, after)
        }
    }
}
