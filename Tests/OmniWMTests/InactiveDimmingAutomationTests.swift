// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import OmniWMAutomation
@testable import OmniWMCtl
import OmniWMIPC
import XCTest

@MainActor
final class InactiveDimmingAutomationTests: XCTestCase {
    private let sessionToken = "inactive-dimming-tests"

    private func makeController() -> WMController {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("InactiveDimmingAutomationTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let settings = SettingsStore(
            persistence: SettingsFilePersistence(
                directory: root.appendingPathComponent("config", isDirectory: true),
                startWatching: false,
                deferSaves: false
            ),
            runtimeState: RuntimeStateStore(
                directory: root.appendingPathComponent("state", isDirectory: true),
                deferSaves: false
            ),
            autosaveEnabled: true
        )
        return WMController(settings: settings)
    }

    private func persisted(_ controller: WMController) throws -> SettingsExport.Borders {
        try SettingsLuauDocument(Data(contentsOf: controller.settings.settingsFileURL)).export.borders
    }

    func testCommandsChangeAndSaveTheSettingAndReportUnchangedValues() throws {
        let controller = makeController()
        var expected = controller.settings.borders.export()
        let initialMode = expected.focusFeedback
        let range = IPCInactiveDimmingStrength.range
        let cycle: (inout SettingsExport.Borders) -> Void = { $0.focusFeedback = $0.focusFeedback.next }
        let steps: [(IPCInactiveDimmingCommand, ExternalCommandResult, (inout SettingsExport.Borders) -> Void)] = [
            (.cycleFocusFeedback, .executed, cycle),
            (.setFocusFeedback(initialMode.next), .noChange, { _ in }),
            (.setDarkModeStrength(range.upperBound), .executed, {
                $0.inactiveWindowDimming?.darkModeStrength = range.upperBound
            }),
            (.setDarkModeStrength(range.upperBound), .noChange, { _ in }),
            (.setLightModeStrength(range.lowerBound), .executed, {
                $0.inactiveWindowDimming?.lightModeStrength = range.lowerBound
            }),
            (.cycleFocusFeedback, .executed, cycle),
            (.cycleFocusFeedback, .executed, cycle),
            (.setFocusFeedback(initialMode), .noChange, { _ in }),
            (.setFocusFeedback(initialMode.next), .executed, { $0.focusFeedback = initialMode.next })
        ]
        for (command, result, change) in steps {
            XCTAssertEqual(
                controller.commandHandler.performCommand(.inactiveDimming(command), source: .ipc),
                result,
                "\(command)"
            )
            change(&expected)
            XCTAssertEqual(controller.settings.borders.export(), expected, "\(command)")
            if result == .executed { XCTAssertEqual(try persisted(controller), expected, "\(command)") }
        }
    }

    func testTheCycleVisitsEveryModeOnceAndReturnsToTheStart() {
        let modes = IPCFocusFeedbackMode.allCases
        for start in modes {
            var visited: [IPCFocusFeedbackMode] = []
            var mode = start
            for _ in modes {
                visited.append(mode)
                mode = mode.next
            }
            XCTAssertEqual(mode, start)
            XCTAssertEqual(Set(visited), Set(modes))
        }
    }

    func testCLIAndScriptWordsBuildTheCommandsAndRejectValuesOutsideTheirRange() throws {
        let range = IPCInactiveDimmingStrength.range
        let accepted: [([String], IPCInactiveDimmingCommand)] = [
            (["cycle-focus-feedback"], .cycleFocusFeedback),
            (
                ["set-inactive-dimming", "dark-mode-strength", String(range.lowerBound)],
                .setDarkModeStrength(range.lowerBound)
            ),
            (
                ["set-inactive-dimming", "dark-mode-strength", String(range.upperBound)],
                .setDarkModeStrength(range.upperBound)
            ),
            (
                ["set-inactive-dimming", "light-mode-strength", String(range.upperBound)],
                .setLightModeStrength(range.upperBound)
            )
        ] + IPCFocusFeedbackMode.allCases.map { (["set-focus-feedback", $0.rawValue], .setFocusFeedback($0)) }
        for (words, command) in accepted {
            XCTAssertEqual(IPCCommandRequest(commandWords: words)?.command, .inactiveDimming(command), "\(words)")
            let parsed = try CLIParser.parse(arguments: ["omnipagesctl", "command"] + words)
            XCTAssertEqual(parsed.request.payload, .command(IPCCommandRequest(.inactiveDimming(command))))
        }
        let rejected = [
            ["set-inactive-dimming", "dark-mode-strength", String(range.upperBound.nextUp)],
            ["set-inactive-dimming", "light-mode-strength", String(range.lowerBound.nextDown)],
            ["set-inactive-dimming", "dark-mode-strength", "nan"],
            ["set-inactive-dimming", "strength", String(range.upperBound)],
            ["set-inactive-dimming", "direction", "dark"],
            ["set-focus-feedback", "dark"],
            ["set-focus-feedback"],
            ["cycle-focus-feedback", IPCFocusFeedbackMode.dim.rawValue],
            ["toggle-inactive-dimming"]
        ]
        for words in rejected {
            XCTAssertNil(IPCCommandRequest(commandWords: words), "\(words)")
        }
        XCTAssertThrowsError(
            try IPCCommandRequest(name: .inactiveDimming(.setDarkModeStrength), argumentValues: [
                .dimmingStrength(range.upperBound.nextUp)
            ])
        )
    }

    func testTheCycleIsAnUnassignedShortcutActionAndAPaletteCommand() throws {
        let controller = makeController()
        let command = HotkeyCommand.inactiveDimming(.cycleFocusFeedback)
        XCTAssertEqual(HotkeyCommand(direct: .inactiveDimming(.cycleFocusFeedback)), command)
        XCTAssertNil(ActionCatalog.spec(for: "toggleInactiveDimming"))
        let spec = try XCTUnwrap(ActionCatalog.spec(for: "cycleFocusFeedback"))
        XCTAssertEqual(spec.command, command)
        XCTAssertEqual(spec.title, "Cycle Focus Feedback")
        XCTAssertEqual(spec.defaultBinding, .unassigned)
        XCTAssertEqual(spec.visibility, .normal)
        XCTAssertEqual(spec.ipcCommandName, .inactiveDimming(.cycleFocusFeedback))
        XCTAssertEqual(
            ActionCatalog.defaultHotkeyBindings().first { $0.id == spec.id },
            HotkeyBinding(id: spec.id, command: command, binding: .unassigned)
        )

        let items = CommandPaletteSearch.buildCommandItems(from: controller)
        let item = try XCTUnwrap(items.first { $0.spec.id == spec.id })
        XCTAssertFalse(item.hasShortcut)
        XCTAssertEqual(CommandPaletteSearch.filterCommandItems(items, query: "focus feedback").first?.spec.id, spec.id)
    }

    func testTheQueryReadsTheSettingAndRoundTripsOnTheWireAndInTheCLI() throws {
        let controller = makeController()
        controller.settings.borders.focusFeedback = .dim
        let range = IPCInactiveDimmingStrength.range
        controller.settings.borders.inactiveWindowDimming = InactiveWindowDimming(
            darkModeStrength: range.upperBound, lightModeStrength: range.lowerBound
        )
        let router = IPCQueryRouter(controller: controller, appVersion: nil, sessionToken: sessionToken)
        let result = IPCResult(query: IPCQueryRequest(name: .inactiveDimming), queryRouter: router)
        let expected = IPCInactiveDimmingQueryResult(
            enabled: true, darkModeStrength: range.upperBound, lightModeStrength: range.lowerBound
        )
        XCTAssertEqual(result, IPCResult(inactiveDimming: expected))

        let response = IPCResponse.success(id: "inactive-dimming", kind: .query, result: result)
        let line = try IPCWire.encodeResponseLine(response)
        XCTAssertEqual(try IPCWire.decodeResponse(from: line), response)
        for pretty in [false, true] {
            var reference = try IPCWire.makeEncoder(prettyPrinted: pretty).encode(response)
            reference.append(0x0A)
            XCTAssertEqual(try IPCWire.encodeResponseLine(response, prettyPrinted: pretty), reference)
        }

        let parsed = try CLIParser.parse(arguments: ["omnipagesctl", "query", "inactive-dimming"])
        XCTAssertEqual(parsed.request.payload, .query(IPCQueryRequest(name: .inactiveDimming)))
        XCTAssertNotNil(IPCAutomationManifest.queryDescriptor(for: .inactiveDimming))
        XCTAssertTrue(
            CLICompletionSelector.suggestions(words: ["omnipagesctl", "query", ""])
                .contains("inactive-dimming")
        )
        let output = try CLIRenderer.responseOutput(response, format: .tsv)
        XCTAssertEqual(
            try XCTUnwrap(String(data: output.data, encoding: .utf8)).trimmingCharacters(in: .newlines)
                .components(separatedBy: "\n"),
            [
                "ENABLED\tDARK MODE STRENGTH\tLIGHT MODE STRENGTH",
                "true\t\(expected.darkModeStrength)\t\(expected.lightModeStrength)"
            ]
        )
    }
}
