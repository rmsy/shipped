// BackgroundRefresh.swift
import Foundation
import BackgroundTasks
import SharedKit

/// Registers and handles the periodic catch-up task.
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

        let op = Task { () -> Bool in
            // Decide the lock even when the catch-up fails, so a missed day
            // end or pass end is still corrected offline.
            let caughtUp = (try? await CatchUp.run()) != nil
            let decided = (try? LockEnforcer.run(.backgroundRefresh)) != nil
            return caughtUp && decided
        }

        task.expirationHandler = { op.cancel() }

        Task {
            let success = await op.value
            task.setTaskCompleted(success: success)
        }
    }
}
