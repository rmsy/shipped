// RemoteFlags.swift
import Foundation
import Observation
import FirebaseRemoteConfig

/// A Remote Config key and the value it has when the config doesn't set it,
/// or sets it to something malformed. A ticket that needs a key adds it in
/// an extension below, beside the others.
struct RemoteFlag<Value: Sendable>: Sendable {
    let key: String
    let fallback: Value
}

// Keys go here, beside the others.

extension RemoteFlag where Value == Bool {
    /// GitHub is having problems: Today shows the outage banner (#122).
    static let gitHubOutage = RemoteFlag(key: "github_outage", fallback: false)
}

extension RemoteFlag where Value == String {
    /// The outage banner's text by language, as JSON (`OutageBanner`); empty
    /// for the app's own text.
    static let gitHubOutageText = RemoteFlag(key: "github_outage_text", fallback: "")
    /// A message for every user on Today, as JSON (`MessageBanner`); empty
    /// for none.
    static let message = RemoteFlag(key: "message", fallback: "")
}

/// Remote Config's values, read through typed keys. Screens take it from the
/// environment (`@Environment(RemoteFlags.self)`); fixtures give it fixed
/// values and it never fetches. Only values the console set are kept, as
/// strings, and every read checks the value's type.
@MainActor
@Observable
final class RemoteFlags {
    private(set) var values: [String: String]
    private let fetches: Bool

    /// The live flags, from Remote Config. Reads nothing until `refresh()`.
    static func live() -> RemoteFlags { RemoteFlags(values: [:], fetches: true) }

    /// Fixed values, for fixtures and tests.
    static func fixed(_ values: [String: String] = [:]) -> RemoteFlags {
        RemoteFlags(values: values, fetches: false)
    }

    private init(values: [String: String], fetches: Bool) {
        self.values = values
        self.fetches = fetches
    }

    subscript(flag: RemoteFlag<Bool>) -> Bool {
        switch values[flag.key]?.lowercased() {
        case "true": return true
        case "false": return false
        default: return flag.fallback
        }
    }

    subscript(flag: RemoteFlag<Int>) -> Int {
        values[flag.key].flatMap { Int($0) } ?? flag.fallback
    }

    subscript(flag: RemoteFlag<String>) -> String {
        values[flag.key] ?? flag.fallback
    }

    /// Fetches and activates the config, then keeps the values it set. Quiet
    /// when it fails: the last values stay.
    func refresh() async {
        guard fetches else { return }
        let config = RemoteConfig.remoteConfig()
        guard (try? await config.fetchAndActivate()) != nil else { return }
        var fresh: [String: String] = [:]
        for key in config.allKeys(from: .remote) {
            fresh[key] = config.configValue(forKey: key).stringValue
        }
        values = fresh
    }
}
