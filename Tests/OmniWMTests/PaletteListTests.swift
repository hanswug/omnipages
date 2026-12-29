// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import XCTest

@MainActor
final class PaletteListTests: XCTestCase {
    private func list() -> PaletteList {
        PaletteList(items: [
            item("balance", "Balance Sizes", .layout),
            item("down", "Move Focused Window to Workspace Down", .move),
            item("up", "Move Focused Window to Workspace Up", .move),
            item("overview", "Toggle Overview", .overview),
            item("switch", "Switch to Next Workspace", .workspace, isLayoutCompatible: false)
        ], states: ["overview": "On"])
    }

    func testPinnedCommandsComeFirstInTheOrderTheyWerePinned() {
        let entries = list().entries(query: "", pinned: ["overview", "balance"])

        XCTAssertEqual(entries.first, .heading("Favorites"))
        XCTAssertEqual(entries.compactMap(\.row?.id), ["overview", "balance", "switch", "down", "up"])
        XCTAssertEqual(entries.compactMap(\.row?.isPinned), [true, true, false, false, false])
        XCTAssertEqual(entries.compactMap(\.row).first?.state, "On")
    }

    func testWithoutPinsThereAreOnlyTheCategories() {
        let entries = list().entries(query: "  ", pinned: ["gone.command"])

        XCTAssertEqual(entries.first, .heading(HotkeyCategory.workspace.localizedDisplayName))
        XCTAssertFalse(entries.contains(.heading("Favorites")))
        XCTAssertEqual(entries.compactMap(\.row?.id), ["switch", "down", "up", "balance", "overview"])
    }

    func testAFavouriteGoesAheadOnlyWhenTheRanksAreEqual() {
        let palette = list()

        XCTAssertEqual(
            palette.entries(query: "move window space", pinned: []).compactMap(\.row?.id), ["down", "up"]
        )
        XCTAssertEqual(
            palette.entries(query: "move window space", pinned: ["up"]).compactMap(\.row?.id), ["up", "down"]
        )
        // "Balance Sizes" is the better match for "bal", pinned or not.
        XCTAssertEqual(palette.entries(query: "bal", pinned: ["up"]).compactMap(\.row?.id), ["balance"])
    }

    func testTypingMarksWhatMatchedAndShowsNoHeadings() throws {
        let entries = list().entries(query: "togle overveiw", pinned: [])

        let row = try XCTUnwrap(entries.first?.row)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(row.bold.map { String(row.title[$0]) }, ["Toggle", "Overview"])
        XCTAssertTrue(list().entries(query: "move banana", pinned: []).isEmpty)
    }

    func testPinsMoveAmongTheShownAndAnUnknownIdStays() {
        let settings = CommandPaletteSettings()
        settings.pinned = ["up", "gone.command", "down"]

        settings.movePin("down", by: -1, among: ["up", "down"])
        XCTAssertEqual(settings.pinned, ["down", "gone.command", "up"])
        settings.movePin("down", by: -1, among: ["down", "up"])
        XCTAssertEqual(settings.pinned, ["down", "gone.command", "up"])
        settings.togglePin("down")
        settings.togglePin("balance")
        XCTAssertEqual(settings.pinned, ["gone.command", "up", "balance"])
    }

    func testPinsAreWrittenToTheSettingsFileAndReadBack() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = SettingsFilePersistence(directory: root, startWatching: false, deferSaves: false)
        try Data("return { commandPalette = { pinned = { 'gone.command' } } }".utf8).write(to: storage.fileURL)
        let settings = SettingsStore(persistence: storage, runtimeState: RuntimeStateStore(directory: root))

        XCTAssertNil(settings.configNotice)
        settings.commandPalette.togglePin("toggleOverview")

        XCTAssertNil(settings.configNotice)
        let saved = try SettingsLuauDocument(Data(contentsOf: storage.fileURL))
        XCTAssertEqual(saved.export.commandPalette.pinned, ["gone.command", "toggleOverview"])
    }

    func testStatesSayWhereASwitchStands() throws {
        let controller = InputControllerTestSupport.controller(for: self)
        let monitor = PaletteTestMonitor.make()
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        controller.workspaceManager.applySettings()
        controller.niriEngine = NiriLayoutEngine()
        controller.niriLayoutHandler.syncMonitorsToNiriEngine()
        let items = CommandPaletteSearch.buildCommandItems(from: controller)

        let states = PaletteStates.states(for: items, controller: controller)

        let count = try XCTUnwrap(controller.barStatus(on: monitor)?.visibleContainers)
        XCTAssertEqual(states["toggleWorkspaceBarVisibility"], "On")
        XCTAssertEqual(states["toggleWorkspaceLayout"], "Niri")
        XCTAssertEqual(states["cycleWorkspacePadding"], "Off")
        XCTAssertEqual(states["setVisibleContainers.\(count)"], "Current")
        XCTAssertNil(states["setVisibleContainers.\(count == 5 ? 1 : 5)"])
        XCTAssertNotNil(states["cycleNewWindowWhere"])
        XCTAssertNotNil(states["cycleNewWindowHow"])
        XCTAssertNotNil(states["cycleFocusFeedback"])
        XCTAssertNil(states["toggleOverview"])
    }

    private func item(
        _ id: String, _ title: String, _ category: HotkeyCategory, isLayoutCompatible: Bool = true
    ) -> CommandPaletteCommandItem {
        CommandPaletteCommandItem(
            spec: ActionSpec(
                id: id, command: .openCommandPalette, title: title, keywords: [], category: category,
                visibility: .normal, layoutCompatibility: .shared, defaultBinding: .unassigned, ipcCommandName: nil
            ),
            shortcut: "Unassigned", hasShortcut: false, shortcutSearchTerms: [],
            isLayoutCompatible: isLayoutCompatible
        )
    }
}

enum PaletteTestMonitor {
    static func make() -> Monitor {
        Monitor(
            id: .init(displayId: 116_000), displayId: 116_000,
            frame: CGRect(x: 0, y: 0, width: 1600, height: 1000),
            visibleFrame: CGRect(x: 0, y: 0, width: 1600, height: 1000), hasNotch: false, name: "Palette"
        )
    }
}
