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
    }

    enum Side: Equatable {
        case left
        case right
        case top
        case bottom
    }

    indirect enum Tile: Equatable {
        // `landing` is the half of this tile the next window takes.
        case window(isFocused: Bool, landing: Side?)
        // `first` is the left or the bottom one, and gets `firstShare` of the length.
        case split(isSideBySide: Bool, firstShare: CGFloat, first: Tile, second: Tile)
    }

    case columns(Columns)
    case tiles(Tile?)
}
