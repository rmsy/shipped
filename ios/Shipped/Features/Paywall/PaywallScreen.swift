// PaywallScreen.swift
import SwiftUI
import SharedKit

/// The paywall (boards 12 and 12b): the commit grid, the headline with the
/// selected plan's billed price, three features, the two plans with Yearly
/// selected, and the button to buy. Then, for a yearly trial when the user
/// chose Never for notifications, the reminder's permission step (12c).
///
/// In onboarding it can't be dismissed: it is done when a plan is bought
/// or restored. Opened as a route, it has Close.
struct PaywallScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(\.onboarding) private var onboarding
    @Environment(\.onboardingStep) private var onboardingStep
    @State private var model = PaywallModel.current()
    /// Set once the step is done; UI tests read it outside onboarding.
    @State private var isDone = false

    private var inOnboarding: Bool { onboardingStep != nil }

    /// In onboarding, whether the store already holds a subscription that
    /// works. Outside it the paywall is for one that ended.
    private var isSubscribed: Bool { inOnboarding && app.subscription?.works(at: app.now) == true }

    var body: some View {
        Group {
            if model.isAskingForReminder {
                TrialReminderStep(
                    // iOS is asked through the notification service, which
                    // leaves the choice as it is, Never included; the model
                    // then reads the answer and has the reminder scheduled.
                    allow: { act {
                        _ = await NotificationService(model: app).askForTrialReminder()
                        return await model.allowReminder()
                    } },
                    skip: { handle(model.skipReminder()) }
                )
                .transition(.opacity)
            } else {
                PaywallOffer(model: model, choice: app.settings.notifications.value,
                             isSubscribed: isSubscribed, act: act, done: { handle(.finish) })
                    .transition(.opacity)
            }
        }
        .shippedAnimation(Motion.fade, value: model.isAskingForReminder)
        .onboardingBack(isActive: model.isAskingForReminder) { model.backFromReminder() }
        .environment(\.onboardingSurface, .brand)
        // A close button of its own rather than a toolbar item, which
        // wouldn't grow with Dynamic Type.
        .safeAreaInset(edge: .top, spacing: 0) { if !inOnboarding { closeBar } }
        .toolbar(inOnboarding ? .automatic : .hidden, for: .navigationBar)
        .background { if !inOnboarding { Color.brand.ignoresSafeArea() } }
        .task { await model.load() }
        .task(id: model.pendingPlan) { await followApproval() }
        .onChange(of: isSubscribed, initial: true) { _, subscribed in
            // Onboarding resumed here after a purchase (the app quit on the
            // reminder's step), or the store answered for a subscription
            // bought before: the step is done. Not while a purchase is
            // still answering, or the reminder is being asked for.
            guard subscribed, !model.isBusy, !model.isAskingForReminder,
                  model.pendingPlan == nil else { return }
            handle(.finish)
        }
        .overlay { doneMarker }
    }

    /// Runs an action and does what it says next.
    private func act(_ action: @escaping @MainActor () async -> PaywallModel.Next) {
        Task { handle(await action()) }
    }

    private var closeBar: some View {
        HStack {
            Spacer()
            Button { router.dismiss() } label: {
                Image(systemName: "xmark")
                    .shippedFont(.emphasis)
                    .foregroundStyle(Color.onBrand)
                    .frame(minWidth: Size.minimumHitTarget, minHeight: Size.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Close", tableName: "Paywall", comment: "VoiceOver: closes the paywall opened outside onboarding."))
            .accessibilityIdentifier("paywall.close")
        }
        .padding(.horizontal, Spacing.s)
    }

    private func handle(_ next: PaywallModel.Next) {
        guard next == .finish, !isDone else { return }
        isDone = true
        if inOnboarding { onboarding.finish() } else { router.dismiss() }
    }

    /// While a purchase waits for approval, goes on once it is approved:
    /// listens first, then reads the state once, so an approval between the
    /// two isn't missed.
    private func followApproval() async {
        guard model.pendingPlan != nil else { return }
        let changes = model.backend.stateChanges()
        if let state = try? await model.backend.currentState(), await approved(state) { return }
        for await state in changes {
            if await approved(state) { return }
        }
    }

    private func approved(_ state: SubscriptionState) async -> Bool {
        let next = await model.stateChanged(state, choice: app.settings.notifications.value)
        guard next != .stay else { return false }
        handle(next)
        return true
    }

    @ViewBuilder private var doneMarker: some View {
        #if DEBUG
        if isDone && !inOnboarding {
            Color.clear.frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityLabel(Text(verbatim: "Done"))
                .accessibilityIdentifier("paywall.done")
        }
        #endif
    }
}

/// Boards 12 and 12b: the plans and the button to buy.
private struct PaywallOffer: View {
    let model: PaywallModel
    let choice: NotificationChoice
    /// Back from the reminder's step, after buying: the button goes on.
    let isSubscribed: Bool
    let act: (@escaping @MainActor () async -> PaywallModel.Next) -> Void
    let done: () -> Void

    @Environment(\.onboardingSurface) private var surface
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The prototype's grid: 28 days of commits, one column a day.
    private static let grid = DotShape.commitGrid(days: [4, 7, 6, 2, 9, 0, 1, 5, 3, 8, 6, 11, 0, 3, 7, 4, 6, 5,
                                                         10, 2, 0, 6, 9, 3, 5, 7, 1, 3])

    var body: some View {
        // The footer below the scroll view, not over it, so nothing
        // scrolls behind the button.
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        DotField(shape: Self.grid, isInteractive: false)
                            .frame(height: Self.grid.referenceHeight * proxy.size.width / DotLayouts.referenceWidth)
                            .accessibilityHidden(true)
                        Spacer(minLength: Spacing.xl)
                        heading
                        Spacer(minLength: Spacing.xl)
                        PaywallFeatures()
                        if !pinsFooter {
                            plans
                                .padding(.top, Spacing.l)
                            Spacer(minLength: Spacing.xl)
                            footer
                        }
                    }
                    .foregroundStyle(surface.primaryText)
                    .padding(.horizontal, Spacing.screen)
                    .padding(.top, Spacing.l)
                    .padding(.bottom, Spacing.m)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            if pinsFooter {
                VStack(spacing: Spacing.m) {
                    plans
                    footer
                }
                .foregroundStyle(surface.primaryText)
                .padding(.horizontal, Spacing.screen)
                .padding(.top, Spacing.s)
                .padding(.bottom, Spacing.m)
            }
        }
        .haptic(.selection, trigger: model.selected)
        .onChange(of: model.message) { _, message in
            if let message { AccessibilityNotification.Announcement(PaywallMessageText.string(message)).post() }
        }
    }

    /// The plans, the price's terms and the button stay on screen while
    /// the rest scrolls, so the choice and the button are never off screen
    /// or cut off at the bottom. At the accessibility sizes they'd take
    /// most of the screen, so they scroll with the rest.
    private var pinsFooter: Bool { !typeSize.isAccessibilitySize }

    @ViewBuilder private var heading: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            switch model.loading {
            case .ready:
                if let offer = model.selectedOffer {
                    Text(verbatim: PaywallText.headline(offer))
                        .shippedFont(.headline)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("paywall.headline")
                        .contentTransition(.opacity)
                    Text(verbatim: PaywallText.detail(offer))
                        .shippedFont(.lede)
                        .foregroundStyle(surface.secondaryText)
                        .accessibilityIdentifier("paywall.detail")
                }
            case .loading:
                ProgressView()
                    .tint(surface.primaryText)
                    .frame(maxWidth: .infinity, minHeight: Size.buttonHeight)
                    .accessibilityLabel(Text("Loading plans", tableName: "Paywall",
                                             comment: "VoiceOver: the paywall is loading the plans' prices."))
            case .failed:
                Text("Couldn’t load the plans.", tableName: "Paywall",
                     comment: "Paywall: the plans' prices couldn't be loaded, as when offline.")
                    .shippedFont(.title2)
                    .accessibilityIdentifier("paywall.loadFailed")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .shippedAnimation(Motion.fade, value: model.selected)
    }

    @ViewBuilder private var plans: some View {
        if !model.offers.isEmpty {
            VStack(spacing: 0) {
                ForEach(model.offers) { offer in
                    if offer.plan != model.offers.first?.plan { PaywallRule() }
                    PlanRow(offer: offer, isSelected: offer.plan == model.selectedOffer?.plan) {
                        model.select(offer.plan)
                    }
                }
            }
            .disabled(model.isBusy)
        }
    }

    private var footer: some View {
        VStack(spacing: Spacing.m) {
            if let message = model.message {
                Text(verbatim: PaywallMessageText.string(message))
                    .shippedFont(.message)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("paywall.message")
            }
            Text("Renews automatically. Cancel anytime in Settings.", tableName: "Paywall",
                 comment: "Paywall: above the button, the subscription's terms.")
                .shippedFont(.footnote)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            mainButton
            PaywallLinks(isBusy: model.isBusy) { act { await model.restore() } }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var mainButton: some View {
        if model.loading == .failed {
            Button { Task { await model.load() } } label: {
                ArrowLabel(Text("Try again", tableName: "Paywall",
                                comment: "Paywall: loads the plans again after they couldn't be loaded."))
            }
            .buttonStyle(surface.buttonStyle)
            .accessibilityIdentifier("paywall.retry")
        } else if isSubscribed {
            Button(action: done) {
                ArrowLabel(Text("Continue", tableName: "Paywall",
                                comment: "Paywall's button once a subscription already works, as after Back from the trial reminder."))
            }
            .buttonStyle(surface.buttonStyle)
            .accessibilityIdentifier("paywall.continue")
        } else {
            Button { act { await model.subscribe(choice: choice) } } label: {
                if model.isBusy {
                    ProgressView().tint(.brand)
                        .accessibilityLabel(Text("Working", tableName: "Paywall",
                                                 comment: "VoiceOver: on the paywall's button while a purchase or restore runs."))
                } else {
                    ArrowLabel(Text(verbatim: PaywallText.subscribe(model.selectedOffer)))
                }
            }
            .buttonStyle(surface.buttonStyle)
            .disabled(model.loading != .ready || model.isBusy)
            .accessibilityIdentifier("paywall.subscribe")
        }
    }
}

/// The three things a subscription brings, between hairlines.
private struct PaywallFeatures: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaywallRule()
            feature(Text("Your apps lock until you hit your goal", tableName: "Paywall",
                         comment: "Paywall: the first thing the subscription brings."))
            PaywallRule()
            feature(Text("Streaks, history and your year in review", tableName: "Paywall",
                         comment: "Paywall: the second thing the subscription brings."))
            PaywallRule()
            feature(Text("Widgets for your Home and Lock Screen", tableName: "Paywall",
                         comment: "Paywall: the third thing the subscription brings."))
            PaywallRule()
        }
        .accessibilityElement(children: .combine)
    }

    private func feature(_ text: Text) -> some View {
        text
            // The board's size, so each fits on one line on a phone.
            .shippedFont(.eyebrow)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, Spacing.s)
    }
}

/// One plan: its radio, name, trial and billed price.
private struct PlanRow: View {
    let offer: PlanOffer
    let isSelected: Bool
    let select: () -> Void

    @Environment(\.onboardingSurface) private var surface
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The board's 66-point row.
    @ScaledMetric(relativeTo: .headline) private var rowHeight: CGFloat = 66

    var body: some View {
        Button(action: select) {
            HStack(alignment: .center, spacing: Spacing.m) {
                radio
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xxs))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: Spacing.s))
                layout {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: PaywallText.name(offer.plan))
                            .shippedFont(.emphasis)
                        if let trial = offer.trial {
                            Text(verbatim: PaywallText.trialLength(trial))
                                .shippedFont(.detail)
                                .foregroundStyle(surface.secondaryText)
                        }
                    }
                    if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: Spacing.s) }
                    Text(verbatim: PaywallText.billed(offer))
                        .shippedFont(.emphasis)
                        .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(surface.primaryText)
            .frame(maxWidth: .infinity, minHeight: max(rowHeight, Size.minimumHitTarget), alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("paywall.plan.\(offer.plan.rawValue)")
    }

    /// A ring, or the filled circle with a check: the shape changes as well
    /// as the colour.
    private var radio: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .symbolRenderingMode(.palette)
            .foregroundStyle(isSelected ? Color.brand : surface.secondaryText, surface.primaryText)
            .shippedFont(.title3)
            .contentTransition(.symbolEffect(.replace))
            .shippedAnimation(Motion.select, value: isSelected)
            .accessibilityHidden(true)
    }
}

/// Restore, Terms and Privacy, under the button.
private struct PaywallLinks: View {
    let isBusy: Bool
    let restore: () -> Void

    @Environment(\.onboardingSurface) private var surface

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Spacing.xxs) { links(dots: true) }
            VStack(spacing: 0) { links(dots: false) }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func links(dots: Bool) -> some View {
        Button(action: restore) {
            label(Text("Restore", tableName: "Paywall", comment: "Paywall: restores a subscription bought before."))
        }
        .disabled(isBusy)
        .accessibilityLabel(Text("Restore purchases", tableName: "Paywall",
                                 comment: "VoiceOver: the paywall's Restore link."))
        .accessibilityIdentifier("paywall.restore")
        if dots { dot }
        Link(destination: PaywallLinks.terms) {
            label(Text("Terms", tableName: "Paywall", comment: "Paywall: opens the Terms of Use."))
        }
        .accessibilityLabel(Text("Terms of Use", tableName: "Paywall", comment: "VoiceOver: the paywall's Terms link."))
        .accessibilityIdentifier("paywall.terms")
        if dots { dot }
        Link(destination: PaywallLinks.privacy) {
            label(Text("Privacy", tableName: "Paywall", comment: "Paywall: opens the Privacy Policy."))
        }
        .accessibilityLabel(Text("Privacy Policy", tableName: "Paywall", comment: "VoiceOver: the paywall's Privacy link."))
        .accessibilityIdentifier("paywall.privacy")
    }

    private func label(_ text: Text) -> some View {
        text
            .underline()
            .shippedFont(.footnote)
            .foregroundStyle(surface.secondaryText)
            .padding(.horizontal, Spacing.s)
            .frame(minWidth: Size.minimumHitTarget, minHeight: Size.minimumHitTarget)
            .contentShape(Rectangle())
    }

    private var dot: some View {
        Text(verbatim: "·")
            .shippedFont(.footnote)
            .foregroundStyle(surface.secondaryText)
            .accessibilityHidden(true)
    }

    /// Apple's standard Terms of Use until Shipped has its own page (#42).
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    /// Where #42 puts the privacy policy.
    static let privacy = BackendClient.baseURL.appendingPathComponent("privacy")
}

/// A button label with the boards' arrow at its end.
struct ArrowLabel: View {
    let text: Text

    init(_ text: Text) {
        self.text = text
    }

    var body: some View {
        HStack(spacing: Spacing.s) {
            text.frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "arrow.right").accessibilityHidden(true)
        }
    }
}

/// The boards' rule between rows on orange: the text's colour, faint.
private struct PaywallRule: View {
    @Environment(\.onboardingSurface) private var surface

    var body: some View {
        Rectangle()
            .fill(surface.primaryText.opacity(0.2))
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// What each message says.
enum PaywallMessageText {
    static func string(_ message: PaywallModel.Message) -> String {
        switch message {
        case .pending:
            return String(localized: "Waiting for approval. This goes on once it’s approved.", table: "Paywall",
                          comment: "Paywall: a purchase waits for approval, as with Ask to Buy.")
        case .purchaseFailed:
            return String(localized: "The purchase didn’t go through. Try again.", table: "Paywall",
                          comment: "Paywall: a purchase failed.")
        case .nothingToRestore:
            return String(localized: "No subscription to restore.", table: "Paywall",
                          comment: "Paywall: Restore found no subscription that is still running.")
        case .restoreFailed:
            return String(localized: "Couldn’t restore. Try again.", table: "Paywall",
                          comment: "Paywall: Restore failed, as when offline.")
        }
    }
}

#if DEBUG
#Preview("Onboarding") { PaywallScreen().onFixture(.notSetUp) }
#Preview("Resubscribe") { PaywallScreen().onFixture(.subscriptionEnded) }
#endif
