// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class SettingsListIdentityTests: XCTestCase {
    func testImplicitRuleIDsSurviveReloadAndReordering() throws {
        let explicit = UUID()
        let first = #"{ bundleId = "org.example.Editor", layout = "float" }"#
        let other = #"{ bundleId = "org.example.Browser", layout = "tile" }"#
        let named = #"{ id = "\#(explicit)", bundleId = "org.example.Music", layout = "float" }"#
        func load(_ rows: [String]) throws -> [UUID] {
            let source = "return { appRules = { " + rows.joined(separator: ", ") + " } }"
            return try SettingsLuauDocument(Data(source.utf8)).export.appRules.map(\.id)
        }
        let rows = [first, first, other, named]
        let ids = try load(rows)
        XCTAssertEqual(Set(ids).count, rows.count)
        XCTAssertEqual(ids.last, explicit)
        XCTAssertEqual(try load(rows), ids)
        XCTAssertEqual(try load([other, named, first, first]), [ids[2], explicit, ids[0], ids[1]])
    }

    func testNativeIDsMatchReorderedAndEditedRowsAndNeverClaimNewKeys() {
        let original = SettingsLuauValue.record(["id": .string("undo"), "binding": .string("Control+Z")])
        let changed = SettingsLuauValue.record(["id": .string("undo"), "binding": .string("Option+Z")])
        let inserted = SettingsLuauValue.record(["id": .string("redo"), "binding": .string("Option+Y")])
        XCTAssertEqual(
            SettingsListIdentity.match(path: ["hotkeys"], old: [original], new: [inserted, changed]),
            [nil, 0]
        )
    }
}
