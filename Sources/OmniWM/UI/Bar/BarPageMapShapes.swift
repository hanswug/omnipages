// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import CoreGraphics
import OmniWMAutomation

struct BarPageMapShapes: Equatable, Sendable {
    enum Role: Equatable, Sendable {
        case here
        case onPage
        case stub
        case landing
        case cut
    }

    struct Shape: Equatable, Sendable {
        let rect: CGRect
        let role: Role
    }

    static let barHeight: CGFloat = 32
    static let contentY: CGFloat = 8
    static let contentHeight: CGFloat = 16
    static let columnWidth: CGFloat = 7
    static let columnGap: CGFloat = 2
    static let stubWidth: CGFloat = 2
    static let stubHeight: CGFloat = 10
    static let stubAdvance: CGFloat = 4
    static let stubPageExtraGap: CGFloat = 2
    static let landingBarWidth: CGFloat = 2
    static let landingBarAdvance: CGFloat = 4
    static let tileFrameWidth: CGFloat = 28

    static let hereColor = NSColor.white
    static let onPageColor = NSColor.white.withAlphaComponent(0.3)
    static let stubColor = NSColor.white.withAlphaComponent(0.35)
    static let landingColor = NSColor(srgbRed: 0.25, green: 0.61, blue: 1, alpha: 1)

    let size: CGSize
    let shapes: [Shape]

    static func color(for role: Role, background: NSColor = .clear) -> NSColor {
        switch role {
        case .here: hereColor
        case .onPage: onPageColor
        case .stub: stubColor
        case .landing: landingColor
        case .cut: background
        }
    }

    static func make(_ map: BarPageMap) -> BarPageMapShapes {
        switch map {
        case let .columns(columns):
            makeColumns(columns)
        case let .tiles(tile):
            makeTiles(tile)
        }
    }

    private static func makeColumns(_ columns: BarPageMap.Columns) -> BarPageMapShapes {
        guard !columns.pages.isEmpty else {
            let rect = CGRect(x: 0, y: contentY, width: landingBarWidth, height: contentHeight)
            return BarPageMapShapes(
                size: CGSize(width: landingBarWidth, height: barHeight),
                shapes: [Shape(rect: rect, role: .landing)]
            )
        }
        var builder = ColumnsBuilder(columns: columns)
        return builder.build()
    }

    // The page you're on is drawn column by column, every other page as a stub. A page the next
    // window lands inside is drawn in full as well: a stub can't say which column it means.
    private struct ColumnsBuilder {
        let pages: [Range<Int>]
        let focused: Int?
        let newColumn: Int?
        let joinTarget: (column: Int, join: BarPageMap.Join)?
        let fullPages: Set<Int>
        var shapes: [Shape] = []
        var cursorX: CGFloat = 0

        init(columns: BarPageMap.Columns) {
            pages = columns.pages
            focused = columns.focused
            let index: Int? = if case let .newColumn(at: index) = columns.landing { index } else { nil }
            let target: (column: Int, join: BarPageMap.Join)? =
                if case let .joins(column: column, join) = columns.landing { (column, join) } else { nil }
            newColumn = index
            joinTarget = target
            var full: Set<Int> = [columns.pages.firstIndex { page in
                columns.focused.map(page.contains) == true
            } ?? 0]
            for (page, range) in columns.pages.enumerated() {
                let joinsHere = target.map { range.contains($0.column) } == true
                let opensInside = index.map { $0 > range.lowerBound && $0 < range.upperBound } == true
                if joinsHere || opensInside { full.insert(page) }
            }
            fullPages = full
        }

        mutating func build() -> BarPageMapShapes {
            for page in pages.indices {
                appendPage(page)
            }
            if newColumn == pages.last?.upperBound, !fullPages.contains(pages.count - 1) {
                appendLandingBar()
            }
            let width = shapes.map(\.rect.maxX).max() ?? 0
            return BarPageMapShapes(
                size: CGSize(width: width, height: BarPageMapShapes.barHeight),
                shapes: shapes
            )
        }

        private mutating func appendPage(_ page: Int) {
            let followsFullPage = fullPages.contains(page - 1)
            let isFull = fullPages.contains(page)
            if page > 0, isFull || followsFullPage {
                cursorX += BarPageMapShapes.stubPageExtraGap
            }
            // A full page before this one has already drawn a bar that stands between the two.
            if newColumn == pages[page].lowerBound, !followsFullPage {
                appendLandingBar()
            }
            if isFull {
                appendColumns(of: pages[page])
            } else {
                appendStub()
            }
        }

        private mutating func appendColumns(of page: Range<Int>) {
            for column in page {
                if column != page.lowerBound, newColumn == column {
                    appendLandingBar()
                }
                let rect = CGRect(
                    x: cursorX,
                    y: BarPageMapShapes.contentY,
                    width: BarPageMapShapes.columnWidth,
                    height: BarPageMapShapes.contentHeight
                )
                shapes.append(Shape(rect: rect, role: focused == column ? .here : .onPage))
                if let joinTarget, joinTarget.column == column {
                    appendJoinIndicator(joinTarget.join)
                }
                cursorX += BarPageMapShapes.columnWidth + BarPageMapShapes.columnGap
            }
            if newColumn == page.upperBound {
                appendLandingBar()
            }
        }

        private mutating func appendStub() {
            shapes.append(Shape(
                rect: CGRect(
                    x: cursorX,
                    y: BarPageMapShapes.contentY + 3,
                    width: BarPageMapShapes.stubWidth,
                    height: BarPageMapShapes.stubHeight
                ),
                role: .stub
            ))
            cursorX += BarPageMapShapes.stubAdvance
        }

        private mutating func appendLandingBar() {
            shapes.append(Shape(
                rect: CGRect(
                    x: cursorX,
                    y: BarPageMapShapes.contentY,
                    width: BarPageMapShapes.landingBarWidth,
                    height: BarPageMapShapes.contentHeight
                ),
                role: .landing
            ))
            cursorX += BarPageMapShapes.landingBarAdvance
        }

        private mutating func appendJoinIndicator(_ join: BarPageMap.Join) {
            switch join {
            case .stacked:
                shapes.append(Shape(
                    rect: CGRect(
                        x: cursorX,
                        y: BarPageMapShapes.contentY + 6,
                        width: BarPageMapShapes.columnWidth,
                        height: 1
                    ),
                    role: .cut
                ))
                shapes.append(Shape(
                    rect: CGRect(
                        x: cursorX,
                        y: BarPageMapShapes.contentY,
                        width: BarPageMapShapes.columnWidth,
                        height: 6
                    ),
                    role: .landing
                ))
            case .tabbed:
                shapes.append(Shape(
                    rect: CGRect(
                        x: cursorX,
                        y: BarPageMapShapes.contentY + BarPageMapShapes.contentHeight - 4,
                        width: BarPageMapShapes.columnWidth,
                        height: 1
                    ),
                    role: .cut
                ))
                shapes.append(Shape(
                    rect: CGRect(
                        x: cursorX,
                        y: BarPageMapShapes.contentY + BarPageMapShapes.contentHeight - 3,
                        width: BarPageMapShapes.columnWidth,
                        height: 3
                    ),
                    role: .landing
                ))
            }
        }
    }

    private static func makeTiles(_ tile: BarPageMap.Tile?) -> BarPageMapShapes {
        let frame = CGRect(x: 0, y: contentY, width: tileFrameWidth, height: contentHeight)
        let size = CGSize(width: tileFrameWidth, height: barHeight)
        guard let tile else {
            return BarPageMapShapes(size: size, shapes: [Shape(rect: frame, role: .landing)])
        }
        var shapes: [Shape] = []
        layoutTile(tile, in: frame, into: &shapes)
        return BarPageMapShapes(size: size, shapes: shapes)
    }

    private static func layoutTile(_ tile: BarPageMap.Tile, in rect: CGRect, into shapes: inout [Shape]) {
        switch tile {
        case let .window(isFocused, landing):
            shapes.append(Shape(rect: rect, role: isFocused ? .here : .onPage))
            if let side = landing {
                appendTileLanding(side: side, in: rect, into: &shapes)
            }
        case let .split(isSideBySide, firstShare, first, second):
            let length = isSideBySide ? rect.width : rect.height
            let firstRect: CGRect
            let secondRect: CGRect
            if length >= 5 {
                let raw = (length * firstShare).rounded()
                let firstLen = min(max(raw, 2), length - 3)
                let secondLen = length - 1 - firstLen
                if isSideBySide {
                    firstRect = CGRect(x: rect.minX, y: rect.minY, width: firstLen, height: rect.height)
                    secondRect = CGRect(
                        x: rect.minX + firstLen + 1,
                        y: rect.minY,
                        width: secondLen,
                        height: rect.height
                    )
                } else {
                    firstRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: firstLen)
                    secondRect = CGRect(x: rect.minX, y: rect.minY + firstLen + 1, width: rect.width, height: secondLen)
                }
            } else if length >= 3 {
                let firstLen = max(1, floor((length - 1) / 2))
                let secondLen = length - 1 - firstLen
                if isSideBySide {
                    firstRect = CGRect(x: rect.minX, y: rect.minY, width: firstLen, height: rect.height)
                    secondRect = CGRect(
                        x: rect.minX + firstLen + 1,
                        y: rect.minY,
                        width: secondLen,
                        height: rect.height
                    )
                } else {
                    firstRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: firstLen)
                    secondRect = CGRect(x: rect.minX, y: rect.minY + firstLen + 1, width: rect.width, height: secondLen)
                }
            } else {
                firstRect = rect
                secondRect = rect
            }
            layoutTile(first, in: firstRect, into: &shapes)
            layoutTile(second, in: secondRect, into: &shapes)
        }
    }

    private static func appendTileLanding(
        side: BarPageMap.Side,
        in rect: CGRect,
        into shapes: inout [Shape]
    ) {
        switch side {
        case .left:
            let half = floor(rect.width / 2)
            guard half >= 1 else { return }
            shapes.append(Shape(
                rect: CGRect(x: rect.minX + half, y: rect.minY, width: 1, height: rect.height),
                role: .cut
            ))
            shapes.append(Shape(
                rect: CGRect(x: rect.minX, y: rect.minY, width: half, height: rect.height),
                role: .landing
            ))
        case .right:
            let half = floor(rect.width / 2)
            guard half >= 1 else { return }
            shapes.append(Shape(
                rect: CGRect(x: rect.maxX - half - 1, y: rect.minY, width: 1, height: rect.height),
                role: .cut
            ))
            shapes.append(Shape(
                rect: CGRect(x: rect.maxX - half, y: rect.minY, width: half, height: rect.height),
                role: .landing
            ))
        case .bottom:
            let half = floor(rect.height / 2)
            guard half >= 1 else { return }
            shapes.append(Shape(
                rect: CGRect(x: rect.minX, y: rect.minY + half, width: rect.width, height: 1),
                role: .cut
            ))
            shapes.append(Shape(
                rect: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: half),
                role: .landing
            ))
        case .top:
            let half = floor(rect.height / 2)
            guard half >= 1 else { return }
            shapes.append(Shape(
                rect: CGRect(x: rect.minX, y: rect.maxY - half - 1, width: rect.width, height: 1),
                role: .cut
            ))
            shapes.append(Shape(
                rect: CGRect(x: rect.minX, y: rect.maxY - half, width: rect.width, height: half),
                role: .landing
            ))
        }
    }

    static func describe(_ map: BarPageMap, status: BarStatus?) -> String {
        switch map {
        case let .columns(columns):
            var parts: [String] = []
            if columns.pages.isEmpty {
                parts.append("Empty workspace")
            } else {
                let pageIndex: Int
                if let focused = columns.focused,
                   let idx = columns.pages.firstIndex(where: { $0.contains(focused) })
                {
                    pageIndex = idx
                } else {
                    pageIndex = 0
                }
                let page = columns.pages[pageIndex]
                let pageDesc = "Page \(pageIndex + 1) of \(columns.pages.count)"
                if let focused = columns.focused, page.contains(focused) {
                    let colNum = focused - page.lowerBound + 1
                    parts.append("\(pageDesc), column \(colNum) of \(page.count) on this page")
                } else {
                    parts.append("\(pageDesc), \(page.count) \(page.count == 1 ? "column" : "columns") on this page")
                }
            }
            parts.append("Visible Containers \(columns.visibleCount)")
            if let rule = status?.newWindows {
                let place: String = switch rule.place {
                case .first: "first"
                case .last: "last"
                case .left: "left"
                case .right: "right"
                case .focused: "focused"
                }
                let join = rule.effectiveJoin.displayName.lowercased()
                parts.append("New windows: \(place), \(join)")
            }
            return parts.joined(separator: ". ")
        case let .tiles(tile):
            let count = countTiles(tile)
            if count == 0 {
                return "Dwindle split, empty"
            }
            return "Dwindle split, \(count) \(count == 1 ? "window" : "windows")"
        }
    }

    private static func countTiles(_ tile: BarPageMap.Tile?) -> Int {
        guard let tile else { return 0 }
        switch tile {
        case .window:
            return 1
        case let .split(_, _, first, second):
            return countTiles(first) + countTiles(second)
        }
    }
}
