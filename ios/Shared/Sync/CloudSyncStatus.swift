// CloudSyncStatus.swift
import Foundation

/// Where iCloud sync stands on this device. Settings shows it (#118), and
/// the second device's screens act on `differentAccount` (#106). Whatever
/// it is, the device keeps working from its own store.
public enum CloudSyncStatus: String, Codable, CaseIterable, Sendable {
    /// Not checked yet this launch.
    case starting
    /// Syncing with the user's iCloud.
    case on
    /// No iCloud account, or iCloud is off for Shipped.
    case signedOut
    /// iCloud is restricted on this device (Screen Time, a managed device).
    case restricted
    /// iCloud can't be reached for now; sync starts again by itself.
    case unavailable
    /// The user's iCloud storage is full: this device's changes wait, and
    /// what other devices send still arrives.
    case full
    /// Signed in to a different iCloud account than Shipped last synced
    /// with. Nothing syncs, either way, until the user chooses (#106).
    case differentAccount
    /// The user deleted Shipped's data in iCloud's settings. This device
    /// keeps its own data and syncs nothing until the user turns sync back
    /// on (#118).
    case deletedInICloud

    /// Whether this device is working from its own store alone.
    public var isWorkingAlone: Bool { self != .on }
}

/// What to do about the iCloud account the device is signed in to. Pure.
public enum CloudAccount {
    /// What iCloud reports.
    public enum Availability: Equatable, Sendable {
        /// Signed in, as the user with this record name.
        case available(user: String)
        case noAccount
        case restricted
        case temporarilyUnavailable
        /// iCloud couldn't say (no network on the first check, for one).
        case couldNotDetermine
    }

    public enum Decision: Equatable, Sendable {
        /// Sync with this account.
        case sync(user: String)
        /// Work alone, showing this status.
        case workAlone(CloudSyncStatus)
    }

    /// Syncs with the account Shipped last synced with, or with any account
    /// when it never synced on this device. A different account gets
    /// `differentAccount`: this device's history is not sent into it
    /// without asking.
    public static func decide(_ availability: Availability, lastUser: String?) -> Decision {
        switch availability {
        case .available(let user):
            guard lastUser == nil || lastUser == user else { return .workAlone(.differentAccount) }
            return .sync(user: user)
        case .noAccount:
            return .workAlone(.signedOut)
        case .restricted:
            return .workAlone(.restricted)
        case .temporarilyUnavailable, .couldNotDetermine:
            return .workAlone(.unavailable)
        }
    }
}
