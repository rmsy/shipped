// SecondDevicePages.swift
import SwiftUI
import SharedKit

/// Welcome back (board DeviceWelcome): the user's data is here; the button
/// starts this device's setup, and "Start fresh instead" offers to begin
/// again from the goal, after asking.
struct WelcomeBackPage: View {
    let flow: SecondDeviceFlowModel

    @State private var confirmingStartFresh = false

    var body: some View {
        SecondDevicePageLayout(
            headline: Text("Welcome back.", tableName: "SecondDevice",
                           comment: "Second device's first page: the headline."),
            detail: Text("Your goal, streak and history are here from iCloud. Pick the apps to lock on this device and you’re set.",
                         tableName: "SecondDevice",
                         comment: "Second device's first page: the line under the headline. 'Device' varies: iPhone, iPad."),
            id: "welcome"
        ) {
            SecondDeviceMainButton(flow: flow)
            SaveFailedLine(isShown: flow.saveFailed)
            TextLinkButton(
                Text("Start fresh instead", tableName: "SecondDevice",
                     comment: "Second device's first page: hides earlier history and runs setup from the goal, after asking."),
                id: "secondDevice.startFresh"
            ) { confirmingStartFresh = true }
        }
        .confirmationDialog(
            Text("Start fresh?", tableName: "SecondDevice",
                 comment: "Second device, asking before starting fresh: the title."),
            isPresented: $confirmingStartFresh,
            titleVisibility: .visible
        ) {
            Button(role: .destructive) { flow.startFresh() } label: {
                Text("Start fresh", tableName: "SecondDevice",
                     comment: "Second device, asking before starting fresh: hides earlier history and runs setup from the goal.")
            }
            .accessibilityIdentifier("secondDevice.startFresh.confirm")
        } message: {
            Text("Earlier history will be hidden on all your devices. Your GitHub accounts stay linked.",
                 tableName: "SecondDevice",
                 comment: "Second device, asking before starting fresh: what starting fresh does.")
        }
    }
}

/// Finish setup (board DeviceFinish): what is left to do on this device,
/// each marked once done, and the button for the next. Shown from the
/// second open on, and when the user goes back from a step.
struct FinishSetupPage: View {
    let flow: SecondDeviceFlowModel

    @Environment(AppModel.self) private var model

    var body: some View {
        SecondDevicePageLayout(
            headline: Text("Finish setup on this device.", tableName: "SecondDevice",
                           comment: "Finish setup page: the headline. 'Device' varies: iPhone, iPad."),
            detail: Text("Your goal, streak and history are already here.", tableName: "SecondDevice",
                         comment: "Finish setup page: the line under the headline."),
            id: "finishSetup"
        ) {
            VStack(spacing: 0) {
                ForEach(SecondDeviceStep.allCases, id: \.self) { step in
                    SecondDeviceRule()
                    ChecklistRow(step: step, isDone: step.isDone(on: model.device))
                }
            }
            .padding(.top, Spacing.xl)
        } buttons: {
            SecondDeviceMainButton(flow: flow)
            SaveFailedLine(isShown: flow.saveFailed)
            Text("Nothing is locked on this device until you finish.", tableName: "SecondDevice",
                 comment: "Finish setup page: under the button. 'Device' varies: iPhone, iPad.")
                .shippedFont(.button)
                .foregroundStyle(OnboardingSurface.brand.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("secondDevice.nothingLocked")
        }
    }
}

/// A row of the checklist: a ring, filled with a check once done.
private struct ChecklistRow: View {
    let step: SecondDeviceStep
    let isDone: Bool

    @Environment(\.onboardingSurface) private var surface
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // At accessibility sizes the ring goes above the words, so they
        // keep the width.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.xs))
            : AnyLayout(HStackLayout(spacing: Spacing.m))
        layout {
            // The shape changes as well as the colour.
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                .symbolRenderingMode(.palette)
                .foregroundStyle(isDone ? surface.background : surface.secondaryText, surface.primaryText)
                .shippedFont(.title3)
                .accessibilityHidden(true)
            title
                .shippedFont(.emphasis)
                .foregroundStyle(surface.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Spacing.m)
        .frame(minHeight: Size.minimumHitTarget)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isDone
            ? Text("Done", tableName: "SecondDevice", comment: "VoiceOver: a Finish setup row whose step is done.")
            : Text("Not done", tableName: "SecondDevice", comment: "VoiceOver: a Finish setup row whose step is still to do."))
        .accessibilityIdentifier("secondDevice.row.\(step.rawValue)")
    }

    private var title: Text {
        switch step {
        case .screenTime:
            return Text("Allow Screen Time", tableName: "SecondDevice",
                        comment: "Second device: allowing Screen Time on this device, as a Finish setup row and as the button that starts the step.")
        case .chooseApps:
            return Text("Pick apps to lock on this device", tableName: "SecondDevice",
                        comment: "Finish setup page: the row for picking apps. 'Device' varies: iPhone, iPad.")
        }
    }
}

/// Signed in to a different iCloud account than the data on this device:
/// merge the two, or not now. Not on the boards; built to match them.
struct OtherICloudAccountPage: View {
    let flow: SecondDeviceFlowModel

    @State private var merging = false

    var body: some View {
        SecondDevicePageLayout(
            headline: Text("This device uses a different iCloud account.", tableName: "SecondDevice",
                           comment: "Second device, signed in to another iCloud account than its data's: the headline. 'Device' varies: iPhone, iPad."),
            detail: Text("Merge the Shipped data on this device into it?", tableName: "SecondDevice",
                         comment: "Second device, signed in to another iCloud account: the question. 'Device' varies: iPhone, iPad."),
            id: "otherICloudAccount"
        ) {
            Button {
                merging = true
                Task {
                    await flow.mergeICloud()
                    merging = false
                }
            } label: {
                Text("Merge", tableName: "SecondDevice",
                     comment: "Second device, signed in to another iCloud account: merges this device's data into it.")
            }
            .buttonStyle(.shippedOnBrand)
            .disabled(merging)
            .accessibilityIdentifier("secondDevice.iCloud.merge")
            TextLinkButton(
                Text("Not now", tableName: "SecondDevice",
                     comment: "Second device, signed in to another iCloud account: goes on without merging."),
                id: "secondDevice.iCloud.notNow"
            ) { flow.keepICloudApart() }
            .disabled(merging)
        }
    }
}

/// Welcome back and finish setup's button: the next step, or Finish once
/// both are done.
private struct SecondDeviceMainButton: View {
    let flow: SecondDeviceFlowModel

    @Environment(\.onboardingSurface) private var surface

    var body: some View {
        Button { flow.goOn() } label: { label }
            .buttonStyle(surface.buttonStyle)
            .accessibilityIdentifier("secondDevice.continue")
    }

    private var label: Text {
        switch flow.nextStep {
        case .screenTime:
            return Text("Allow Screen Time", tableName: "SecondDevice",
                        comment: "Second device: allowing Screen Time on this device, as a Finish setup row and as the button that starts the step.")
        case .chooseApps:
            return Text("Pick apps", tableName: "SecondDevice",
                        comment: "Second device: the button that starts the step for picking apps to lock.")
        case nil:
            return Text("Finish", tableName: "SecondDevice",
                        comment: "Second device: the button once both steps are done; shows the app.")
        }
    }
}

/// A save that failed, under the button that tried. The flow announces it.
struct SaveFailedLine: View {
    let isShown: Bool

    @Environment(\.onboardingSurface) private var surface

    var body: some View {
        if isShown {
            Text(Self.words)
                .shippedFont(.message)
                .foregroundStyle(surface.primaryText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("secondDevice.saveFailed")
        }
    }

    static var words: String {
        String(localized: "Couldn’t save. Try again.", table: "SecondDevice",
               comment: "Second device: a save failed; the same button tries again.")
    }
}

/// The boards' quiet second action under the main button: bold text in
/// the page's secondary colour, as wide as the page.
private struct TextLinkButton: View {
    let title: Text
    let id: String
    let action: () -> Void

    @Environment(\.onboardingSurface) private var surface

    init(_ title: Text, id: String, action: @escaping () -> Void) {
        self.title = title
        self.id = id
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            title
                .shippedFont(.button)
                .foregroundStyle(surface.secondaryText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: Size.minimumHitTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

/// The boards' rule between rows on orange: the text's colour, faint.
private struct SecondDeviceRule: View {
    @Environment(\.onboardingSurface) private var surface

    var body: some View {
        Rectangle()
            .fill(surface.primaryText.opacity(0.14))
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// The boards' page on orange: the headline and its line low on the
/// screen, anything else under them, then the buttons. It all scrolls at
/// large text sizes or on a short screen.
struct SecondDevicePageLayout<Content: View, Buttons: View>: View {
    let headline: Text
    let detail: Text
    /// The page's name in its elements' identifiers.
    let id: String
    @ViewBuilder let content: Content
    @ViewBuilder let buttons: Buttons

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: Spacing.xxl)
                    VStack(alignment: .leading, spacing: Spacing.s) {
                        headline
                            .shippedFont(.headline)
                            .foregroundStyle(Self.surface.primaryText)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("secondDevice.\(id).headline")
                        detail
                            .shippedFont(.lede)
                            .foregroundStyle(Self.surface.secondaryText)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    content
                    VStack(spacing: Spacing.m) { buttons }
                        .padding(.top, Spacing.xxl)
                }
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.m)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height, alignment: .topLeading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { Self.surface.background.ignoresSafeArea() }
        .environment(\.onboardingSurface, Self.surface)
        // Dark type on the orange, in dark mode too.
        .statusBar(on: Self.surface.statusBarScheme)
    }

    /// The boards' pages are all on orange.
    private static var surface: OnboardingSurface { .brand }
}

extension SecondDevicePageLayout where Content == EmptyView {
    /// A page with nothing between its headline and its buttons.
    init(headline: Text, detail: Text, id: String, @ViewBuilder buttons: () -> Buttons) {
        self.init(headline: headline, detail: detail, id: id, content: { EmptyView() }, buttons: buttons)
    }
}
