// OnboardingStep.swift
import SwiftUI
import SharedKit

/// The 13 steps of onboarding, in the order they run.
enum OnboardingStep: String, CaseIterable, Codable, Hashable, Sendable {
    // #109: what distracts you, and the practice ship.
    case distractions
    case practiceLocked
    case practiceUnlocked
    case practiceDayTwo
    // #110: GitHub, the goal, the promise and the days.
    case connectGitHub
    case dailyGoal
    case promise
    case countingDays
    // #111: Screen Time, the apps and notifications.
    case screenTime
    case chooseApps
    case notifications
    // #52.
    case paywall
    // #108.
    case goShip

    /// 1 to 13, as the progress shows it.
    var number: Int { (Self.numbers[self] ?? 0) + 1 }

    static let count = allCases.count
    private static let numbers = Dictionary(uniqueKeysWithValues: allCases.enumerated().map { ($1, $0) })

    /// The background the step sits on, from the onboarding prototype's
    /// palette for it. A step can change it while it shows with
    /// `.onboardingSurface(_:)`, as the practice's day two does.
    var surface: OnboardingSurface {
        switch self {
        case .distractions, .practiceLocked, .practiceDayTwo, .connectGitHub, .paywall:
            return .brand
        case .practiceUnlocked, .dailyGoal, .promise, .countingDays, .screenTime, .chooseApps,
             .notifications, .goShip:
            return .canvas
        }
    }

    /// Whether what the step asks for is already there, so it is skipped:
    /// a GitHub account is connected (linked, with the App installed for it),
    /// or Screen Time is allowed. Skipped
    /// steps are skipped going back too.
    func isSatisfied(by snapshot: AppSnapshot) -> Bool {
        switch self {
        case .connectGitHub: return !LinkedAccounts.installed(snapshot.settings).isEmpty
        case .screenTime: return snapshot.device?.screenTimeAllowed == true
        default: return false
        }
    }
}

/// What a step sits on: the brand orange, or the screen's own background.
enum OnboardingSurface: Hashable, Sendable {
    case brand
    case canvas

    var background: Color {
        switch self {
        case .brand: return .brand
        case .canvas: return .canvas
        }
    }

    /// Headlines, the back button and the step number.
    var primaryText: Color {
        switch self {
        case .brand: return .onBrand
        case .canvas: return .textPrimary
        }
    }

    var secondaryText: Color {
        switch self {
        case .brand: return .onBrandSecondary
        case .canvas: return .textSecondary
        }
    }

    /// The current step's mark in the progress.
    var accent: Color {
        switch self {
        case .brand: return .onBrand
        case .canvas: return .brandText
        }
    }

    /// The step's main button.
    var buttonStyle: ShippedButtonStyle {
        switch self {
        case .brand: return .shippedOnBrand
        case .canvas: return .shippedPrimary
        }
    }

    /// What the status bar sits on: light for the orange, so its type is
    /// dark in dark mode too; the system's own on the screen's background.
    var statusBarScheme: ColorScheme? {
        switch self {
        case .brand: return .light
        case .canvas: return nil
        }
    }
}

/// Which step comes next, before, and on opening the app. Pure: it reads
/// only what it is given.
enum OnboardingNavigation {
    /// The first step not finished and not already satisfied; Go ship once
    /// every other one is.
    static func resume(completed: Set<OnboardingStep>, snapshot: AppSnapshot) -> OnboardingStep {
        OnboardingStep.allCases.first { !completed.contains($0) && !$0.isSatisfied(by: snapshot) } ?? .goShip
    }

    /// The step after `step`, skipping satisfied ones; nil after Go ship.
    static func next(after step: OnboardingStep, snapshot: AppSnapshot) -> OnboardingStep? {
        let all = OnboardingStep.allCases
        guard let index = all.firstIndex(of: step) else { return nil }
        return all[(index + 1)...].first { !$0.isSatisfied(by: snapshot) }
    }

    /// The step before `step`, skipping satisfied ones. Nil on the first
    /// step, as in the prototype, and on Go ship: the paywall is done by
    /// then and isn't shown again.
    static func previous(before step: OnboardingStep, snapshot: AppSnapshot) -> OnboardingStep? {
        guard step != .goShip else { return nil }
        let all = OnboardingStep.allCases
        guard let index = all.firstIndex(of: step) else { return nil }
        return all[..<index].last { !$0.isSatisfied(by: snapshot) }
    }
}
