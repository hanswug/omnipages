// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

// Starting the services takes over the screen: windows are moved and hotkeys registered. A test
// process has the rights to do that on the Mac somebody is working on, and once did. So
// `startServices` asks for this permit, which a test run only gets for a live check it asked for.
struct ServiceStartPermit {
    static let liveChecksVariable = "OMNIPAGES_LIVE_CHECKS"

    private init() {}

    static func request(
        underTests: Bool = NSClassFromString("XCTestCase") != nil,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> ServiceStartPermit? {
        !underTests || environment[liveChecksVariable] == "1" ? ServiceStartPermit() : nil
    }
}
