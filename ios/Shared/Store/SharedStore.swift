// SharedStore.swift
import Foundation

/// The one store the app, its extensions and background tasks share, in the
/// app group, with a lock that works across processes. It holds the
/// contract's types: day records, settings, linked accounts, pass use,
/// subscription state, and this device's setup and markers.
///
/// A stub until #94.
public final class SharedStore: Sendable {
    public static let ticket = 94

    /// Opens the store in the app group.
    public static func open(appGroup: String = AppGroupStorage.defaultAppGroup) throws -> SharedStore {
        throw NotImplemented("SharedStore.open", ticket: ticket)
    }

    private init() {}
}
