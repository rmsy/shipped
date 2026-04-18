// DedupRing.swift
import Foundation

/// Fixed-capacity ring buffer of event IDs, persisted in the App Group's
/// `UserDefaults` so it is shared between the app and all extensions.
public final class DedupRing: @unchecked Sendable {
    public static let defaultCapacity = 200
    public static let defaultKey = "DedupRing.ids.v1"

    private let defaults: UserDefaults
    private let key: String
    private let capacity: Int
    private let queue = DispatchQueue(label: "me.isaacmoore.shipped.dedupring")

    public init(defaults: UserDefaults,
                key: String = DedupRing.defaultKey,
                capacity: Int = DedupRing.defaultCapacity) {
        precondition(capacity > 0, "capacity must be positive")
        self.defaults = defaults
        self.key = key
        self.capacity = capacity
    }

    public convenience init(appGroup: String = AppGroupStorage.defaultAppGroup,
                            capacity: Int = DedupRing.defaultCapacity) {
        let store = UserDefaults(suiteName: appGroup) ?? .standard
        self.init(defaults: store, capacity: capacity)
    }

    public func contains(_ id: String) -> Bool {
        queue.sync {
            let ids = loadLocked()
            return ids.contains(id)
        }
    }

    /// Appends `id`, evicting the oldest entry if the ring is full.
    /// Returns `true` if the id was newly inserted; `false` if it was already
    /// present (no mutation performed).
    @discardableResult
    public func remember(_ id: String) -> Bool {
        queue.sync {
            var ids = loadLocked()
            if ids.contains(id) { return false }
            ids.append(id)
            if ids.count > capacity {
                ids.removeFirst(ids.count - capacity)
            }
            defaults.set(ids, forKey: key)
            return true
        }
    }

    public func clear() {
        queue.sync {
            defaults.removeObject(forKey: key)
        }
    }

    private func loadLocked() -> [String] {
        (defaults.array(forKey: key) as? [String]) ?? []
    }
}
