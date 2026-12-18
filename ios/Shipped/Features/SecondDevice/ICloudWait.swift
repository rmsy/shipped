// ICloudWait.swift
import SwiftUI
import SharedKit

/// Before onboarding on a device where it hasn't started: waits up to a few
/// seconds (`ICloudWaitRule.limit`) for iCloud's first answer, so a
/// returning user on a slow connection goes to welcome back, not through
/// onboarding. If iCloud brings their data meanwhile, the app turns to the
/// second-device flow (`FirstScreen.next`) and this never shows `content`.
/// Not on the boards; built to match them.
///
/// The shell wraps onboarding in it. On fixture data and under tests,
/// where iCloud sync doesn't run, iCloud has always answered.
struct ICloudWait<Content: View>: View {
    @ViewBuilder let content: Content

    @Environment(AppModel.self) private var model
    @State private var timedOut = false
    /// The wait showed. Then onboarding shows only once the model has
    /// read the store again (`released`), so what iCloud brought decides
    /// the page first.
    @State private var waited = false
    @State private var released = false

    var body: some View {
        let waits = ICloudWaitRule.waits(hasAnswered: model.iCloud.hasAnswered(), timedOut: timedOut,
                                         onboardingStarted: onboardingStarted)
        if waits || (waited && !released) {
            ICloudWaitPage()
                .onAppear { waited = true }
                .task {
                    try? await Task.sleep(for: ICloudWaitRule.limit)
                    timedOut = true
                }
                .onChange(of: waits) { _, waiting in
                    guard !waiting else { return }
                    // iCloud's data is in the store before it answers.
                    model.reload()
                    released = true
                }
        } else {
            content
        }
    }

    /// Onboarding finished a step on this device, on this launch or before.
    private var onboardingStarted: Bool {
        !OnboardingProgressStore.store(for: model).load().completed.isEmpty
    }
}

/// The wait: the brand's orange and a spinner, with what it waits for.
private struct ICloudWaitPage: View {
    var body: some View {
        VStack(spacing: Spacing.m) {
            ProgressView()
                .tint(Color.onBrand)
                .accessibilityHidden(true)
            Text("Checking iCloud…", tableName: "SecondDevice",
                 comment: "Shown for a few seconds on a new device while iCloud is asked for the user's data.")
                .shippedFont(.emphasis)
                .foregroundStyle(Color.onBrand)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("secondDevice.iCloudWait")
        }
        .padding(Spacing.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Color.brand.ignoresSafeArea() }
        .onboardingStatusBar(for: .brand)
    }
}
