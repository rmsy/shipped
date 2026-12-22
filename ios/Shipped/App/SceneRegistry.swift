// SceneRegistry.swift
// Debug builds only. Every screen the scene launcher can open alone, with
// the fixtures it is tested on: SceneRenderTests renders each scene on each
// of its fixtures. Each feature keeps its scenes in a
// `SceneSet+<Feature>.swift` in its own folder, and a screen ticket adds or
// changes them there, never here. A new feature adds its one line to `sets`.
#if DEBUG
import SwiftUI

enum SceneRegistry {
    /// One line per feature, in alphabetical order.
    @MainActor static let sets: [SceneSet] = [
        .accounts,
        .cards,
        .designSystem,
        .emergencyPass,
        .filters,
        .help,
        .history,
        .motivation,
        .notifications,
        .onboarding,
        .paywall,
        .problems,
        .recap,
        .secondDevice,
        .settings,
        .share,
        .shell,
        .subscription,
        .today,
        .you,
    ]

    /// Every scene, each on its own fixtures and then on those other features
    /// add to it.
    @MainActor static let all: [SceneEntry] = sets.flatMap(\.scenes).map { entry in
        entry.adding(fixtures: sets.flatMap { $0.alsoOn[entry.name] ?? [] })
    }

    @MainActor static func entry(named name: String) -> SceneEntry? {
        all.first { $0.name == name }
    }

    /// Every scene and fixture pair, as "scene/fixture".
    @MainActor static var manifest: [String] {
        all.flatMap { entry in entry.fixtures.map { "\(entry.name)/\($0.rawValue)" } }
    }
}

/// One screen the launcher can open.
struct SceneEntry: Identifiable {
    let name: String
    /// The ticket that builds the screen.
    let ticket: Int
    /// The fixtures it is rendered on in tests; the first is the default.
    private(set) var fixtures: [Fixture]
    /// Whether it opens as the root of a navigation stack, as a tab or a
    /// pushed screen does. A flow with a stack of its own doesn't.
    let inNavigationStack: Bool
    let make: @MainActor () -> AnyView

    var id: String { name }

    init<Content: View>(_ name: String, ticket: Int, fixtures: [Fixture], inNavigationStack: Bool = true,
                        @ViewBuilder _ make: @escaping @MainActor () -> Content) {
        self.name = name
        self.ticket = ticket
        self.fixtures = fixtures
        self.inNavigationStack = inNavigationStack
        self.make = { AnyView(make()) }
    }

    /// The same scene, on these fixtures too.
    func adding(fixtures more: [Fixture]) -> SceneEntry {
        var entry = self
        entry.fixtures += more
        return entry
    }
}

/// One feature's scenes, and the fixtures of its own that it adds to another
/// feature's scene: a card puts Today on the fixture that shows it.
struct SceneSet {
    let scenes: [SceneEntry]
    /// By the other scene's name. They come after the scene's own fixtures,
    /// in the order of `SceneRegistry.sets`.
    var alsoOn: [String: [Fixture]] = [:]
}
#endif
