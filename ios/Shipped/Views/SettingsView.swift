import SwiftUI
import SharedKit

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState

    @State private var resetMinutes: Int = 4 * 60
    @State private var confirmingSignOut = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Hour", selection: resetHour) {
                        ForEach(0..<24, id: \.self) { h in
                            Text(String(format: "%02d:00", h)).tag(h)
                        }
                    }
                } header: {
                    Text("Daily reset")
                } footer: {
                    Text("Counters zero at this local time each day.")
                }

                Section("Appearance") {
                    Picker("Palette", selection: paletteBinding) {
                        Text("Green").tag(PaletteKind.green)
                        Text("Blue").tag(PaletteKind.blue)
                        Text("Sunset").tag(PaletteKind.sunset)
                    }
                    .pickerStyle(.segmented)

                    Picker("Appearance", selection: appearanceBinding) {
                        Text("Auto").tag(AppearanceMode.auto)
                        Text("Light").tag(AppearanceMode.light)
                        Text("Dark").tag(AppearanceMode.dark)
                    }
                    .pickerStyle(.segmented)
                }

                Section("Account") {
                    if let login = appState.userLogin {
                        LabeledContent("Signed in as", value: "@\(login)")
                    }
                    Button("Sign out", role: .destructive) {
                        confirmingSignOut = true
                    }
                }

                Section("Build") {
                    LabeledContent("Version", value: versionString)
                    Button {
                        NotificationCenter.default.post(name: .replaySplash, object: nil)
                    } label: {
                        Label("Replay launch animation", systemImage: "play.circle")
                    }
                }
            }
            .navigationTitle("Settings")
        }
        .onAppear {
            resetMinutes = appState.storage.resetTimeOfDayMinutes
        }
        .onChange(of: resetMinutes) { newValue in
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

    private var resetHour: Binding<Int> {
        Binding(get: { resetMinutes / 60 },
                set: { resetMinutes = $0 * 60 })
    }

    private var paletteBinding: Binding<PaletteKind> {
        Binding(
            get: { appState.preferences.palette },
            set: {
                var p = appState.preferences
                p.palette = $0
                appState.setPreferences(p)
            }
        )
    }

    private var appearanceBinding: Binding<AppearanceMode> {
        Binding(
            get: { appState.preferences.appearance },
            set: {
                var p = appState.preferences
                p.appearance = $0
                appState.setPreferences(p)
            }
        )
    }

    private var versionString: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    @MainActor
    private func performSignOut() async {
        if let token = appState.storage.apnsToken {
            try? await BackendClient(authorizer: appState.authorizer).unregisterDevice(apnsToken: token)
        }
        appState.signOut()
    }
}
