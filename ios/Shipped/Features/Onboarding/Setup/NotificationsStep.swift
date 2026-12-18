// NotificationsStep.swift
import SwiftUI
import SharedKit

/// Step 11, Notifications: Every commit, Only big moments (chosen to start)
/// or Never, with a preview of what each puts on the Lock Screen.
/// Continuing with a choice that notifies shows Apple's prompt, which iOS
/// shows once, through `NotificationService`; declining it still saves the
/// choice, without comment, and quiets only this device. Never asks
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
        let system = model.setupNotificationSystem
        let choice = chosen ?? NotificationStepRules.initialChoice(model.settings.notifications)
        SetupScaffold(title: Text("How often should we notify you?", tableName: "OnboardingSetup",
                                  comment: "Notifications step's headline.")) { _ in
            NotificationPreview(choice: choice, goal: model.goal)
                .shippedAnimation(Motion.fade, value: choice)
                .padding(.vertical, Spacing.xl)
            choices(selected: choice)
        } buttons: {
            Button { save(choice, system) } label: {
                Text("Continue", tableName: "OnboardingSetup",
                     comment: "Notifications step: saves the choice and goes on.")
            }
            .buttonStyle(surface.buttonStyle)
            .disabled(asking)
            .accessibilityIdentifier("onboarding.continue")
        }
        .notificationPrompts(system)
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

    private func save(_ choice: NotificationChoice, _ system: NotificationSystem) {
        guard !asking else { return }
        asking = true
        Task {
            defer { asking = false }
            do {
                try await NotificationService(model: model, system: system).chooseInOnboarding(choice)
            } catch {
                // Not saved: the step stays, and Continue tries again.
                return
            }
            onboarding.finish()
        }
    }
}

extension NotificationService {
    /// Step 11's Continue. This first device notifies, so its switch goes
    /// on first; then `choose(_:)` saves the choice, showing Apple's prompt
    /// first for one that notifies if iOS hasn't asked. Declining keeps the
    /// choice, which syncs to the user's other devices, and quiets only
    /// this one.
    func chooseInOnboarding(_ choice: NotificationChoice) async throws {
        if model.device?.notifyOnThisDevice != true {
            try model.updateDevice { $0.notifyOnThisDevice = true }
        }
        try await choose(choice)
        // Never on a new install is the default already, which `choose`
        // leaves alone. Stamped now, it is the user's own choice: the step
        // shows it on coming back, and it wins over other devices' defaults.
        if model.settings.notifications.changedAt == .distantPast {
            try model.changeSettings { settings, now in settings.notifications = Stamped(choice, changedAt: now) }
        }
        // A switch turned on under a choice already saved saves no
        // settings, which is what tells the Worker: tell it here. It sends
        // only what changed.
        await system.reportState()
    }
}

/// A choice: its name, and a check in a circle when chosen, an empty
/// circle when not, so the two differ by more than colour.
private struct ChoiceRow: View {
    let title: Text
    let isSelected: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            // At accessibility sizes the mark goes above the words, which
            // then have the row's full width and keep their words whole.
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    mark
                    label
                }
            } else {
                HStack(spacing: Spacing.m) {
                    label
                    Spacer(minLength: 0)
                    mark
                }
            }
        }
        .padding(.vertical, Spacing.m)
        .frame(maxWidth: .infinity, minHeight: Size.minimumHitTarget, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var label: some View {
        title
            .shippedFont(.title3)
            .foregroundStyle(.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var mark: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .shippedFont(.title3)
            .foregroundStyle(isSelected ? Color.textPrimary : Color.textSecondary)
            .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview("Notifications") { NotificationsStep().onFixture(.notSetUp, inNavigationStack: false) }
#endif
