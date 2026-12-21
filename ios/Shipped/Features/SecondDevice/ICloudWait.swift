// ICloudWait.swift
import SwiftUI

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
    /// Nil until decided on first showing; then whether the wait is on.
    /// It ends only once the model has read the store again, so what
    /// iCloud brought decides the page before onboarding can show.
    @State private var waiting: Bool?

    var body: some View {
        if waiting == false {
            content
        } else {
            ICloudWaitPage().task { await wait() }
        }
    }

    private func wait() async {
        let onboardingStarted = !OnboardingProgressStore.store(for: model).load().completed.isEmpty
        guard ICloudWaitRule.waits(hasAnswered: model.iCloud.hasAnswered(), onboardingStarted: onboardingStarted) else {
            waiting = false
            return
        }
        waiting = true
        let deadline = ContinuousClock.now.advanced(by: ICloudWaitRule.limit)
        while !model.iCloud.hasAnswered(), ContinuousClock.now < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard !Task.isCancelled else { return }
        // iCloud's data is in the store before it answers.
        model.reload()
        waiting = false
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
        .statusBar(on: OnboardingSurface.brand.statusBarScheme)
    }
}
