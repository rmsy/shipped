// RouteScreen.swift
import SwiftUI

/// The screen for each route. Each screen's type lives in its feature
/// folder; a screen ticket fills it in and never edits this file.
struct RouteScreen: View {
    let route: Route

    var body: some View {
        switch route {
        case .recap: RecapScreen()
        case .streakEnded: StreakEndedScreen()
        case .afterTheGoal: AfterTheGoalScreen()
        case .share(let subject): ShareScreen(subject: subject)
        case .settings: SettingsScreen()
        case .settingsPage(let page): SettingsPageScreen(page: page)
        case .accounts: AccountsScreen()
        case .whatCounts: WhatCountsScreen()
        case .notifications: NotificationSettingsScreen()
        case .emergencyPass: EmergencyPassScreen()
        case .subscription: SubscriptionScreen()
        case .paywall: PaywallScreen()
        case .help: HelpScreen()
        case .problem(let problem): ProblemScreen(problem: problem)
        }
    }
}

/// A navigation stack whose pushed routes open their screens.
struct RouteStack<Root: View>: View {
    let path: Binding<[Route]>
    let root: Root

    init(path: Binding<[Route]>, @ViewBuilder root: () -> Root) {
        self.path = path
        self.root = root()
    }

    var body: some View {
        NavigationStack(path: path) {
            root.navigationDestination(for: Route.self) { RouteScreen(route: $0) }
        }
    }
}

/// Presents the router's route at `level` over this view, in a stack of its
/// own so it can push, with the next level presented over that in turn.
struct RoutePresentations: ViewModifier {
    let router: Router
    let level: Int

    func body(content: Content) -> some View {
        content
            .sheet(item: router.presented(at: level, as: .sheet)) { route in
                layer(route)
            }
            .fullScreenCover(item: router.presented(at: level, as: .fullScreen)) { route in
                layer(route)
            }
    }

    private func layer(_ route: Route) -> some View {
        RouteStack(path: router.path(at: level)) { RouteScreen(route: route) }
            .routePresentations(router, level: level + 1)
    }
}

extension View {
    /// Presents `router`'s routes over this view.
    func routePresentations(_ router: Router, level: Int = 0) -> some View {
        modifier(RoutePresentations(router: router, level: level))
    }

    /// Marks a root or a scene for UI tests: one container element with
    /// this identifier, its children still reachable inside.
    func testMarker(_ identifier: String) -> some View {
        accessibilityElement(children: .contain).accessibilityIdentifier(identifier)
    }
}
