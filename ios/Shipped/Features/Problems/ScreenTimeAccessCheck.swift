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

    /// iOS can say "not determined" for a while before it has read the
    /// app's access, so access that seems gone is read again after each of
    /// these waits, about seven seconds in all, and saved as off only if
    /// every read agrees. A wrong "off" would open the apps until the next
    /// return, so it waits rather than risk one.
    private static let settle: [Duration] = [.seconds(1), .seconds(2), .seconds(4)]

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
            for wait in Self.settle {
                try? await Task.sleep(for: wait)
                guard change(system) == false else { return }
            }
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
