// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import XCTest

// Things that stay and were only tested through OmniShell's tests, which went with it.
final class SavedFromOmniShellTests: XCTestCase {
    func testBordersFollowACapturedWindowsRoundedCorners() throws {
        let side = 100
        let context = try XCTUnwrap(CGContext(
            data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: 20, cornerHeight: 20, transform: nil))
        context.fillPath()
        let image = try XCTUnwrap(context.makeImage())

        let contour = try XCTUnwrap(WindowCornerContour(image: image, observedSize: rect.size))
        let path = contour.path(in: rect)

        XCTAssertFalse(path.contains(CGPoint(x: 2, y: 2)))
        XCTAssertTrue(path.contains(CGPoint(x: 12, y: 12)))
        XCTAssertTrue(path.contains(CGPoint(x: 50, y: 1)))
    }

    func testWatchingAMissingSettingsFileStopsAtTheLastFolderThatExists() throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let missing = root.appendingPathComponent("not-there/settings.luau")

        let paths = SettingsFileObservationDirectories.paths(for: missing).map(\.lastPathComponent)

        XCTAssertTrue(paths.contains(root.lastPathComponent))
        XCTAssertFalse(paths.contains("not-there"))
    }

    // Quitting with Settings on a hidden workspace must not leave it off screen.
    @MainActor
    func testStoppingBringsAParkedSettingsWindowBackOnScreen() throws {
        let fixture = try HostedSettingsWindowFixture()
        defer { fixture.close() }
        let window = fixture.makeWindow()
        let token = try XCTUnwrap(fixture.admit(window))
        window.setFrameOrigin(CGPoint(x: 5000, y: 100))

        let restorations = fixture.manager.prepareManagementStop()
        fixture.manager.restoreForManagementStop(restorations)

        XCTAssertEqual(restorations.map(\.token), [token])
        XCTAssertTrue(fixture.monitor.visibleFrame.intersects(window.frame), "\(window.frame)")
    }

    @MainActor
    func testQuittingClosesTheSettingsWindowOnceAndLetsItGo() throws {
        let fixture = try HostedSettingsWindowFixture()
        defer { fixture.close() }
        let token = try XCTUnwrap(fixture.admit(fixture.makeWindow()))

        fixture.manager.shutdown()
        fixture.manager.shutdown()

        XCTAssertTrue(fixture.manager.windows.isEmpty)
        XCTAssertNil(fixture.controller.workspaceManager.entry(for: token))
    }
}
