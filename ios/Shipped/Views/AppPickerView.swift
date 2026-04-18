// AppPickerView.swift
import SwiftUI
import FamilyControls
import SharedKit

struct AppPickerView: View {
    @EnvironmentObject private var appState: AppState
    @State private var showingPicker = false
    @State private var selection = FamilyActivitySelection()
    @State private var authError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Shielded apps") {
                    Text("Currently shielding \(selection.applicationTokens.count) apps and \(selection.categoryTokens.count) categories.")
                    Button("Choose apps…") {
                        Task { await requestAuthAndPresent() }
                    }
                }
                if let err = authError {
                    Section {
                        Text(err).foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Apps")
            .familyActivityPicker(isPresented: $showingPicker, selection: $selection)
            .onAppear(perform: loadSelection)
            .onChange(of: selection) { newValue in
                persist(newValue)
            }
        }
    }

    @MainActor
    private func requestAuthAndPresent() async {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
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
        // Single choke-point — mutator both persists the selection and calls
        // ShieldController.sync, so if the goal is met the shield stays
        // cleared even though the user just re-picked apps.
        appState.mutator.setShieldedAppsSelection(data)
    }
}
