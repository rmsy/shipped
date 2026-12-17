// OnboardingStatusBar.swift
import SwiftUI
import UIKit

extension OnboardingSurface {
    /// The appearance the window asks for while the step shows, so the
    /// status bar reads on it: light on the orange, which draws it dark;
    /// the system's own on the screen's background.
    var statusBarScheme: ColorScheme? {
        switch self {
        case .brand: return .light
        case .canvas: return nil
        }
    }
}

extension View {
    /// Draws the status bar for `surface` while the rest goes on in the
    /// system's light or dark.
    ///
    /// SwiftUI sets the status bar only through the window's appearance,
    /// so on the orange the window is asked for light, and the system's
    /// own appearance, read from the screen, is put back for everything
    /// drawn inside.
    func onboardingStatusBar(for surface: OnboardingSurface) -> some View {
        modifier(OnboardingStatusBarModifier(surface: surface))
    }
}

private struct OnboardingStatusBarModifier: ViewModifier {
    let surface: OnboardingSurface
    @Environment(\.colorScheme) private var windowScheme
    /// Nil until the reader has a screen; the window's until then.
    @State private var systemScheme: ColorScheme?

    func body(content: Content) -> some View {
        content
            .environment(\.colorScheme, systemScheme ?? windowScheme)
            .preferredColorScheme(surface.statusBarScheme)
            .background {
                SystemColorSchemeReader { systemScheme = $0 }
                    .accessibilityHidden(true)
            }
    }
}

/// Reports the system's light or dark setting, now and whenever it
/// changes. It reads the screen, which the window's own appearance
/// doesn't change.
private struct SystemColorSchemeReader: UIViewRepresentable {
    let changed: @MainActor (ColorScheme) -> Void

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.changed = changed
    }

    final class Probe: UIView {
        var changed: @MainActor (ColorScheme) -> Void = { _ in }
        private weak var screen: UIScreen?
        private var registration: (any UITraitChangeRegistration)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let now = window?.windowScene?.screen
            guard now !== screen else { return }
            if let registration { screen?.unregisterForTraitChanges(registration) }
            registration = nil
            screen = now
            guard let now else { return }
            registration = now.registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
                [weak self] (screen: UIScreen, _: UITraitCollection) in
                self?.report(screen.traitCollection)
            }
            report(now.traitCollection)
        }

        private func report(_ traits: UITraitCollection) {
            let scheme: ColorScheme = traits.userInterfaceStyle == .dark ? .dark : .light
            // Outside the view update that moved the probe.
            Task { @MainActor [changed] in changed(scheme) }
        }
    }
}
