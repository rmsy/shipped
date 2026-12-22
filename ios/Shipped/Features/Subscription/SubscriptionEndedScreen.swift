// SubscriptionEndedScreen.swift
import SwiftUI
import SharedKit

/// "Subscription ended" (board SubEnded): every app is unlocked and the
/// streak waits. Both plans, Resubscribe, Restore, Terms and Privacy. The
/// app opens on it while the subscription has ended (`SubscriptionGate`),
/// and it goes once a purchase, a restore or a payment Apple collects
/// makes the subscription work again.
///
/// While Apple still retries the payment (billing retry after the grace
/// period) it also offers Apple's payment details, which can settle it
/// without a new purchase; the board doesn't draw that.
struct SubscriptionEndedScreen: View {
    /// Set while a purchase runs or the trial reminder's step shows, so the
    /// screen stays until they are done.
    @Binding var isBuying: Bool

    @Environment(AppModel.self) private var app
    @State private var model: PaywallModel?

    init(isBuying: Binding<Bool> = .constant(false)) {
        _isBuying = isBuying
    }

    var body: some View {
        Group {
            if let model, model.isAskingForReminder {
                // A never-subscribed user can still start the yearly
                // trial here: the paywall's reminder step, as after it.
                TrialReminderStep(
                    allow: { Task { _ = await model.allowReminder(asking: NotificationService(model: app)) } },
                    skip: { _ = model.skipReminder() }
                )
                .transition(.opacity)
            } else if let model {
                SubscriptionEndedContent(model: model)
                    .transition(.opacity)
            } else {
                Color.brand
            }
        }
        .shippedAnimation(Motion.fade, value: model?.isAskingForReminder)
        .environment(\.onboardingSurface, .brand)
        .statusBar(on: OnboardingSurface.brand.statusBarScheme)
        .onChange(of: (model?.isBusy ?? false) || (model?.isAskingForReminder ?? false), initial: true) { _, buying in
            isBuying = buying
        }
        .background(Color.brand.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task {
            let model = model ?? PaywallModel.forSubscription(app)
            self.model = model
            #if DEBUG
            async let followed: Void = FixtureSubscription.follow(model.backend, in: app)
            #endif
            await model.load()
            #if DEBUG
            await followed
            #endif
        }
    }
}

private struct SubscriptionEndedContent: View {
    let model: PaywallModel

    @Environment(AppModel.self) private var app

    var body: some View {
        let standing = SubscriptionStanding(app.subscription, now: app.now)
        // Resubscribing now locks the apps again: today counts and its
        // goal isn't met. Worked out once the plans are there to buy.
        let locksAgain = model.loading == .ready
            && SubscriptionEndedRules.resubscribingLocks(app.snapshot, now: app.now, timeZone: app.timeZone)
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: SubscriptionText.endedEyebrow)
                        .shippedFont(.eyebrow)
                        .foregroundStyle(Color.onBrandSecondary)
                    Spacer(minLength: Spacing.xxl)
                    heading
                    if standing.offersPaymentUpdate {
                        retrying.padding(.top, Spacing.l)
                    }
                    plans.padding(.top, Spacing.xl)
                    footer(locksAgain: locksAgain).padding(.top, Spacing.l)
                }
                .foregroundStyle(Color.onBrand)
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .haptic(.selection, trigger: model.selected)
        .onChange(of: model.message) { _, message in
            if let message { AccessibilityNotification.Announcement(PaywallMessageText.string(message)).post() }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(verbatim: SubscriptionText.endedHeadline)
                .shippedFont(.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("subscription.ended.headline")
            Text(verbatim: SubscriptionText.endedDetail(streak: app.streak))
                .shippedFont(.lede)
                .accessibilityIdentifier("subscription.ended.detail")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Billing retry: Apple may still collect the payment.
    private var retrying: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(verbatim: SubscriptionText.stillRetrying)
                .shippedFont(.message)
                .fixedSize(horizontal: false, vertical: true)
            Link(destination: SubscriptionLinks.updatePayment) {
                Text(verbatim: SubscriptionText.updatePayment)
                    .underline()
                    .shippedFont(.button)
                    .frame(minHeight: Size.minimumHitTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("subscription.ended.updatePayment")
        }
    }

    @ViewBuilder private var plans: some View {
        switch model.loading {
        case .ready:
            VStack(spacing: 0) {
                PaywallRule()
                ForEach(model.offers) { offer in
                    PlanRow(offer: offer, isSelected: offer.plan == model.selectedOffer?.plan,
                            style: .compact, idPrefix: "subscription") {
                        model.select(offer.plan)
                    }
                    PaywallRule()
                }
            }
            .disabled(model.isBusy)
        case .loading:
            ProgressView()
                .tint(Color.onBrand)
                .frame(maxWidth: .infinity, minHeight: Size.buttonHeight)
                .accessibilityLabel(Text(verbatim: SubscriptionText.loadingPlans))
        case .failed:
            Text(verbatim: SubscriptionText.loadFailed)
                .shippedFont(.title3)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("subscription.ended.loadFailed")
        }
    }

    private func footer(locksAgain: Bool) -> some View {
        VStack(spacing: Spacing.m) {
            if let message = model.message {
                Text(verbatim: PaywallMessageText.string(message))
                    .shippedFont(.message)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("subscription.message")
            }
            if locksAgain {
                Label {
                    Text(verbatim: SubscriptionText.locksAgain)
                } icon: {
                    Image(systemName: "lock.fill")
                }
                .shippedFont(.message)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("subscription.ended.locksAgain")
            }
            mainButton
            PaywallLinks(isBusy: model.isBusy, idPrefix: "subscription") {
                Task { _ = await model.restore() }
            }
        }
        .shippedAnimation(Motion.fade, value: model.message)
    }

    @ViewBuilder private var mainButton: some View {
        if model.loading == .failed {
            Button { Task { await model.load() } } label: {
                ArrowLabel(Text(verbatim: SubscriptionText.tryAgain))
            }
            .buttonStyle(.shippedOnBrand)
            .accessibilityIdentifier("subscription.ended.retry")
        } else {
            // A free trial (never subscribed before) gets its reminder
            // from the subscription service, and asks for permission as
            // the paywall does; the screen shows that step
            // (`isAskingForReminder`).
            Button { Task { _ = await model.subscribe(choice: app.settings.notifications.value) } } label: {
                if model.isBusy {
                    ProgressView().tint(Color.brand)
                        .accessibilityLabel(Text(verbatim: SubscriptionText.working))
                } else {
                    ArrowLabel(Text(verbatim: SubscriptionText.resubscribe))
                }
            }
            .buttonStyle(.shippedOnBrand)
            .disabled(model.loading != .ready || model.isBusy)
            .accessibilityIdentifier("subscription.resubscribe")
        }
    }
}

/// The rules behind "Subscription ended". Pure.
enum SubscriptionEndedRules {
    /// Whether a subscription that works would lock apps now: the lock's
    /// own decision (`LockDecision`, through Settings' check) on the same
    /// data with an active subscription. Today counts, its goal isn't met
    /// and no pass is running.
    static func resubscribingLocks(_ snapshot: AppSnapshot, now: Date, timeZone: TimeZone) -> Bool {
        var subscribed = snapshot
        subscribed.subscription = SubscriptionState(status: .active, checkedAt: now)
        let outcome = SettingsLockCheck.outcome(subscribed.settings, snapshot: subscribed, now: now, timeZone: timeZone)
        return outcome?.isLocked == true
    }
}

/// Restore on Settings › Subscription: the paywall's link.
struct SubscriptionRestoreButton: View {
    let isBusy: Bool
    let color: Color
    let restore: () -> Void

    var body: some View {
        RestoreLink(isBusy: isBusy, color: color, identifier: "subscription.restore", restore: restore)
    }
}

#if DEBUG
#Preview("Expired") { SubscriptionEndedScreen().onFixture(.subscriptionEnded) }
#Preview("Billing retry") { SubscriptionEndedScreen().onFixture(.billingRetry) }
#endif
