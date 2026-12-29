// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
@testable import OmniWM
import XCTest

// The palette as a whole, with no window on screen and no other app touched: the test stands in for
// the app the user came from.
@MainActor
final class NativePaletteTests: XCTestCase {
    private final class Outside {
        var isFrontmost = true
        var asked = 0
        var restored: [CommandPaletteFocusTarget] = []
        var performed: [HotkeyCommand] = []
        var failures: [String] = []
        var shortcutsOpened: [String] = []
        var panelWasUpWhenPerformed = false
    }

    private var outside = Outside()
    private var controller: WMController!
    private var palette: NativePalette!

    override func setUp() async throws {
        outside = Outside()
        controller = InputControllerTestSupport.controller(for: self)
        let outside = outside
        var environment = CommandPaletteEnvironment()
        environment.frontmostApplication = { outside.isFrontmost ? .current : nil }
        environment.ownProcessIdentifier = { -1 }
        environment.presentCommandFailure = { outside.failures.append($0) }
        environment.runningApplication = { _ in
            outside.asked += 1
            return nil
        }
        environment.performCommand = { [unowned self] _, command in
            outside.performed.append(command)
            outside.panelWasUpWhenPerformed = palette.isVisible
            return .executed
        }
        palette = NativePalette(
            environment: environment,
            ownedWindowRegistry: OwnedWindowRegistry(surfaceCoordinator: SurfaceCoordinator())
        )
        palette.present = { _ in }
        palette.openShortcutSettings = { _, id in outside.shortcutsOpened.append(id) }
    }

    override func tearDown() async throws {
        palette.dismiss(reason: .selection)
        palette = nil
    }

    func testTheSameKeyOpensAndCloses() throws {
        palette.toggle(wmController: controller)
        XCTAssertTrue(palette.isVisible)
        XCTAssertNotNil(try view().selectedID)

        palette.toggle(wmController: controller)
        XCTAssertFalse(palette.isVisible)
    }

    func testTheListStandsAtItsVeryTopOnTheFirstOpeningAfterTypingAndBackOnTheFirstRow() throws {
        palette.toggle(wmController: controller)
        let view = try view()
        func assertAtTop(line: UInt = #line) {
            view.layoutSubtreeIfNeeded()
            let table = view.tableView
            XCTAssertGreaterThan(table.visibleRect.height, 100, line: line)
            XCTAssertTrue(table.visibleRect.contains(table.rect(ofRow: 0)), "\(table.visibleRect)", line: line)
        }

        assertAtTop()
        view.moveSelection(by: 40)
        view.moveSelection(by: -40)
        assertAtTop()
        view.moveSelection(by: 40)
        view.query = "window"
        palette.paletteView(view, didType: "window")
        assertAtTop()
        view.query = ""
        palette.paletteView(view, didType: "")
        assertAtTop()
    }

    func testCommandsAreListedAndTheListNeverTakesTheCursor() throws {
        palette.toggle(wmController: controller)
        let ids = try view().entries.compactMap(\.row?.id)

        XCTAssertTrue(ids.contains("toggleOverview"))
        XCTAssertFalse(try view().tableView.acceptsFirstResponder)
    }

    func testTypingInTheFieldSearchesAndReopeningStartsEmptyWithTheCursorThere() throws {
        palette.toggle(wmController: controller)
        func type(_ text: String) throws {
            let editor = try XCTUnwrap(palette.panel?.firstResponder as? NSTextView)
            editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        }

        try type("togle overveiw")
        XCTAssertEqual(try view().selectedID, "toggleOverview")
        XCTAssertEqual(try view().entries.count, 1)

        palette.toggle(wmController: controller)
        palette.toggle(wmController: controller)
        XCTAssertEqual(try view().query, "")
        XCTAssertGreaterThan(try view().entries.count, 20)
        try type("balance")
        XCTAssertEqual(try view().query, "balance")
    }

    func testEscapeAsksForTheKeyboardBackAndAClickElsewhereDoesNot() throws {
        palette.toggle(wmController: controller)
        palette.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        XCTAssertFalse(palette.isVisible)
        XCTAssertEqual(outside.asked, 0)

        palette.toggle(wmController: controller)
        try view().query = "typed"
        palette.paletteViewCancel(try view())
        XCTAssertFalse(palette.isVisible)
        XCTAssertEqual(outside.asked, 1)
    }

    func testACommandRunsOnlyOnceTheAppItCameFromHasTheKeyboard() throws {
        let executorEnvironment = waitingPalette()
        palette.toggle(wmController: controller)
        outside.isFrontmost = false

        palette.paletteView(try view(), run: "toggleOverview")

        XCTAssertFalse(palette.isVisible)
        XCTAssertEqual(outside.restored.count, 1)
        XCTAssertEqual(outside.performed, [])
        outside.isFrontmost = true
        executorEnvironment.post(
            name: NSWorkspace.didActivateApplicationNotification, object: nil,
            userInfo: [NSWorkspace.applicationUserInfoKey: NSRunningApplication.current]
        )
        let ran = expectation(for: NSPredicate { [outside] _, _ in !outside.performed.isEmpty }, evaluatedWith: nil)
        wait(for: [ran], timeout: 2)
        XCTAssertEqual(outside.performed, [.presentation(.overview)])
        XCTAssertFalse(outside.panelWasUpWhenPerformed)
    }

    func testGoingToAnotherAppWhileACommandWaitsCancelsIt() async throws {
        let executorEnvironment = waitingPalette()
        let other = try XCTUnwrap(NSWorkspace.shared.runningApplications.first {
            $0.processIdentifier != NSRunningApplication.current.processIdentifier && !$0.isTerminated
        })
        palette.toggle(wmController: controller)
        outside.isFrontmost = false
        palette.paletteView(try view(), run: "toggleOverview")

        for app in [other, .current] {
            executorEnvironment.post(
                name: NSWorkspace.didActivateApplicationNotification, object: nil,
                userInfo: [NSWorkspace.applicationUserInfoKey: app]
            )
            outside.isFrontmost = true
        }
        try await Task.sleep(for: .milliseconds(100))

        XCTAssertEqual(outside.performed, [])
        XCTAssertEqual(outside.failures.count, 1)
    }

    func testOpenSettingsRunsWithoutGivingTheKeyboardBackFirst() throws {
        palette.toggle(wmController: controller)

        palette.paletteView(try view(), run: "openSettings")

        XCTAssertEqual(outside.performed, [.openSettings])
        XCTAssertEqual(outside.asked, 0)
    }

    func testTheCommandThatOpensThePaletteOnlyClosesIt() throws {
        palette.toggle(wmController: controller)

        palette.paletteView(try view(), run: "openCommandPalette")

        XCTAssertFalse(palette.isVisible)
        XCTAssertEqual(outside.performed, [])
        XCTAssertEqual(outside.asked, 1)
    }

    func testACommandForTheOtherLayoutDoesNotRun() throws {
        palette.toggle(wmController: controller)

        palette.paletteView(try view(), run: "moveColumn.up")

        XCTAssertTrue(palette.isVisible)
        XCTAssertEqual(outside.performed, [])
    }

    func testCommandDPinsTheSelectedRowAndItStaysSelected() throws {
        palette.toggle(wmController: controller)
        let view = try view()
        view.moveSelection(by: 3)
        let id = try XCTUnwrap(view.selectedID)

        XCTAssertTrue(view.performKeyEquivalent(with: try key("d", code: kVK_ANSI_D, [.command, .capsLock])))

        XCTAssertEqual(controller.settings.commandPalette.pinned, [id])
        XCTAssertEqual(view.selectedID, id)
        XCTAssertEqual(view.entries.first, .heading("Favorites"))
        XCTAssertTrue(view.performKeyEquivalent(with: try key("d", code: kVK_ANSI_D, .command)))
        XCTAssertEqual(controller.settings.commandPalette.pinned, [])
    }

    func testTheRowsMenuPinsMovesAndOpensTheShortcut() throws {
        controller.settings.commandPalette.pinned = ["toggleOverview", "openSettings"]
        palette.toggle(wmController: controller)
        let view = try view()

        let first = try XCTUnwrap(palette.paletteView(view, menuFor: "toggleOverview"))
        XCTAssertEqual(first.items.map(\.title), ["Unpin", "Move Up", "Move Down", "", "Change Shortcut…"])
        XCTAssertEqual(first.items.map(\.isEnabled).prefix(3), [true, false, true])
        first.performActionForItem(at: 2)
        XCTAssertEqual(controller.settings.commandPalette.pinned, ["openSettings", "toggleOverview"])

        let other = try XCTUnwrap(palette.paletteView(view, menuFor: "openCommandPalette"))
        XCTAssertEqual(other.items.map(\.title), ["Pin", "", "Change Shortcut…"])
        other.performActionForItem(at: 2)
        XCTAssertEqual(outside.shortcutsOpened, ["openCommandPalette"])
        XCTAssertFalse(palette.isVisible)
        XCTAssertEqual(outside.asked, 0)
    }

    func testArrowsReturnAndEscapeWorkFromTheSearchField() throws {
        palette.toggle(wmController: controller)
        let view = try view()
        var said: [String] = []
        view.announce = { said.append($0) }
        let first = view.selectedID
        func press(_ selector: Selector) -> Bool {
            view.control(view.searchField, textView: NSTextView(), doCommandBy: selector)
        }

        XCTAssertTrue(press(#selector(NSResponder.moveDown(_:))))
        XCTAssertNotEqual(view.selectedID, first)
        XCTAssertEqual(said.count, 1)
        XCTAssertTrue(press(#selector(NSResponder.moveUp(_:))))
        XCTAssertEqual(view.selectedID, first)
        XCTAssertTrue(press(#selector(NSResponder.moveUp(_:))))
        XCTAssertNotEqual(view.selectedID, first)
        XCTAssertFalse(press(#selector(NSResponder.moveToBeginningOfLine(_:))))
        XCTAssertTrue(press(#selector(NSResponder.cancelOperation(_:))))
        XCTAssertFalse(palette.isVisible)
    }

    func testHoveringTakesTheSelectionOnlyOnceTheMouseHasMoved() throws {
        palette.toggle(wmController: controller)
        let view = try view()
        var pointer = CGPoint(x: 10, y: 10)
        view.pointerLocation = { pointer }
        view.layoutSubtreeIfNeeded()
        view.show(view.entries, selecting: nil)
        let first = view.selectedID
        let row = view.tableView.selectedRow + 2
        let rect = view.tableView.rect(ofRow: row)
        let inWindow = view.tableView.convert(CGPoint(x: rect.midX, y: rect.midY), to: nil)
        let moved = try XCTUnwrap(NSEvent.mouseEvent(
            with: .mouseMoved, location: inWindow, modifierFlags: [], timestamp: 0,
            windowNumber: palette.panel?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 0,
            pressure: 0
        ))

        view.mouseMoved(with: moved)
        XCTAssertEqual(view.selectedID, first)
        pointer.x += 1
        view.mouseMoved(with: moved)
        XCTAssertEqual(view.selectedID, view.entries[row].row?.id)
    }

    func testARowSaysItsStateItsShortcutAndWhyItIsGrey() {
        let row = PaletteRow(
            id: "x", title: "Toggle Workspace Bar", state: "On", shortcut: "⌥B", isPinned: true, isEnabled: false
        )

        XCTAssertEqual(
            PaletteView.accessibilityText(for: row),
            "Toggle Workspace Bar, On, ⌥B, pinned, not available in this layout"
        )
    }

    func testThePanelOpensWhereItWasLeftOrALittleAboveTheMiddle() {
        let screen = NSRect(x: 0, y: 0, width: 1600, height: 1000)

        XCTAssertEqual(
            NativePalette.frame(last: nil, screen: screen, visible: screen),
            NSRect(x: 480, y: 365, width: 640, height: 430)
        )
        let left = NSRect(x: 40, y: 50, width: 700, height: 500)
        XCTAssertEqual(NativePalette.frame(last: left, screen: screen, visible: screen), left)
        let elsewhere = NSRect(x: 2000, y: 50, width: 640, height: 430)
        XCTAssertEqual(NativePalette.frame(last: elsewhere, screen: screen, visible: screen).minX, 480)
    }

    // A palette whose hand-back waits, as with a real app that takes a moment to come forward.
    private func waitingPalette() -> NotificationCenter {
        let outside = outside
        let center = NotificationCenter()
        var environment = CommandPaletteEnvironment()
        environment.frontmostApplication = { outside.isFrontmost ? .current : nil }
        environment.ownProcessIdentifier = { -1 }
        environment.presentCommandFailure = { outside.failures.append($0) }
        environment.runningApplication = { _ in .current }
        environment.focusedWindowID = { _ in nil }
        environment.applicationActivationNotifications = center
        environment.restoreCommandFocus = { target in
            outside.restored.append(target)
            return true
        }
        environment.performCommand = { [unowned self] _, command in
            outside.performed.append(command)
            outside.panelWasUpWhenPerformed = palette.isVisible
            return .executed
        }
        palette = NativePalette(
            environment: environment,
            ownedWindowRegistry: OwnedWindowRegistry(surfaceCoordinator: SurfaceCoordinator())
        )
        palette.present = { _ in }
        return center
    }

    private func view() throws -> PaletteView {
        try XCTUnwrap(palette.view)
    }

    private func key(_ characters: String, code: Int, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code)
        ))
    }
}
