// RootView.swift
import SwiftUI
import SharedKit

struct RootView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        if appState.isSignedIn, appState.userLogin != nil {
            MainTabView()
        } else {
            SignInView()
        }
    }
}

struct MainTabView: View {
    var body: some View {
        TabView {
            DashboardView()
                .tabItem { Label("Today", systemImage: "target") }
            GoalEditorView()
                .tabItem { Label("Goal", systemImage: "flag") }
            FilterEditorView()
                .tabItem { Label("Filters", systemImage: "line.3.horizontal.decrease.circle") }
            AppPickerView()
                .tabItem { Label("Apps", systemImage: "square.grid.2x2") }
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
    }
}
