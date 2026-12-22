import Foundation

extension LockOutcome {
    /// Whether this decision leaves the apps open at `now` for a reason
    /// other than the goal, such as a running emergency pass: then meeting
    /// the goal opens nothing, so nothing should say it will. A decision
    /// whose `until` has passed says nothing about `now`.
    public func appsAlreadyOpen(at now: Date) -> Bool {
        guard !isLocked, reason != .goalMet else { return false }
        return until.map { $0 > now } ?? true
    }
}
