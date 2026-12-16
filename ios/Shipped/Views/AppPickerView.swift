import SwiftUI
import FamilyControls
import ManagedSettings
import SharedKit

struct AppPickerView: View {
    @EnvironmentObject private var appState: AppState

    @State private var showingPicker = false
    @State private var selection = FamilyActivitySelection()
    @State private var authError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Shielding")
                        Spacer()
                        Text("\(selection.applicationTokens.count) apps · \(selection.categoryTokens.count) categories")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    ForEach(Array(selection.applicationTokens), id: \.self) { token in
                        Label(token)
                    }
                    Button {
                        Task { await requestAuthAndPresent() }
                    } label: {
                        Label("Choose apps…", systemImage: "plus")
                    }
                } header: {
                    Text("Shielded apps")
                }

                if let err = authError {
                    Section {
                        Text(err).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Apps")
        }
        .familyActivityPicker(isPresented: $showingPicker, selection: $selection)
        .onAppear(perform: loadSelection)
        .onChange(of: selection) { newValue in persist(newValue) }
    }

    @MainActor
    private func requestAuthAndPresent() async {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            DeviceActivityScheduler.rescheduleDailyInterval(
                minutesAfterLocalMidnight: appState.storage.resetTimeOfDayMinutes
            )
            showingPicker = true
        } catch {
            authError = String(describing: error)
        }
    }

    private func loadSelection() {
        guard let data = appState.storage.shieldedAppsSelection else { return }
        if let decoded = try? JSONDecoder().decode(FamilyActivitySelection.self, from: data) {
            selection = decoded
        }
    }

    private func persist(_ sel: FamilyActivitySelection) {
        guard let data = try? JSONEncoder().encode(sel) else { return }
        appState.storage.shieldedAppsSelection = data
        _ = try? LockEnforcer.run(.settingsChanged)
    }
}
