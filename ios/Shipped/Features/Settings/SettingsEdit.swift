// SettingsEdit.swift
import Foundation
import SharedKit

extension AppModel {
    /// Changes the synced settings through the store, which runs the lock
    /// decision at once. `change` gets the source's clock to stamp what it
    /// changes with, so the latest change wins across devices.
    ///
    /// If something else changed the settings since the model last read
    /// them (another device through iCloud, or an extension), the store
    /// refuses the stale copy: the model reads them again and applies the
    /// change once more on top.
    func changeSettings(_ change: (inout UserSettings, _ now: Date) -> Void) throws {
        try saveOnFreshCopy {
            var settings = self.settings
            change(&settings, self.source.now)
            return .settings(settings)
        }
    }

    /// Changes this device's setup (the picked apps) the same way.
    func changeDevice(_ change: (inout DeviceSetup) -> Void) throws {
        try saveOnFreshCopy {
            guard var device = self.device else { return nil }
            change(&device)
            return .device(device)
        }
    }

    private func saveOnFreshCopy(_ make: () -> StoreChange?) throws {
        guard let first = make() else { return }
        do {
            try save(first)
        } catch is StoreSource.ChangedElsewhere {
            reload()
            guard let second = make() else { return }
            try save(second)
        }
    }
}
