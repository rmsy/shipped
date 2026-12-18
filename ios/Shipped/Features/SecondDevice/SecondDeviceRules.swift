// SecondDeviceRules.swift
import Foundation
import SharedKit

/// The two things a second device sets up for itself, in order: Screen
/// Time, then the apps to lock (#111's steps). Everything else came from
/// iCloud.
enum SecondDeviceStep: String, CaseIterable, Codable, Sendable {
    case screenTime
    case chooseApps

    /// Whether this device already has what the step asks for.
    func isDone(on device: DeviceSetup?) -> Bool {
        switch self {
        case .screenTime: return device?.screenTimeAllowed == true
        case .chooseApps: return device?.appSelection != nil
        }
    }

    /// The first step not done yet; nil once both are.
    static func next(on device: DeviceSetup?) -> SecondDeviceStep? {
        allCases.first { !$0.isDone(on: device) }
    }
}

/// What the second-device flow shows. Pure: it reads only what it is given.
enum SecondDevicePage: Equatable, Sendable {
    /// This device is signed in to a different iCloud account than the
    /// data it holds: merge the two?
    case otherICloudAccount
    /// The first time: welcome back, and a way to start fresh.
    case welcome
    /// Afterwards, until setup is finished: what is left to do.
    case finishSetup
    /// One of the two steps.
    case step(SecondDeviceStep)
    /// The user chose to start fresh: the onboarding, from the goal.
    case startedFresh

    /// - Parameters:
    ///   - progress: what this device saved of the flow.
    ///   - iCloud: iCloud sync's status.
    ///   - answeredICloud: the user answered the iCloud question this
    ///     launch, so it isn't asked again until the next.
    ///   - step: the step on screen, if one is.
    static func current(progress: SecondDeviceProgress, iCloud: CloudSyncStatus, answeredICloud: Bool,
                        step: SecondDeviceStep?) -> SecondDevicePage {
        if progress.startedFresh { return .startedFresh }
        if iCloud == .differentAccount, !answeredICloud { return .otherICloudAccount }
        if let step { return .step(step) }
        return progress.welcomed ? .finishSetup : .welcome
    }
}

/// "Start fresh instead": earlier history hides on every device, linked
/// accounts stay, and onboarding runs from the goal.
enum StartingFresh {
    /// The onboarding steps a fresh start doesn't show: the practice, and
    /// GitHub, whose accounts stay linked. It starts at the daily goal.
    static let skippedSteps: Set<OnboardingStep> = {
        let all = OnboardingStep.allCases
        let goal = all.firstIndex(of: .dailyGoal) ?? all.startIndex
        return Set(all[..<goal])
    }()

    /// The synced markers with history before `today` hidden from `now` on
    /// (#105's marker), the rest as they were.
    static func markers(_ markers: SyncedMarkers, today: DayKey, now: Date) -> SyncedMarkers {
        var markers = markers
        markers.startFresh = StartFresh.marker(from: today, at: now)
        return markers
    }
}

/// How long a device with nothing set up waits for iCloud before showing
/// onboarding, so a returning user on a slow connection isn't taken for a
/// new one. Pure.
enum ICloudWaitRule {
    /// "A few seconds": long enough for a slow first answer, short enough
    /// that a new user offline isn't kept waiting long.
    static let limit: Duration = .seconds(5)

    /// Waits until iCloud has answered or the limit has passed, and only
    /// before onboarding has started on this device: once it has, the
    /// user has been through this wait already.
    static func waits(hasAnswered: Bool, timedOut: Bool, onboardingStarted: Bool) -> Bool {
        !hasAnswered && !timedOut && !onboardingStarted
    }
}
