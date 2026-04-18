// ShieldActionExtension.swift
import Foundation
import ManagedSettings
import SharedKit

final class ShieldActionExtension: ShieldActionDelegate {
    private static let githubClientID = "Iv23liGtPWzDQTOgokpo"

    private let storage = AppGroupStorage()
    private let keychain = KeychainStore()
    private let shield = ShieldController()
    private lazy var tokenManager = TokenManager(
        storage: keychain,
        clientID: Self.githubClientID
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
                let result = try await Reconciler.reconcile(client: client, storage: storage)
                if GoalEvaluator.isMet(goal: storage.goal, progress: result.progress) {
                    shield.clear()
                    completion(.close)
                } else {
                    completion(.defer)
                }
            } catch {
                completion(.defer)
            }
        }
    }
}
