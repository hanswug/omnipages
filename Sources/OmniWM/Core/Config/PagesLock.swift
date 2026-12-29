// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

enum PagesLock {
    static let centerFocusedColumn = CenterFocusedColumn.never
    static let alwaysCenterSingleColumn = false
    static let singleWindowFit = SingleWindowFit.fullScreen
    static let edgeOverscroll = NiriEdgeOverscroll.disabled
    static let shrinkToFit = true
    static let minimumVisibleContainerCount = 1

    static func visibleContainerCount(_ count: Int) -> Int {
        max(minimumVisibleContainerCount, count)
    }
}
