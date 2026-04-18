// ShieldActionExtension.swift
import Foundation
import ManagedSettings
import SharedKit

final class ShieldActionExtension: ShieldActionDelegate {
    /// Keep in sync with `BackendClient.baseURL` in the main-app target —
    /// the extension doesn't link that file.
    private static let workerBaseURL = URL(string: "https://shipped.rmsy.workers.dev")!

    private let storage = AppGroupStorage()
    private let keychain = KeychainStore()
    private let shield = ShieldController()
    private lazy var tokenManager = TokenManager(
        storage: keychain,
        workerBaseURL: Self.workerBaseURL
    )

    override func handle(action: ShieldAction,
                         for application: ApplicationToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        perform(completion: completionHandler)
    }

    override func handle(action: ShieldAction,
                         for webDomain: WebDomainToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        perform(completion: completionHandler)
    }

    override func handle(action: ShieldAction,
                         for category: ActivityCategoryToken,
                         completionHandler: @escaping (ShieldActionResponse) -> Void) {
        perform(completion: completionHandler)
    }

    private func perform(completion: @escaping (ShieldActionResponse) -> Void) {
        let tokenManager = self.tokenManager
        let client = GitHubClient(
            tokenProvider: { try await tokenManager.currentAccessToken() },
            onUnauthorized: { try await tokenManager.forceRefresh() }
        )
        Task { [storage, shield] in
            do {
                _ = try await Reconciler.reconcile(
                    client: client,
                    storage: storage,
                    shieldSyncer: shield
                )
                // `sync` already ran inside Reconciler and set the shield to
                // match goal-met; re-read to decide the shield-action response.
                let isMet = GoalEvaluator.isMet(goal: storage.goal, progress: storage.dailyProgress)
                completion(isMet ? .close : .defer)
            } catch {
                completion(.defer)
            }
        }
    }
}
