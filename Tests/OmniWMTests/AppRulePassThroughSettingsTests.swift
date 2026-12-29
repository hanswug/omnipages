// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
import Foundation
@testable import OmniWM
@testable import OmniWMCtl
import OmniWMIPC
import XCTest

@MainActor
final class AppRulePassThroughSettingsTests: XCTestCase {
    private let bundle = "com.mitchellh.ghostty"
    private let keys = ["Option+H", "LeftOption+L", "Hyper+J"]

    private func ruleSource(_ passThrough: String, id: UUID? = nil) -> String {
        let explicitID = id.map { "id = '\($0)', " } ?? ""
        return "{ \(explicitID)bundleId = '\(bundle)', passThrough = \(passThrough) }"
    }

    private func list(_ chords: [String]) -> String {
        "{ " + chords.map(SettingsLuauValue.quoted).joined(separator: ", ") + " }"
    }

    func testSettingsAcceptAValidatedPassThroughOnlyRule() throws {
        let id = UUID()
        let source = ruleSource(list(keys), id: id)
        let configured = try SettingsLuauDocument(Data("return { appRules = { \(source) } }".utf8))
        let rule = try XCTUnwrap(configured.export.appRules.first)
        XCTAssertEqual(rule.id, id)
        let passThrough = rule.passThrough
        XCTAssertEqual(passThrough.chords, keys)
        XCTAssertTrue(rule.hasEffect)
        XCTAssertFalse(rule.hasWindowManagementEffect)

        let customMask = UInt32(controlKey | optionKey)
        let resolved = passThrough.resolve(hyperMask: customMask)
        XCTAssertEqual(resolved.map(\.modifiers), [UInt32(optionKey), UInt32(optionKey), customMask])
        XCTAssertEqual(
            try XCTUnwrap(resolved.dropFirst().first).sidedModifiers,
            SidedModifiers(left: UInt32(optionKey))
        )

        var draft = AppRuleDraft(rule: rule)
        draft.titleMatcherMode = .substring
        draft.titleSubstring = "Project"
        XCTAssertTrue(draft.isValid)
        let edited = draft.makeRule()
        var desired = configured.export
        desired.appRules = [edited]
        let sourceWithEdit = try configured.edit(from: configured.export, to: desired)
        XCTAssertNil(sourceWithEdit.question)
        XCTAssertEqual(try SettingsLuauDocument(sourceWithEdit.source).export.appRules, [edited])
        XCTAssertEqual(edited.passThrough, passThrough)
    }

    func testSettingsRejectInvalidListsAndChords() {
        let limit = AppRuleShortcutPassThrough.maximumCount
        let oversizedChord = String(repeating: " ", count: AppRuleShortcutPassThrough.maximumChordBytes) + keys[0]
        let cases = [
            "'\(keys[0])'",
            "{ one = '\(keys[0])' }",
            "{ '\(keys[0])', [3] = '\(keys[1])' }",
            "{ true }",
            list(["Option+NotAKey"]),
            list(["Unassigned"]),
            list([oversizedChord]),
            list(Array(repeating: keys[0], count: limit + 1))
        ]
        for chords in cases {
            let source = ruleSource(chords)
            XCTAssertThrowsError(
                try SettingsLuauDocument(Data("return { appRules = { \(source) } }".utf8)), chords
            )
        }
    }

    func testSettingsAcceptTheListAndChordLimits() throws {
        let padding = AppRuleShortcutPassThrough.maximumChordBytes - keys[0].utf8.count
        let chord = keys[0] + String(repeating: " ", count: padding)
        let chords = Array(repeating: chord, count: AppRuleShortcutPassThrough.maximumCount)
        let source = ruleSource(list(chords))
        let configured = try SettingsLuauDocument(Data("return { appRules = { \(source) } }".utf8))
        XCTAssertEqual(configured.export.appRules.first?.passThrough.chords, chords)
    }

    func testSettingsPreserveAnExplicitlyEmptyListOnARuleWithAnotherEffect() throws {
        let fields = "bundleId = '\(bundle)', layout = 'float'"
        let rules = "{ \(fields), passThrough = {} }, { \(fields) }"
        let configured = try SettingsLuauDocument(Data("return { appRules = { \(rules) } }".utf8))
        let savedLists = configured.export.appRules.map(\.passThrough)
        XCTAssertEqual(savedLists.map(\.isSpecified), [true, false])
        XCTAssertTrue(savedLists.allSatisfy(\.isEmpty))
        let reopened = try SettingsLuauDocument(SettingsLuauDocument.initialSource(configured.export))
        XCTAssertEqual(reopened.export.appRules.map(\.passThrough), savedLists)
    }

    func testRuleReplaceCarriesTheSavedChordList() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let persistence = SettingsFilePersistence(directory: directory, startWatching: false, deferSaves: false)
        let settings = SettingsStore(
            persistence: persistence, runtimeState: RuntimeStateStore(directory: directory), autosaveEnabled: false
        )
        let controller = WMController(settings: settings)
        controller.layoutRefreshController.suspendForLockScreen()
        defer { controller.layoutRefreshController.resetState() }

        let matching = AppRule(bundleId: bundle, passThrough: try AppRuleShortcutPassThrough(keys))
        let ordinary = AppRule(bundleId: "com.example.Editor", layout: .tile)
        settings.appRules = [matching, ordinary]
        let title = "Project"
        let router = IPCRuleRouter(controller: controller, sessionToken: "")
        let invocation = try CLIParser.parse(arguments: [
            "omniwmctl", "rule", "replace", matching.id.uuidString, "--bundle-id", bundle, "--title-substring", title
        ])
        guard case let .rule(request) = invocation.request.payload else { return XCTFail("Expected a rule request") }
        let report = try await router.handle(request).get()
        XCTAssertTrue(try XCTUnwrap(report.rules.first).isValid)
        let saved = try XCTUnwrap(settings.appRules.first)
        XCTAssertEqual(saved.id, matching.id)
        XCTAssertEqual(saved.titleSubstring, title)
        XCTAssertEqual(saved.passThrough, matching.passThrough)
        let ordinaryResult = await router.handle(
            .replace(id: ordinary.id.uuidString, rule: IPCRuleDefinition(bundleId: ordinary.bundleId))
        )
        XCTAssertEqual(ordinaryResult, .failure(.invalidArguments))
        XCTAssertEqual(settings.appRules, [saved, ordinary])
    }
}
