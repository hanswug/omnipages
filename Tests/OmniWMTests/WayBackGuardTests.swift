// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

final class WayBackGuardTests: XCTestCase {
    func testTheTestRunnerItselfArmsNothing() {
        XCTAssertNil(WayBackGuard.script(in: .main))
    }

    func testOmniPagesRunsItsBundledScriptAsAGuard() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let called = root.appendingPathComponent("called")
        let bundle = try makeBundle(
            in: root,
            identifier: "com.hanswug.omnipages",
            script: "echo \"$1\" >'\(called.path).part' && /bin/mv '\(called.path).part' '\(called.path)'"
        )

        WayBackGuard.arm(bundle: bundle)

        let deadline = Date(timeIntervalSinceNow: failureBound)
        while !FileManager.default.fileExists(atPath: called.path), Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(try String(contentsOf: called, encoding: .utf8), "guard\n")
    }

    func testAnotherAppsBundleIsLeftAlone() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let bundle = try makeBundle(in: root, identifier: "com.example.other", script: "exit 0")

        XCTAssertNil(WayBackGuard.script(in: bundle))
    }

    private func makeBundle(in root: URL, identifier: String, script: String) throws -> Bundle {
        let app = root.appendingPathComponent("Fixture.app")
        let resources = app.appendingPathComponent("Contents/Resources")
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        let plist = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": identifier], format: .xml, options: 0
        )
        try plist.write(to: app.appendingPathComponent("Contents/Info.plist"))
        try Data(script.utf8).write(to: resources.appendingPathComponent("way-back.sh"))
        return try XCTUnwrap(Bundle(url: app))
    }
}
