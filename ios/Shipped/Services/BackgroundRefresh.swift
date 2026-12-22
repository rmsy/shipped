// BackgroundRefresh.swift
import Foundation
import BackgroundTasks
import SharedKit

/// Registers and handles the periodic catch-up task, which also runs the
/// daily GitHub backfill for a phone whose app isn't opened.
public enum BackgroundRefresh {
    public static let taskIdentifier = "me.isaacmoore.shipped.refresh"

    public static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier,
                                        using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            handle(task: task)
        }
        schedule()
    }

    public static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60) // ~1h
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(task: BGAppRefreshTask) {
        schedule() // chain the next run

        let op = Task {
            await run(catchUp: { try? await CatchUp.run() },
                      decideLock: { (try? LockEnforcer.run(.backgroundRefresh)) != nil },
                      backfill: { await Backfill.runDaily() })
        }

        task.expirationHandler = { op.cancel() }

        Task {
            let success = await op.value
            task.setTaskCompleted(success: success)
        }
    }

    /// One background refresh; true if it caught up and decided the lock.
    /// The lock is decided even when the catch-up fails, so a missed day end
    /// or pass end is still corrected offline. The backfill comes last: it
    /// needs the log's newest answer, and mustn't hold up the lock. It
    /// doesn't start when the Worker didn't answer: it may have to renew a
    /// GitHub token through the Worker, and if iOS stops the app before that
    /// answer is saved, the account has to be reauthorized.
    static func run(catchUp: () async -> CatchUp.Outcome?, decideLock: () -> Bool,
                    backfill: () async -> Void) async -> Bool {
        let outcome = await catchUp()
        let decided = decideLock()
        if let outcome, outcome != .offline { await backfill() }
        return outcome != nil && decided
    }
}
