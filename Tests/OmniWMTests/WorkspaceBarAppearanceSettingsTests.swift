// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

final class WorkspaceBarAppearanceSettingsTests: XCTestCase {
    func testAppearanceDefaultsAndRoundTrips() throws {
        var export = SettingsExport.defaults()
        XCTAssertFalse(export.workspaceBar.transparentBackground)
        XCTAssertFalse(export.workspaceBar.solidBlackBackground)

        export.workspaceBar.transparentBackground = true
        export.workspaceBar.solidBlackBackground = true
        let data = try SettingsLuauDocument.initialSource(export)
        let source = String(decoding: data, as: UTF8.self)

        XCTAssertTrue(source.contains("transparentBackground = true"))
        XCTAssertTrue(source.contains("solidBlackBackground = true"))
        let decoded = try SettingsLuauFixture.decode(data)
        XCTAssertTrue(decoded.workspaceBar.transparentBackground)
        XCTAssertTrue(decoded.workspaceBar.solidBlackBackground)
    }

    func testOmittedAppearanceSettingsUseDefaults() throws {
        let data = try SettingsLuauDocument.initialSource(.defaults())
        let source = String(decoding: data, as: UTF8.self)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter {
                !$0.contains("transparentBackground") &&
                    !$0.contains("solidBlackBackground")
            }
            .joined(separator: "\n")

        let result = try SettingsLuauDocument(Data(source.utf8))

        XCTAssertFalse(result.export.workspaceBar.transparentBackground)
        XCTAssertFalse(result.export.workspaceBar.solidBlackBackground)
    }

    func testCurrentSchemaRejectsInvalidAppearanceType() throws {
        var export = SettingsExport.defaults()
        export.monitorBarSettings = [MonitorBarSettings(
            monitorName: "Built-in",
            transparentBackground: false,
            solidBlackBackground: false
        )]
        let source = String(decoding: try SettingsLuauDocument.initialSource(export), as: UTF8.self)
        for keyValue in [
            "transparentBackground = false",
            "solidBlackBackground = false"
        ] {
            let key = keyValue.components(separatedBy: " = ")[0]
            let matches = source.ranges(of: keyValue)
            XCTAssertEqual(matches.count, 2, key)
            for range in matches {
                var invalid = source
                invalid.replaceSubrange(range, with: "\(key) = \"invalid\"")
                XCTAssertThrowsError(try SettingsLuauFixture.decode(Data(invalid.utf8)), key)
            }
        }
    }

    func testMonitorAppearanceOverrideRoundTrips() throws {
        var export = SettingsExport.defaults()
        export.monitorBarSettings = [
            MonitorBarSettings(
                monitorName: "Built-in",
                transparentBackground: true,
                solidBlackBackground: true
            ),
            MonitorBarSettings(monitorName: "External")
        ]

        let decoded = try SettingsLuauFixture.decode(SettingsLuauDocument.initialSource(export))

        XCTAssertEqual(decoded.monitorBarSettings[0].transparentBackground, true)
        XCTAssertEqual(decoded.monitorBarSettings[0].solidBlackBackground, true)
        XCTAssertNil(decoded.monitorBarSettings[1].transparentBackground)
        XCTAssertNil(decoded.monitorBarSettings[1].solidBlackBackground)
    }

    @MainActor
    func testResolvedBarSettingsMergesAppearanceOverride() {
        let settings = makeSettingsStore()
        settings.workspaceBar.transparentBackground = false
        settings.workspaceBar.solidBlackBackground = false
        let monitor = Monitor(
            id: .init(displayId: 7),
            displayId: 7,
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
            hasNotch: true,
            name: "Built-in"
        )

        let resolved = settings.workspaceBar.resolved(for: monitor)
        XCTAssertFalse(resolved.transparentBackground)
        XCTAssertFalse(resolved.solidBlackBackground)

        settings.workspaceBar.update(
            MonitorBarSettings(
                monitorName: "Built-in",
                transparentBackground: true,
                solidBlackBackground: true
            ),
            for: monitor
        )

        let resolvedOverride = settings.workspaceBar.resolved(for: monitor)
        XCTAssertTrue(resolvedOverride.transparentBackground)
        XCTAssertTrue(resolvedOverride.solidBlackBackground)
    }

    @MainActor
    func testAppearanceSettingsApplyAndExport() {
        let settings = makeSettingsStore()
        var export = SettingsExport.defaults()
        export.workspaceBar.transparentBackground = true
        export.workspaceBar.solidBlackBackground = true

        settings.applyExport(export)

        XCTAssertEqual(settings.toExport().workspaceBar, export.workspaceBar)
        XCTAssertTrue(settings.workspaceBar.transparentBackground)
        XCTAssertTrue(settings.workspaceBar.solidBlackBackground)
    }

    @MainActor
    func testNilAppearanceOverrideFieldsFallBackToGlobalValues() {
        let cases: [(
            transparent: Bool,
            solidBlack: Bool
        )] = [
            (true, true),
            (false, false)
        ]
        for row in cases {
            let settings = makeSettingsStore()
            let monitor = makeMonitor()
            settings.workspaceBar.transparentBackground = row.transparent
            settings.workspaceBar.solidBlackBackground = row.solidBlack
            settings.workspaceBar.update(
                MonitorBarSettings(
                    monitorName: monitor.name, monitorDisplayUUID: monitor.displayUUID,
                    monitorDisplayId: monitor.displayId,
                    transparentBackground: false, solidBlackBackground: false
                ),
                for: monitor
            )
            let explicit = settings.workspaceBar.resolved(for: monitor)
            XCTAssertFalse(explicit.transparentBackground)
            XCTAssertFalse(explicit.solidBlackBackground)

            settings.workspaceBar.update(
                MonitorBarSettings(
                    monitorName: monitor.name, monitorDisplayUUID: monitor.displayUUID,
                    monitorDisplayId: monitor.displayId
                ),
                for: monitor
            )
            let fallback = settings.workspaceBar.resolved(for: monitor)
            XCTAssertEqual(fallback.transparentBackground, row.transparent)
            XCTAssertEqual(fallback.solidBlackBackground, row.solidBlack)
        }
    }
}

private extension WorkspaceBarAppearanceSettingsTests {
    @MainActor
    func makeSettingsStore() -> SettingsStore {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMBarAppearanceTests-\(UUID().uuidString)", isDirectory: true)
        return SettingsStore(
            persistence: SettingsFilePersistence(
                directory: root.appendingPathComponent("config", isDirectory: true),
                startWatching: false,
                deferSaves: false
            ),
            runtimeState: RuntimeStateStore(
                directory: root.appendingPathComponent("state", isDirectory: true),
                deferSaves: false
            ),
            autosaveEnabled: false
        )
    }

    func makeMonitor() -> Monitor {
        Monitor(
            id: .init(displayId: 7),
            displayId: 7,
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
            hasNotch: true,
            name: "Built-in"
        )
    }
}
