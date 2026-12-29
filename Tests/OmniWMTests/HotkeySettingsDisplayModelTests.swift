// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
@testable import OmniWM
import XCTest

final class HotkeySettingsDisplayModelTests: XCTestCase {
    func testSearchFindsSizingColumnAndNormalCommands() {
        let sizing = [
            "resizeContainerPrimarySpan.shrink",
            "resizeContainerPrimarySpan.grow",
            "resizeWindowSecondarySpan.shrink",
            "resizeWindowSecondarySpan.grow"
        ]
        let cases: [(String, [String], [String])] = [
            ("increase", sizing, ["resizeContainerPrimarySpan.grow", "resizeWindowSecondarySpan.grow"]),
            ("decrease", sizing, ["resizeContainerPrimarySpan.shrink", "resizeWindowSecondarySpan.shrink"]),
            ("column", ["moveColumn.left", "moveColumn.right"], ["moveColumn.left", "moveColumn.right"]),
            ("left", ["move.left", "moveColumn.left"], ["move.left", "moveColumn.left"])
        ]
        for (search, ids, expected) in cases {
            let bindings = HotkeyBindingRegistry.defaults().filter { ids.contains($0.id) }
            XCTAssertEqual(bindings.count, ids.count, search)
            XCTAssertEqual(Set(searchIDs(search, bindings: bindings)), Set(expected), search)
        }
    }

    func testSearchFindsAdvancedCommandByConfiguredShortcut() throws {
        let shortcut = try XCTUnwrap(KeySymbolMapper.fromHumanReadable("Hyper+Minus"))
        let binding = try XCTUnwrap(HotkeyBindingRegistry.makeBinding(
            id: "resizeContainerPrimarySpan.shrink",
            binding: shortcut
        ))

        XCTAssertEqual(searchIDs("hyper+minus", bindings: [binding]), [binding.id])
    }

    func testListShowsAdvancedCommandsAndExcludesUnassignableCommands() throws {
        let advanced = try XCTUnwrap(HotkeyBindingRegistry.makeBinding(id: "moveColumn.left", binding: .unassigned))
        let unavailable = HotkeyBinding(
            id: "consumeOrExpelWindowLeft",
            command: .focusNavigation(.previous),
            trigger: .unassigned
        )
        let bindings = [advanced, unavailable]

        XCTAssertEqual(searchIDs("", bindings: bindings), [advanced.id])
        XCTAssertEqual(searchIDs("   ", bindings: bindings), [advanced.id])
    }

    func testSearchPreservesCategoryAndBindingOrderAndOmitsEmptyGroups() {
        let bindings = Array(HotkeyBindingRegistry.defaults().reversed())
        let groups = HotkeySettingsDisplayModel.search("left", bindings: bindings)
        let categories = groups.map(\.category)
        XCTAssertEqual(categories, HotkeyCategory.allCases.filter { categories.contains($0) })
        XCTAssertFalse(groups.isEmpty)
        for group in groups {
            XCTAssertFalse(group.bindings.isEmpty)
            XCTAssertTrue(group.bindings.allSatisfy { $0.category == group.category })
            let ids = Set(group.bindings.map(\.id))
            XCTAssertEqual(group.bindings.map(\.id), bindings.filter { ids.contains($0.id) }.map(\.id))
        }
    }

    func testSearchGroupsPresentationBindings() throws {
        let defaults = HotkeyBindingRegistry.defaults()
        let nextDisplay = try XCTUnwrap(defaults.first { $0.command == .overviewShortcut(.nextDisplay) })
        let previousDisplay = try XCTUnwrap(defaults.first { $0.command == .overviewShortcut(.previousDisplay) })
        let bindings = [nextDisplay, previousDisplay]
        let shortcuts = PresentationShortcuts.defaults

        let groups = HotkeySettingsDisplayModel.search("", bindings: bindings, presentationShortcuts: shortcuts)
        XCTAssertEqual(groups.map(\.category), [.overview])
        XCTAssertEqual(groups.flatMap(\.bindings), bindings)
    }

    @MainActor
    func testRecordingPresentationBindingKeepsGlobalAndOtherSurfaceBindings() throws {
        let settings = InputControllerTestSupport.controller(for: self).settings
        let defaults = HotkeyBindingRegistry.defaults()
        let firstOverview = try XCTUnwrap(defaults.first { $0.command == .overviewShortcut(.nextDisplay) })
        let secondOverview = try XCTUnwrap(defaults.first { $0.command == .overviewShortcut(.previousDisplay) })
        let openPalette = try XCTUnwrap(defaults.first { $0.command == .openCommandPalette })

        let spec = try XCTUnwrap(ActionCatalog.spec(for: firstOverview.command))
        let shared = HotkeyTrigger.chord(spec.defaultBinding)
        settings.hotkeyBindings = [firstOverview, secondOverview, openPalette]
        settings.updateTrigger(for: openPalette.id, newTrigger: shared)

        guard case let .conflict(alert) = HotkeyBindingEditor.capture(
            shared,
            for: secondOverview.id,
            settings: settings
        )
        else {
            return XCTFail("Expected Replace for a chord shared by two overview actions")
        }
        XCTAssertEqual(alert.conflictingCommands, [firstOverview.command.displayName])
        HotkeyBindingEditor.applyConflictResolution(alert, settings: settings)

        let saved = Dictionary(uniqueKeysWithValues: settings.hotkeyBindings.map { ($0.id, $0.binding) })
        XCTAssertEqual(saved[firstOverview.id], HotkeyTrigger.unassigned)
        XCTAssertEqual(saved[secondOverview.id], shared)
        XCTAssertEqual(saved[openPalette.id], shared)
    }

    func testSearchUpdatesImmediatelyAfterShortcutChanges() throws {
        let first = try XCTUnwrap(HotkeyBindingRegistry.makeBinding(
            id: "move.left",
            binding: KeyBinding(keyCode: UInt32(kVK_F18), modifiers: UInt32(optionKey)).settingSide(.right)
        ))
        let reset = try XCTUnwrap(HotkeyBindingRegistry.makeBinding(id: first.id, binding: .unassigned))
        XCTAssertEqual(searchIDs("F18", bindings: [first]), [first.id])
        XCTAssertEqual(searchIDs(first.binding.humanReadableString, bindings: [first]), [first.id])
        XCTAssertTrue(searchIDs("F18", bindings: [reset]).isEmpty)
        XCTAssertEqual(searchIDs("Unassigned", bindings: [reset]), [first.id])
    }

    func testSearchUsesCurrentHyperCompositionAfterMetadataIsCached() throws {
        let original = try XCTUnwrap(HyperKeyModifiers(carbonMask: KeySymbolMapper.hyperModifiers))
        defer { KeySymbolMapper.setHyperKeyModifiers(original) }
        KeySymbolMapper.setHyperKeyModifiers(.default)
        let binding = try XCTUnwrap(HotkeyBindingRegistry.makeBinding(
            id: "move.left",
            binding: KeyBinding(keyCode: UInt32(kVK_F18), modifiers: HyperKeyModifiers.default.carbonMask)
        ))
        XCTAssertEqual(searchIDs("Hyper+F18", bindings: [binding]), [binding.id])
        KeySymbolMapper
            .setHyperKeyModifiers(try XCTUnwrap(HyperKeyModifiers.fromHumanReadable("Control+Option+Command")))
        XCTAssertTrue(searchIDs("Hyper+F18", bindings: [binding]).isEmpty)
        XCTAssertEqual(searchIDs(binding.binding.humanReadableString, bindings: [binding]), [binding.id])
    }

    func testSearchKeepsUncataloguedBindingFallbackAndNoMatchState() {
        let binding = HotkeyBinding(id: "custom-binding", command: .focusNavigation(.previous), trigger: .unassigned)
        XCTAssertEqual(searchIDs(binding.command.displayName, bindings: [binding]), [binding.id])
        XCTAssertEqual(searchIDs(binding.command.layoutCompatibility.rawValue, bindings: [binding]), [binding.id])
        let groups = HotkeySettingsDisplayModel.search("zzzznotfound", bindings: HotkeyBindingRegistry.defaults())
        XCTAssertTrue(groups.isEmpty)
    }

    func testFilterPillsClassifyDefaultsChangedClearedCustomAndPresentationDefault() throws {
        let customChord = KeyBinding(keyCode: UInt32(kVK_F19), modifiers: UInt32(optionKey | shiftKey))
        let visibleDefaults = HotkeySettingsDisplayModel.search("", bindings: HotkeyBindingRegistry.defaults())
            .flatMap(\.bindings)
        let assignedDefaults = visibleDefaults.filter {
            if case .chord = $0.binding { return $0.binding != .chord(customChord) }
            return false
        }
        XCTAssertGreaterThanOrEqual(assignedDefaults.count, 3)

        let keptDefault = assignedDefaults[0]
        let changedDefault = try XCTUnwrap(HotkeyBindingRegistry.makeBinding(
            id: assignedDefaults[1].id,
            binding: customChord
        ))
        let clearedDefault = try XCTUnwrap(HotkeyBindingRegistry.makeBinding(
            id: assignedDefaults[2].id,
            binding: .unassigned
        ))
        let customAssigned = HotkeyBinding(
            id: "custom-assigned-binding",
            command: .focusNavigation(.previous),
            trigger: .chord(KeyBinding(keyCode: UInt32(kVK_F18), modifiers: UInt32(optionKey)))
        )
        let customUnassigned = HotkeyBinding(
            id: "custom-unassigned-binding",
            command: .focusNavigation(.previous),
            trigger: .unassigned
        )
        let presentationDefault = try XCTUnwrap(
            visibleDefaults.first { $0.binding == .presentationDefault }
        )

        let bindings = [
            keptDefault,
            changedDefault,
            clearedDefault,
            customAssigned,
            customUnassigned,
            presentationDefault
        ]

        XCTAssertEqual(
            Set(searchIDs("", bindings: bindings, filter: .all)),
            Set(bindings.map(\.id))
        )
        XCTAssertEqual(
            Set(searchIDs("", bindings: bindings, filter: .assigned)),
            Set([keptDefault.id, changedDefault.id, customAssigned.id, presentationDefault.id])
        )
        XCTAssertEqual(
            Set(searchIDs("", bindings: bindings, filter: .assignedByMe)),
            Set([changedDefault.id, customAssigned.id])
        )
        XCTAssertEqual(
            Set(searchIDs("", bindings: bindings, filter: .unassigned)),
            Set([clearedDefault.id, customUnassigned.id])
        )
    }

    func testFilterByPressedKeyAloneMatchesChordsAndPresentationDefaults() throws {
        let chord = KeyBinding(keyCode: UInt32(kVK_F18), modifiers: UInt32(optionKey))
        let otherChord = KeyBinding(keyCode: UInt32(kVK_F19), modifiers: UInt32(optionKey))
        let matching = try XCTUnwrap(HotkeyBindingRegistry.makeBinding(id: "move.left", binding: chord))
        let nonMatching = try XCTUnwrap(HotkeyBindingRegistry.makeBinding(id: "moveColumn.left", binding: otherChord))
        let unassigned = try XCTUnwrap(HotkeyBindingRegistry.makeBinding(id: "moveColumn.right", binding: .unassigned))
        let presentation = try XCTUnwrap(
            HotkeyBindingRegistry.defaults().first { $0.command == .overviewShortcut(.nextDisplay) }
        )
        let presentationChord = try XCTUnwrap(ActionCatalog.spec(for: presentation.command)?.defaultBinding)
        let bindings = [matching, nonMatching, unassigned, presentation]

        XCTAssertEqual(
            searchIDs("", bindings: bindings, presentationShortcuts: .defaults, trigger: .chord(chord)),
            [matching.id]
        )
        XCTAssertEqual(
            searchIDs("", bindings: bindings, presentationShortcuts: .defaults, trigger: .chord(presentationChord)),
            [presentation.id]
        )
    }

    func testFilterCombinesKeyTextAndPillWithAnd() throws {
        let sharedChord = KeyBinding(keyCode: UInt32(kVK_F18), modifiers: UInt32(optionKey))
        let changedMatch = try XCTUnwrap(HotkeyBindingRegistry.makeBinding(id: "move.left", binding: sharedChord))
        let changedOtherText = try XCTUnwrap(HotkeyBindingRegistry.makeBinding(
            id: "resizeContainerPrimarySpan.grow",
            binding: sharedChord
        ))
        let visibleDefaults = HotkeySettingsDisplayModel.search("", bindings: HotkeyBindingRegistry.defaults())
            .flatMap(\.bindings)
        let keptDefault = try XCTUnwrap(visibleDefaults.first {
            if case .chord = $0.binding { return $0.id != changedMatch.id && $0.id != changedOtherText.id }
            return false
        })
        let bindings = [changedMatch, changedOtherText, keptDefault]

        XCTAssertEqual(
            searchIDs("left", bindings: bindings, filter: .assignedByMe, trigger: .chord(sharedChord)),
            [changedMatch.id]
        )
        XCTAssertEqual(
            searchIDs("increase", bindings: bindings, filter: .assignedByMe, trigger: .chord(sharedChord)),
            [changedOtherText.id]
        )
        XCTAssertTrue(
            searchIDs("left", bindings: bindings, filter: .unassigned, trigger: .chord(sharedChord)).isEmpty
        )
        XCTAssertTrue(
            searchIDs(
                keptDefault.command.displayName,
                bindings: bindings,
                filter: .assignedByMe,
                trigger: keptDefault.binding
            ).isEmpty
        )
    }

    func testFilterByEitherSidePressMatchesLeftOnlyChord() throws {
        let leftOnly = KeyBinding(keyCode: UInt32(kVK_F18), modifiers: UInt32(optionKey)).settingSide(.left)
        let rightOnly = KeyBinding(keyCode: UInt32(kVK_F18), modifiers: UInt32(optionKey)).settingSide(.right)
        let eitherPress = KeyBinding(keyCode: UInt32(kVK_F18), modifiers: UInt32(optionKey))
        let leftBinding = try XCTUnwrap(HotkeyBindingRegistry.makeBinding(id: "move.left", binding: leftOnly))
        let rightBinding = try XCTUnwrap(HotkeyBindingRegistry.makeBinding(id: "moveColumn.left", binding: rightOnly))
        let bindings = [leftBinding, rightBinding]

        XCTAssertEqual(
            Set(searchIDs("", bindings: bindings, trigger: .chord(eitherPress))),
            Set([leftBinding.id, rightBinding.id])
        )
        XCTAssertEqual(
            searchIDs("", bindings: bindings, trigger: .chord(leftOnly)),
            [leftBinding.id]
        )
    }

    func testAllWithNoFilterMatchesDefaultSearchOutput() {
        let bindings = HotkeyBindingRegistry.defaults()
        let baseline = HotkeySettingsDisplayModel.search("", bindings: bindings, presentationShortcuts: .defaults)
        let explicit = HotkeySettingsDisplayModel.search(
            "",
            bindings: bindings,
            presentationShortcuts: .defaults,
            filter: .all,
            trigger: nil
        )
        XCTAssertEqual(explicit.map(\.category), baseline.map(\.category))
        XCTAssertEqual(explicit.map { $0.bindings.map(\.id) }, baseline.map { $0.bindings.map(\.id) })
    }

    private func searchIDs(
        _ query: String,
        bindings: [HotkeyBinding],
        presentationShortcuts: PresentationShortcuts? = nil,
        filter: HotkeySettingsDisplayModel.Filter = .all,
        trigger: HotkeyTrigger? = nil
    ) -> [String] {
        HotkeySettingsDisplayModel.search(
            query,
            bindings: bindings,
            presentationShortcuts: presentationShortcuts,
            filter: filter,
            trigger: trigger
        )
        .flatMap(\.bindings).map(\.id)
    }
}
