// StatusBar.swift
import SwiftUI
import UIKit

extension View {
    /// Draws the status bar for content on a light or dark `background`
    /// while this view shows: dark type on light, light type on dark. Nil
    /// leaves it to the system.
    ///
    /// Of the screens in a window that set it, the last to arrive wins, so
    /// a full-screen cover sets its own over the screen below. Nothing else
    /// changes: alerts, sheets and the keyboard keep the system's light or
    /// dark.
    func statusBar(on background: ColorScheme?) -> some View {
        self.background { StatusBarRequest(background: background) }
    }
}

extension UIStatusBarStyle {
    /// The style whose type reads on `background`.
    init(on background: ColorScheme) {
        self = background == .light ? .darkContent : .lightContent
    }
}

/// The status bar each showing screen asked for, in the order they came;
/// the latest one applies. Pure, for one window scene.
struct StatusBarRequests {
    private var requests: [(id: ObjectIdentifier, background: ColorScheme?)] = []

    /// What the latest screen asked for: nil for the system's own.
    var background: ColorScheme? { requests.last?.background ?? nil }

    var isEmpty: Bool { requests.isEmpty }

    /// Adds a screen's request, or changes it in place.
    mutating func set(_ background: ColorScheme?, for id: ObjectIdentifier) {
        if let index = requests.firstIndex(where: { $0.id == id }) {
            requests[index].background = background
        } else {
            requests.append((id, background))
        }
    }

    mutating func remove(_ id: ObjectIdentifier) {
        requests.removeAll { $0.id == id }
    }
}

/// Puts a screen's request on its window scene's status bar while the
/// screen is in a window.
private struct StatusBarRequest: UIViewRepresentable {
    let background: ColorScheme?

    func makeUIView(context: Context) -> Marker {
        Marker()
    }

    func updateUIView(_ marker: Marker, context: Context) {
        marker.background = background
    }

    final class Marker: UIView {
        var background: ColorScheme? {
            didSet { if background != oldValue { send() } }
        }
        private weak var scene: UIWindowScene?

        init() {
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let new = window?.windowScene
            if let scene, scene !== new {
                SceneStatusBar.for(scene).remove(ObjectIdentifier(self))
            }
            scene = new
            send()
        }

        private func send() {
            guard let scene else { return }
            SceneStatusBar.for(scene).set(background, for: ObjectIdentifier(self))
        }
    }
}

/// One window scene's status bar: a window of its own above the app's,
/// which takes no touches and draws nothing, and whose controller gives
/// the status bar style. It shows only while a screen asks for a style.
@MainActor
private final class SceneStatusBar {
    private static var all: [ObjectIdentifier: SceneStatusBar] = [:]

    static func `for`(_ scene: UIWindowScene) -> SceneStatusBar {
        let key = ObjectIdentifier(scene)
        if let existing = all[key], existing.scene === scene { return existing }
        let new = SceneStatusBar(scene: scene)
        all[key] = new
        return new
    }

    private weak var scene: UIWindowScene?
    private var requests = StatusBarRequests()
    private var window: StatusBarWindow?

    private init(scene: UIWindowScene) {
        self.scene = scene
    }

    func set(_ background: ColorScheme?, for id: ObjectIdentifier) {
        requests.set(background, for: id)
        update()
    }

    func remove(_ id: ObjectIdentifier) {
        requests.remove(id)
        update()
    }

    private func update() {
        guard let style = requests.background.map(UIStatusBarStyle.init(on:)) else {
            window?.isHidden = true
            if requests.isEmpty, let scene { Self.all[ObjectIdentifier(scene)] = nil }
            return
        }
        guard let window = window ?? makeWindow() else { return }
        window.controller.style = style
        window.isHidden = false
    }

    private func makeWindow() -> StatusBarWindow? {
        guard let scene else { return nil }
        let window = StatusBarWindow(windowScene: scene)
        self.window = window
        return window
    }
}

private final class StatusBarWindow: UIWindow {
    let controller = StatusBarController()

    override init(windowScene: UIWindowScene) {
        super.init(windowScene: windowScene)
        windowLevel = .normal + 1
        backgroundColor = .clear
        accessibilityElementsHidden = true
        rootViewController = controller
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var canBecomeKey: Bool { false }

    /// Touches go to the app's window below.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { nil }
}

private final class StatusBarController: UIViewController {
    var style: UIStatusBarStyle = .default {
        didSet { if style != oldValue { setNeedsStatusBarAppearanceUpdate() } }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { style }
}
