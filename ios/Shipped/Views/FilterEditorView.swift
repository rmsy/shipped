import SwiftUI
import SharedKit

struct FilterEditorView: View {
    @EnvironmentObject private var appState: AppState

    @State private var draft: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Scope", selection: scopeBinding) {
                        Text("All repos").tag(DefaultScope.all)
                        Text("Public only").tag(DefaultScope.publicOnly)
                        Text("Manual").tag(DefaultScope.none)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Default scope")
                } footer: {
                    Text(footerForScope(appState.filterV2.defaultScope))
                }

                Section {
                    HStack {
                        TextField("owner/name", text: $draft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit(addRepo)
                        Button("Add", action: addRepo)
                            .disabled(!isDraftValid)
                    }

                    ForEach(appState.filterV2.repos, id: \.name) { rule in
                        repoRow(rule: rule)
                    }
                } header: {
                    Text("Repos")
                } footer: {
                    Text("Listed repos override the default above.")
                }
            }
            .navigationTitle("Filters")
        }
    }

    // MARK: - Bindings

    private var scopeBinding: Binding<DefaultScope> {
        Binding(
            get: { appState.filterV2.defaultScope },
            set: { newValue in
                var f = appState.filterV2
                f.defaultScope = newValue
                appState.setFilterV2(f)
            }
        )
    }

    private func stateBinding(for rule: RepoRule) -> Binding<RepoState> {
        Binding(
            get: { rule.state },
            set: { newValue in
                var f = appState.filterV2
                if let idx = f.repos.firstIndex(where: { $0.name == rule.name }) {
                    f.repos[idx].state = newValue
                    appState.setFilterV2(f)
                }
            }
        )
    }

    // MARK: - Rows

    private func repoRow(rule: RepoRule) -> some View {
        HStack {
            Text(rule.name)
                .font(.body.monospaced())
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Picker("State", selection: stateBinding(for: rule)) {
                Text("count").tag(RepoState.count)
                Text("ignore").tag(RepoState.ignore)
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .labelsHidden()
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                remove(rule: rule)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }

    // MARK: - Actions

    private var isDraftValid: Bool {
        let trimmed = draft.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && trimmed.contains("/")
    }

    private func addRepo() {
        let trimmed = draft.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, trimmed.contains("/") else { return }
        var f = appState.filterV2
        guard !f.repos.contains(where: { $0.name == trimmed }) else {
            draft = ""
            return
        }
        f.repos.append(RepoRule(name: trimmed, state: .count))
        appState.setFilterV2(f)
        draft = ""
    }

    private func remove(rule: RepoRule) {
        var f = appState.filterV2
        f.repos.removeAll { $0.name == rule.name }
        appState.setFilterV2(f)
    }

    private func footerForScope(_ scope: DefaultScope) -> String {
        switch scope {
        case .all:
            return "Counts commits from every repo. Ignore specific ones below."
        case .publicOnly:
            return "Counts commits from public repos only. Private repos are ignored unless listed below."
        case .none:
            return "Counts nothing by default. Only repos you mark “count” below will count."
        }
    }
}
