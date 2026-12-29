// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

final class TrackpadGestureIntentTests: XCTestCase {
    private func makeConfig(
        columnEnabled: Bool = true,
        columnFingers: Int = 3
    ) -> TrackpadGestureIntent.Config {
        TrackpadGestureIntent.Config(
            columnScrollEnabled: columnEnabled,
            columnScrollFingerCount: columnFingers
        )
    }

    func testMinimumFingerCountMatchesColumnScrollConfiguration() {
        var config = makeConfig(columnEnabled: false)
        XCTAssertEqual(config.minimumFingerCount, 0)
        config.columnScrollEnabled = true
        config.columnScrollFingerCount = 4
        XCTAssertEqual(config.minimumFingerCount, 4)
        config.columnScrollFingerCount = 3
        XCTAssertEqual(config.minimumFingerCount, 3)
    }

    func testGestureStartAllowedOnlyForConfiguredFingerCount() {
        let config = makeConfig(columnFingers: 3)
        XCTAssertTrue(TrackpadGestureIntent.allowsGestureStart(config, fingerCount: 3))
        XCTAssertFalse(TrackpadGestureIntent.allowsGestureStart(config, fingerCount: 4))
        XCTAssertFalse(TrackpadGestureIntent.allowsGestureStart(config, fingerCount: 2))
    }

    func testGestureStartRejectedWhenDisabled() {
        let config = makeConfig(columnEnabled: false)
        XCTAssertFalse(TrackpadGestureIntent.allowsGestureStart(config, fingerCount: 3))
    }

    func testCandidateModeRejectsColumnOnlyCountOverDwindleContext() {
        let config = makeConfig()
        XCTAssertFalse(TrackpadGestureIntent.hasCandidateMode(config, fingerCount: 3, columnContextAvailable: false))
        XCTAssertTrue(TrackpadGestureIntent.hasCandidateMode(config, fingerCount: 3, columnContextAvailable: true))
    }

    func testShouldCommitColumnScrollInputMatrix() {
        let cases: [(
            label: String,
            config: TrackpadGestureIntent.Config,
            fingers: Int,
            translation: CGVector,
            axis: SwipeAxis,
            columnContext: Bool,
            expected: Bool
        )] = [
            (
                "commitsColumnScrollForSharedCountHorizontalSwipe",
                makeConfig(),
                3,
                CGVector(dx: 50, dy: 10),
                .horizontal,
                true,
                true
            ),
            (
                "rejectsColumnCountVerticalSwipeOnHorizontalAxis",
                makeConfig(),
                3,
                CGVector(dx: 10, dy: 50),
                .horizontal,
                true,
                false
            ),
            (
                "rejectsColumnSwipeWithoutColumnContext",
                makeConfig(),
                3,
                CGVector(dx: 50, dy: 10),
                .horizontal,
                false,
                false
            ),
            (
                "rejectsWithNoCandidates",
                makeConfig(columnEnabled: false),
                3,
                CGVector(dx: 50, dy: 10),
                .horizontal,
                true,
                false
            ),
            (
                "commitsColumnScrollForVerticalSwipeOnVerticalAxis",
                makeConfig(),
                3,
                CGVector(dx: 10, dy: 50),
                .vertical,
                true,
                true
            ),
            (
                "rejectsColumnCountHorizontalSwipeOnVerticalAxis",
                makeConfig(),
                3,
                CGVector(dx: 50, dy: 10),
                .vertical,
                true,
                false
            )
        ]
        for row in cases {
            XCTAssertEqual(
                TrackpadGestureIntent.shouldCommitColumnScroll(
                    row.config, fingerCount: row.fingers, cumulativeTranslation: row.translation,
                    columnScrollAxis: row.axis, columnContextAvailable: row.columnContext
                ),
                row.expected,
                row.label
            )
        }
    }
}
