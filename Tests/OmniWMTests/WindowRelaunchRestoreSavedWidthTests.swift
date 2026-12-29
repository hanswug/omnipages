// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
@testable import OmniWM
import XCTest

@MainActor
final class WindowRelaunchRestoreSavedWidthTests: XCTestCase {
    private static let fullWidth = NiriContainerSizingState(
        width: .fixed(730),
        presetWidthIndex: 2,
        isFullWidth: true,
        savedWidth: .proportion(0.6),
        hasManualSingleWindowWidthOverride: false
    )

    func testRelaunchedWindowKeepsItsSavedColumnWidth() throws {
        let fixture = try RelaunchFixture()
        let old = fixture.admit(pid: 901, windowId: 501, title: "Thread A", to: fixture.second)
        fixture.layout(fixture.second)
        try fixture.setColumnSizing(Self.fullWidth, of: old, in: fixture.second)

        fixture.controller.axEventHandler.handleAppTerminated(pid: old.pid)
        let relaunched = fixture.admit(pid: 903, windowId: 503, title: "Thread A", to: fixture.first)

        fixture.layout(fixture.second)
        XCTAssertEqual(fixture.engine?.containerSizingState(for: relaunched, in: fixture.second), Self.fullWidth)
    }

    func testWindowKeepsItsSavedColumnWidthAfterAnOmniWMRestart() throws {
        let session = try RelaunchFixture()
        let old = session.admit(pid: 901, windowId: 501, title: "Thread A", to: session.second)
        session.layout(session.second)
        try session.setColumnSizing(Self.fullWidth, of: old, in: session.second)
        session.layout(session.second)
        session.manager.flushPersistedWindowRestoreCatalogNow()
        let catalog = session.controller.settings.loadPersistedWindowRestoreCatalog()

        for (pid, windowId, state) in [(901, 501, "still open"), (911, 511, "reopened")] {
            let fixture = try RelaunchFixture(bootRestoreCatalog: catalog)
            let window = fixture.admit(pid: pid_t(pid), windowId: windowId, title: "Thread A", to: fixture.first)

            XCTAssertEqual(fixture.manager.workspace(for: window), fixture.second, state)
            fixture.layout(fixture.second)
            XCTAssertEqual(
                fixture.engine?.containerSizingState(for: window, in: fixture.second), Self.fullWidth, state
            )
        }
    }
}
