// EmergencyPassScreen.swift
import SwiftUI
import SharedKit

/// The emergency pass: one a week, hold to use, one hour (#101). Opens from
/// Settings only. Three states, from the Pass and PassUsed boards and, for
/// the running state the boards don't draw, the Pass board's own running
/// ring: available (press and hold the ring), running (the time left and
/// when apps lock again), used (when, and when the next pass comes).
///
/// VoiceOver and Switch Control can't press and hold, so activating the
/// ring with them asks to confirm instead: just as deliberate, one step
/// more.
struct EmergencyPassScreen: View {
    @Environment(AppModel.self) private var model

    /// Counts the passes started here, for the haptic.
    @State private var started = 0
    @State private var failed = false
    @State private var scroll = ScrollPosition(edge: .top)

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                PassPage(pass: model.pass ?? .available, modelNow: model.now, timeZone: model.timeZone,
                         failed: failed, use: use, ended: { await model.refresh() })
                    .padding(.horizontal, Spacing.screen)
                    .padding(.vertical, Spacing.l)
                    .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollPosition($scroll)
            // At large text sizes the ring is reached by scrolling, and the
            // next state's page is shorter: its ring would end up off screen.
            .onChange(of: model.pass) { scroll.scrollTo(edge: .top) }
        }
        .background(.canvas)
        // The board's small title at the top is the bar's, so Settings'
        // back button and swipe stay.
        .navigationTitle(PassCopy.title)
        .navigationBarTitleDisplayMode(.inline)
        .haptic(.passStarted, trigger: started)
        .task(id: model.now) {
            guard model.isLive else { return }
            await PassActivityController.endFinished(at: model.now)
        }
    }

    private func use() {
        if usePass() {
            started += 1
            failed = false
        } else {
            failed = true
        }
    }

    /// Uses the pass now, if it is still available: reads the store and the
    /// clock afresh first, since the screen may have stood open for a while
    /// or another device may have used it. Saving writes the use to the
    /// synced store and decides the lock; then this device schedules the
    /// pass's end and starts its Live Activity. Returns whether it started.
    private func usePass() -> Bool {
        model.reload()
        // A failed read leaves the last clock and uses: a pass started
        // from them could start in the past and end early.
        guard model.loadError == nil else { return false }
        let now = model.now
        do {
            guard let use = try PassRules.use(at: now, uses: model.passUses, dayEnd: model.settings.dayEnd.value,
                                              timeZone: model.timeZone, deviceID: model.device?.deviceID) else {
                // Used already, here or on another device: the page shows it.
                return false
            }
            try model.save(.passUse(use))
            if model.isLive { PassActivityController.passStarted(use, now: now) }
            return true
        } catch {
            return false
        }
    }
}

/// One state of the pass, laid out.
private struct PassPage: View {
    let pass: PassAvailability
    let modelNow: Date
    let timeZone: TimeZone
    /// Using the pass failed last time.
    let failed: Bool
    let use: () -> Void
    /// The running pass's countdown reached its end: decides the lock again,
    /// in case Screen Time's callback is late, and reads the store and the
    /// clock afresh, which shows the used state.
    let ended: () async -> Void

    var body: some View {
        switch pass {
        case .available:
            available
        case .running(let use):
            running(use)
        case .used(let use, let nextAt):
            used(use, nextAt: nextAt)
        }
    }

    private var available: some View {
        PassPageLayout(heading: .available) {
            PassHoldRing(use: use)
        } bottom: {
            (failed ? PassCopy.useFailed : PassCopy.passesLeft(1))
                .shippedFont(.footnote)
                .foregroundStyle(.textSecondary)
        }
    }

    private func running(_ use: PassUse) -> some View {
        PassPageLayout(heading: .running) {
            PassCountdownRing(use: use, modelNow: modelNow, ended: ended)
        } bottom: {
            PassCopy.locksAgain(at: use.endsAt, timeZone: timeZone)
                .shippedFont(.lede)
                .foregroundStyle(.textSecondary)
        }
    }

    private func used(_ use: PassUse, nextAt: Date) -> some View {
        PassPageLayout(heading: nil) {
            PassRing(fraction: 0) {
                PassCopy.used
                    .shippedFont(.headline)
                Text(PassCopy.usedAt(use.startedAt, timeZone: timeZone))
                    .shippedFont(.footnote)
                    .foregroundStyle(.textSecondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(PassCopy.usedLabel(use.startedAt, timeZone: timeZone))
            .accessibilityIdentifier("pass.used")
        } bottom: {
            PassCopy.nextPass(nextAt, timeZone: timeZone)
                .shippedFont(.title)
                .foregroundStyle(.textPrimary)
            PassCopy.onePerWeek
                .shippedFont(.lede)
                .foregroundStyle(.textSecondary)
        }
    }
}

/// The text at the top of the page.
private struct PassHeading: View {
    let headline: Text
    var lede: Text?

    static var available: PassHeading { PassHeading(headline: PassCopy.headline, lede: PassCopy.lede) }
    static var running: PassHeading { PassHeading(headline: PassCopy.running) }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            headline
                .shippedFont(.headline)
                .foregroundStyle(.textPrimary)
            lede?
                .shippedFont(.lede)
                .foregroundStyle(.textSecondary)
        }
    }
}

/// The page's frame, the same in every state: a heading at the top, the ring
/// in the middle and the rest of the text at the bottom. The space above and
/// below the ring is shared equally, and every state keeps room for the
/// tallest heading, so the ring stays put when the state changes. At
/// accessibility sizes that room would be most of a screen: there each state
/// takes only what it needs, and the page scrolls.
private struct PassPageLayout<Ring: View, Bottom: View>: View {
    let heading: PassHeading?
    @ViewBuilder let ring: Ring
    @ViewBuilder let bottom: Bottom

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                if !dynamicTypeSize.isAccessibilitySize {
                    PassHeading.available.hidden()
                    PassHeading.running.hidden()
                }
                heading
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, Spacing.m)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            ring
                // Its own height always: a page that scrolls would squeeze it.
                .fixedSize(horizontal: false, vertical: true)
                // The least space around it. Small at the regular sizes, so
                // the ring stays centered on a short phone.
                .padding(.vertical, dynamicTypeSize.isAccessibilitySize ? Spacing.xxl : Spacing.l)
            VStack(spacing: Spacing.m) { bottom }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
    }
}

/// The running pass's ring: the time left, every second, emptying as the
/// hour runs out. The model's clock moves only at quarter hours, so the
/// ring counts on from `modelNow` by the real time since it was read; under
/// a fixture, whose clock stands still, it counts on from the fixture's
/// time. At the pass's end it calls `ended`.
private struct PassCountdownRing: View {
    let use: PassUse
    let modelNow: Date
    let ended: () async -> Void

    @State private var anchor: ClockAnchor?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = timeLeft(at: context.date)
            PassRing(fraction: left / PassRules.duration) {
                Text(trackedNumber: Duration.seconds(left.rounded(.up)).formatted(.time(pattern: .minuteSecond)))
                    .shippedFont(.stat)
                    .monospacedDigit()
                PassCopy.left
                    .shippedFont(.footnote)
                    .foregroundStyle(.textSecondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(PassCopy.minutesLeft(Int((left / 60).rounded(.up))))
            .accessibilityIdentifier("pass.running")
        }
        .onChange(of: modelNow, initial: true) { _, now in
            anchor = ClockAnchor(model: now, real: .now)
        }
        .task(id: use.endsAt) {
            guard (try? await Task.sleep(for: .seconds(timeLeft(at: .now)))) != nil else { return }
            await ended()
        }
    }

    /// The seconds left at the real time `real`, never below zero.
    private func timeLeft(at real: Date) -> TimeInterval {
        let now = anchor?.time(at: real) ?? modelNow
        return max(0, use.endsAt.timeIntervalSince(now))
    }
}

/// A moment on the model's clock and the real time it was read at.
private struct ClockAnchor {
    let model: Date
    let real: Date

    func time(at real: Date) -> Date {
        model.addingTimeInterval(max(0, real.timeIntervalSince(self.real)))
    }
}

private extension AppModel {
    /// Whether the model reads the real store, as opposed to a fixture in
    /// a preview, a test or the scene launcher. Only then does using the
    /// pass reach Screen Time and the Lock Screen.
    var isLive: Bool { source is StoreSource }
}

#if DEBUG
#Preview("Available") {
    EmergencyPassScreen().onFixture(.threeOfFive)
}

#Preview("Running") {
    EmergencyPassScreen().onFixture(.passRunning)
}

#Preview("Used") {
    EmergencyPassScreen().onFixture(.passUsed)
}
#endif
