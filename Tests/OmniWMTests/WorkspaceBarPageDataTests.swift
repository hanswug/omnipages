// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import XCTest

// What the Workspace Bar page offers and writes, and that a value set for one display reaches its bar.
@MainActor
final class WorkspaceBarPageDataTests: XCTestCase {
    private let monitor = Monitor(
        id: .init(displayId: 116_000), displayId: 116_000,
        frame: CGRect(x: 0, y: 0, width: 1600, height: 1000),
        visibleFrame: CGRect(x: 0, y: 0, width: 1600, height: 970), hasNotch: false, name: "Page"
    )
    private let other = Monitor(
        id: .init(displayId: 116_001), displayId: 116_001,
        frame: CGRect(x: 1600, y: 0, width: 1600, height: 1000),
        visibleFrame: CGRect(x: 1600, y: 0, width: 1600, height: 970), hasNotch: false, name: "Other"
    )

    func testOnlyWhatTheNativeBarDrawsIsOfferedAndASavedValueStillShows() {
        XCTAssertEqual(
            WorkspaceBarPageData.positions(including: .bottom), [.overlappingMenuBar, .belowMenuBar, .bottom]
        )
        XCTAssertEqual(WorkspaceBarPageData.positions(including: .left).last, .left)
        XCTAssertFalse(WorkspaceBarPageData.offeredNotchModes.contains(where: \.isSplit))
        XCTAssertEqual(WorkspaceBarPageData.drawn(WorkspaceBarNotchMode.splitActiveLeft), .off)
        XCTAssertEqual(WorkspaceBarPageData.drawn(WorkspaceBarFullWidthNotchMode.rightOfNotch), .off)
    }

    func testOneDisplaysValuesReachItsBarAloneAndResetGoesBackToTheCommonOnes() throws {
        let controller = InputControllerTestSupport.controller(for: self)
        controller.workspaceManager.applyMonitorConfigurationChange([monitor, other])
        controller.workspaceManager.applySettings()
        let bar = NativeBar(menuBarHold: nil)
        bar.orderPanel = { _, _ in }
        addTeardownBlock { @MainActor in bar.cleanup() }
        controller.installNativeSurfaces(bar: bar)
        bar.setup(controller: controller, settings: controller.settings)
        controller.hasStartedServices = true
        let settings = controller.settings.workspaceBar
        settings.enabled = true
        settings.height = 24
        settings.position = .belowMenuBar
        let target = try XCTUnwrap(
            MonitorOverrideTarget.choices(monitors: [monitor], layers: [settings.monitorOverrides]).first
        )
        func height(on display: Monitor) throws -> CGFloat {
            controller.updateWorkspaceBarSettings()
            controller.surfaceReconciler.reconcileNow()
            return try XCTUnwrap(bar.contentView(on: display.id)?.window).frame.height
        }

        WorkspaceBarPageData.setOverride(\.height, to: 40, for: target, in: &settings.monitorOverrides)

        XCTAssertEqual(try height(on: monitor), 40)
        XCTAssertEqual(try height(on: other), 24)

        WorkspaceBarPageData.setOverride(\.enabled, to: false, for: target, in: &settings.monitorOverrides)
        controller.updateWorkspaceBarSettings()
        controller.surfaceReconciler.reconcileNow()
        XCTAssertNil(bar.contentView(on: monitor.id))
        XCTAssertNotNil(bar.contentView(on: other.id))

        WorkspaceBarPageData.resetOverride(\.enabled, for: target, in: &settings.monitorOverrides)
        XCTAssertEqual(settings.monitorOverrides.count, 1)
        WorkspaceBarPageData.resetOverride(\.height, for: target, in: &settings.monitorOverrides)
        XCTAssertTrue(settings.monitorOverrides.isEmpty, "a display that overrides nothing keeps no row")
        XCTAssertEqual(try height(on: monitor), 24)
    }
}
