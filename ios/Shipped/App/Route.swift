// Route.swift
import SwiftUI
import SharedKit

/// The three tabs, in order.
enum AppTab: String, CaseIterable, Hashable, Sendable {
    case today, history, you

    var title: Text {
        switch self {
        case .today: return Text("Today", tableName: "App", comment: "Tab: today's progress.")
        case .history: return Text("History", tableName: "App", comment: "Tab: past days.")
        case .you: return Text("You", tableName: "App", comment: "Tab: streaks, totals, Share and Settings.")
        }
    }

    var systemImage: String {
        switch self {
        case .today: return "flame"
        case .history: return "square.grid.3x3"
        case .you: return "person.crop.circle"
        }
    }
}

/// Every screen that is pushed or presented, rather than a tab or a flow.
/// A screen opens another with `router.show(_:)`; each route knows how it
/// is presented, and `RouteScreen` knows its view.
enum Route: Hashable, Identifiable, Sendable {
    case recap
    /// A streak ended and the user hasn't seen it yet (#112).
    case streakEnded
    case afterTheGoal
    case share(ShareSubject)
    case settings
    case settingsPage(SettingsPage)
    case accounts
    /// Repos, orgs, branches and co-authored commits (#119). Its own pages
    /// are pushed inside its feature.
    case whatCounts
    case notifications
    case emergencyPass
    case subscription
    case paywall
    case help
    case problem(Problem)

    enum Presentation: Sendable {
        case push, sheet, fullScreen
    }

    var presentation: Presentation {
        switch self {
        case .recap, .afterTheGoal, .streakEnded, .paywall, .problem: return .fullScreen
        case .share: return .sheet
        case .settings, .settingsPage, .accounts, .whatCounts, .notifications,
             .emergencyPass, .subscription, .help:
            return .push
        }
    }

    var id: Self { self }
}

/// What Share makes art for (#114).
enum ShareSubject: Hashable, Sendable {
    case streak
    case day(DayKey)
    case year(Int)
}

/// Settings' own pages (#118). The others have routes of their own.
enum SettingsPage: String, CaseIterable, Hashable, Sendable {
    case goal, days, dayEnd, lockedApps
}

/// Where the shell keeps navigation. Screens read it from the environment
/// and call `show(_:)` and `dismiss()`; they never present a route
/// themselves. Presented routes stack, so Share can open over the recap; a
/// pushed route goes onto whatever is on top.
@MainActor
@Observable
final class Router {
    /// A presented route and what was pushed inside it.
    struct Layer: Equatable {
        let route: Route
        var path: [Route] = []
    }

    var tab: AppTab
    var paths: [AppTab: [Route]] = [:]
    /// Presented routes, bottom first.
    private(set) var layers: [Layer] = []

    init(tab: AppTab = .today) {
        self.tab = tab
    }

    func show(_ route: Route) {
        switch route.presentation {
        case .sheet, .fullScreen:
            layers.append(Layer(route: route))
        case .push:
            if layers.isEmpty {
                paths[tab, default: []].append(route)
            } else {
                layers[layers.count - 1].path.append(route)
            }
        }
    }

    /// Goes back one pushed screen, or closes the presented one on top.
    func dismiss() {
        if let top = layers.indices.last {
            if layers[top].path.isEmpty { layers.removeLast() } else { layers[top].path.removeLast() }
        } else if paths[tab]?.isEmpty == false {
            paths[tab]?.removeLast()
        }
    }

    /// Closes every presented route, and what was pushed in them, and shows
    /// `tab` at its root.
    func reset(to tab: AppTab) {
        layers = []
        paths[tab] = []
        self.tab = tab
    }

    func path(for tab: AppTab) -> Binding<[Route]> {
        Binding(get: { self.paths[tab] ?? [] }, set: { self.paths[tab] = $0 })
    }

    /// The route presented at `level` the given way, if any. Setting `nil`
    /// (a swipe down) closes it and everything over it.
    func presented(at level: Int, as presentation: Route.Presentation) -> Binding<Route?> {
        Binding(
            get: {
                guard self.layers.indices.contains(level) else { return nil }
                let route = self.layers[level].route
                return route.presentation == presentation ? route : nil
            },
            set: { route in
                if route == nil, self.layers.count > level { self.layers.removeSubrange(level...) }
            }
        )
    }

    /// What was pushed inside the route presented at `level`.
    func path(at level: Int) -> Binding<[Route]> {
        Binding(
            get: { self.layers.indices.contains(level) ? self.layers[level].path : [] },
            set: { if self.layers.indices.contains(level) { self.layers[level].path = $0 } }
        )
    }
}

extension AppTab {
    /// The tab a widget's link opens (`WidgetLink`), or `nil` for a link
    /// Shipped doesn't know. Case and anything after the host are ignored.
    init?(link url: URL) {
        func matches(_ link: URL?) -> Bool {
            guard let link, let host = url.host()?.lowercased() else { return false }
            return link.scheme?.lowercased() == url.scheme?.lowercased() && link.host()?.lowercased() == host
        }
        if matches(WidgetLink.today) {
            self = .today
        } else if matches(WidgetLink.history) {
            self = .history
        } else {
            return nil
        }
    }
}

extension Router {
    /// Opens the tab a widget's `url` names, at its root, closing everything
    /// presented over the tabs, but only while the tabs show: onboarding,
    /// the second-device flow and whatever shows `inPlaceOfTabs` stay as
    /// they are.
    ///
    /// The recap and "Streak ended" play by themselves once, often in the
    /// same moment the tap brings Shipped forward; closing them would lose
    /// them for the day. So either stays, with the tab changed under it,
    /// and only what was opened over it closes.
    func open(_ url: URL, screen: FirstScreen, inPlaceOfTabs: InPlaceOfTabs?) {
        guard screen == .tabs, inPlaceOfTabs == nil, let linked = AppTab(link: url) else { return }
        let playing = layers.prefix(1).filter { Self.playOnce.contains($0.route) }
        reset(to: linked)
        layers = playing
    }

    private static let playOnce: Set<Route> = [.recap, .streakEnded]
}
