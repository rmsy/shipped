// FeedbackDetails.swift
import Foundation
import SharedKit

/// What a feedback email says about the app, the phone and the user's
/// settings, so a report can be acted on without asking back. It names
/// only kinds and counts: never a token, link key, account or repo name,
/// email address or commit message. It is built from the whole snapshot
/// so its test can hand it all of those and check that none gets through.
///
/// The lines are in English whatever the app's language, since they are
/// read by support, not by the user.
struct FeedbackDetails: Equatable, Sendable {
    struct Line: Equatable, Sendable {
        let name: String
        let value: String
    }

    let lines: [Line]

    /// One "Name: value" per line.
    var text: String {
        lines.map { "\($0.name): \($0.value)" }.joined(separator: "\n")
    }

    init(snapshot: AppSnapshot, context: Context) {
        let settings = snapshot.settings
        let accounts = snapshot.activeAccounts
        let toReconnect = accounts.count(where: { $0.state == .needsReconnect })
        lines = [
            Line(name: "App", value: "\(context.appVersion) (\(context.build))"),
            Line(name: "iOS", value: context.system),
            Line(name: "Device", value: context.model),
            Line(name: "Locale", value: context.locale),
            Line(name: "Language", value: context.language),
            Line(name: "Goal", value: String(settings.goal.value)),
            Line(name: "Day end", value: Self.clock(settings.dayEnd.value)),
            Line(name: "Days", value: Self.days(settings.countingDays.value.days)),
            Line(name: "Branch rule", value: settings.branchRule.value.rawValue),
            Line(name: "Notifications", value: settings.notifications.value.rawValue),
            Line(name: "Accounts",
                 value: toReconnect == 0 ? String(accounts.count) : "\(accounts.count), \(toReconnect) to reconnect"),
            Line(name: "Screen Time", value: Self.screenTime(snapshot.device)),
        ]
    }

    /// "04:00", on a 24-hour clock.
    static func clock(_ dayEnd: DayEnd) -> String {
        let minutes = dayEnd.minutesAfterMidnight
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    /// "mon tue wed thu fri", Monday first.
    static func days(_ days: Set<Weekday>) -> String {
        days.sorted().map { String($0.rawValue.prefix(3)) }.joined(separator: " ")
    }

    static func screenTime(_ device: DeviceSetup?) -> String {
        guard let device else { return "not set up" }
        return device.screenTimeAllowed ? "allowed" : "not allowed"
    }

    /// What the details say about the app and the phone, apart from the
    /// store: read from the system by `current`, fixed in tests.
    struct Context: Equatable, Sendable {
        var appVersion: String
        var build: String
        var system: String
        var model: String
        var locale: String
        /// The language the app is showing, which can differ from the
        /// locale's when the app has no translation for it.
        var language: String

        static var current: Context {
            let info = Bundle.main.infoDictionary ?? [:]
            let os = ProcessInfo.processInfo.operatingSystemVersion
            return Context(
                appVersion: info["CFBundleShortVersionString"] as? String ?? "?",
                build: info["CFBundleVersion"] as? String ?? "?",
                system: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
                model: modelIdentifier,
                locale: Locale.current.identifier,
                language: Bundle.main.preferredLocalizations.first ?? "?"
            )
        }

        /// The model's identifier, such as "iPhone17,1"; on the simulator,
        /// the model it simulates.
        static var modelIdentifier: String {
            if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
                return "\(simulated) (Simulator)"
            }
            var system = utsname()
            uname(&system)
            return withUnsafeBytes(of: system.machine) { bytes in
                String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
            }
        }
    }
}
