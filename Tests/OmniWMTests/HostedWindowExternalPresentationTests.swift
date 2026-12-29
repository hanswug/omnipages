// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import XCTest

@MainActor
final class HostedWindowExternalPresentationTests: XCTestCase {
    func testExternalOverviewKeepsItsExistingFallbacks() throws {
        let fixture = try HostedPresentationFixture()
        defer { fixture.close() }
        let external = try fixture.addExternal()
        let process = NSRunningApplication.current
        var environment = OverviewEnvironment()
        var queriedTokens: [WindowToken] = []
        environment.windowTitle = { entry in
            queriedTokens.append(entry.token)
            return ""
        }
        let overview = OverviewWindowFacts(wmController: fixture.controller, environment: environment)
        let tile = overview.makeOverviewWindowData(
            for: external, preferredFrame: CGRect(x: 100, y: 100, width: 600, height: 400),
            appInfoCache: fixture.controller.appInfoCache
        )
        XCTAssertEqual(queriedTokens, [external.token])
        XCTAssertEqual(tile.title, process.localizedName ?? "Window")
        XCTAssertEqual(tile.appName, process.localizedName)
        XCTAssertEqual(tile.appIcon?.tiffRepresentation, process.icon?.tiffRepresentation)
    }
}
