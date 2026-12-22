// Announcements.swift
import Accessibility
import SwiftUI
import UIKit

/// When VoiceOver says an announcement, next to whatever else it is saying.
enum AnnouncementTiming: Equatable, Sendable {
    /// At once and to the end. For a change that also moves VoiceOver's
    /// focus, such as a button giving way to another or a page opening on
    /// top: the focus's own speech would cut an ordinary announcement off.
    case now
    /// After what VoiceOver is saying. For a change that comes with speech
    /// of its own, such as an adjusted value, which it mustn't cut off.
    case afterSpeech
}

/// Says to VoiceOver what changed on a page that stays the same page.
/// Announce with `.announces(_:trigger:timing:)`, not by posting to
/// VoiceOver yourself. It says nothing while VoiceOver is off. Tests put
/// their own in the environment.
struct Announcer: Sendable {
    var isVoiceOverOn: @MainActor @Sendable () -> Bool
    var post: @MainActor @Sendable (String, AnnouncementTiming) -> Void

    static let live = Announcer(
        isVoiceOverOn: { UIAccessibility.isVoiceOverRunning },
        post: { words, timing in
            var announcement = AttributedString(words)
            announcement.accessibilitySpeechAnnouncementPriority = timing == .now ? .high : .low
            AccessibilityNotification.Announcement(announcement).post()
        }
    )

    /// Says `words` as one announcement, with a pause between them: two
    /// announcements in a row could cut each other off.
    @MainActor
    func announce(_ words: [String], timing: AnnouncementTiming = .now) {
        guard !words.isEmpty, isVoiceOverOn() else { return }
        post(words.joined(separator: "\n"), timing)
    }
}

extension EnvironmentValues {
    /// What `.announces(_:trigger:timing:)` speaks through.
    @Entry var announcer = Announcer.live
}

extension View {
    /// Says `words`, the ones the change put on screen, each time `trigger`
    /// changes. With no words it says nothing, as when a line goes away.
    func announces<Trigger: Equatable>(_ words: [String], trigger: Trigger,
                                       timing: AnnouncementTiming = .now) -> some View {
        modifier(AnnouncesModifier(words: words, trigger: trigger, timing: timing))
    }
}

private struct AnnouncesModifier<Trigger: Equatable>: ViewModifier {
    let words: [String]
    let trigger: Trigger
    let timing: AnnouncementTiming

    @Environment(\.announcer) private var announcer

    func body(content: Content) -> some View {
        content.onChange(of: trigger) { announcer.announce(words, timing: timing) }
    }
}
