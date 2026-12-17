// PassRing.swift
import SwiftUI
import SharedKit

/// The pass's ring, from the Pass board: a 210-point circle with a
/// 10-point track, filled in orange from the top, clockwise, by `fraction`,
/// with its lines in the middle. It grows with the text, up to the width it
/// is given.
struct PassRing<Content: View>: View {
    let fraction: Double
    @ViewBuilder let content: Content

    @ScaledMetric(relativeTo: .largeTitle) private var side: CGFloat = 210
    private let lineWidth: CGFloat = 10

    var body: some View {
        ZStack {
            Circle()
                .stroke(.hairline, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0), 1))
                .stroke(.brand, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: Spacing.xs) {
                content
            }
            .foregroundStyle(.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .padding(lineWidth + Spacing.l)
        }
        .padding(lineWidth / 2)
        .frame(maxWidth: side)
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: .infinity)
    }
}

/// The ring that uses the pass: press and hold for 1.6 seconds while it
/// fills; letting go early empties it and nothing happens. At the end, the
/// pass is used (the screen plays the haptic).
///
/// VoiceOver, Switch Control and Voice Control activate it instead, which
/// asks to confirm first.
struct PassHoldRing: View {
    let use: () -> Void

    /// How long to hold, from the board.
    static let holdDuration: TimeInterval = 1.6

    @State private var progress: Double = 0
    @State private var isHolding = false
    @State private var confirming = false

    var body: some View {
        PassRing(fraction: progress) {
            PassRingNumber(Int(PassRules.duration / 60).formatted(.number))
                .shippedFont(.numeral)
            (isHolding ? PassCopy.keepHolding : PassCopy.holdToUse)
                .shippedFont(.footnote)
                .foregroundStyle(.textSecondary)
        }
        .scaleEffect(isHolding ? 0.95 : 1)
        .shippedAnimation(Motion.press, value: isHolding)
        .contentShape(Circle())
        .onLongPressGesture(minimumDuration: Self.holdDuration, maximumDistance: Size.minimumHitTarget) {
            finish()
        } onPressingChanged: { pressing in
            pressing ? begin() : cancel()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PassCopy.holdLabel)
        .accessibilityHint(PassCopy.holdHint)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { confirming = true }
        .accessibilityIdentifier("pass.hold")
        .alert(PassCopy.confirmTitle, isPresented: $confirming) {
            Button(action: use) { PassCopy.confirmUse }
            Button(role: .cancel) {} label: { PassCopy.confirmCancel }
        } message: {
            PassCopy.confirmMessage
        }
    }

    /// The finger went down: fill the ring over the hold. The fill shows
    /// progress, not movement, so it stays under Reduce Motion.
    private func begin() {
        isHolding = true
        withAnimation(.linear(duration: Self.holdDuration)) { progress = 1 }
    }

    /// The finger lifted or moved off before the end.
    private func cancel() {
        guard isHolding else { return }
        isHolding = false
        withAnimation(.easeOut(duration: 0.35)) { progress = 0 }
    }

    /// Held to the end. Whichever of this and the finger lifting comes
    /// first, the ring ends empty: if the pass started, the page has moved
    /// on; if it didn't, the ring is ready again.
    private func finish() {
        isHolding = false
        use()
        progress = 0
    }
}

/// A number for the ring, with its style's tight tracking between the
/// digits but none after the last: tracking after the last digit makes the
/// text narrower than its ink, and SwiftUI cuts the digit off (as on You,
/// #241).
struct PassRingNumber: View {
    let value: String

    init(_ value: String) {
        self.value = value
    }

    var body: some View {
        if let last = value.last {
            Text(verbatim: String(value.dropLast())) + Text(verbatim: String(last)).tracking(0)
        } else {
            Text(verbatim: value)
        }
    }
}
