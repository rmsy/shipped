// Reconciler.swift
import Foundation

/// Authoritative-counts overwrite path. Called on app foreground, BG refresh,
/// and ShieldAction re-check — overwrites local `DailyProgress` with what
/// GitHub reports, since pushes are only additive between reconciliations.
public enum Reconciler {
    public struct Outcome: Sendable, Equatable {
        public let progress: DailyProgress
        public let newlyUnlocked: Bool
    }

    /// Convenience overload that builds the `GitHubClient` from a
    /// `TokenManager`. The production callers (DashboardView,
    /// BackgroundRefresh, ShieldActionExtension, foreground reconcile in
    /// RootView) all reconcile through the same token pipeline.
    public static func reconcile(tokenManager: TokenManager,
                                 storage: AppGroupStorage,
                                 shieldSyncer: ShieldSyncing,
                                 timezone: TimeZone = .current,
                                 now: Date = Date()) async throws -> Outcome {
        let client = GitHubClient(
            tokenProvider: { try await tokenManager.currentAccessToken() },
            onUnauthorized: { try await tokenManager.forceRefresh() }
        )
        return try await reconcile(client: client,
                                   storage: storage,
                                   shieldSyncer: shieldSyncer,
                                   timezone: timezone,
                                   now: now)
    }

    public static func reconcile(client: GitHubClient,
                                 storage: AppGroupStorage,
                                 shieldSyncer: ShieldSyncing,
                                 timezone: TimeZone = .current,
                                 now: Date = Date()) async throws -> Outcome {
        guard let login = storage.userLogin else {
            throw ReconcilerError.notSignedIn
        }

        let goal = storage.goal
        let filter = storage.filter
        let wasMet = GoalEvaluator.isMet(goal: goal, progress: storage.dailyProgress)

        // The "day" boundary is the user's configured reset time, not midnight.
        let since = GitHubClient.mostRecentResetBoundary(
            now: now,
            resetMinutesPastMidnight: storage.resetTimeOfDayMinutes,
            timezone: timezone
        )

        var fresh = try await client.fetchTodayCounts(login: login,
                                                     filter: filter,
                                                     since: since)

        // Preserve unlockedAt across the overwrite if we were already unlocked
        // and the new counts still clear the goal.
        let existing = storage.dailyProgress
        if let existingUnlock = existing.unlockedAt,
           existing.date == fresh.date {
            fresh.unlockedAt = existingUnlock
        }

        let isMet = GoalEvaluator.isMet(goal: goal, progress: fresh)
        if isMet, fresh.unlockedAt == nil {
            fresh.unlockedAt = now
        } else if !isMet {
            fresh.unlockedAt = nil
        }

        storage.dailyProgress = fresh
        shieldSyncer.sync(storage: storage)
        return Outcome(progress: fresh, newlyUnlocked: isMet && !wasMet)
    }
}

public enum ReconcilerError: Error, Equatable {
    case notSignedIn
}
