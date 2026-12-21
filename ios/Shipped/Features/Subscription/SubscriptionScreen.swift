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
/// The plan isn't in `SubscriptionState`: it comes from `AppModel.plan`
/// (#272), and the plan row is left out while that isn't known.
struct SubscriptionScreen: View {
    @Environment(AppModel.self) private var app
    @State private var model: PaywallModel?
    @State private var showsManage = false

    var body: some View {
        let standing = SubscriptionStanding(app.subscription, now: app.now)
        let text = SubscriptionText(timeZone: app.timeZone, now: app.now)
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: SubscriptionText.pageTitle)
                        .shippedFont(.eyebrow)
                        .foregroundStyle(.textSecondary)
                        .accessibilityAddTraits(.isHeader)
                    details(standing, text: text).padding(.top, Spacing.card)
                    Spacer(minLength: Spacing.xxl)
                    heading(standing, text: text)
                    actions(standing).padding(.top, Spacing.xxl)
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
            .edgeDemo()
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
    @ViewBuilder private func details(_ standing: SubscriptionStanding, text: SubscriptionText) -> some View {
        let plan = planName(standing)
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

    /// The plan's name while it runs through the App Store: a trial, an
    /// active subscription or a payment problem. Lifetime access has no
    /// plan; its headline says so.
    private func planName(_ standing: SubscriptionStanding) -> String? {
        guard standing.hasAppStoreSubscription, !standing.isEnded else { return nil }
        switch app.plan {
        case .yearly: return PaywallText.name(.yearly)
        case .monthly: return PaywallText.name(.monthly)
        case .lifetime, nil: return nil
        }
    }

    private func heading(_ standing: SubscriptionStanding, text: SubscriptionText) -> some View {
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

    private func actions(_ standing: SubscriptionStanding) -> some View {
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
            SubscriptionRestoreButton(isBusy: model?.isBusy ?? true, color: .textSecondary) {
                guard let model else { return }
                Task { _ = await model.restore() }
            }
        }
        .frame(maxWidth: .infinity)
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
#Preview("Active") { SubscriptionScreen().onFixture(.threeOfFive) }
#Preview("Payment problem") { SubscriptionScreen().onFixture(.paymentProblem) }
#Preview("Lifetime") { SubscriptionScreen().onFixture(.lifetime) }
#endif
