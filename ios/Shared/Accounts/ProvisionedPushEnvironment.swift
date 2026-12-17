// ProvisionedPushEnvironment.swift
import Foundation

/// The push environment this build really uses, read from its provisioning
/// profile rather than guessed from the build configuration: a debug build
/// signed for distribution, or a release build signed for development,
/// still gets its pushes.
public enum ProvisionedPushEnvironment {
    /// This build's environment, from the app's embedded profile, read
    /// once.
    public static let current: PushEnvironment = {
        let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
            .flatMap { try? Data(contentsOf: $0) }
        #if targetEnvironment(simulator)
        let isSimulator = true
        #else
        let isSimulator = false
        #endif
        return environment(profile: profile, isSimulator: isSimulator)
    }()

    /// The environment `profile` grants as its `aps-environment`
    /// entitlement. Without a profile, or without that entitlement, a
    /// simulator uses the sandbox and a device production, as App Store
    /// builds, which carry no profile, do.
    public static func environment(profile: Data?, isSimulator: Bool) -> PushEnvironment {
        switch profile.flatMap(apsEnvironment(in:)) {
        case "development": return .sandbox
        case "production": return .production
        default: return isSimulator ? .sandbox : .production
        }
    }

    /// The `aps-environment` entitlement in a provisioning profile: a
    /// property list wrapped in a signature, read without checking it.
    static func apsEnvironment(in profile: Data) -> String? {
        guard let start = profile.range(of: Data("<?xml".utf8)),
              let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                  from: profile.subdata(in: start.lowerBound..<end.upperBound), format: nil
              ) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any] else {
            return nil
        }
        return entitlements["aps-environment"] as? String
    }
}
