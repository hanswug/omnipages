// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

extension NiriPictureCoverageTests {
    @MainActor private final class PermissionState {
        var granted = true
    }

    @MainActor
    func testPermissionChangesUpdateEngineEvenWithNoActiveVerticalWorkspace() throws {
        let controller = WindowAdmissionTestSupport.controller(prefix: "OmniWMNiriPictureCoverageTests")
        let monitor = nativeMonitor(id: 100, frame: sourceFrame)
        controller.settings.monitors.updateOrientationSettings(
            .init(monitorName: monitor.name, monitorDisplayId: monitor.displayId, orientation: .horizontal),
            for: monitor
        )
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        controller.enableNiriLayout()
        let engine = try XCTUnwrap(controller.niriEngine)
        XCTAssertEqual(engine.edgePicturesAvailable, ScreenCapturePermissionMonitor.shared.isGranted)
        XCTAssertEqual(controller.workspaceManager.monitors.map {
            controller.settings.monitors.effectiveOrientation(for: $0)
        }, [.horizontal])
        let permissionState = PermissionState()
        let permission = ScreenCapturePermissionMonitor(
            preflight: { permissionState.granted }, notificationCenter: NotificationCenter()
        )
        XCTAssertTrue(permission.isGranted)
        let pictures = NiriEdgePictures(capture: { _, completion in
            XCTFail("Capability propagation must not capture a window")
            completion(nil)
            return nil
        }, activate: { _, _ in })
        controller.observePictureCaptureState(pictures, permission: permission)
        controller.workspaceManager.withEngineMutationScope { engine.edgePicturesAvailable = true }

        permissionState.granted = false
        XCTAssertFalse(permission.refresh())
        XCTAssertFalse(engine.edgePicturesAvailable)
        permissionState.granted = true
        XCTAssertTrue(permission.refresh())
        XCTAssertTrue(engine.edgePicturesAvailable)
    }
}
