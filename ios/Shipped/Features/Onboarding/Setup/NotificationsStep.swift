// NotificationsStep.swift
import SwiftUI
import SharedKit

/// Step 11, Notifications: Every commit, Only big moments (chosen to start)
/// or Never, with a preview of what each puts on the Lock Screen.
/// Continuing with a choice that notifies shows Apple's prompt, which iOS
/// shows once; declining it saves Never, without comment. Never asks
/// nothing. The choice goes to the synced settings, and this first device
/// notifies.
struct NotificationsStep: View {
    @Environment(AppModel.self) private var model
    @Environment(\.onboarding) private var onboarding
    @Environment(\.onboardingSurface) private var surface

    /// Nil until the step first shows, then the choice on screen.
    @State private var chosen: NotificationChoice?
    @State private var asking = false

    var body: some View {
        let system = model.setupSystem
        let choice = chosen ?? NotificationStepRules.initialChoice(model.settings.notifications)
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                Text("How often should we notify you?", tableName: "OnboardingSetup",
                     comment: "Notifications step's headline.")
                    .shippedFont(.headline)
                    .foregroundStyle(surface.primaryText)
                    .accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                NotificationPreview(notices: PreviewNotice.notices(for: choice, goal: model.goal), goal: model.goal)
                    .shippedAnimation(Motion.fade, value: choice)
                choices(selected: choice)
            }
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.l)
            .padding(.bottom, Spacing.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button { save(choice, system) } label: {
                Text("Continue", tableName: "OnboardingSetup",
                     comment: "Notifications step: saves the choice and goes on.")
            }
            .buttonStyle(surface.buttonStyle)
            .disabled(asking)
            .accessibilityIdentifier("onboarding.continue")
            .padding(.horizontal, Spacing.screen)
            .padding(.top, Spacing.s)
            .padding(.bottom, Spacing.m)
        }
        .setupPrompts(system)
        .haptic(.selection, trigger: chosen)
    }

    private func choices(selected: NotificationChoice) -> some View {
        ShippedList {
            ForEach(NotificationChoice.allCases, id: \.self) { option in
                Button { chosen = option } label: {
                    ChoiceRow(title: title(of: option), isSelected: option == selected)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option == selected ? .isSelected : [])
                .accessibilityIdentifier("setup.notifications.\(option.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func title(of choice: NotificationChoice) -> Text {
        switch choice {
        case .everyCommit:
            return Text("Every commit", tableName: "OnboardingSetup",
                        comment: "Notifications step: the choice that notifies on each counted commit.")
        case .bigMoments:
            return Text("Only big moments", tableName: "OnboardingSetup",
                        comment: "Notifications step: the choice that notifies when the goal is met and on streak milestones.")
        case .never:
            return Text("Never", tableName: "OnboardingSetup",
                        comment: "Notifications step: the choice that never notifies.")
        }
    }

    private func save(_ choice: NotificationChoice, _ system: SetupSystem) {
        guard !asking else { return }
        asking = true
        Task {
            let permitted: Bool? = NotificationStepRules.asksPermission(choice)
                ? await system.requestNotifications()
                : nil
            let saved = NotificationStepRules.saved(choice, permitted: permitted)
            let now = model.source.now
            try? model.updateSettings { $0.notifications = Stamped(saved, changedAt: now) }
            try? model.updateDevice { $0.notifyOnThisDevice = true }
            asking = false
            onboarding.finish()
        }
    }
}

/// A choice: its name, and a check in a circle when chosen, an empty
/// circle when not, so the two differ by more than colour.
private struct ChoiceRow: View {
    let title: Text
    let isSelected: Bool

    var body: some View {
        HStack(spacing: Spacing.m) {
            title
                .shippedFont(.title3)
                .foregroundStyle(.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .shippedFont(.title3)
                .foregroundStyle(isSelected ? Color.textPrimary : Color.textSecondary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, Spacing.m)
        .frame(maxWidth: .infinity, minHeight: Size.minimumHitTarget, alignment: .leading)
        .contentShape(Rectangle())
    }
}

#if DEBUG
#Preview("Notifications") { NotificationsStep().onFixture(.notSetUp, inNavigationStack: false) }
#endif
