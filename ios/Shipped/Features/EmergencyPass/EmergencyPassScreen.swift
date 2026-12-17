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

    /// The real time `model.now` was read at, so the running countdown can
    /// move every second between the model's quarter-hour ticks. Under a
    /// fixture, whose clock stands still, it counts on from the fixture's
    /// time.
    @State private var anchor: ClockAnchor?
    /// Counts the passes started here, for the haptic.
    @State private var started = 0
    @State private var failed = false

    var body: some View {
        ScrollView {
            content
                .padding(.horizontal, Spacing.screen)
                .padding(.vertical, Spacing.l)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(.canvas)
        .navigationTitle(PassCopy.title)
        .toolbar(.hidden, for: .navigationBar)
        .haptic(.passStarted, trigger: started)
        .onChange(of: model.now, initial: true) { _, now in
            anchor = ClockAnchor(model: now, real: .now)
        }
        .task(id: model.now) {
            guard model.isLive else { return }
            await PassActivityController.endFinished(at: model.now)
        }
    }

    private var content: some View {
        // Every second while the pass runs, and only then. One timeline
        // in every state, so the page keeps its identity as the pass
        // starts.
        let isRunning = model.pass?.isRunning == true
        return TimelineView(.animation(minimumInterval: 1, paused: !isRunning)) { context in
            page(at: isRunning ? anchor?.time(at: context.date) ?? model.now : model.now)
        }
    }

    /// The page as it stands at `now`: the countdown can reach the pass's
    /// end before the model next reloads.
    private func page(at now: Date) -> some View {
        let pass = (try? PassRules.availability(uses: model.passUses, now: now, dayEnd: model.settings.dayEnd.value,
                                                timeZone: model.timeZone)) ?? model.pass ?? .available
        return PassPage(pass: pass, now: now, timeZone: model.timeZone, failed: failed) {
            if usePass() {
                started += 1
                failed = false
            } else {
                failed = true
            }
        }
    }

    /// Uses the pass now, if it is still available: reads the store and the
    /// clock afresh first, since the screen may have stood open for a while
    /// or another device may have used it. Saving writes the use to the
    /// synced store and decides the lock; then this device schedules the
    /// pass's end and starts its Live Activity. Returns whether it started.
    private func usePass() -> Bool {
        model.reload()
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

/// A moment on the model's clock and the real time it was read at.
private struct ClockAnchor {
    let model: Date
    let real: Date

    func time(at real: Date) -> Date {
        model.addingTimeInterval(max(0, real.timeIntervalSince(self.real)))
    }
}

/// One state of the pass, laid out.
private struct PassPage: View {
    let pass: PassAvailability
    let now: Date
    let timeZone: TimeZone
    /// Using the pass failed last time.
    let failed: Bool
    let use: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PassCopy.title
                .shippedFont(.eyebrow)
                .foregroundStyle(.textSecondary)
                .accessibilityAddTraits(.isHeader)
            switch pass {
            case .available:
                available
            case .running(let use):
                running(use)
            case .used(let use, let nextAt):
                used(use, nextAt: nextAt)
            }
        }
    }

    private var available: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading(PassCopy.headline, PassCopy.lede)
            PassHoldRing(use: use)
            .padding(.vertical, Spacing.xxl)
            footnote(failed ? PassCopy.useFailed : PassCopy.passesLeft(1))
        }
    }

    private func running(_ use: PassUse) -> some View {
        let left = max(0, use.endsAt.timeIntervalSince(now))
        return VStack(alignment: .leading, spacing: 0) {
            heading(PassCopy.running, PassCopy.locksAgain(at: use.endsAt, timeZone: timeZone))
            PassRing(fraction: left / PassRules.duration) {
                Text(Duration.seconds(left.rounded(.up)), format: .time(pattern: .minuteSecond))
                    .shippedFont(.stat)
                    .monospacedDigit()
                PassCopy.left
                    .shippedFont(.footnote)
                    .foregroundStyle(.textSecondary)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(PassCopy.minutesLeft(Int((left / 60).rounded(.up))))
            .accessibilityIdentifier("pass.running")
            .padding(.vertical, Spacing.xxl)
        }
    }

    private func used(_ use: PassUse, nextAt: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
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
            .padding(.vertical, Spacing.xxl)
            VStack(spacing: Spacing.m) {
                PassCopy.nextPass(nextAt, timeZone: timeZone)
                    .shippedFont(.title)
                    .foregroundStyle(.textPrimary)
                PassCopy.onePerWeek
                    .shippedFont(.lede)
                    .foregroundStyle(.textSecondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
        }
    }

    private func heading(_ title: Text, _ lede: Text) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            title
                .shippedFont(.headline)
                .foregroundStyle(.textPrimary)
            lede
                .shippedFont(.lede)
                .foregroundStyle(.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, Spacing.m)
    }

    private func footnote(_ text: Text) -> some View {
        text
            .shippedFont(.footnote)
            .foregroundStyle(.textSecondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }
}

private extension PassAvailability {
    var isRunning: Bool {
        if case .running = self { return true }
        return false
    }
}

extension AppModel {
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
