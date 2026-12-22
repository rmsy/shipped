// StatusBarTests.swift
import SwiftUI
import UIKit
import XCTest
@testable import Shipped

final class StatusBarTests: XCTestCase {
    func testTheTypeReadsOnTheBackground() {
        XCTAssertEqual(UIStatusBarStyle(on: .light), .darkContent)
        XCTAssertEqual(UIStatusBarStyle(on: .dark), .lightContent)
    }

    func testWithNoRequestTheSystemDecides() {
        let requests = StatusBarRequests()
        XCTAssertNil(requests.background)
        XCTAssertTrue(requests.isEmpty)
    }

    func testTheLastScreenToArriveWins() {
        let screen = ObjectIdentifier(Int.self), cover = ObjectIdentifier(String.self)
        var requests = StatusBarRequests()
        requests.set(.light, for: screen)
        requests.set(.dark, for: cover)
        XCTAssertEqual(requests.background, .dark)

        // The screen below changing its own doesn't take over.
        requests.set(nil, for: screen)
        XCTAssertEqual(requests.background, .dark)

        requests.remove(cover)
        XCTAssertNil(requests.background)
        XCTAssertFalse(requests.isEmpty)
    }

    func testALaterScreenAskingForTheSystemsOwnWins() {
        let screen = ObjectIdentifier(Int.self), cover = ObjectIdentifier(String.self)
        var requests = StatusBarRequests()
        requests.set(.light, for: screen)
        requests.set(nil, for: cover)
        XCTAssertNil(requests.background)

        requests.remove(cover)
        XCTAssertEqual(requests.background, .light)
    }

    func testAChangeAppliesInPlace() {
        let screen = ObjectIdentifier(Int.self)
        var requests = StatusBarRequests()
        requests.set(.light, for: screen)
        requests.set(.dark, for: screen)
        XCTAssertEqual(requests.background, .dark)

        requests.remove(screen)
        XCTAssertTrue(requests.isEmpty)
    }
}

/// A screen's request, from SwiftUI's containers to the scene's status bar.
/// The test's screens ask for `.dark` and the app hosting the tests never
/// does, so its own request doesn't matter.
@MainActor
final class StatusBarScreenTests: XCTestCase {
    private var window: UIWindow?
    private let screens = Screens()

    override func tearDown() async throws {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    func testPickingAnotherTabDropsTheRequestBeforeTheScreenLeaves() async throws {
        let scene = try show(Tabs(screens: screens))
        try await wait("the first tab asks") { Self.background(in: scene) == .dark }

        screens.tab = 1
        try await wait("the request drops") { Self.background(in: scene) != .dark }
        XCTAssertNotNil(screens.asking?.window)

        screens.tab = 0
        try await wait("the tab asks again") { Self.background(in: scene) == .dark }
    }

    func testAPushDropsTheRequestBeforeTheScreenLeaves() async throws {
        let scene = try show(Stack(screens: screens))
        try await wait("the root asks") { Self.background(in: scene) == .dark }

        screens.path = [1]
        try await wait("the request drops") { Self.background(in: scene) != .dark }
        XCTAssertNotNil(screens.asking?.window)

        screens.path = []
        try await wait("the root asks again") { Self.background(in: scene) == .dark }
    }

    func testASwipeBackWaitsUntilTheFingerLifts() async throws {
        let navigation = UINavigationController(
            rootViewController: UIHostingController(rootView: Asking(screens: screens))
        )
        let scene = try show(navigation)
        try await wait("the root asks") { Self.background(in: scene) == .dark }
        navigation.pushViewController(UIViewController(), animated: false)
        try await wait("the request drops") { Self.background(in: scene) != .dark }

        let cancelled = SwipeBack()
        try await drag(cancelled, in: navigation)
        XCTAssertNotEqual(Self.background(in: scene), .dark)
        cancelled.cancel()
        try await wait("the swipe is undone") { navigation.transitionCoordinator == nil }
        XCTAssertEqual(navigation.viewControllers.count, 2)
        XCTAssertNotEqual(Self.background(in: scene), .dark)

        let completed = SwipeBack()
        try await drag(completed, in: navigation)
        XCTAssertNotEqual(Self.background(in: scene), .dark)
        completed.finish()
        try await wait("the root asks again") { Self.background(in: scene) == .dark }
        // While the rest of the animation still runs.
        XCTAssertNotNil(navigation.transitionCoordinator)
    }

    func testACoverSetsItsOwnAndTheScreenBelowKeepsIts() async throws {
        let scene = try show(Covered(screens: screens))
        try await wait("the screen asks") { Self.background(in: scene) == .dark }

        screens.isCovered = true
        try await wait("the cover asks") { Self.background(in: scene) == .light }

        screens.isCovered = false
        try await wait("the screen's is back") { Self.background(in: scene) == .dark }
    }

    private static func background(in scene: UIWindowScene) -> ColorScheme? {
        SceneStatusBar.for(scene).requests.background
    }

    /// Drags `navigation`'s top screen halfway off and holds it there.
    private func drag(_ swipe: SwipeBack, in navigation: UINavigationController) async throws {
        navigation.delegate = swipe
        navigation.popViewController(animated: true)
        try await wait("the swipe starts") { navigation.transitionCoordinator?.isInteractive == true }
        swipe.update(0.5)
        try await Task.sleep(for: .milliseconds(100))
    }

    private func show(_ view: some View) throws -> UIWindowScene {
        try show(UIHostingController(rootView: view))
    }

    private func show(_ controller: UIViewController) throws -> UIWindowScene {
        let scene = try XCTUnwrap(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        )
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.isHidden = false
        self.window = window
        return scene
    }

    /// Looks again every hundredth of a second, well inside a transition.
    private func wait(
        _ what: String, file: StaticString = #filePath, line: UInt = #line, until isTrue: () -> Bool
    ) async throws {
        let end = Date().addingTimeInterval(5)
        while !isTrue() {
            guard Date() < end else { return XCTFail("Timed out waiting until \(what)", file: file, line: line) }
            try await Task.sleep(for: .milliseconds(10))
        }
    }
}

/// A swipe back that the test moves itself.
private final class SwipeBack: UIPercentDrivenInteractiveTransition, UINavigationControllerDelegate,
    UIViewControllerAnimatedTransitioning {
    func navigationController(
        _ navigationController: UINavigationController,
        animationControllerFor operation: UINavigationController.Operation,
        from fromVC: UIViewController, to toVC: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? { self }

    func navigationController(
        _ navigationController: UINavigationController,
        interactionControllerFor animationController: UIViewControllerAnimatedTransitioning
    ) -> UIViewControllerInteractiveTransitioning? { self }

    func transitionDuration(using context: UIViewControllerContextTransitioning?) -> TimeInterval { 2 }

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        guard let from = context.view(forKey: .from), let to = context.view(forKey: .to) else {
            return context.completeTransition(false)
        }
        context.containerView.insertSubview(to, belowSubview: from)
        UIView.animate(withDuration: transitionDuration(using: context), delay: 0, options: .curveLinear) {
            from.transform = CGAffineTransform(translationX: from.bounds.width, y: 0)
        } completion: { _ in
            from.transform = .identity
            context.completeTransition(!context.transitionWasCancelled)
        }
    }
}

@MainActor @Observable
private final class Screens {
    var tab = 0
    var path: [Int] = []
    var isCovered = false
    /// The view of the screen that asks for a status bar.
    @ObservationIgnored weak var asking: UIView?
}

/// A screen that asks for a status bar on dark.
private struct Asking: View {
    let screens: Screens

    var body: some View {
        Color.black
            .background { Probe(screens: screens) }
            .statusBar(on: .dark)
    }

    private struct Probe: UIViewRepresentable {
        let screens: Screens

        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            screens.asking = view
            return view
        }

        func updateUIView(_ view: UIView, context: Context) {}
    }
}

private struct Tabs: View {
    @Bindable var screens: Screens

    var body: some View {
        TabView(selection: $screens.tab) {
            Asking(screens: screens).tabItem { Text(verbatim: "0") }.tag(0)
            Color.gray.tabItem { Text(verbatim: "1") }.tag(1)
        }
    }
}

private struct Stack: View {
    @Bindable var screens: Screens

    var body: some View {
        NavigationStack(path: $screens.path) {
            Asking(screens: screens)
                .navigationDestination(for: Int.self) { _ in Color.gray }
        }
    }
}

private struct Covered: View {
    @Bindable var screens: Screens

    var body: some View {
        Asking(screens: screens)
            .fullScreenCover(isPresented: $screens.isCovered) {
                Color.white.statusBar(on: .light)
            }
    }
}
