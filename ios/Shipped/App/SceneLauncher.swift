// SceneLauncher.swift
// Debug builds only: open one screen alone on a fixture, the whole app on a
// fixture, or the list of every scene. Debug-only, so its text is not
// localised.
#if DEBUG
import SwiftUI

/// `-scene <name> [-fixture <name>]`.
struct SceneLauncher: View {
    let scene: String
    let fixture: String?

    var body: some View {
        if let entry = SceneRegistry.entry(named: scene) {
            if let fixture = resolvedFixture(for: entry) {
                SceneHost(entry: entry, fixture: fixture)
            } else {
                LaunchProblem(message: "No fixture “\(self.fixture ?? "")” for “\(scene)”.")
            }
        } else {
            LaunchProblem(message: "No scene named “\(scene)”.")
        }
    }

    /// The fixture named, or the scene's first.
    private func resolvedFixture(for entry: SceneEntry) -> Fixture? {
        guard let fixture else { return entry.fixtures.first }
        return Fixture(rawValue: fixture)
    }
}

/// One scene on one fixture, marked for the UI test.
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
/// expects, and nothing from the network. Previews use it through
/// `.onFixture(_:)`.
struct FixtureHost<Content: View>: View {
    let inNavigationStack: Bool
    let content: Content
    @State private var model: AppModel
    @State private var router = Router()
    @State private var flags = RemoteFlags.fixed()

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
            FixtureHost(fixture, inNavigationStack: false) { RootView() }
        } else {
            LaunchProblem(message: "No fixture named “\(fixture)”.")
        }
    }
}

/// `-scenes`: every scene and its fixtures. Tap one to open it.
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
                    // The UI test reads every scene and fixture from here.
                    Text(verbatim: "\(SceneRegistry.all.count) scenes")
                        .accessibilityIdentifier("scene-manifest")
                        .accessibilityLabel(Text(verbatim: SceneRegistry.manifest.joined(separator: ",")))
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
