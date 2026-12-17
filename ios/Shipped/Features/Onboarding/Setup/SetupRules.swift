// SetupRules.swift
// What steps 9 to 11 decide, kept apart from their views so it can be
// tested, and the writes they make.
import FamilyControls
import Foundation
import SharedKit

/// What the app picker came back with.
struct AppPicks: Equatable {
    /// The picks as `DeviceSetup.appSelection` keeps them.
    let data: Data
    /// No app, category or website: nothing would lock.
    let isEmpty: Bool

    /// The `FamilyActivitySelection` encoded as JSON, as the lock reads it
    /// back. Nil if it can't be encoded.
    init?(_ selection: FamilyActivitySelection) {
        guard let data = try? JSONEncoder().encode(selection) else { return nil }
        self.init(data: data, isEmpty: Self.isEmpty(selection))
    }

    init(data: Data, isEmpty: Bool) {
        self.data = data
        self.isEmpty = isEmpty
    }

    static func isEmpty(_ selection: FamilyActivitySelection) -> Bool {
        selection.applicationTokens.isEmpty && selection.categoryTokens.isEmpty
            && selection.webDomainTokens.isEmpty
    }

    /// This device's earlier picks, so the picker opens on them; nothing
    /// picked if there are none or they can't be read.
    static func selection(from data: Data?) -> FamilyActivitySelection {
        data.flatMap { try? JSONDecoder().decode(FamilyActivitySelection.self, from: $0) }
            ?? FamilyActivitySelection()
    }
}

/// How step 11 turns the choice into the setting.
enum NotificationStepRules {
    /// The choice shown on arrival: the user's own if they made one, as
    /// when they come back to the step, else Only big moments.
    static func initialChoice(_ setting: Stamped<NotificationChoice>) -> NotificationChoice {
        setting.changedAt == .distantPast ? .bigMoments : setting.value
    }

    /// Only a choice that notifies asks iOS for permission.
    static func asksPermission(_ choice: NotificationChoice) -> Bool {
        choice != .never
    }

    /// What is saved: the choice, or Never when iOS's permission was
    /// declined. `permitted` is nil when nothing was asked.
    static func saved(_ choice: NotificationChoice, permitted: Bool?) -> NotificationChoice {
        permitted == false ? .never : choice
    }
}

extension AppModel {
    /// Changes this device's setup and saves it. If something else wrote
    /// it since the last load, reads it again and tries once more, so a
    /// stale copy never undoes that write.
    func updateDevice(_ change: (inout DeviceSetup) -> Void) throws {
        try retryingOnce {
            guard var device = self.device else { throw SetupSaveError.noDevice }
            change(&device)
            try save(.device(device))
        }
    }

    /// Changes the synced settings and saves them, as `updateDevice` does.
    func updateSettings(_ change: (inout UserSettings) -> Void) throws {
        try retryingOnce {
            var settings = self.settings
            change(&settings)
            try save(.settings(settings))
        }
    }

    private func retryingOnce(_ attempt: () throws -> Void) throws {
        do {
            try attempt()
        } catch {
            reload()
            try attempt()
        }
    }
}

/// This device's setup isn't there yet; the store makes it on first open.
struct SetupSaveError: Error {
    static let noDevice = SetupSaveError()
}
