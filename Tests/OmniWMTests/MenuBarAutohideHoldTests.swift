// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import XCTest

@MainActor
final class FakeMenuBarAutohide {
    var preference: Bool? = false
    var succeeds = true
    var calls: [Bool?] = []

    var system: MenuBarAutohideHold.System {
        MenuBarAutohideHold.System(
            preference: { self.preference },
            apply: { value in
                self.calls.append(value)
                if self.succeeds { self.preference = value }
                return self.succeeds
            }
        )
    }
}

@MainActor
final class MenuBarAutohideHoldTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> RuntimeStateStore {
        RuntimeStateStore(directory: directory, deferSaves: false)
    }

    private func handBack(_ hold: MenuBarHideHold?, to menuBar: FakeMenuBarAutohide) {
        store().menuBarHideHold = hold
        MenuBarAutohideHold.handBack(runtimeState: store(), system: menuBar.system)
    }

    func testAMenuBarLeftHiddenByAnEarlierReleaseIsHandedBack() {
        for previous in [nil, false] {
            let menuBar = FakeMenuBarAutohide()
            menuBar.preference = true
            handBack(MenuBarHideHold(previous: previous), to: menuBar)
            XCTAssertEqual(menuBar.calls, [previous])
            XCTAssertEqual(menuBar.preference, previous)
            XCTAssertNil(store().menuBarHideHold)
        }
    }

    func testAChangeTheUserMadeSinceIsKept() {
        for preference in [nil, false] {
            let menuBar = FakeMenuBarAutohide()
            menuBar.preference = preference
            handBack(MenuBarHideHold(previous: false), to: menuBar)
            XCTAssertEqual(menuBar.calls, [])
            XCTAssertNil(store().menuBarHideHold)
        }
    }

    func testAHoldThatDiedWhileTheMenuBarWasShownIsHandedBack() {
        for previous in [nil, false, true] {
            let menuBar = FakeMenuBarAutohide()
            handBack(MenuBarHideHold(previous: previous, temporarilyVisible: true), to: menuBar)
            XCTAssertEqual(menuBar.calls, [previous])
            XCTAssertNil(store().menuBarHideHold)
        }
        let menuBar = FakeMenuBarAutohide()
        menuBar.preference = true
        handBack(MenuBarHideHold(previous: false, temporarilyVisible: true), to: menuBar)
        XCTAssertEqual(menuBar.calls, [true])
        XCTAssertNil(store().menuBarHideHold)
    }

    func testAFailedHandBackIsTriedAgainAtTheNextStart() {
        let menuBar = FakeMenuBarAutohide()
        menuBar.preference = true
        menuBar.succeeds = false
        handBack(MenuBarHideHold(previous: false), to: menuBar)
        XCTAssertEqual(store().menuBarHideHold, MenuBarHideHold(previous: false))

        menuBar.succeeds = true
        MenuBarAutohideHold.handBack(runtimeState: store(), system: menuBar.system)
        XCTAssertEqual(menuBar.preference, false)
        XCTAssertNil(store().menuBarHideHold)
    }

    func testAStartWithNothingNotedTouchesNothing() {
        let menuBar = FakeMenuBarAutohide()
        menuBar.preference = true
        handBack(nil, to: menuBar)
        XCTAssertEqual(menuBar.calls, [])
    }
}
