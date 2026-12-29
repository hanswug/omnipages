// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
@testable import OmniWM
import XCTest

final class OverviewShortcutResolutionTests: XCTestCase {
    func testLetterShortcutFollowsTypedLetter() {
        let bindings = HotkeyBindingRegistry.defaults()
        let azertyLayout: [UInt16: UInt16] = [
            UInt16(kVK_ANSI_Z): KeyboardLayoutKeyCode.letter("w"),
            UInt16(kVK_ANSI_W): KeyboardLayoutKeyCode.letter("z")
        ]
        let shortcuts = PresentationShortcuts(bindings: bindings, layout: azertyLayout)

        XCTAssertEqual(
            shortcuts.overviewAction(keyCode: UInt16(kVK_ANSI_Z), modifiers: .command),
            .closeSelection
        )
        XCTAssertNil(shortcuts.overviewAction(keyCode: UInt16(kVK_ANSI_W), modifiers: .command))
        XCTAssertEqual(shortcuts.label(for: .overviewShortcut(.closeSelection)), "⌘W")

        let nonASCIILayout: [UInt16: UInt16] = [
            UInt16(kVK_ANSI_W): 0x0446
        ]
        let fallbackShortcuts = PresentationShortcuts(bindings: bindings, layout: nonASCIILayout)
        XCTAssertEqual(
            fallbackShortcuts.overviewAction(keyCode: UInt16(kVK_ANSI_W), modifiers: .command),
            .closeSelection
        )
    }

    func testAmbiguousLocalChordIsInactiveAndReportsIt() {
        let shared = KeyBinding(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(cmdKey))
        let first = HotkeyBinding(
            id: "overview.nextSelection",
            command: .overviewShortcut(.nextSelection),
            trigger: .chord(shared)
        )
        let second = HotkeyBinding(
            id: "overview.previousSelection",
            command: .overviewShortcut(.previousSelection),
            trigger: .chord(shared)
        )
        let shortcuts = PresentationShortcuts(bindings: [first, second])
        let expectedNote =
            "Another shortcut in this view uses the same key. The shared key is inactive where both actions are available."

        XCTAssertNil(shortcuts.overviewAction(keyCode: UInt16(kVK_ANSI_K), modifiers: .command))
        XCTAssertFalse(shortcuts.overviewChords.contains(shared))
        XCTAssertEqual(shortcuts.notes(for: first, globalBindings: []), [expectedNote])
        XCTAssertEqual(shortcuts.notes(for: second, globalBindings: []), [expectedNote])
    }

    @MainActor
    func testGlobalLocalOverlapWarnsAndNeverRegistersLocalAction() {
        let shared = KeyBinding(keyCode: UInt32(kVK_ANSI_W), modifiers: UInt32(cmdKey))
        let globalBinding = HotkeyBinding(
            id: "focus.left",
            command: .focus(.left),
            trigger: .chord(shared)
        )
        let overviewBinding = HotkeyBinding(
            id: "overview.closeSelection",
            command: .overviewShortcut(.closeSelection),
            trigger: .chord(shared)
        )
        let bindings = [globalBinding, overviewBinding]
        let shortcuts = PresentationShortcuts(bindings: bindings)

        XCTAssertEqual(
            shortcuts.notes(for: globalBinding, globalBindings: [globalBinding]),
            ["Overview uses this shortcut while it is open."]
        )
        XCTAssertEqual(
            shortcuts.notes(for: overviewBinding, globalBindings: [globalBinding]),
            ["This shortcut takes priority over the matching global shortcut while this view is open."]
        )

        let plan = HotkeyCenter.registrationPlan(for: bindings)
        XCTAssertEqual(plan.registrations.map(\.command), [.focus(.left)])
        XCTAssertTrue(plan.sideSpecificRegistrations.isEmpty)
        XCTAssertTrue(plan.failures.isEmpty)
    }
}
