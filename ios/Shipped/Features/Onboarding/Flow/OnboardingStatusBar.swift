// OnboardingStatusBar.swift
import SwiftUI
import UIKit

extension View {
    /// Draws the status bar for `surface` while the rest goes on in the
    /// system's light or dark.
    ///
    /// SwiftUI sets the status bar only through the window's appearance,
    /// so on the orange the window is asked for light, and the system's
    /// own appearance, read from the window's scene, is put back for everything
    /// drawn inside.
    func onboardingStatusBar(for surface: OnboardingSurface) -> some View {
        modifier(OnboardingStatusBarModifier(surface: surface))
    }
}

private struct OnboardingStatusBarModifier: ViewModifier {
    let surface: OnboardingSurface
    @Environment(\.colorScheme) private var windowScheme
    /// Nil until the reader has a scene; the window's until then.
    @State private var systemScheme: ColorScheme?

    func body(content: Content) -> some View {
        content
            .environment(\.colorScheme, systemScheme ?? windowScheme)
            .preferredColorScheme(surface.statusBarScheme)
            .background { SystemColorSchemeReader(scheme: $systemScheme) }
    }
}

/// Keeps `scheme` at the system's light or dark setting, read from the
/// window's scene, which the window's own appearance doesn't change.
private struct SystemColorSchemeReader: UIViewRepresentable {
    let scheme: Binding<ColorScheme?>

    func makeUIView(context: Context) -> Probe {
        let probe = Probe(scheme: scheme)
        probe.isUserInteractionEnabled = false
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {}

    final class Probe: UIView {
        private let scheme: Binding<ColorScheme?>
        /// The scene watched, and the watch, while the probe is in it.
        private var watch: (scene: UIWindowScene, registration: any UITraitChangeRegistration)?

        init(scheme: Binding<ColorScheme?>) {
            self.scheme = scheme
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let scene = window?.windowScene
            guard scene !== watch?.scene else { return }
            // The scene can outlive the probe, so the watch ends with it.
            if let watch { watch.scene.unregisterForTraitChanges(watch.registration) }
            watch = nil
            guard let scene else { return }
            // The scene's traits are the system's: what the window asks for
            // stays below it. Its screen's can still hold the old value
            // when the scene's change arrives.
            let registration = scene.registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
                [weak self] (scene: UIWindowScene, _: UITraitCollection) in
                self?.report(scene.traitCollection)
            }
            watch = (scene, registration)
            report(scene.traitCollection)
        }

        private func report(_ traits: UITraitCollection) {
            let new: ColorScheme = traits.userInterfaceStyle == .dark ? .dark : .light
            // Outside the view update that moved the probe.
            Task { @MainActor [scheme] in
                if scheme.wrappedValue != new { scheme.wrappedValue = new }
            }
        }
    }
}
