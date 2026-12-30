// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

// What the page map says about the workspace a screen is on. Made by `WMController.pageMap(on:)`.
enum BarPageMap: Equatable {
    enum Join: Equatable {
        case tabbed
        case stacked
    }

    enum Landing: Equatable {
        // A column of its own, before the column at this index; `columns` means after the last.
        case newColumn(at: Int)
        case joins(column: Int, Join)
    }

    struct Columns: Equatable {
        // Column indexes of each page, in order. Empty when the workspace is empty.
        var pages: [Range<Int>]
        var focused: Int?
        var visibleCount: Int
        var landing: Landing?
        // New windows are set to open on the focused column.
        var onFocused = false
        var joinsWhenFull = false
    }

    enum Side: Equatable {
        case left
        case right
        case top
        case bottom
    }

    struct Tiles: Equatable {
        var windowCount: Int
        var hasFocused: Bool
        var landing: Side?
    }

    case columns(Columns)
    case tiles(Tiles)
}
