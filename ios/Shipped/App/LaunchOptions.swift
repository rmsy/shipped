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
