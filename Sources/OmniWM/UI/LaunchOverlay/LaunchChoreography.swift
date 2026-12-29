// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

struct LaunchChoreography {
    static let fadeInEnd: CFTimeInterval = 0.15
    static let slide: ClosedRange<CFTimeInterval> = 0.35 ... 0.8
    static let fadeOutStart: CFTimeInterval = 1.0
    static let totalDuration: CFTimeInterval = 1.15
}

struct LaunchColumn: Equatable {
    var centerX: CGFloat
    var width: CGFloat
    var height: CGFloat
    var presence: CGFloat
    var opacity: CGFloat

    func moved(toward other: LaunchColumn, by progress: CGFloat) -> LaunchColumn {
        func between(_ from: CGFloat, _ to: CGFloat) -> CGFloat {
            from + (to - from) * progress
        }
        return LaunchColumn(
            centerX: between(centerX, other.centerX),
            width: between(width, other.width),
            height: between(height, other.height),
            presence: between(presence, other.presence),
            opacity: between(opacity, other.opacity)
        )
    }
}

// The app icon's page and its neighbours, in the icon's units around its
// centre, as one strip of columns that slides on by a page of two.
enum LaunchStrip {
    static let columns = -1 ... 4
    static let columnsPerPage = 2
    static let visibleWidth: CGFloat = 668
    static let tallestColumn: CGFloat = 500
    static let cornerRadius: CGFloat = 36

    private static let farLeft = LaunchColumn(centerX: -400, width: 0, height: 200, presence: 0, opacity: 0)
    private static let slots = [
        LaunchColumn(centerX: -305, width: 58, height: 320, presence: 0, opacity: 1),
        LaunchColumn(centerX: -122, width: 196, height: tallestColumn, presence: 1, opacity: 1),
        LaunchColumn(centerX: 122, width: 196, height: tallestColumn, presence: 1, opacity: 1),
        LaunchColumn(centerX: 305, width: 58, height: 320, presence: 0, opacity: 1)
    ]
    private static let farRight = LaunchColumn(centerX: 400, width: 0, height: 200, presence: 0, opacity: 0)

    static func slot(_ index: Int) -> LaunchColumn {
        if index < -1 { return farLeft }
        if index > 2 { return farRight }
        return slots[index + 1]
    }

    static func column(_ index: Int, progress: CGFloat) -> LaunchColumn {
        slot(index).moved(toward: slot(index - columnsPerPage), by: progress)
    }
}
