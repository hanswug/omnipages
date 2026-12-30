// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

final class SingleWindowFitTests: XCTestCase {
    func testUnknownSingleWindowAspectRatioKeysAreRejected() throws {
        for section in ["niri", "dwindle", "monitorNiriOverrides", "monitorDwindleOverrides"] {
            let isList = section.hasPrefix("monitor")
            let row = "{ singleWindowAspectRatio = 'fill', monitorName = 'Display' }"
            let value = isList ? "{ \(row) }" : "{ singleWindowAspectRatio = 'fill' }"
            let expected = section + (isList ? "[0]" : "") + ".singleWindowAspectRatio"
            let source = Data("return { \(section) = \(value) }".utf8)
            XCTAssertThrowsError(try SettingsLuauDocument(source)) { error in
                XCTAssertTrue(error.localizedDescription.contains(expected), error.localizedDescription)
            }
        }
    }
}
