// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import XCTest

@MainActor
final class FakeMenuBarAutohide {
    var preference: Bool? = false
    var succeeds = true
    var writesWhenFailing = false
    var calls: [Bool?] = []
    var nativeAutohide = false

    var system: MenuBarAutohideHold.System {
        MenuBarAutohideHold.System(
            preference: { self.preference },
            apply: { value in
                self.calls.append(value)
                if self.succeeds || self.writesWhenFailing {
                    self.preference = value
                }
                if self.succeeds {
                    self.nativeAutohide = value == true
                }
                return self.succeeds
            }
        )
    }
}

@MainActor
final class MenuBarAutohideHoldTests: XCTestCase {
    private static let positionsAwayFromTheMenuBar = WorkspaceBarPosition.allCases.filter { $0 != .overlappingMenuBar }
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> RuntimeStateStore {
        RuntimeStateStore(directory: directory, deferSaves: false)
    }

    func testStartupLeavesOrdinaryPersistentHoldForCurrentBarPolicy() {
        for preference in [nil, false, true] {
            let menuBar = FakeMenuBarAutohide()
            menuBar.preference = preference
            menuBar.nativeAutohide = preference != true
            let state = store()
            state.menuBarHideHold = MenuBarHideHold(previous: nil)

            _ = MenuBarAutohideHold(system: menuBar.system, runtimeState: state)

            XCTAssertEqual(menuBar.nativeAutohide, preference != true)
            XCTAssertEqual(menuBar.preference, preference)
            XCTAssertTrue(menuBar.calls.isEmpty)
            XCTAssertEqual(state.menuBarHideHold, MenuBarHideHold(previous: nil))
        }
    }

    func testStartupRestoresInterruptedMenuAccessBeforeApplyingCurrentBarPolicy() {
        for previous in [nil, false, true] {
            let menuBar = FakeMenuBarAutohide()
            menuBar.preference = false
            let state = store()
            state.menuBarHideHold = MenuBarHideHold(previous: previous, temporarilyVisible: true)

            let hold = MenuBarAutohideHold(system: menuBar.system, runtimeState: state)

            XCTAssertEqual(menuBar.preference, previous)
            XCTAssertEqual(menuBar.calls, [previous])
            XCTAssertNil(store().menuBarHideHold)
            hold.update(hiding: true)
            XCTAssertEqual(menuBar.preference, true)
            XCTAssertEqual(menuBar.calls, previous == true ? [true] : [previous, true])
        }
    }

    func testStartupKeepsExternalChangeAfterInterruptedMenuAccess() {
        let menuBar = FakeMenuBarAutohide()
        menuBar.preference = true
        let state = store()
        state.menuBarHideHold = MenuBarHideHold(previous: false, temporarilyVisible: true)

        _ = MenuBarAutohideHold(system: menuBar.system, runtimeState: state)

        XCTAssertEqual(menuBar.preference, true)
        XCTAssertEqual(menuBar.calls, [true])
        XCTAssertNil(store().menuBarHideHold)
    }

    func testHidesTheMenuBarOnlyWhileNeededAndRestoresTheUsersValue() {
        let menuBar = FakeMenuBarAutohide()
        let state = store()
        let hold = MenuBarAutohideHold(system: menuBar.system, runtimeState: state)
        hold.update(hiding: false)
        XCTAssertEqual(menuBar.calls, [])
        hold.update(hiding: true)
        hold.update(hiding: true)
        XCTAssertEqual(menuBar.calls, [true])
        XCTAssertEqual(state.menuBarHideHold, MenuBarHideHold(previous: false))
        hold.update(hiding: false)
        XCTAssertEqual(menuBar.calls, [true, false])
        XCTAssertNil(state.menuBarHideHold)
    }

    func testAnAbsentSettingIsRemovedAgainOnRestore() {
        let menuBar = FakeMenuBarAutohide()
        menuBar.preference = nil
        let hold = MenuBarAutohideHold(system: menuBar.system, runtimeState: store())
        hold.update(hiding: true)
        hold.update(hiding: false)
        XCTAssertEqual(menuBar.calls, [true, nil])
        XCTAssertNil(menuBar.preference)
    }

    func testLeavesAMenuBarTheUserAlreadyHidesAlone() {
        let menuBar = FakeMenuBarAutohide()
        menuBar.preference = true
        let state = store()
        let hold = MenuBarAutohideHold(system: menuBar.system, runtimeState: state)
        hold.update(hiding: true)
        hold.update(hiding: false)
        XCTAssertEqual(menuBar.calls, [])
        XCTAssertNil(state.menuBarHideHold)
    }

    func testAChangeTheUserMakesDuringTheHoldIsKept() {
        let menuBar = FakeMenuBarAutohide()
        let state = store()
        let hold = MenuBarAutohideHold(system: menuBar.system, runtimeState: state)
        hold.update(hiding: true)
        menuBar.preference = nil
        hold.update(hiding: false)
        XCTAssertEqual(menuBar.calls, [true])
        XCTAssertNil(menuBar.preference)
        XCTAssertNil(state.menuBarHideHold)
    }

    func testRestoresAfterACrashThroughTheRuntimeState() {
        let menuBar = FakeMenuBarAutohide()
        MenuBarAutohideHold(system: menuBar.system, runtimeState: store()).update(hiding: true)
        XCTAssertEqual(store().menuBarHideHold, MenuBarHideHold(previous: false))

        let relaunched = MenuBarAutohideHold(system: menuBar.system, runtimeState: store())
        relaunched.update(hiding: true)
        XCTAssertEqual(menuBar.calls, [true])
        relaunched.update(hiding: false)
        XCTAssertEqual(menuBar.calls, [true, false])
        XCTAssertNil(store().menuBarHideHold)

        MenuBarAutohideHold(system: menuBar.system, runtimeState: store()).update(hiding: true)
        MenuBarAutohideHold(system: menuBar.system, runtimeState: store()).update(hiding: false)
        XCTAssertEqual(menuBar.calls, [true, false, true, false])
    }

    func testAHoldTheUserUndidWhileOmniWMWasNotRunningIsReplaced() {
        let menuBar = FakeMenuBarAutohide()
        menuBar.preference = nil
        MenuBarAutohideHold(system: menuBar.system, runtimeState: store()).update(hiding: true)
        menuBar.preference = false

        let relaunched = MenuBarAutohideHold(system: menuBar.system, runtimeState: store())
        relaunched.update(hiding: true)
        XCTAssertEqual(menuBar.calls, [true, true])
        XCTAssertEqual(store().menuBarHideHold, MenuBarHideHold(previous: false))
        relaunched.update(hiding: false)
        XCTAssertEqual(menuBar.calls, [true, true, false])
        XCTAssertNil(store().menuBarHideHold)
    }

    func testAHideThatFailsAfterWritingThePreferenceIsStillRestored() {
        let menuBar = FakeMenuBarAutohide()
        menuBar.succeeds = false
        menuBar.writesWhenFailing = true
        let state = store()
        let hold = MenuBarAutohideHold(system: menuBar.system, runtimeState: state)
        hold.update(hiding: true)
        XCTAssertEqual(menuBar.preference, true)
        XCTAssertEqual(state.menuBarHideHold, MenuBarHideHold(previous: false))
        menuBar.succeeds = true
        hold.update(hiding: false)
        XCTAssertEqual(menuBar.calls, [true, false])
        XCTAssertEqual(menuBar.preference, false)
        XCTAssertNil(state.menuBarHideHold)
    }

    func testAFailedChangeLeavesNoHoldAndWaitsForTheNextRequest() {
        let menuBar = FakeMenuBarAutohide()
        menuBar.succeeds = false
        let state = store()
        let hold = MenuBarAutohideHold(system: menuBar.system, runtimeState: state)
        hold.update(hiding: true)
        hold.update(hiding: true)
        XCTAssertEqual(menuBar.calls, [true])
        XCTAssertNil(state.menuBarHideHold)
        hold.update(hiding: false)
        XCTAssertEqual(menuBar.calls, [true])
        hold.update(hiding: true)
        XCTAssertEqual(menuBar.calls, [true, true])
    }

    func testAFullWidthBarOverTheMenuBarSitsAtTheScreenTopWhetherOrNotTheMenuBarIsHidden() {
        let settings = WorkspaceBarSettings()
        settings.reserveLayoutSpace = true
        func geometry(visibleTop: CGFloat, height: Double, fullWidth: Bool = true) -> (CGRect, CGFloat) {
            let monitor = Monitor(
                id: .init(displayId: 8),
                displayId: 8,
                frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: visibleTop),
                hasNotch: true,
                notchRange: 656 ... 856,
                name: "Notched"
            )
            settings.height = height
            settings.fullWidth = fullWidth
            let resolved = settings.resolved(for: monitor)
            let geometry = WorkspaceBarGeometry.resolve(monitor: monitor, resolved: resolved, isVisible: true)
            return (
                geometry.frame(fittingLength: 200, monitor: monitor, resolved: resolved),
                geometry.reservedInsets.top
            )
        }
        for height in [24.0, 40.0] {
            let shown = geometry(visibleTop: 945, height: height)
            XCTAssertEqual(shown.0.minY, 982 - height)
            XCTAssertEqual(shown.0, geometry(visibleTop: 982, height: height).0)
            XCTAssertEqual(shown.1, max(0, 945 - (982 - height)))
        }
        XCTAssertNotEqual(
            geometry(visibleTop: 945, height: 24, fullWidth: false).0,
            geometry(visibleTop: 982, height: 24, fullWidth: false).0
        )
    }

    func testFullWidthBarsAwayFromTheMenuBarLeaveTheUsersAutohidePreferenceAlone() {
        let monitor = Monitor(
            id: .init(displayId: 7),
            displayId: 7,
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
            hasNotch: false,
            name: "Plain"
        )
        let settings = WorkspaceBarSettings()
        settings.fullWidth = true

        for position in Self.positionsAwayFromTheMenuBar {
            settings.position = position
            for preference in [nil, false, true] {
                let menuBar = FakeMenuBarAutohide()
                menuBar.preference = preference
                menuBar.nativeAutohide = preference == true
                let state = store()
                state.menuBarHideHold = nil
                let hold = MenuBarAutohideHold(system: menuBar.system, runtimeState: state)

                hold.update(hiding: MenuBarAutohideHold.hidesMenuBar(settings.resolved(for: monitor)))

                XCTAssertEqual(menuBar.preference, preference, "\(position)")
                XCTAssertEqual(menuBar.nativeAutohide, preference == true, "\(position)")
                XCTAssertTrue(menuBar.calls.isEmpty, "\(position)")
                XCTAssertNil(state.menuBarHideHold, "\(position)")
            }
        }
    }

    func testMovingAFullWidthBarAwayFromTheMenuBarRestoresTheUsersAutohidePreference() {
        let monitor = Monitor(
            id: .init(displayId: 7),
            displayId: 7,
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
            hasNotch: false,
            name: "Plain"
        )
        let settings = WorkspaceBarSettings()
        settings.fullWidth = true

        for position in Self.positionsAwayFromTheMenuBar {
            for preference in [nil, false, true] {
                let menuBar = FakeMenuBarAutohide()
                menuBar.preference = preference
                menuBar.nativeAutohide = preference == true
                let state = store()
                state.menuBarHideHold = nil
                let hold = MenuBarAutohideHold(system: menuBar.system, runtimeState: state)

                settings.position = .overlappingMenuBar
                hold.update(hiding: MenuBarAutohideHold.hidesMenuBar(settings.resolved(for: monitor)))
                XCTAssertTrue(menuBar.nativeAutohide, "\(position)")

                settings.position = position
                hold.update(hiding: MenuBarAutohideHold.hidesMenuBar(settings.resolved(for: monitor)))

                XCTAssertEqual(menuBar.preference, preference, "\(position)")
                XCTAssertEqual(menuBar.nativeAutohide, preference == true, "\(position)")
                XCTAssertEqual(menuBar.calls, preference == true ? [] : [true, preference], "\(position)")
                XCTAssertNil(state.menuBarHideHold, "\(position)")
            }
        }
    }

    func testOnlyAFullWidthBarOverlappingTheMenuBarHidesIt() {
        let plain = Monitor(
            id: .init(displayId: 7),
            displayId: 7,
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            visibleFrame: CGRect(x: 0, y: 0, width: 1512, height: 950),
            hasNotch: false,
            name: "Plain"
        )
        let notched = Monitor(
            id: .init(displayId: 8),
            displayId: 8,
            frame: plain.frame,
            visibleFrame: plain.visibleFrame,
            hasNotch: true,
            notchRange: 656 ... 856,
            name: "Notched"
        )
        let settings = WorkspaceBarSettings()
        func hides(on monitor: Monitor) -> Bool {
            MenuBarAutohideHold.hidesMenuBar(settings.resolved(for: monitor))
        }
        XCTAssertFalse(hides(on: plain))
        settings.fullWidth = true
        XCTAssertTrue(hides(on: plain))
        XCTAssertTrue(hides(on: notched))
        settings.fullWidthNotchMode = .moveBelowMenuBar
        XCTAssertTrue(hides(on: notched))
        XCTAssertTrue(hides(on: plain))
        for position in Self.positionsAwayFromTheMenuBar {
            settings.position = position
            XCTAssertFalse(hides(on: plain), "\(position)")
            XCTAssertFalse(hides(on: notched), "\(position)")
            settings.fullWidth = false
            XCTAssertFalse(hides(on: plain), "\(position)")
            XCTAssertFalse(hides(on: notched), "\(position)")
            settings.fullWidth = true
        }
    }
}
