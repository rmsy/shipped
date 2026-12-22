// SceneLauncher.swift
// Debug builds only: open one screen alone on a fixture, the whole app on a
// fixture, or the list of every scene. Debug-only, so its text is not
// localised.
#if DEBUG
import SwiftUI
import SharedKit

/// `-scene <name> [-fixture <name>]`.
struct SceneLauncher: View {
    let scene: String
    let fixture: String?

    var body: some View {
        if let resolved = Self.resolve(scene: scene, fixture: fixture) {
            SceneHost(entry: resolved.entry, fixture: resolved.fixture)
        } else {
            LaunchProblem(message: "No scene “\(scene)” with fixture “\(fixture ?? "(its first)")”.")
        }
    }

    /// The registered scene and the fixture named, or the scene's first.
    static func resolve(scene: String, fixture: String?) -> (entry: SceneEntry, fixture: Fixture)? {
        guard let entry = SceneRegistry.entry(named: scene) else { return nil }
        guard let fixture else { return entry.fixtures.first.map { (entry, $0) } }
        return Fixture(rawValue: fixture).map { (entry, $0) }
    }
}

/// One scene on one fixture, marked for UI tests.
struct SceneHost: View {
    let entry: SceneEntry
    let fixture: Fixture

    var body: some View {
        FixtureHost(fixture, inNavigationStack: entry.inNavigationStack) {
            entry.make().testMarker("scene.\(entry.name)")
        }
    }
}

/// Any view on a fixture, with the model, router and flags a screen
/// expects, and nothing from the network: Remote Config holds only what
/// `-remoteFlag` launch arguments set. Previews use it through
/// `.onFixture(_:)`. It follows the fixture's changes while it shows, as
/// `RootView` does, so "Simulate commit" works on a lone screen.
struct FixtureHost<Content: View>: View {
    let inNavigationStack: Bool
    let content: Content
    @State private var model: AppModel
    @State private var router = Router()
    @State private var flags = RemoteFlags.fixed(LaunchOptions.remoteFlags)

    init(_ fixture: Fixture, inNavigationStack: Bool = true, @ViewBuilder content: () -> Content) {
        self.inNavigationStack = inNavigationStack
        self.content = content()
        _model = State(initialValue: AppModel(source: FakeStore(fixture)))
    }

    var body: some View {
        Group {
            if inNavigationStack {
                RouteStack(path: router.path(for: router.tab)) { content }
            } else {
                content
            }
        }
        .routePresentations(router)
        .environment(model)
        .environment(router)
        .environment(flags)
        .task { await model.watchChanges() }
    }
}

extension View {
    /// Shows this view on a fixture, in a navigation stack, as the scene
    /// launcher would: `#Preview { TodayScreen().onFixture(.threeOfFive) }`,
    /// inside `#if DEBUG`.
    func onFixture(_ fixture: Fixture, inNavigationStack: Bool = true) -> some View {
        FixtureHost(fixture, inNavigationStack: inNavigationStack) { self }
    }
}

/// `-fixture <name>`: the whole app on a fixture.
struct FixtureRoot: View {
    let fixture: String

    var body: some View {
        if let fixture = Fixture(rawValue: fixture) {
            FixtureApp(fixture: fixture)
        } else {
            LaunchProblem(message: "No fixture named “\(fixture)”.")
        }
    }
}

/// `RootView` on a fixture, set up as the live app sets it up. Not in a
/// `FixtureHost`: `RootView` keeps its own router and follows changes
/// itself, and a second watcher would run a second clock.
private struct FixtureApp: View {
    @State private var model: AppModel
    @State private var flags = RemoteFlags.fixed(LaunchOptions.remoteFlags)

    init(fixture: Fixture) {
        _model = State(initialValue: AppModel(source: FakeStore(fixture)))
    }

    var body: some View {
        RootView()
            .environment(model)
            .environment(flags)
    }
}

/// `-scenes`: every scene and its fixtures. Tap one to open it. The
/// accessibility audit (`ShippedUITests/Accessibility/`) reads the list of
/// scenes from it.
struct SceneList: View {
    @State private var open: Opened?

    private struct Opened: Identifiable {
        let entry: SceneEntry
        let fixture: Fixture
        var id: String { "\(entry.name)/\(fixture.rawValue)" }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(verbatim: "\(SceneRegistry.manifest.count) scenes and fixtures")
                        // Every "scene/fixture" pair, for the accessibility audit.
                        .accessibilityIdentifier("scenes.manifest")
                        .accessibilityValue(Text(verbatim: SceneRegistry.manifest.joined(separator: " ")))
                    // Which Worker and GitHub App this build talks to.
                    LabeledContent {
                        Text(verbatim: BackendEnvironment.current.workerURL.host() ?? "")
                    } label: {
                        Text(verbatim: "Backend: \(BackendEnvironment.current.rawValue)")
                    }
                    .accessibilityIdentifier("scenes.backend")
                }
                ForEach(SceneRegistry.all) { entry in
                    Section {
                        ForEach(entry.fixtures, id: \.self) { fixture in
                            Button {
                                open = Opened(entry: entry, fixture: fixture)
                            } label: {
                                Text(verbatim: fixture.rawValue)
                            }
                        }
                    } header: {
                        Text(verbatim: "\(entry.name) (#\(entry.ticket))")
                    }
                }
            }
            .navigationTitle(Text(verbatim: "Scenes"))
        }
        .fullScreenCover(item: $open) { opened in
            SceneHost(entry: opened.entry, fixture: opened.fixture)
                .overlay(alignment: .bottomTrailing) {
                    Button {
                        open = nil
                    } label: {
                        Text(verbatim: "Close scene")
                    }
                    .buttonStyle(.borderedProminent)
                    .padding()
                }
        }
    }
}

private struct LaunchProblem: View {
    let message: String

    var body: some View {
        Text(verbatim: message)
            .padding()
            .accessibilityIdentifier("launch-problem")
    }
}
#endif
