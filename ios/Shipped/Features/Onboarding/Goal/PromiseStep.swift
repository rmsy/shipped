// PromiseStep.swift
import SwiftUI
import SharedKit

/// Step 7, the promise: the goal in words, signed with a finger, then
/// "I promise". Initials can be typed instead, and VoiceOver and Switch
/// Control sign with the pad's own action. Nothing about the signature is
/// kept: the step only waits for one. Once promised the page turns orange
/// for a moment, and the flow goes on.
struct PromiseStep: View {
    @Environment(AppModel.self) private var model
    @Environment(\.onboarding) private var onboarding

    @State private var signature: Signature
    @State private var initials = ""
    @State private var isTyping = false
    @State private var isMade = false

    /// How long the promise stands before the flow goes on, as in the
    /// prototype.
    private static let pause: Duration = .milliseconds(900)

    init(signature: Signature = Signature()) {
        _signature = State(initialValue: signature)
    }

    private var isSigned: Bool {
        isTyping ? !initials.trimmingCharacters(in: .whitespaces).isEmpty : signature.isSigned
    }

    var body: some View {
        OnboardingScaffold { size in
            let scale = GoalPageScale.scale(for: size)
            VStack(spacing: 0) {
                PromiseWords(goal: model.goal, scale: scale)
                Spacer(minLength: Spacing.s)
                SignatureField(signature: $signature, initials: $initials, isTyping: isTyping)
                    .frame(height: 170 * scale)
                    .allowsHitTesting(!isMade)
                Spacer(minLength: Spacing.s)
                if isMade {
                    PromiseMade()
                } else {
                    SignatureTools(isTyping: $isTyping, hasInk: isTyping ? !initials.isEmpty : !signature.isEmpty) {
                        signature.clear()
                        initials = ""
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
        } buttons: {
            PromiseButton { promise() }
                .disabled(!isSigned || isMade)
                // Its space stays, so the page doesn't move.
                .opacity(isMade ? 0 : 1)
                .accessibilityHidden(isMade)
        }
        .onboardingSurface(isMade ? .brand : .canvas)
        .haptic(.promiseMade, trigger: isMade)
        .task(id: isMade) {
            guard isMade else { return }
            // Cancelled when the user goes back meanwhile.
            guard (try? await Task.sleep(for: Self.pause)) != nil else { return }
            onboarding.finish()
        }
    }

    private func promise() {
        guard isSigned, !isMade else { return }
        withShippedAnimation(Motion.colorChange) { isMade = true }
        AccessibilityNotification.Announcement(PromiseMade.text).post()
    }
}

/// "I promise to ship 5 commits a day.", the number as large as the goal
/// step's. VoiceOver reads it as one heading.
private struct PromiseWords: View {
    let goal: Int
    let scale: CGFloat

    @Environment(\.onboardingSurface) private var surface
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(spacing: Spacing.s) {
            Text("Your promise", tableName: "OnboardingGoal", comment: "Promise step: the small line at the top.")
                .shippedFont(.rowValue)
                .foregroundStyle(surface.accent)
            Text("I promise to ship", tableName: "OnboardingGoal",
                 comment: "Promise step: above the large number, as 'I promise to ship 5 commits a day.'")
                .shippedFont(.title)
                .foregroundStyle(surface.primaryText)
            GoalNumber(goal: goal, locale: locale)
                .fill(surface.accent)
                .frame(height: (goal < 10 ? 199 : 160) * scale)
                .padding(.vertical, Spacing.xs)
            Text(verbatim: Self.unit(goal))
                .shippedFont(.title)
                .foregroundStyle(surface.primaryText)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("I promise to ship \(goal) commits a day.", tableName: "OnboardingGoal",
                                 comment: "Promise step: the promise as VoiceOver reads it, with the goal."))
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("promise.words")
    }

    private static func unit(_ goal: Int) -> String {
        String(localized: "promise unit \(goal)", table: "OnboardingGoal",
               comment: "Promise step: the words under the large number, ending the sentence, as 'commits a day.' The number itself isn't in the text; use it only for the plural.")
    }
}

/// Where the promise is signed: a line to write on with a finger, or a
/// field for initials.
private struct SignatureField: View {
    @Binding var signature: Signature
    @Binding var initials: String
    let isTyping: Bool

    @Environment(\.onboardingSurface) private var surface
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var isFocused: Bool
    @State private var size: CGSize = .zero
    /// The stroke being drawn: where it began, and whether it writes or
    /// scrolls the page. Nil with the pen up.
    @State private var stroke: (start: CGPoint, writes: Bool)?

    private static let longestInitials = 6

    var body: some View {
        ZStack {
            if isTyping { field } else { pad }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(surface.secondaryText)
                .frame(height: 1)
                .padding(.bottom, Spacing.l)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .onChange(of: isTyping) { isFocused = isTyping }
    }

    private var pad: some View {
        ZStack {
            if signature.isEmpty { Self.prompt.foregroundStyle(surface.secondaryText) }
            SignatureInk(signature: signature)
                .foregroundStyle(surface.accent)
        }
        .shippedFont(.countUnit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        // At accessibility sizes the page scrolls under the pad: a finger
        // moving up or down there scrolls, and only one moving sideways
        // writes.
        .gesture(writing(from: 0), including: dynamicTypeSize.isAccessibilitySize ? .subviews : .all)
        .simultaneousGesture(writing(from: 10), including: dynamicTypeSize.isAccessibilitySize ? .all : .subviews)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(signature.isSigned
            ? Text("Signature", tableName: "OnboardingGoal",
                   comment: "Promise step: VoiceOver's name for the signature once there is one.")
            : Self.prompt)
        .accessibilityValue(signature.isSigned ? Text(verbatim: Self.signed) : Text(verbatim: ""))
        .accessibilityAddTraits(signature.isSigned ? [] : .isButton)
        // Signs without drawing, for VoiceOver, Switch Control and a
        // keyboard.
        .accessibilityAction { sign() }
        .accessibilityIdentifier("promise.pad")
    }

    private var field: some View {
        TextField(text: $initials) {
            Text("Your initials", tableName: "OnboardingGoal",
                 comment: "Promise step: the empty field for typing initials in place of a signature.")
        }
        .shippedFont(.headline)
        .foregroundStyle(surface.accent)
        .multilineTextAlignment(.center)
        .textInputAutocapitalization(.characters)
        .autocorrectionDisabled()
        .submitLabel(.done)
        .focused($isFocused)
        .onChange(of: initials) { _, typed in
            if typed.count > Self.longestInitials { initials = String(typed.prefix(Self.longestInitials)) }
        }
        .accessibilityIdentifier("promise.initials")
    }

    private static var prompt: Text {
        Text("Sign here", tableName: "OnboardingGoal",
             comment: "Promise step: on the empty line to sign with a finger, and VoiceOver's name for it; VoiceOver's double tap signs.")
    }

    private static var signed: String {
        String(localized: "Signed", table: "OnboardingGoal",
               comment: "Promise step: VoiceOver's value for the signature, and what it says after signing.")
    }

    /// Writes once the finger has moved `distance`.
    private func writing(from distance: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: distance)
            .onChanged { value in
                if let stroke, stroke.start == value.startLocation {
                    if stroke.writes { signature.add(value.location, time: value.time, in: size) }
                } else {
                    let writes = distance == 0 || abs(value.translation.width) > abs(value.translation.height)
                    stroke = (value.startLocation, writes)
                    if writes { signature.begin(at: value.location, time: value.time, in: size) }
                }
            }
            .onEnded { _ in stroke = nil }
    }

    private func sign() {
        guard !signature.isSigned else { return }
        withShippedAnimation(Motion.fade) { signature = .drawn(in: size) }
        AccessibilityNotification.Announcement(Self.signed).post()
    }
}

/// Under the line: typing or drawing, and Clear once there is something to
/// clear.
private struct SignatureTools: View {
    @Binding var isTyping: Bool
    let hasInk: Bool
    let clear: () -> Void

    @Environment(\.onboardingSurface) private var surface

    var body: some View {
        HStack {
            Button { isTyping.toggle() } label: {
                Image(systemName: isTyping ? "signature" : "keyboard")
                    .shippedFont(.emphasis)
                    .frame(minWidth: Size.minimumHitTarget, minHeight: Size.minimumHitTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(isTyping
                ? Text("Draw signature", tableName: "OnboardingGoal",
                       comment: "Promise step: VoiceOver's name for the button that goes back to signing with a finger.")
                : Text("Type initials", tableName: "OnboardingGoal",
                       comment: "Promise step: VoiceOver's name for the button that types initials in place of a signature."))
            .accessibilityIdentifier("promise.type")
            Spacer(minLength: Spacing.s)
            if hasInk {
                Button(action: clear) {
                    Text("Clear", tableName: "OnboardingGoal",
                         comment: "Promise step: removes the signature, to start over.")
                        .shippedFont(.eyebrow)
                        .frame(minWidth: Size.minimumHitTarget, minHeight: Size.minimumHitTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("promise.clear")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(surface.accent)
    }
}

/// "Promise made", with a check, while the page is orange.
private struct PromiseMade: View {
    @Environment(\.onboardingSurface) private var surface

    static var text: String {
        String(localized: "Promise made", table: "OnboardingGoal",
               comment: "Promise step: for a moment after 'I promise', under the signature.")
    }

    var body: some View {
        Label { Text(verbatim: Self.text) } icon: { Image(systemName: "checkmark") }
            .shippedFont(.emphasis)
            .foregroundStyle(surface.primaryText)
            .frame(maxWidth: .infinity, minHeight: Size.minimumHitTarget)
            .shippedTransition(.rise)
            .accessibilityIdentifier("promise.made")
    }
}

private struct PromiseButton: View {
    let action: () -> Void

    @Environment(\.onboardingSurface) private var surface

    var body: some View {
        Button(action: action) {
            Text("I promise", tableName: "OnboardingGoal",
                 comment: "Promise step: the button that makes the promise, once it is signed.")
        }
        .buttonStyle(surface.buttonStyle)
        .accessibilityIdentifier("onboarding.continue")
    }
}

#if DEBUG
#Preview("Promise") {
    OnboardingStepHost(.promise).onFixture(.threeOfFive, inNavigationStack: false)
}
#Preview("Promise, signed") {
    OnboardingStepHost(.promise) { PromiseStep(signature: .sample) }
        .onFixture(.threeOfFive, inNavigationStack: false)
}
#endif
