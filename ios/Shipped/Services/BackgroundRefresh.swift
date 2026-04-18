// BackgroundRefresh.swift
import Foundation
import BackgroundTasks
import SharedKit

/// Registers and handles the periodic reconciliation task.
public enum BackgroundRefresh {
    public static let taskIdentifier = "me.isaacmoore.shipped.refresh"

    public static func register(storage: AppGroupStorage,
                                 keychain: KeychainStore,
                                 tokenManager: TokenManager) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier,
                                        using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            handle(task: task,
                   storage: storage,
                   keychain: keychain,
                   tokenManager: tokenManager)
        }
        schedule()
    }

    public static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 60 * 60) // ~1h
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(task: BGAppRefreshTask,
                               storage: AppGroupStorage,
                               keychain: KeychainStore,
                               tokenManager: TokenManager) {
        schedule() // chain the next run

        let op = Task { () -> Bool in
            let client = GitHubClient(
                tokenProvider: { try await tokenManager.currentAccessToken() },
                onUnauthorized: { try await tokenManager.forceRefresh() }
            )
            do {
                _ = try await Reconciler.reconcile(
                    client: client,
                    storage: storage,
                    shieldSyncer: ShieldController()
                )
                return true
            } catch {
                return false
            }
        }

        task.expirationHandler = { op.cancel() }

        Task {
            let success = await op.value
            task.setTaskCompleted(success: success)
        }
    }
}
