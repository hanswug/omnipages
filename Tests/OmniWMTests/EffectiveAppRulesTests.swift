// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import XCTest

final class EffectiveAppRulesTests: XCTestCase {
    func testTheRevisionMovesOnlyWhenTheRulesDo() {
        let float = AppRule(bundleId: "com.example.Editor", layout: .float)
        let tile = AppRule(bundleId: "com.example.Browser", layout: .tile)
        var rules = EffectiveAppRules(configured: [float])
        XCTAssertEqual(rules.effective, [float])
        XCTAssertEqual(rules.snapshot.rules, [float])
        let first = rules.snapshot.revision

        rules.setConfiguredRules([float])
        XCTAssertEqual(rules.snapshot.revision, first)

        rules.setConfiguredRules([float, tile])
        XCTAssertEqual(rules.effective, [float, tile])
        XCTAssertEqual(rules.snapshot.rules, [float, tile])
        XCTAssertEqual(rules.snapshot.revision, first + 1)

        rules.setConfiguredRules([])
        XCTAssertTrue(rules.effective.isEmpty)
        XCTAssertEqual(rules.snapshot.revision, first + 2)
    }
}
