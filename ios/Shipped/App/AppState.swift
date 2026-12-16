// AppState.swift
import Foundation
import SharedKit

/// The app's long-lived services, owned by `AppDelegate`: the shared store,
/// the token manager the 0.1 registration still uses, and the live
/// `AppModel` that screens read.
@MainActor
final class AppState {
    let tokenManager: TokenManager

    /// The model screens read, over the shared store. Made on first use, so
    /// a launch on fixture data (`LaunchOptions`) never builds it.
    private var model: AppModel?

    init(keychain: KeychainStore = KeychainStore(),
         tokenManager: TokenManager? = nil,
         authorizer: RequestAuthorizer? = nil) {
        self.tokenManager = tokenManager ?? TokenManager(
            storage: keychain,
            workerBaseURL: BackendClient.baseURL,
            authorizer: authorizer
        )
    }

    /// The shared store in the app group, opened on first use, or why it
    /// couldn't be.
    private(set) lazy var store = Result { try SharedStore.open() }

    /// When the day ends, in minutes after local midnight.
    var dayEndMinutes: Int {
        ((try? store.get().read(.settings)) ?? .initial).dayEnd.value.minutesAfterMidnight
    }

    /// The live model, made now.
    func liveModel() -> AppModel {
        if let model { return model }
        let made = AppModel(source: StoreSource())
        model = made
        return made
    }

    /// Something outside the app's own writes changed the store, such as a
    /// silent push: read it again. The store announces its own changes too;
    /// this covers a push applied before its announcement arrives.
    func refreshFromStorage() {
        model?.reload()
    }
}
