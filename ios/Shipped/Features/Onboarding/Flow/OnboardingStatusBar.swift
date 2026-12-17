// OnboardingStatusBar.swift
import SwiftUI
import UIKit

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
            .background { SystemColorSchemeReader(scheme: $systemScheme) }
    }
}

/// Keeps `scheme` at the system's light or dark setting. It reads the
/// screen, which the window's own appearance doesn't change.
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
        /// The screen watched, and the watch, while the probe is on it.
        private var watch: (screen: UIScreen, registration: any UITraitChangeRegistration)?

        init(scheme: Binding<ColorScheme?>) {
            self.scheme = scheme
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let screen = window?.windowScene?.screen
            guard screen !== watch?.screen else { return }
            // The screen outlives the probe, so the watch ends with it.
            if let watch { watch.screen.unregisterForTraitChanges(watch.registration) }
            watch = nil
            guard let screen else { return }
            let registration = screen.registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
                [weak self] (screen: UIScreen, _: UITraitCollection) in
                self?.report(screen.traitCollection)
            }
            watch = (screen, registration)
            report(screen.traitCollection)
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
