// EventApplier.swift
import Foundation

/// Configures how events are attributed to the local user.
public struct EventAttributionConfig: Sendable, Equatable {
    /// Count `pr_closed` events only when `actor == userLogin`.
    public var prClosedRequiresActorMatch: Bool
    /// Count `issue_closed` events only when `actor == userLogin`.
    public var issueClosedRequiresActorMatch: Bool

    public init(prClosedRequiresActorMatch: Bool = true,
                issueClosedRequiresActorMatch: Bool = true) {
        self.prClosedRequiresActorMatch = prClosedRequiresActorMatch
        self.issueClosedRequiresActorMatch = issueClosedRequiresActorMatch
    }

    public static let `default` = EventAttributionConfig()
}

/// Applies a single event descriptor to local progress.
public enum EventApplier {
    /// Applies `ev` in-place to `progress`.
    /// - Returns: `true` if this application caused `progress` to *newly*
    ///   meet the goal. Returns `false` if the goal was already met, the
    ///   event was filtered out, or the goal is still unmet.
    @discardableResult
    public static func apply(_ ev: EventDescriptor,
                             goal: Goal,
                             filter: Filter,
                             progress: inout DailyProgress,
                             userLogin: String,
                             config: EventAttributionConfig = .default,
                             now: Date = Date()) -> Bool {
        // Filter by org/repo first.
        guard FilterEvaluator.isAllowed(filter: filter, org: ev.org, repo: ev.repo) else {
            return false
        }

        let wasMet = GoalEvaluator.isMet(goal: goal, progress: progress)

        let loginLower = userLogin.lowercased()

        switch ev.kind {
        case .push:
            // Worker already narrowed `delta` to commits by this user, so we
            // trust it unconditionally here.
            progress.commits += max(0, ev.delta)
        case .prClosed:
            if config.prClosedRequiresActorMatch,
               ev.actor.lowercased() != loginLower {
                return false
            }
            progress.prsClosed += max(0, ev.delta)
        case .issueClosed:
            if config.issueClosedRequiresActorMatch,
               ev.actor.lowercased() != loginLower {
                return false
            }
            progress.issuesClosed += max(0, ev.delta)
        }

        let isMet = GoalEvaluator.isMet(goal: goal, progress: progress)
        if isMet, progress.unlockedAt == nil {
            progress.unlockedAt = now
        }
        return isMet && !wasMet
    }
}
