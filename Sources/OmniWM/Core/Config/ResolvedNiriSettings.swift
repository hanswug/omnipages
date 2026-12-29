// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

struct ResolvedNiriSettings: Equatable {
    let visibleContainerCount: Int
    let defaultContainerPrimarySpan: Double?
    let centerFocusedColumn: CenterFocusedColumn
    let alwaysCenterSingleColumn: Bool
    let singleWindowFit: SingleWindowFit
    let infiniteLoop: Bool
    var edgeOverscroll: NiriEdgeOverscroll = .disabled
    var fitsVisibleContainerCount = true
}
