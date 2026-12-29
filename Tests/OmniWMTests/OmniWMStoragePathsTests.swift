// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import OmniWMIPC
import XCTest

final class OmniWMStoragePathsTests: XCTestCase {
    private let home = URL(fileURLWithPath: "/Users/contributor", isDirectory: true)

    func testTheIPCSocketLivesInOmniPagesOwnSupportFolder() throws {
        let override = getenv(IPCSocketPath.environmentKey).map { String(cString: $0) }
        unsetenv(IPCSocketPath.environmentKey)
        defer { if let override { setenv(IPCSocketPath.environmentKey, override, 1) } }
        let socket = URL(fileURLWithPath: IPCSocketPath.resolvedPath())
        XCTAssertEqual(socket.deletingLastPathComponent().lastPathComponent, "com.hanswug.omnipages")
        XCTAssertEqual(socket.deletingLastPathComponent().deletingLastPathComponent(), URL.applicationSupportDirectory)
    }

    func testSettingsAndStateLiveInOmniPagesOwnFolders() {
        let paths = OmniWMStoragePaths.resolve(environment: [:], homeDirectory: home)

        XCTAssertEqual(paths.configDirectory.path, "\(home.path)/.config/omnipages")
        XCTAssertEqual(paths.stateDirectory.path, "\(home.path)/.local/state/omnipages")
        XCTAssertEqual(paths.diagnosticsDirectory.path, "\(home.path)/.local/state/omnipages/diagnostics")
    }

    func testAbsoluteXDGOverridesStillUseTheOmniPagesFolder() {
        let paths = OmniWMStoragePaths.resolve(
            environment: ["XDG_CONFIG_HOME": "/custom/config/", "XDG_STATE_HOME": "/custom/state/"],
            homeDirectory: home
        )

        XCTAssertEqual(paths.configDirectory.path, "/custom/config/omnipages")
        XCTAssertEqual(paths.stateDirectory.path, "/custom/state/omnipages")
    }

    func testInvalidXDGOverridesUseDefaultBaseDirectories() {
        for invalidPath in ["", "relative/path", "~/custom"] {
            let paths = OmniWMStoragePaths.resolve(
                environment: ["XDG_CONFIG_HOME": invalidPath, "XDG_STATE_HOME": invalidPath],
                homeDirectory: home
            )

            XCTAssertEqual(paths, OmniWMStoragePaths.resolve(environment: [:], homeDirectory: home), invalidPath)
        }
    }
}
