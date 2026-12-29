// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import CoreGraphics
@testable import OmniWM
import XCTest

final class OverviewScrollInputTests: XCTestCase {
    func testDominantDeltaPreservesSignsTiesAndNoiseFiltering() {
        let cases: [(String, CGFloat, CGFloat, CGFloat)] = [
            ("verticalNegative", 1, -8, -8), ("verticalPositive", -1, 8, 8),
            ("horizontalPositive", 9, 2, 9), ("horizontalNegative", -9, 2, -9),
            ("positiveTie", 5, 5, 5), ("oppositeSignTie", -5, 5, 5),
            ("horizontalNoise", 0.00005, 0, 0), ("verticalNoise", 0, -0.00005, 0),
            ("aboveEpsilon", 0, 0.0002, 0.0002), ("zero", 0, 0, 0)
        ]
        for (label, x, y, expected) in cases {
            XCTAssertEqual(OverviewScrollInput.dominantDelta(deltaX: x, deltaY: y), expected, label)
        }
    }
}
