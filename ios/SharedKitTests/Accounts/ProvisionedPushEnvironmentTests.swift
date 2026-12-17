// ProvisionedPushEnvironmentTests.swift
import XCTest
@testable import SharedKit

/// The push environment comes from the provisioning profile, not the build
/// configuration.
final class ProvisionedPushEnvironmentTests: XCTestCase {
    /// A profile as Apple ships one: a property list inside a signature.
    private func profile(aps: String?) -> Data {
        let entitlement = aps.map { "<key>aps-environment</key><string>\($0)</string>" } ?? ""
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>Name</key><string>match Development</string>\
        <key>Entitlements</key><dict>\(entitlement)<key>get-task-allow</key><true/></dict></dict></plist>
        """
        return Data([0x30, 0x82, 0x3a, 0x00, 0x06, 0x09]) + Data(plist.utf8) + Data([0xa0, 0x82, 0x01, 0x00])
    }

    func testADevelopmentProfileUsesTheSandbox() {
        XCTAssertEqual(ProvisionedPushEnvironment.environment(profile: profile(aps: "development"), isSimulator: false),
                       .sandbox)
    }

    func testADistributionProfileUsesProduction() {
        XCTAssertEqual(ProvisionedPushEnvironment.environment(profile: profile(aps: "production"), isSimulator: true),
                       .production)
    }

    func testNoProfileIsProductionOnADeviceAndTheSandboxInTheSimulator() {
        XCTAssertEqual(ProvisionedPushEnvironment.environment(profile: nil, isSimulator: false), .production)
        XCTAssertEqual(ProvisionedPushEnvironment.environment(profile: nil, isSimulator: true), .sandbox)
    }

    func testAProfileWithoutPushFallsBackTheSameWay() {
        XCTAssertNil(ProvisionedPushEnvironment.apsEnvironment(in: profile(aps: nil)))
        XCTAssertEqual(ProvisionedPushEnvironment.environment(profile: profile(aps: nil), isSimulator: false),
                       .production)
        XCTAssertEqual(ProvisionedPushEnvironment.environment(profile: Data("garbage".utf8), isSimulator: true),
                       .sandbox)
    }
}
