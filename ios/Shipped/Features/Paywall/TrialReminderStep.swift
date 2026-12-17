// TrialReminderStep.swift
import SwiftUI

/// Board 12c: after a yearly trial starts, for a user who chose Never for
/// notifications, asks to allow the one reminder before the trial ends.
/// Back (from the flow) returns to the paywall.
struct TrialReminderStep: View {
    let allow: () -> Void
    let skip: () -> Void

    @Environment(\.onboardingSurface) private var surface

    /// The prototype draws the bell at 220 of its 390 points.
    private static let bellHeight: CGFloat = 300
    private static let smallestBell: CGFloat = 140

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Get your trial reminder?", tableName: "Paywall",
                         comment: "Trial reminder step, after the paywall: the headline.")
                        .shippedFont(.headline)
                        .foregroundStyle(surface.primaryText)
                        .accessibilityAddTraits(.isHeader)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Spacing.xl)
                    // Labelled, as Go ship's flame is: the audit reads a
                    // hidden field of dots as text nobody can reach.
                    DotField(shape: .symbol(.bell), tint: surface.primaryText,
                             label: Text("Bell", tableName: "Paywall",
                                         comment: "Trial reminder step: VoiceOver's name for the bell made of dots."))
                        .frame(maxWidth: .infinity)
                        .frame(height: bellHeight(in: proxy.size))
                    Spacer(minLength: Spacing.xl)
                    Text("We’ll send one notification, \(TrialReminder.daysBefore) days before your trial ends.",
                         tableName: "Paywall",
                         comment: "Trial reminder step: under the bell. The number is how many days before the trial ends.")
                        .shippedFont(.lede)
                        .foregroundStyle(surface.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: Spacing.xl)
                    buttons
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.top, Spacing.l)
                .padding(.bottom, Spacing.m)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .testMarker("paywall.reminder")
    }

    private var buttons: some View {
        VStack(spacing: Spacing.s) {
            Button(action: allow) {
                ArrowLabel(Text("Allow notifications", tableName: "Paywall",
                                comment: "Trial reminder step: asks iOS to allow notifications."))
            }
            .buttonStyle(surface.buttonStyle)
            .accessibilityIdentifier("paywall.reminder.allow")
            Button(action: skip) {
                Text("Not now", tableName: "Paywall", comment: "Trial reminder step: goes on without the reminder.")
                    .shippedFont(.button)
                    .foregroundStyle(surface.primaryText)
                    .frame(maxWidth: .infinity, minHeight: Size.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("paywall.reminder.notNow")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// The prototype's size, smaller on a short screen or at large text.
    private func bellHeight(in size: CGSize) -> CGFloat {
        let byWidth = Self.bellHeight * size.width / 390
        let byHeight = size.height * 0.35
        return max(Self.smallestBell, min(Self.bellHeight, byWidth, byHeight))
    }
}

#if DEBUG
/// The step alone, for the scene launcher and the accessibility audit.
struct TrialReminderScene: View {
    var body: some View {
        TrialReminderStep(allow: {}, skip: {})
            .environment(\.onboardingSurface, .brand)
            .background(Color.brand.ignoresSafeArea())
    }
}

#Preview { TrialReminderScene().onFixture(.notSetUp) }
#endif
