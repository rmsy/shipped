// PushApplier.swift
import Foundation

/// Applies a silent push: adds its commits to their days, records the
/// "commits didn't count" notice and any account change (`Arrival`), then
/// decides the lock. A payload this app can't read changes nothing and asks
/// for a catch-up, as does one that says commits were left out (`more`).
///
/// In two steps, so the handler can apply the push before it awaits
/// anything: `apply(userInfo:)` takes it in and decides the lock;
/// `complete(_:)` catches up if asked and tells the Worker this device's
/// state.
public enum PushApplier {
    /// Whether the push brought anything new, for iOS's fetch result.
    public enum Result: Sendable {
        case newData
        case noData
    }

    /// What applying a push did.
    public struct Applied: Equatable, Sendable {
        /// The store gained something: a commit, a notice or an account's
        /// state.
        public var changed: Bool
        /// The push left something out, or couldn't be read: catch up.
        public var needsCatchUp: Bool

        public init(changed: Bool, needsCatchUp: Bool) {
            self.changed = changed
            self.needsCatchUp = needsCatchUp
        }
    }

    /// Takes the push in and decides the lock. Throws only when the store
    /// can't be opened or written; the caller should then catch up.
    public static func apply(userInfo: [AnyHashable: Any]) throws -> Applied {
        let store = try Ingest.openStore()
        return try apply(userInfo: userInfo, store: store, now: Date(), timeZone: .current) { store in
            _ = try LockEnforcer.run(.push, store: store)
        }
    }

    /// Catches up if `applied` asks for it (`CatchUp.run`, which decides the
    /// lock again if that added something), then tells the Worker this
    /// device's state if it changed. Returns whether anything new arrived.
    public static func complete(_ applied: Applied) async -> Result {
        if applied.needsCatchUp {
            // The catch-up decides the lock and reports the state itself.
            let added = (try? await CatchUp.run(force: true)) == .added
            return applied.changed || added ? .newData : .noData
        }
        if let store = try? Ingest.openStore() {
            await DeviceStateReport.sendIfChanged(store: store)
        }
        return applied.changed ? .newData : .noData
    }

    static func apply(userInfo: [AnyHashable: Any], store: SharedStore, now: Date, timeZone: TimeZone,
                      decide: (SharedStore) throws -> Void) throws -> Applied {
        guard let payload = try? PushPayload.decode(fromUserInfo: userInfo) else {
            // An unknown version or a payload cut short: the log has it all.
            return Applied(changed: false, needsCatchUp: true)
        }
        let contents = Arrival.Contents(commits: payload.commits, accounts: payload.accounts ?? [],
                                        uncounted: payload.uncounted, fromWorker: true)
        let changed = try Arrival.take(contents, store: store, now: now, timeZone: timeZone)
        // A failed decision is corrected at the next entry point.
        try? decide(store)
        return Applied(changed: changed, needsCatchUp: payload.more)
    }
}
