// ChooseAppsStep.swift
import FamilyControls
import SwiftUI
import SharedKit

/// Step 10, Choose apps: Apple's picker for apps, categories and websites.
/// What is picked is saved on this device only, and the step finishes.
/// Closing the picker with nothing picked says nothing will lock, and
/// going on without apps takes a second tap.
/// Nothing locks here either way; the lock first runs after the paywall.
///
/// Reusable outside onboarding (#106): it finishes through
/// `\.onboarding`, which a caller can set.
struct ChooseAppsStep: View {
    @Environment(AppModel.self) private var model
    @Environment(\.onboarding) private var onboarding
    @Environment(\.onboardingSurface) private var surface

    @State private var picking = false
    @State private var selection = FamilyActivitySelection()
    /// The picker closed with nothing picked: the step asks whether to go
    /// on with nothing to lock.
    @State private var pickedNothing = false

    var body: some View {
        SetupPage(
            title: title,
            shape: .symbol(.apps),
            artLabel: Text("App icons", tableName: "OnboardingSetup",
                           comment: "Choose apps step: VoiceOver's name for the picture of app icons in dots."),
            info: info
        ) {
            Button { picking = true } label: {
                Text("Choose apps", tableName: "OnboardingSetup",
                     comment: "Choose apps step: the button that opens Apple's app picker.")
            }
            .buttonStyle(surface.buttonStyle)
            .accessibilityIdentifier("onboarding.continue")
            if pickedNothing {
                Button { lockNothing() } label: {
                    Text("Continue without apps", tableName: "OnboardingSetup",
                         comment: "Choose apps step, after nothing was picked: goes on with nothing to lock.")
                }
                .buttonStyle(.shippedSecondary)
                .accessibilityIdentifier("setup.lockNothing")
            } else if keepsEarlierPicks {
                Button { onboarding.finish() } label: {
                    Text("Keep these apps", tableName: "OnboardingSetup",
                         comment: "Choose apps step, back on it with apps already picked: goes on with them.")
                }
                .buttonStyle(.shippedSecondary)
                .accessibilityIdentifier("setup.keepApps")
            }
        }
        .appPicker(isPresented: $picking, selection: $selection, system: model.setupSystem) { picks in
            picked(picks)
        }
        .onAppear { selection = AppPicks.selection(from: model.device?.appSelection) }
    }

    /// Back on the step with apps picked before: they can be kept as they
    /// are.
    private var keepsEarlierPicks: Bool {
        AppPicks.hasPicks(model.device?.appSelection)
    }

    private var title: Text {
        pickedNothing
            ? Text("Nothing will lock.", tableName: "OnboardingSetup",
                   comment: "Choose apps step's headline after the picker closed with nothing picked.")
            : Text("Which apps should lock?", tableName: "OnboardingSetup",
                   comment: "Choose apps step's headline.")
    }

    private var info: Text {
        pickedNothing
            ? Text("You can choose apps later in Settings.", tableName: "OnboardingSetup",
                   comment: "Choose apps step, after nothing was picked: the line under the apps.")
            : Text("They’ll open after \(model.goal) commits.", tableName: "OnboardingSetup",
                   comment: "Choose apps step: the line under the apps, with the daily goal, as 'They’ll open after 5 commits.'")
    }

    private func picked(_ picks: AppPicks) {
        if picks.isEmpty {
            withShippedAnimation(Motion.fade) { pickedNothing = true }
        } else {
            save(picks)
        }
    }

    private func lockNothing() {
        guard let nothing = AppPicks.nothing else { return }
        save(nothing)
    }

    /// Saves the picks and goes on. If they can't be saved, the step stays
    /// and the picker can be opened again.
    private func save(_ picks: AppPicks) {
        guard (try? model.updateDevice { $0.appSelection = picks.data }) != nil else { return }
        onboarding.finish()
    }
}

extension View {
    /// Apple's picker for apps, categories and websites, or with the fake
    /// system a stand-in. `done` gets what was picked each time it closes.
    func appPicker(isPresented: Binding<Bool>, selection: Binding<FamilyActivitySelection>, system: SetupSystem,
                   done: @escaping (AppPicks) -> Void) -> some View {
        #if DEBUG
        let fake = system is FakeSetupSystem
        #else
        let fake = false
        #endif
        return modifier(AppPickerModifier(isPresented: isPresented, selection: selection, fake: fake, done: done))
    }
}

private struct AppPickerModifier: ViewModifier {
    @Binding var isPresented: Bool
    @Binding var selection: FamilyActivitySelection
    let fake: Bool
    let done: (AppPicks) -> Void
    /// The selection when the picker opened.
    @State private var opened: FamilyActivitySelection?

    @ViewBuilder func body(content: Content) -> some View {
        #if DEBUG
        if fake {
            content.sheet(isPresented: $isPresented) {
                FakeAppPicker { picks in
                    isPresented = false
                    done(picks)
                }
                .interactiveDismissDisabled()
            }
        } else {
            system(content)
        }
        #else
        system(content)
        #endif
    }

    private func system(_ content: Content) -> some View {
        content
            .familyActivityPicker(isPresented: $isPresented, selection: $selection)
            .onChange(of: isPresented) { wasShown, isShown in
                if isShown {
                    opened = selection
                    return
                }
                // Cancel leaves the selection as it was, as Done with no
                // change does: neither picks anything new. Only an empty
                // one is reported, so the step can say nothing will lock.
                guard wasShown, let picks = AppPicks(selection) else { return }
                if picks.isEmpty || selection != opened { done(picks) }
            }
    }
}

#if DEBUG
/// Stands in for Apple's picker on fixture data, which can't make real
/// picks: "Pick apps" gives picks the fake store keeps as they are. Debug
/// only, so the words aren't localised.
private struct FakeAppPicker: View {
    let done: (AppPicks) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(verbatim: "Choose apps")
                .shippedFont(.screenTitle)
                .foregroundStyle(.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: "Demo: stands in for Apple’s picker on fixture data.")
                .shippedFont(.message)
                .foregroundStyle(.textSecondary)
            Spacer(minLength: Spacing.xl)
            Button { done(AppPicks(data: Data("fixture picks".utf8), isEmpty: false)) } label: {
                Text(verbatim: "Pick apps")
            }
            .buttonStyle(.shippedPrimary)
            .accessibilityIdentifier("setup.fakePicker.pick")
            Button {
                if let nothing = AppPicks.nothing { done(nothing) }
            } label: {
                Text(verbatim: "Done")
            }
            .buttonStyle(.shippedSecondary)
            .accessibilityIdentifier("setup.fakePicker.done")
        }
        .padding(Spacing.screen)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Choose apps") { ChooseAppsStep().onFixture(.notSetUp, inNavigationStack: false) }
#endif
