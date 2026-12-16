// Registrar.swift
import Foundation
import SharedKit

/// Single choke-point for "tell the Worker about this device", from the
/// APNs-token-arrival path. The Worker upserts idempotently. The 0.1
/// registration: #102 replaces it.
enum Registrar {
    static func registerCurrentDevice(store: SharedStore,
                                      tokenManager: TokenManager,
                                      backend: BackendClient = BackendClient()) async {
        guard let apnsToken = try? store.read(.deviceSetup).pushToken else { return }
        let installationIds = Self.installationIds
        guard !installationIds.isEmpty else { return }
        let ghToken = try? await tokenManager.currentAccessToken()
        do {
            try await backend.registerDevice(apnsToken: apnsToken,
                                             installationIds: installationIds,
                                             githubToken: ghToken)
        } catch {
            #if DEBUG
            print("[Registrar] registerDevice failed: \(error)")
            #endif
        }
    }

    /// The GitHub App installations a 0.1 sign-in saved. They aren't part of
    /// the shared store's contract, so they are read where 0.1 left them.
    private static var installationIds: [Int] {
        UserDefaults(suiteName: SharedStore.appGroup)?.array(forKey: "shipped.installationIds.v1") as? [Int] ?? []
    }
}
