// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import TestScreenGuard
import XCTest

// The guard that keeps tests off the screen of the person at the Mac.
@MainActor
final class TestScreenGuardTests: XCTestCase {
    func testAnOrderedWindowCannotBeSeenOrClicked() {
        for order: (NSWindow) -> Void in [
            { $0.orderFront(nil) }, { $0.makeKeyAndOrderFront(nil) }, { $0.orderFrontRegardless() },
            { $0.order(.above, relativeTo: 0) }, { $0.orderBack(nil) }
        ] {
            let window = NSWindow(
                contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: .borderless,
                backing: .buffered, defer: false
            )
            window.isReleasedWhenClosed = false
            order(window)
            window.alphaValue = 0.8

            let pointer = Unmanaged.passUnretained(window).toOpaque()
            XCTAssertEqual(omni_test_guard_real_alpha(pointer), 0)
            XCTAssertNotEqual(omni_test_guard_really_ignores_mouse(pointer), 0)
            XCTAssertEqual(window.alphaValue, 0.8, "the app still reads what it set")
            window.close()
        }
    }

    func testAnAlertIsAnsweredWithCancelAndNeverShown() {
        let alert = NSAlert()
        alert.messageText = "Would have stopped the run"
        let before = omni_test_guard_refused_alerts()

        XCTAssertEqual(alert.runModal(), .alertSecondButtonReturn)
        var sheetAnswer: NSApplication.ModalResponse?
        alert.beginSheetModal(for: NSWindow()) { sheetAnswer = $0 }

        XCTAssertEqual(sheetAnswer, .alertSecondButtonReturn)
        XCTAssertEqual(omni_test_guard_refused_alerts(), before + 2)
        XCTAssertFalse(alert.window.isVisible)
    }
}
