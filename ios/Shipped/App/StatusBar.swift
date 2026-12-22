// StatusBar.swift
import SwiftUI
import UIKit

extension View {
    /// Draws the status bar for content on a light or dark `background`
    /// while this view shows: dark type on light, light type on dark. Nil
    /// leaves it to the system. It stops applying as soon as another tab is
    /// picked or a screen is pushed over this one, and applies again on a
    /// swipe back once the finger lifts.
    ///
    /// Of the screens showing that set it, the last to arrive wins, so a
    /// full-screen cover sets its own over the screen below. Nothing else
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
/// screen shows. A view controller, because UIKit tells one that its screen
/// is going as soon as another tab is picked or a screen slides over it;
/// the view itself stays in the window until the animation ends.
private struct StatusBarRequest: UIViewControllerRepresentable {
    let background: ColorScheme?

    func makeUIViewController(context: Context) -> Marker {
        Marker()
    }

    func updateUIViewController(_ marker: Marker, context: Context) {
        marker.background = background
    }

    static func dismantleUIViewController(_ marker: Marker, coordinator: ()) {
        marker.withdraw()
    }

    final class Marker: UIViewController {
        var background: ColorScheme? {
            didSet { send() }
        }
        /// The scene holding this request, nil while the screen isn't showing.
        private weak var scene: UIWindowScene?

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            whenDecided { $0.arrive() }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            arrive()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            whenDecided { $0.withdraw() }
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            withdraw()
        }

        /// Runs `change` now, or during a swipe back once the finger lifts
        /// and the swipe goes through: until then the screen being swiped
        /// away still covers most of the status bar, and may stay.
        private func whenDecided(_ change: @escaping (Marker) -> Void) {
            guard let transitionCoordinator, transitionCoordinator.isInteractive else { return change(self) }
            transitionCoordinator.notifyWhenInteractionChanges { [weak self] context in
                guard let self, !context.isInteractive, !context.isCancelled else { return }
                change(self)
            }
        }

        private func arrive() {
            scene = view.window?.windowScene
            send()
        }

        private func send() {
            guard let scene else { return }
            SceneStatusBar.for(scene).set(background, for: ObjectIdentifier(self))
        }

        func withdraw() {
            guard let scene else { return }
            SceneStatusBar.for(scene).remove(ObjectIdentifier(self))
            self.scene = nil
        }
    }
}

/// One window scene's status bar: a window of its own above the app's,
/// which takes no touches and draws nothing, and whose controller gives
/// the status bar style. It shows only while a screen asks for a style.
@MainActor
final class SceneStatusBar {
    private static var all: [ObjectIdentifier: SceneStatusBar] = [:]

    static func `for`(_ scene: UIWindowScene) -> SceneStatusBar {
        let key = ObjectIdentifier(scene)
        if let existing = all[key], existing.scene === scene { return existing }
        let new = SceneStatusBar(scene: scene)
        all[key] = new
        return new
    }

    private weak var scene: UIWindowScene?
    private(set) var requests = StatusBarRequests()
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
        if window == nil, let scene { window = StatusBarWindow(windowScene: scene) }
        guard let window else { return }
        window.controller.style = style
        window.isHidden = false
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
