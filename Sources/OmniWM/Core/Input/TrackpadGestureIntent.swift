// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

enum TrackpadGestureIntent {
    struct Config: Equatable {
        var columnScrollEnabled: Bool
        var columnScrollFingerCount: Int

        var minimumFingerCount: Int {
            columnScrollEnabled ? columnScrollFingerCount : 0
        }
    }

    static func allowsGestureStart(_ config: Config, fingerCount: Int) -> Bool {
        config.columnScrollEnabled && fingerCount == config.columnScrollFingerCount
    }

    static func hasCandidateMode(
        _ config: Config,
        fingerCount: Int,
        columnContextAvailable: Bool
    ) -> Bool {
        config.columnScrollEnabled && fingerCount == config.columnScrollFingerCount && columnContextAvailable
    }

    static func shouldCommitColumnScroll(
        _ config: Config,
        fingerCount: Int,
        cumulativeTranslation: CGVector,
        columnScrollAxis: SwipeAxis,
        columnContextAvailable: Bool
    ) -> Bool {
        let dominantAxis: SwipeAxis = abs(cumulativeTranslation.dx) > abs(cumulativeTranslation.dy) ?
            .horizontal : .vertical
        return config.columnScrollEnabled
            && fingerCount == config.columnScrollFingerCount
            && columnContextAvailable
            && dominantAxis == columnScrollAxis
    }

    static let recognitionThreshold: CGFloat = 16

    static func reachedRecognitionThreshold(x: CGFloat, y: CGFloat) -> Bool {
        x * x + y * y >= recognitionThreshold * recognitionThreshold
    }
}
