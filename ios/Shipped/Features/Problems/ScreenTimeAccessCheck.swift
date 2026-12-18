// ScreenTimeAccessCheck.swift
import SwiftUI
import SharedKit

extension View {
    /// Keeps this device's saved Screen Time access in step with iOS, on
    /// open and each return to the foreground (#123). Turned off, the
    /// "Screen Time access is off" screen shows and the lock opens the apps
    /// (`LockDecision`); turned back on in Settings, both clear. The root
    /// view applies it. Does nothing on fixture data, where the fake system
    /// starts with access off.
    func checksScreenTimeAccess() -> some View {
        modifier(ScreenTimeAccessCheck())
    }
}

private struct ScreenTimeAccessCheck: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    /// iOS can say "not determined" for a moment before it has read the
    /// app's access, so access that seems gone is read again after this.
    private static let settle: Duration = .seconds(1)

    func body(content: Content) -> some View {
        content.onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active, !model.runsOnFixture else { return }
            Task { await check() }
        }
    }

    private func check() async {
        let system = model.setupSystem
        guard let allowed = change(system) else { return }
        if !allowed {
            try? await Task.sleep(for: Self.settle)
            guard change(system) == false else { return }
        }
        // Saving decides the lock again. A failed save is tried at the
        // next return to the foreground.
        try? model.updateDevice { $0.screenTimeAllowed = allowed }
    }

    private func change(_ system: SetupSystem) -> Bool? {
        ScreenTimeAccess.change(saved: model.device?.screenTimeAllowed, systemAllows: system.isScreenTimeAllowed,
                                setupFinished: model.snapshot.setupFinished)
    }
}
