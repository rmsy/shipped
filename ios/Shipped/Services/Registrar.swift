// Registrar.swift
import Foundation
import SharedKit

/// Single choke-point for "tell the Worker about this device". Shared between
/// the sign-in completion path and the APNs-token-arrival path — both fire
/// independently and the Worker upserts idempotently, so whichever has the
/// required state (apns_token + installation_ids + user token) first wins.
enum Registrar {
    static func registerCurrentDevice(storage: AppGroupStorage,
                                      tokenManager: TokenManager,
                                      backend: BackendClient = BackendClient()) async {
        guard let apnsToken = storage.apnsToken else { return }
        let installationIds = storage.installationIds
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
}
