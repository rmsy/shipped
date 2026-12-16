// Motion.swift
// The animations the boards use, each with what it becomes under Reduce
// Motion. The boards themselves turn every animation off under Reduce
// Motion; here movement goes, and a fade stays where it says something.
import SwiftUI
import UIKit

struct MotionToken {
    let name: String
    /// The animation as the boards draw it.
    let animation: Animation
    /// Under Reduce Motion: nil changes at once.
    let reduced: Animation?

    func resolved(reduceMotion: Bool) -> Animation? {
        reduceMotion ? reduced : animation
    }
}

enum Motion {
    /// Today's fill rising, with its overshoot: 0.9 s,
    /// cubic-bezier(.25, 1.3, .4, 1). Reduced: changes at once.
    static let fill = MotionToken(
        name: "fill",
        animation: .timingCurve(0.25, 1.3, 0.4, 1, duration: 0.9),
        reduced: nil
    )
    /// Something arriving with a bounce (the boards' "pop"): 0.55 s,
    /// cubic-bezier(.3, 1.5, .5, 1). Reduced: a fade.
    static let pop = MotionToken(
        name: "pop",
        animation: .timingCurve(0.3, 1.5, 0.5, 1, duration: 0.55),
        reduced: .easeOut(duration: 0.3)
    )
    /// A press, as on the pass's hold button: 0.3 s, same curve as pop.
    /// Reduced: changes at once.
    static let press = MotionToken(
        name: "press",
        animation: .timingCurve(0.3, 1.5, 0.5, 1, duration: 0.3),
        reduced: nil
    )
    /// History's lens following a finger: 0.35 s,
    /// cubic-bezier(.3, 1.3, .5, 1). Reduced: changes at once.
    static let select = MotionToken(
        name: "select",
        animation: .timingCurve(0.3, 1.3, 0.5, 1, duration: 0.35),
        reduced: nil
    )
    /// Content rising into place: 0.5 s, cubic-bezier(.2, .9, .3, 1).
    /// Reduced: a fade. Pair with `.shippedTransition(.rise)`.
    static let rise = MotionToken(
        name: "rise",
        animation: .timingCurve(0.2, 0.9, 0.3, 1, duration: 0.5),
        reduced: .easeOut(duration: 0.3)
    )
    /// A bar or line growing: 0.8 s, cubic-bezier(.2, .9, .3, 1).
    /// Reduced: changes at once.
    static let grow = MotionToken(
        name: "grow",
        animation: .timingCurve(0.2, 0.9, 0.3, 1, duration: 0.8),
        reduced: nil
    )
    /// A colour change (the count turning black as the goal is met): 0.4 s
    /// ease. Not movement, so the same under Reduce Motion.
    static let colorChange = MotionToken(
        name: "colorChange",
        animation: .easeInOut(duration: 0.4),
        reduced: .easeInOut(duration: 0.4)
    )
    /// A cross-fade (switching the share art): 0.3 s ease. The same under
    /// Reduce Motion.
    static let fade = MotionToken(
        name: "fade",
        animation: .easeInOut(duration: 0.3),
        reduced: .easeInOut(duration: 0.3)
    )

    /// How long the recap's commits take to stream past.
    static let streamDuration: Double = 3.6
    /// The recap's commits streaming up the screen, slow then fast: 3.6 s,
    /// cubic-bezier(.6, 0, .9, .4). Reduced: nothing streams; the recap
    /// shows its lines standing still.
    static let stream = MotionToken(
        name: "stream",
        animation: .timingCurve(0.6, 0, 0.9, 0.4, duration: streamDuration),
        reduced: nil
    )

    static let all: [MotionToken] = [fill, pop, press, select, rise, grow, colorChange, fade, stream]
}

/// How a view enters and leaves. Each moves only without Reduce Motion;
/// with it, each is a fade.
enum ShippedTransition {
    /// Rising 16 points as it fades in.
    case rise
    /// Growing from 86% as it fades in.
    case pop

    func transition(reduceMotion: Bool) -> AnyTransition {
        guard !reduceMotion else { return .opacity }
        switch self {
        case .rise: return .opacity.combined(with: .offset(y: 16))
        case .pop: return .opacity.combined(with: .scale(scale: 0.86))
        }
    }
}

private struct ShippedTransitionModifier: ViewModifier {
    let kind: ShippedTransition
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transition(kind.transition(reduceMotion: reduceMotion))
    }
}

private struct ShippedAnimationModifier<Value: Equatable>: ViewModifier {
    let token: MotionToken
    let value: Value
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(token.resolved(reduceMotion: reduceMotion), value: value)
    }
}

extension View {
    /// Sets how the view enters and leaves, honouring Reduce Motion.
    func shippedTransition(_ kind: ShippedTransition) -> some View {
        modifier(ShippedTransitionModifier(kind: kind))
    }

    /// Animates changes to `value` with a motion token, or its Reduce
    /// Motion alternative.
    func shippedAnimation<Value: Equatable>(_ token: MotionToken, value: Value) -> some View {
        modifier(ShippedAnimationModifier(token: token, value: value))
    }
}

/// `withAnimation` for a motion token, honouring Reduce Motion.
func withShippedAnimation<Result>(
    _ token: MotionToken,
    reduceMotion: Bool = UIAccessibility.isReduceMotionEnabled,
    _ body: () throws -> Result
) rethrows -> Result {
    try withAnimation(token.resolved(reduceMotion: reduceMotion), body)
}
