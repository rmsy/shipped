// StoreProblem.swift
import Foundation

/// Why the store refused a read or a write.
public enum SharedStoreError: Error, Equatable, CustomStringConvertible {
    /// The app group's container isn't available: the target lacks the app
    /// group entitlement.
    case noAppGroup(String)
    /// The file was written by a newer version of the app. It is left as it
    /// is: this version neither reads nor writes it.
    case newerFormat(file: String, format: Int)
    /// The write would drop a counted commit or lower its weight.
    case notAddOnly(day: DayKey, commit: CommitID)
    /// A day record written under another day's key.
    case wrongDay(file: DayKey, record: DayKey)
    /// `write` was called from inside another `write` on the same thread.
    case nestedWrite
    /// A file system call failed.
    case io(String)

    public var description: String {
        switch self {
        case .noAppGroup(let group): "no container for app group \(group)"
        case .newerFormat(let file, let format): "\(file) has format \(format), newer than \(SharedStore.format)"
        case .notAddOnly(let day, let commit): "a write to \(day) would drop or lower commit \(commit)"
        case .wrongDay(let file, let record): "the record for \(record) was written to \(file)"
        case .nestedWrite: "SharedStore.write called inside another write"
        case .io(let detail): detail
        }
    }
}

/// Something wrong the store found on disk and dealt with. Kept in the store
/// until the app takes it with `SharedStore.takeProblems()` and reports it,
/// because the extensions don't run Sentry. A newer-format file is reported
/// once per process.
public struct StoreProblem: Codable, Equatable, Sendable, CustomStringConvertible {
    public enum Kind: String, Codable, Sendable {
        /// A file from a newer version of the app: left untouched.
        case newerFormat
        /// A file that couldn't be read: set aside, and a fresh one started.
        case corrupt
    }

    public var kind: Kind
    /// The file's path inside the store.
    public var file: String
    /// For `newerFormat`: the file's format.
    public var format: Int?
    /// For `corrupt`: where the file was moved, inside the store.
    public var setAsideAs: String?
    /// For `corrupt`: why it couldn't be read.
    public var detail: String?
    public var foundAt: Date

    public var description: String {
        switch kind {
        case .newerFormat: "\(file) is from a newer version (format \(format ?? 0)); left untouched"
        case .corrupt: "\(file) was unreadable (\(detail ?? "?")); set aside as \(setAsideAs ?? "?")"
        }
    }
}
