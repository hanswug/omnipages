// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import XCTest

@MainActor
final class ServiceStartGuardTests: XCTestCase {
    func testOnlyTheAppAndAChosenLiveCheckMayStartTheServices() {
        XCTAssertNil(ServiceStartPermit.request(underTests: true, environment: [:]))
        XCTAssertNil(ServiceStartPermit.request(underTests: true, environment: ["OMNIPAGES_LIVE_CHECKS": "0"]))
        XCTAssertNotNil(ServiceStartPermit.request(underTests: true, environment: ["OMNIPAGES_LIVE_CHECKS": "1"]))
        XCTAssertNotNil(ServiceStartPermit.request(underTests: false, environment: [:]))
    }

    func testEnablingTheControllerInATestStartsNothing() throws {
        // Never go on if this process would get a permit: the next lines would take over the screen.
        try XCTSkipIf(ServiceStartPermit.request() != nil, "A live check run")
        let controller = InputControllerTestSupport.controller(for: self)

        controller.setEnabled(true)
        controller.serviceLifecycleManager.start()

        XCTAssertFalse(controller.hasStartedServices)
    }
}
