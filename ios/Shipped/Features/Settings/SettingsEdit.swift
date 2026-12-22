// SettingsEdit.swift
import Foundation
import SharedKit

extension AppModel {
    /// `settings` with one setting changed to `value`, stamped now by the
    /// source's clock, so the latest change wins across devices. `nil` if
    /// it already has that value.
    private func settings<Value>(changing setting: WritableKeyPath<UserSettings, Stamped<Value>>,
                                 to value: Value) -> UserSettings? {
        guard settings[keyPath: setting].value != value else { return nil }
        var changed = settings
        changed[keyPath: setting] = Stamped(value, changedAt: source.now)
        return changed
    }

    /// Whether setting one setting to `value` locks apps that are open now
    /// (`SettingsLockCheck`), so a page can say so before saving.
    func settingLocksAgain<Value>(_ setting: WritableKeyPath<UserSettings, Stamped<Value>>,
                                  to value: Value) -> Bool {
        guard let changed = settings(changing: setting, to: value) else { return false }
        return SettingsLockCheck.locksAgain(to: changed, snapshot: snapshot, now: now, timeZone: timeZone)
    }

    /// Saves one setting; does nothing if it is unchanged. The store runs
    /// the lock decision at once, and merges the save into what it holds,
    /// so a change made elsewhere since the model last read stays.
    func setSetting<Value>(_ setting: WritableKeyPath<UserSettings, Stamped<Value>>, to value: Value) throws {
        guard let changed = settings(changing: setting, to: value) else { return }
        try save(.settings(changed))
    }
}
