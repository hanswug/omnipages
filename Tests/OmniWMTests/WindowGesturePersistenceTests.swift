// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

final class WindowGesturePersistenceTests: XCTestCase {
    func testDwindleGroupDragAcrossDisplaysDefaultsToGroupAndRoundTrips() throws {
        XCTAssertEqual(SettingsExport.defaults().gestures.dwindleGroupDragAcrossDisplays, .group)
        for mode in DwindleGroupDrag.allCases {
            var export = SettingsExport.defaults()
            export.gestures.dwindleGroupDragAcrossDisplays = mode
            let encoded = try SettingsLuauDocument.initialSource(export)
            XCTAssertTrue(
                String(decoding: encoded, as: UTF8.self)
                    .contains("dwindleGroupDragAcrossDisplays = \"\(mode.rawValue)\"")
            )
            XCTAssertEqual(try SettingsLuauFixture.decode(encoded), export)
        }

        let canonical = String(decoding: try SettingsLuauDocument.initialSource(.defaults()), as: UTF8.self)
        let omitted = Data(
            canonical.components(separatedBy: "\n")
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("dwindleGroupDragAcrossDisplays") }
                .joined(separator: "\n").utf8
        )
        let result = try SettingsLuauDocument(omitted)

        XCTAssertEqual(result.export.gestures.dwindleGroupDragAcrossDisplays, .group)
        XCTAssertThrowsError(try SettingsLuauFixture.decode(replacingDefault(
            "dwindleGroupDragAcrossDisplays",
            with: "\"tile\""
        )))
    }

    private func replacingDefault(_ key: String, with value: String) throws -> Data {
        let canonical = String(decoding: try SettingsLuauDocument.initialSource(.defaults()), as: UTF8.self)
        return Data(
            canonical.components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces).hasPrefix("\(key) = ") ? "\(key) = \(value)," : $0 }
                .joined(separator: "\n").utf8
        )
    }
}
