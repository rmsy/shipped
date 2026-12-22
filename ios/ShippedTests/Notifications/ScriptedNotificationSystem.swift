// ScriptedNotificationSystem.swift
@testable import Shipped

/// iOS's notification permission, scripted: where it starts, and what its
/// prompt answers, which it shows only while iOS hasn't asked.
@MainActor
final class ScriptedNotificationSystem: NotificationSystem {
    private(set) var current: NotificationPermission
    private let answer: Bool
    /// How many times the app asked, whether or not the prompt showed.
    private(set) var asks = 0
    /// How many times the prompt showed.
    private(set) var prompts = 0
    /// How many times the Worker was told this device's state.
    private(set) var reports = 0
    /// Called as each report starts.
    var onReport: () -> Void = {}
    /// Reports that start while this is true don't finish until
    /// `releaseReports()`, as with no answer from the Worker.
    var holdsReports = false
    private var held: [CheckedContinuation<Void, Never>] = []

    init(_ permission: NotificationPermission, answer: Bool = true) {
        current = permission
        self.answer = answer
    }

    func permission() async -> NotificationPermission { current }

    func ask() async -> Bool {
        asks += 1
        guard current == .notAsked else { return current == .allowed }
        prompts += 1
        current = answer ? .allowed : .denied
        return answer
    }

    func reportState() async {
        reports += 1
        onReport()
        if holdsReports { await withCheckedContinuation { held.append($0) } }
    }

    func releaseReports() {
        holdsReports = false
        held.forEach { $0.resume() }
        held = []
    }
}
