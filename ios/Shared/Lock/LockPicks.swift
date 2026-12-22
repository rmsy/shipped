// LockPicks.swift
import Foundation
#if canImport(FamilyControls)
import FamilyControls
#endif

/// What the device's picks hold, once read back.
public enum PicksReading: Equatable, Sendable {
    /// At least one app, category or website.
    case picked
    /// Read back, but nothing is picked.
    case empty
    /// Can't be read, as on a restored phone.
    case unreadable
}

#if canImport(FamilyControls)
/// The picks as `DeviceSetup.appSelection` keeps them: a
/// `FamilyActivitySelection` encoded as JSON. The one reading of them, and
/// of what counts as nothing picked, for the shield and Settings.
/// Onboarding still has its own copy (`AppPicks`).
public enum LockPicks {
    public static func read(_ picks: Data) -> PicksReading {
        guard let selection = selection(from: picks) else { return .unreadable }
        return isEmpty(selection) ? .empty : .picked
    }

    /// `nil` if the picks can't be read.
    public static func selection(from picks: Data) -> FamilyActivitySelection? {
        try? JSONDecoder().decode(FamilyActivitySelection.self, from: picks)
    }

    public static func data(from selection: FamilyActivitySelection) throws -> Data {
        try JSONEncoder().encode(selection)
    }

    public static func isEmpty(_ selection: FamilyActivitySelection) -> Bool {
        selection.applicationTokens.isEmpty && selection.categoryTokens.isEmpty
            && selection.webDomainTokens.isEmpty
    }
}
#endif
