// FilterEditorView.swift
import SwiftUI
import SharedKit

struct FilterEditorView: View {
    @EnvironmentObject private var appState: AppState
    @State private var newOrg: String = ""
    @State private var newRepo: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Included orgs (empty = all)") {
                    ForEach(Array(appState.filter.includeOrgs).sorted(), id: \.self) { org in
                        HStack {
                            Text(org)
                            Spacer()
                            Button(role: .destructive) {
                                var f = appState.filter
                                f.includeOrgs.remove(org)
                                appState.setFilter(f)
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                        }
                    }
                    HStack {
                        TextField("org-login", text: $newOrg)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Add") {
                            guard !newOrg.isEmpty else { return }
                            var f = appState.filter
                            f.includeOrgs.insert(newOrg)
                            appState.setFilter(f)
                            newOrg = ""
                        }
                    }
                }

                Section("Excluded orgs") {
                    ForEach(Array(appState.filter.excludeOrgs).sorted(), id: \.self) { org in
                        HStack {
                            Text(org)
                            Spacer()
                            Button(role: .destructive) {
                                var f = appState.filter
                                f.excludeOrgs.remove(org)
                                appState.setFilter(f)
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                        }
                    }
                }

                Section("Included repos (empty = all)") {
                    ForEach(Array(appState.filter.includeRepos).sorted(), id: \.self) { repo in
                        Text(repo)
                    }
                    HStack {
                        TextField("owner/name", text: $newRepo)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Add") {
                            guard newRepo.contains("/") else { return }
                            var f = appState.filter
                            f.includeRepos.insert(newRepo)
                            appState.setFilter(f)
                            newRepo = ""
                        }
                    }
                }

                Section("Excluded repos") {
                    ForEach(Array(appState.filter.excludeRepos).sorted(), id: \.self) { repo in
                        Text(repo)
                    }
                }
            }
            .navigationTitle("Filters")
        }
    }
}
