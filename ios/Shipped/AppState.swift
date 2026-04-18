// AppState.swift
import Foundation
import SwiftUI
import SharedKit

/// Lightweight shared state object handed to SwiftUI views. Owns the
/// AppGroupStorage + keychain + `TokenManager` so views can mutate through a
/// single object.
@MainActor
final class AppState: ObservableObject {
    /// Public-ish GitHub App OAuth client id. Used only on the authorize leg
    /// (embedded in the URL shown to the user in-browser). The Worker owns
    /// the matching client_secret server-side; the iOS binary never does.
    static let githubClientID = "Iv23liGtPWzDQTOgokpo"

    let storage: AppGroupStorage
    let keychain: KeychainStore
    let tokenManager: TokenManager
    let mutator: StateMutator

    @Published var userLogin: String?
    @Published var isSignedIn: Bool
    @Published var goal: Goal
    @Published var filter: Filter
    @Published var progress: DailyProgress

    init(storage: AppGroupStorage = AppGroupStorage(),
         keychain: KeychainStore = KeychainStore(),
         tokenManager: TokenManager? = nil,
         shieldSyncer: ShieldSyncing = ShieldController()) {
        self.storage = storage
        self.keychain = keychain
        self.tokenManager = tokenManager ?? TokenManager(
            storage: keychain,
            workerBaseURL: BackendClient.baseURL
        )
        self.mutator = StateMutator(storage: storage, shieldSyncer: shieldSyncer)
        self.userLogin = storage.userLogin
        // Synchronous signed-in probe: read the access-token entry directly
        // from the same keychain `TokenManager` writes to. The real refresh
        // logic runs on first API call.
        let signedIn: Bool = {
            let value = try? keychain.getString(account: TokenManager.accessAccount)
            return (value ?? nil) != nil
        }()
        self.isSignedIn = signedIn
        self.goal = storage.goal
        self.filter = storage.filter
        self.progress = storage.dailyProgress
    }

    func refreshFromStorage() {
        userLogin = storage.userLogin
        goal = storage.goal
        filter = storage.filter
        progress = storage.dailyProgress
        let value = try? keychain.getString(account: TokenManager.accessAccount)
        isSignedIn = (value ?? nil) != nil
    }

    func setGoal(_ newGoal: Goal) {
        mutator.setGoal(newGoal)
        goal = newGoal
    }

    func setFilter(_ newFilter: Filter) {
        mutator.setFilter(newFilter)
        filter = newFilter
    }

    func signOut() {
        // Delete token entries synchronously via the same keychain the
        // `TokenManager` writes to, so `isSignedIn` observes the change
        // immediately after `refreshFromStorage()`.
        try? keychain.delete(account: TokenManager.accessAccount)
        try? keychain.delete(account: TokenManager.refreshAccount)
        try? keychain.delete(account: TokenManager.expiryAccount)
        try? keychain.delete(account: TokenManager.refreshExpiryAccount)
        try? keychain.deleteGitHubToken()
        storage.wipeAll()
        refreshFromStorage()
    }
}
