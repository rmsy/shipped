// LaunchOptions.swift
import Foundation

/// How the app was asked to start. Debug builds read launch arguments; a
/// release build always starts normally.
///
/// - `-scene <name> [-fixture <name>]`: one registered screen alone, on a
///   fixture (the scene's first if none is named), skipping onboarding and
///   the network.
/// - `-fixture <name>`: the whole app on a fixture.
/// - `-scenes`: the list of every scene, to open one from.
/// - `-remoteFlag <key> <value>`, any number of them, with any of the above:
///   Remote Config's values (`remoteFlags`).
enum LaunchOptions: Equatable {
    case normal
    case scene(name: String, fixture: String?)
    case fixture(String)
    case sceneList

    static var current: LaunchOptions {
        #if DEBUG
        return parse(ProcessInfo.processInfo.arguments)
        #else
        return .normal
        #endif
    }

    /// Remote Config's values for a launch on a fixture, by key. Empty in a
    /// release build. A normal launch reads the live config instead.
    static var remoteFlags: [String: String] {
        remoteFlags(from: ProcessInfo.processInfo.arguments, debug: isDebugBuild)
    }

    /// Each `-remoteFlag <key> <value>`; the last wins when a key repeats. As
    /// in `parse`, a key or value that starts with "-" is the next flag, and
    /// a flag without its value is ignored.
    static func remoteFlags(from arguments: [String], debug: Bool) -> [String: String] {
        guard debug else { return [:] }
        var flags: [String: String] = [:]
        for index in arguments.indices.dropLast(2) where arguments[index] == "-remoteFlag" {
            let (key, value) = (arguments[index + 1], arguments[index + 2])
            if !key.hasPrefix("-"), !value.hasPrefix("-") { flags[key] = value }
        }
        return flags
    }

    static func parse(_ arguments: [String]) -> LaunchOptions {
        func value(after flag: String) -> String? {
            guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else {
                return nil
            }
            let value = arguments[index + 1]
            return value.hasPrefix("-") ? nil : value
        }
        if arguments.contains("-scenes") { return .sceneList }
        if let scene = value(after: "-scene") { return .scene(name: scene, fixture: value(after: "-fixture")) }
        if let fixture = value(after: "-fixture") { return .fixture(fixture) }
        return .normal
    }
}

#if DEBUG
private let isDebugBuild = true
#else
private let isDebugBuild = false
#endif
