// CountsEditor.swift
import Foundation
import Observation
import SharedKit

/// Makes a page's changes to what counts. Each saves at once, which counts
/// today again and decides the lock (`StoreSource.save`), except one that
/// would lock apps that are open now: that one waits in `ask` for the user's
/// answer, and cancelling it changes nothing.
@MainActor
@Observable
final class CountsEditor {
    /// A change waiting for an answer.
    struct Ask: Equatable, Identifiable {
        let id = UUID()
        let change: CountsChange
        let drop: CountsDrop
    }

    private(set) var ask: Ask?
    /// The last change couldn't be saved.
    private(set) var saveFailed = false
    /// What to do once a change that asks first is saved and its sheet gone.
    @ObservationIgnored private var afterwards: (() -> Void)?

    /// Saves `change`, or asks first. `then` runs once it is saved; not if
    /// the user cancels or saving fails.
    func request(_ change: CountsChange, in model: AppModel, then: (() -> Void)? = nil) {
        afterwards = nil
        saveFailed = false
        if let drop = CountsDrop.from(change, snapshot: model.snapshot, now: model.now, timeZone: model.timeZone) {
            afterwards = then
            ask = Ask(change: change, drop: drop)
        } else if save(change, in: model) {
            then?()
        }
    }

    /// The user went ahead with the change that asked.
    func confirm(in model: AppModel) {
        guard let ask else { return }
        if !save(ask.change, in: model) { afterwards = nil }
        self.ask = nil
    }

    /// The user cancelled, or swiped the sheet away.
    func cancel() {
        guard ask != nil else { return }
        ask = nil
        afterwards = nil
    }

    /// The sheet has gone. Closing the page waits for this: a page closed
    /// while a sheet over it is still closing can stay open.
    func sheetClosed() {
        afterwards?()
        afterwards = nil
    }

    /// The settings the page's switches show: a change that waits for an
    /// answer already shows as made, and goes back when it is cancelled.
    func shown(in model: AppModel) -> UserSettings {
        ask?.change.applied(to: model.settings, now: model.now) ?? model.settings
    }

    private func save(_ change: CountsChange, in model: AppModel) -> Bool {
        do {
            try model.changeSettings { change.apply(to: &$0, now: $1) }
            return true
        } catch {
            saveFailed = true
            return false
        }
    }
}
