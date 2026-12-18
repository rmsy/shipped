// SubscriptionScreen.swift
import StoreKit
import SwiftUI
import SharedKit

/// Settings › Subscription: how the subscription stands, the plan, the day
/// it renews or ends, Apple's Manage Subscriptions sheet and Restore.
///
/// During a payment problem it is the Payment problem board: what happened,
/// the day access ends when Apple gives one, and Apple's payment details.
/// The other states aren't drawn, so they follow it with their own
/// headline. Lifetime access (TestFlight testers) shows that in place of a
/// plan, and has nothing to manage.
///
/// The plan isn't in `SubscriptionState`: #272 carries it to the model and
/// passes it in here. Until then it is `nil`, and the plan row is left out.
struct SubscriptionScreen: View {
    let plan: Plan?

    @Environment(AppModel.self) private var app
    @State private var model: PaywallModel?
    @State private var showsManage = false

    init(plan: Plan? = nil) {
        self.plan = plan
    }

    private var standing: SubscriptionStanding { SubscriptionStanding(app.subscription, now: app.now) }
    private var text: SubscriptionText { SubscriptionText(timeZone: app.timeZone, now: app.now) }

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: SubscriptionText.pageTitle)
                        .shippedFont(.eyebrow)
                        .foregroundStyle(.textSecondary)
                        .accessibilityAddTraits(.isHeader)
                    details.padding(.top, Spacing.card)
                    Spacer(minLength: Spacing.xxl)
                    heading
                    actions.padding(.top, Spacing.xxl)
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(.canvas)
        .manageSubscriptionsSheet(isPresented: $showsManage)
        .testMarker("subscription.page")
        .task {
            if model == nil { model = PaywallModel.forSubscription(app) }
        }
        .onChange(of: model?.message) { _, message in
            if let message { AccessibilityNotification.Announcement(PaywallMessageText.string(message)).post() }
        }
    }

    /// The plan and the date, as Settings' rows draw them.
    @ViewBuilder private var details: some View {
        let plan = planValue
        let date = text.dateRow(standing)
        if plan != nil || date != nil {
            ShippedList {
                if let plan {
                    ValueRow(Text(verbatim: SubscriptionText.planLabel), value: Text(verbatim: plan))
                        .accessibilityIdentifier("subscription.plan")
                }
                if let date {
                    ValueRow(Text(verbatim: date.label), value: Text(verbatim: date.value))
                        .accessibilityIdentifier("subscription.date")
                }
            }
        }
    }

    /// The plan's name, or lifetime access in its place.
    private var planValue: String? {
        if standing == .lifetime { return nil }
        guard let plan, !standing.isEnded, standing != .unknown else { return nil }
        return SubscriptionText.planName(plan)
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(verbatim: SubscriptionText.headline(standing))
                .shippedFont(.headline)
                .foregroundStyle(.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("subscription.headline")
            if case .paymentProblem(let accessEndsAt) = standing {
                Text(verbatim: text.paymentProblemDetail(accessEndsAt: accessEndsAt))
                    .shippedFont(.lede)
                    .foregroundStyle(.textSecondary)
                    .accessibilityIdentifier("subscription.detail")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var actions: some View {
        VStack(spacing: Spacing.m) {
            if let message = model?.message {
                Text(verbatim: PaywallMessageText.string(message))
                    .shippedFont(.message)
                    .foregroundStyle(.textPrimary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("subscription.message")
            }
            if standing.offersPaymentUpdate {
                StackedButtons {
                    Link(destination: SubscriptionLinks.updatePayment) {
                        Text(verbatim: SubscriptionText.updatePayment)
                    }
                    .accessibilityIdentifier("subscription.updatePayment")
                } secondary: {
                    manageButton
                }
            } else if standing.hasAppStoreSubscription {
                manageButton.buttonStyle(.shippedPrimary)
            }
            SubscriptionLinksRow(isBusy: model?.isBusy ?? true, onBrand: false) {
                guard let model else { return }
                Task { _ = await model.restore() }
            }
        }
        .shippedAnimation(Motion.fade, value: model?.message)
    }

    private var manageButton: some View {
        Button { showsManage = true } label: {
            Text(verbatim: SubscriptionText.manage)
        }
        .accessibilityIdentifier("subscription.manage")
    }
}

#if DEBUG
#Preview("Active") { SubscriptionScreen(plan: .yearly).onFixture(.threeOfFive) }
#Preview("Payment problem") { SubscriptionScreen(plan: .monthly).onFixture(.paymentProblem) }
#Preview("Lifetime") { SubscriptionScreen().onFixture(.lifetime) }
#endif
