// SettingsView.swift
import SwiftUI
import SharedKit

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var resetMinutes: Int = 4 * 60
    @State private var confirmingSignOut = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Daily reset") {
                    Picker("Hour", selection: $resetHour) {
                        ForEach(0..<24, id: \.self) { h in
                            Text(String(format: "%02d:00", h)).tag(h)
                        }
                    }
                    Text("Counters zero at this local time each day.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Account") {
                    if let login = appState.userLogin {
                        Text("Signed in as @\(login)")
                    }
                    Button("Sign out", role: .destructive) {
                        confirmingSignOut = true
                    }
                }

                Section("Build") {
                    HStack {
                        Text("Bundle")
                        Spacer()
                        Text(Bundle.main.bundleIdentifier ?? "?")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Settings")
            .onAppear {
                resetMinutes = appState.storage.resetTimeOfDayMinutes
            }
            .onChange(of: resetMinutes) { _, newValue in
                appState.storage.resetTimeOfDayMinutes = newValue
                DeviceActivityScheduler.rescheduleDailyInterval(minutesAfterLocalMidnight: newValue)
            }
            .confirmationDialog("Sign out of Shipped?",
                                isPresented: $confirmingSignOut,
                                titleVisibility: .visible) {
                Button("Sign out", role: .destructive) {
                    Task { await performSignOut() }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private var resetHour: Binding<Int> {
        Binding(get: { resetMinutes / 60 },
                set: { resetMinutes = $0 * 60 })
    }

    @MainActor
    private func performSignOut() async {
        if let token = appState.storage.apnsToken {
            try? await BackendClient().unregisterDevice(apnsToken: token)
        }
        appState.signOut()
    }
}
