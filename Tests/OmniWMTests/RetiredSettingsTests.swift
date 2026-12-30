// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import XCTest

@MainActor
final class RetiredSettingsTests: XCTestCase {
    // What 0.1.0 wrote and nothing reads any more, at the values its default file had.
    private static let defaults = [
        "windowLevel = \"popup\"", "fullWidth = false",
        "fullWidthNotchMode = \"rightOfNotch\"", "fullWidthIgnoresDock = false"
    ]
    private static let chosen = [
        "windowLevel = \"normal\"", "fullWidth = true",
        "fullWidthNotchMode = \"moveBelowMenuBar\"", "fullWidthIgnoresDock = true"
    ]

    private func text(_ export: SettingsExport) throws -> String {
        String(decoding: try SettingsLuauDocument.initialSource(export), as: UTF8.self)
    }

    private func adding(_ lines: [String], after marker: String, in source: String) throws -> String {
        let range = try XCTUnwrap(source.range(of: marker))
        let added = "\n-- kept\n" + lines.map { $0 + "," }.joined(separator: "\n")
        return source.replacingCharacters(in: range, with: marker + added)
    }

    private func withOverride() -> SettingsExport {
        var export = SettingsExport.defaults()
        export.monitorBarSettings = [MonitorBarSettings(monitorName: "Studio Display", height: 30)]
        return export
    }

    private func oldFile(_ export: SettingsExport, section: [String], override: [String]) throws -> String {
        var source = try adding(section, after: "workspaceBar = {", in: text(export))
        if !export.monitorBarSettings.isEmpty {
            source = try adding(override, after: "monitorName = \"Studio Display\",", in: source)
        }
        return source
    }

    func testAnOlderFileLoadsAndMeansTheSame() throws {
        for (export, lines) in [(SettingsExport.defaults(), Self.defaults), (withOverride(), Self.chosen)] {
            let source = try oldFile(export, section: lines, override: lines)
            let document = try SettingsLuauDocument(Data(source.utf8))
            XCTAssertEqual(try text(document.export), try text(export))

            var unknown: [String] = []
            _ = try SettingsLuauDocument.decodeExport(
                LuauTableDocument(Data(source.utf8)).sourceValue,
                reportUnknown: { unknown.append($0.map(\.stringValue).joined(separator: ".")) }
            )
            XCTAssertEqual(unknown, [])
        }
    }

    func testSavingAChangeLeavesRetiredKeysAndCommentsInPlace() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Retired-\(UUID())")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent(SettingsFilePersistence.fileName)
        try Data(oldFile(withOverride(), section: Self.chosen, override: Self.chosen).utf8).write(to: file)

        let persistence = SettingsFilePersistence(directory: directory, startWatching: false, deferSaves: false)
        let outcome = persistence.loadOutcome()
        XCTAssertNil(outcome.notice)
        var export = try XCTUnwrap(outcome.export)
        export.workspaceBar.height = 40
        export.monitorBarSettings[0].height = 44
        try persistence.saveImmediately(export)

        let saved = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        XCTAssertEqual(saved.components(separatedBy: "-- kept").count, 3)
        for line in Self.chosen {
            XCTAssertEqual(saved.components(separatedBy: line + ",").count, 3, line)
        }
        let reloaded = try SettingsLuauDocument(Data(saved.utf8)).export
        XCTAssertEqual(reloaded.workspaceBar.height, 40)
        XCTAssertEqual(reloaded.monitorBarSettings.first?.height, 44)
    }

    func testARetiredKeyIsOnlyAcceptedWhereItUsedToBe() throws {
        for (marker, line) in [("workspaceBar = {", "fullHeight = true"), ("focus = {", "windowLevel = \"popup\"")] {
            let source = try adding([line], after: marker, in: text(.defaults()))
            XCTAssertThrowsError(try SettingsLuauDocument(Data(source.utf8)), line)
        }
    }

    func testRuleWithLayoutAndRetiredWidthLoadsAndKeepsItsLayout() throws {
        var export = SettingsExport.defaults()
        export.appRules = [AppRule(bundleId: "com.example.app", layout: .float)]
        let source = try adding(
            ["initialContainerPrimarySpan = 0.5"],
            after: "bundleId = \"com.example.app\",",
            in: text(export)
        )

        let document = try SettingsLuauDocument(Data(source.utf8))
        XCTAssertEqual(document.export.appRules.count, 1)
        XCTAssertEqual(document.export.appRules[0].bundleId, "com.example.app")
        XCTAssertEqual(document.export.appRules[0].layout, .float)

        var unknown: [String] = []
        _ = try SettingsLuauDocument.decodeExport(
            LuauTableDocument(Data(source.utf8)).sourceValue,
            reportUnknown: { unknown.append($0.map(\.stringValue).joined(separator: ".")) }
        )
        XCTAssertEqual(unknown, [])
    }

    func testRuleWithOnlyRetiredWidthStillLetsTheFileLoad() throws {
        var export = SettingsExport.defaults()
        export.appRules = [AppRule(bundleId: "com.example.widthOnly")]
        let source = try adding(
            ["initialContainerPrimarySpan = 0.75"],
            after: "bundleId = \"com.example.widthOnly\",",
            in: text(export)
        )

        let document = try SettingsLuauDocument(Data(source.utf8))
        XCTAssertEqual(document.export.appRules.map(\.bundleId), ["com.example.widthOnly"])

        var unknown: [String] = []
        _ = try SettingsLuauDocument.decodeExport(
            LuauTableDocument(Data(source.utf8)).sourceValue,
            reportUnknown: { unknown.append($0.map(\.stringValue).joined(separator: ".")) }
        )
        XCTAssertEqual(unknown, [])
    }

    func testRuleWithLayoutAndRetiredMinimumSizesKeepsItsLayout() throws {
        var export = SettingsExport.defaults()
        export.appRules = [AppRule(bundleId: "com.example.app", layout: .float)]
        let source = try adding(
            ["minWidth = 500", "minHeight = 400"],
            after: "bundleId = \"com.example.app\",",
            in: text(export)
        )

        let document = try SettingsLuauDocument(Data(source.utf8))
        XCTAssertEqual(document.export.appRules.count, 1)
        XCTAssertEqual(document.export.appRules[0].bundleId, "com.example.app")
        XCTAssertEqual(document.export.appRules[0].layout, .float)

        var unknown: [String] = []
        _ = try SettingsLuauDocument.decodeExport(
            LuauTableDocument(Data(source.utf8)).sourceValue,
            reportUnknown: { unknown.append($0.map(\.stringValue).joined(separator: ".")) }
        )
        XCTAssertEqual(unknown, [])
    }

    func testRuleWithTitleMatcherAndRetiredMinimumSizeLoads() throws {
        var export = SettingsExport.defaults()
        export.appRules = [AppRule(bundleId: "com.example.app", titleSubstring: "Inspector")]
        let source = try adding(
            ["minWidth = 500"],
            after: "bundleId = \"com.example.app\",",
            in: text(export)
        )

        let document = try SettingsLuauDocument(Data(source.utf8))
        XCTAssertEqual(document.export.appRules.count, 1)
        XCTAssertEqual(document.export.appRules[0].bundleId, "com.example.app")
        XCTAssertEqual(document.export.appRules[0].titleSubstring, "Inspector")

        var unknown: [String] = []
        _ = try SettingsLuauDocument.decodeExport(
            LuauTableDocument(Data(source.utf8)).sourceValue,
            reportUnknown: { unknown.append($0.map(\.stringValue).joined(separator: ".")) }
        )
        XCTAssertEqual(unknown, [])
    }
}
