// Analytics.swift
import Foundation
import FirebaseAnalytics

/// Every analytics event the app sends, typed, so none can carry a repo
/// name, a username or an email: parameters are numbers and names from our
/// own enums only. A ticket that needs an event adds a case here.
enum AnalyticsEvent: Equatable {
    /// A tab became visible.
    case tabShown(AppTab)

    var name: String {
        switch self {
        case .tabShown: return "tab_shown"
        }
    }

    var parameters: [String: AnalyticsValue] {
        switch self {
        case .tabShown(let tab): return ["tab": .name(tab.rawValue)]
        }
    }
}

/// A parameter's value: a count, or a name from one of our enums.
enum AnalyticsValue: Equatable {
    case count(Int)
    case name(String)

    var firebaseValue: Any {
        switch self {
        case .count(let value): return value
        case .name(let value): return value
        }
    }
}

/// Where events go: Firebase Analytics, or nowhere when the app runs on
/// fixtures.
@MainActor
enum Analytics {
    static var isEnabled = true

    static func log(_ event: AnalyticsEvent) {
        guard isEnabled else { return }
        FirebaseAnalytics.Analytics.logEvent(event.name, parameters: event.parameters.mapValues(\.firebaseValue))
    }
}
