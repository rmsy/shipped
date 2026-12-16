// AppState.swift
import Foundation
import SharedKit

/// The app's long-lived services, owned by `AppDelegate`: the 0.1 storage,
/// keychain and token manager it still registers the device with, and the
/// live `AppModel` that screens read.
@MainActor
final class AppState {
    let storage: AppGroupStorage
    let tokenManager: TokenManager

    /// The model screens read, over the shared store. Made on first use, so
    /// a launch on fixture data (`LaunchOptions`) never opens the store.
    private var model: AppModel?

    init(storage: AppGroupStorage = AppGroupStorage(),
         keychain: KeychainStore = KeychainStore(),
         tokenManager: TokenManager? = nil,
         authorizer: RequestAuthorizer? = nil) {
        self.storage = storage
        self.tokenManager = tokenManager ?? TokenManager(
            storage: keychain,
            workerBaseURL: BackendClient.baseURL,
            authorizer: authorizer
        )
    }

    /// The live model, made now.
    func liveModel() -> AppModel {
        if let model { return model }
        let made = AppModel(source: StoreSource())
        model = made
        return made
    }

    /// Something outside the app's own writes changed the store, such as a
    /// silent push: read it again. The store announces its own changes too
    /// (#94); this covers a push that arrives before it does.
    func refreshFromStorage() {
        model?.reload()
    }
}
