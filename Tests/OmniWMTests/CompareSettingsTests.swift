// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import ApplicationServices
@testable import OmniWM
import XCTest

/// The comparison with OmniHW runs both apps on Scripts/compare/settings.luau. An app that rejects the file
/// falls back to the defaults, which tile every window on the screen, so a cut key has to fail here first.
@MainActor
final class CompareSettingsTests: XCTestCase {
    private func lines() throws -> [String] {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Scripts/compare/settings.luau")
        return try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
    }

    /// What the harness gives OmniPages: every line but the ones marked for OmniHW.
    private func export() throws -> SettingsExport {
        let own = try lines().filter { !$0.hasSuffix("-- OmniHW") }.joined(separator: "\n")
        return try SettingsLuauDocument(Data(own.utf8)).export
    }

    private func facts(_ bundleId: String, title: String) -> WindowRuleFacts {
        WindowRuleFacts(
            appName: "App",
            ax: AXWindowFacts(
                role: kAXWindowRole as String,
                subrole: kAXStandardWindowSubrole as String,
                title: title,
                hasCloseButton: true,
                hasFullscreenButton: true,
                fullscreenButtonEnabled: true,
                hasZoomButton: true,
                hasMinimizeButton: true,
                appPolicy: .regular,
                bundleId: bundleId,
                attributeFetchSucceeded: true,
                isMain: false,
                isModal: false
            ),
            sizeConstraints: nil,
            windowServer: nil
        )
    }

    func testTheSettingsLoadAsTheHarnessExpectsThem() throws {
        let export = try export()

        XCTAssertTrue(export.ipcEnabled)
        XCTAssertFalse(export.hotkeysEnabled)
        XCTAssertFalse(export.animationsEnabled)
        XCTAssertFalse(export.workspaceBar.enabled)
        XCTAssertEqual(export.gaps.size, 8)
        XCTAssertEqual(export.workspaceConfigurations.map(\.name), ["1", "2"])
        XCTAssertEqual(export.workspacePaddingPresets.map(\.name), ["Narrow", "Low"])
    }

    func testBothAppsStepThroughTheSameSizes() throws {
        let old = try XCTUnwrap(lines().first {
            $0.contains("containerPrimarySpanPresets") && $0.hasSuffix("-- OmniHW")
        })
        let listed = old.drop { $0 != "{" }.dropFirst().prefix { $0 != "}" }
            .split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }

        XCTAssertFalse(listed.isEmpty)
        XCTAssertEqual(try export().sizing.presets, listed)
    }

    func testOnlyTheTestWindowsTile() throws {
        let engine = WindowRuleEngine()
        engine.rebuild(rules: try export().appRules)

        func disposition(_ bundleId: String, title: String) -> WindowDecisionDisposition {
            engine.decision(for: facts(bundleId, title: title), token: nil, appFullscreen: false).disposition
        }

        XCTAssertEqual(disposition("com.apple.Safari", title: "A page"), .floating)
        XCTAssertEqual(disposition("com.apple.finder", title: ""), .floating)
        XCTAssertEqual(disposition("com.hanswug.omnipages.compare", title: "compare pages 1"), .managed)
    }
}
