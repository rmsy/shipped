// ScreenTimeAccessCheck.swift
import SharedKit

/// Keeps this device's saved Screen Time access in step with iOS (#123).
/// `StoreSource.refresh()` reads it on open and each return to the
/// foreground, beside the catch-up and before the lock decides (#398), so
/// one return makes one decision with iOS's answer. Turned off, the "Screen
/// Time access is off" screen shows and the lock opens the apps
/// (`LockDecision`); turned back on in Settings, both clear. Fixture data
/// never refreshes, so it never reads the real iOS.
@MainActor
enum ScreenTimeAccessCheck {
    /// iOS can say "not determined" for a while before it has read the
    /// app's access, so access that seems gone is read again after each of
    /// these waits, about seven seconds in all, and saved as off only if
    /// every read agrees. A wrong "off" would open the apps until the next
    /// return, so it waits rather than risk one.
    static let settle: [Duration] = [.seconds(1), .seconds(2), .seconds(4)]

    /// The value to save, or `nil` when nothing changes (the rule is
    /// `ScreenTimeAccess.change`). Access that comes back is saved at once;
    /// access that goes is saved only once the settle reads agree, and not
    /// at all if the wait is cancelled.
    static func change(saved: Bool?, setupFinished: Bool, systemAllows: @MainActor () -> Bool,
                       sleep: @MainActor (Duration) async throws -> Void) async -> Bool? {
        func read() -> Bool? {
            ScreenTimeAccess.change(saved: saved, systemAllows: systemAllows(), setupFinished: setupFinished)
        }
        guard let allowed = read() else { return nil }
        if !allowed {
            for wait in settle {
                do { try await sleep(wait) } catch { return nil }
                guard read() == false else { return nil }
            }
        }
        return allowed
    }
}
