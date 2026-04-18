// ShippedApp.swift
import SwiftUI

@main
struct ShippedApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appDelegate.appState)
        }
    }
}
