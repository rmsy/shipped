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
    let authorizer: RequestAuthorizer?

    @Published var userLogin: String?
    @Published var isSignedIn: Bool
    @Published var goal: Goal
    @Published var filter: Filter
    @Published var filterV2: FilterV2
    @Published var progress: DailyProgress
    @Published var preferences: UserPreferences

    init(storage: AppGroupStorage = AppGroupStorage(),
         keychain: KeychainStore = KeychainStore(),
         tokenManager: TokenManager? = nil,
         shieldSyncer: ShieldSyncing = ShieldController(),
         authorizer: RequestAuthorizer? = nil) {
        self.storage = storage
        self.keychain = keychain
        self.tokenManager = tokenManager ?? TokenManager(
            storage: keychain,
            workerBaseURL: BackendClient.baseURL,
            authorizer: authorizer
        )
        self.authorizer = authorizer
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
        self.filterV2 = storage.filterV2
        self.progress = storage.dailyProgress
        self.preferences = storage.userPreferences
    }

    func refreshFromStorage() {
        userLogin = storage.userLogin
        goal = storage.goal
        filter = storage.filter
        filterV2 = storage.filterV2
        progress = storage.dailyProgress
        preferences = storage.userPreferences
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
        filterV2 = FilterV2.fromLegacy(newFilter)
    }

    func setFilterV2(_ newFilter: FilterV2) {
        mutator.setFilterV2(newFilter)
        filterV2 = newFilter
        filter = newFilter.toLegacy()
    }

    func setPreferences(_ newPrefs: UserPreferences) {
        mutator.setUserPreferences(newPrefs)
        preferences = newPrefs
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
