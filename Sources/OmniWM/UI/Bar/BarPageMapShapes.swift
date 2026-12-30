// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import CoreGraphics
import OmniWMAutomation

struct BarPageMapShapes: Equatable, Sendable {
    enum Role: Equatable, Sendable {
        // A column that is already there, yours or another one.
        case existing
        case landing
        // On Focused is set.
        case join
        // Another place is set, but there is no other column there, so the window joins this one.
        case fallback
        case muted
    }

    struct Shape: Equatable, Sendable {
        let rect: CGRect
        let role: Role
    }

    static let barHeight: CGFloat = 32
    static let signWidth: CGFloat = 22
    static let contentY: CGFloat = 8
    static let contentHeight: CGFloat = 16
    static let signSize = CGSize(width: signWidth, height: barHeight)

    static let landingColor = NSColor(srgbRed: 0.25, green: 0.61, blue: 1, alpha: 1)
    static let landingTextColorLight = NSColor(srgbRed: 0, green: 0x66 / 255.0, blue: 0xCC / 255.0, alpha: 1)
    static let joinColorDark = NSColor(srgbRed: 1, green: 0xB3 / 255.0, blue: 0x40 / 255.0, alpha: 1)
    static let fallbackColorDark = NSColor(srgbRed: 0xA9 / 255.0, green: 0x7B / 255.0, blue: 1, alpha: 1)
    static let fallbackColorLight = NSColor(srgbRed: 0x7A / 255.0, green: 0x45 / 255.0, blue: 0xD9 / 255.0, alpha: 1)
    static let joinColorLight = NSColor(srgbRed: 0xC9 / 255.0, green: 0x77 / 255.0, blue: 0, alpha: 1)

    let size: CGSize
    let shapes: [Shape]

    static func color(for role: Role, palette: BarPalette) -> NSColor {
        switch role {
        case .existing: palette.text
        case .landing: landingColor
        case .join: palette.isLightBar ? joinColorLight : joinColorDark
        case .fallback: palette.isLightBar ? fallbackColorLight : fallbackColorDark
        case .muted: palette.text.withAlphaComponent(0.45)
        }
    }

    static func make(_ map: BarPageMap) -> BarPageMapShapes {
        switch map {
        case let .columns(columns):
            BarPageMapShapes(size: signSize, shapes: makeColumns(columns))
        case let .tiles(tiles):
            BarPageMapShapes(size: signSize, shapes: makeTiles(tiles))
        }
    }

    private static func makeColumns(_ columns: BarPageMap.Columns) -> [Shape] {
        guard !columns.pages.isEmpty else {
            return [fullBlock(.landing)]
        }
        guard let landing = columns.landing else {
            return [fullBlock(columns.focused != nil ? .existing : .muted)]
        }
        guard let focused = columns.focused else {
            return makeUnfocusedColumns(landing: landing)
        }
        switch landing {
        case let .newColumn(at: index):
            // Orange is On Focused, whatever the new window becomes there.
            let yours: Role = columns.onFocused ? .join : .existing
            if index == focused + 1 {
                return sideBySide(left: yours, right: .landing)
            } else if index == focused {
                return sideBySide(left: .landing, right: yours)
            } else if index > focused + 1 {
                return farApart(left: .existing, right: .landing)
            } else {
                return farApart(left: .landing, right: .existing)
            }
        case let .joins(column: target, join):
            if target == focused {
                return joinShapes(
                    join, originX: 0, width: signWidth, baseRole: columns.onFocused ? .join : .fallback
                )
            } else if target > focused {
                return [
                    Shape(rect: CGRect(x: 0, y: contentY, width: 5, height: contentHeight), role: .existing),
                    dot(x: 6.5)
                ] + joinShapes(join, originX: 10, width: 12, baseRole: .existing)
            } else {
                return joinShapes(join, originX: 0, width: 12, baseRole: .existing) + [
                    dot(x: 13.5),
                    Shape(rect: CGRect(x: 17, y: contentY, width: 5, height: contentHeight), role: .existing)
                ]
            }
        }
    }

    private static func makeUnfocusedColumns(landing: BarPageMap.Landing) -> [Shape] {
        switch landing {
        case let .newColumn(at: index):
            if index == 0 {
                return sideBySide(left: .landing, right: .muted)
            }
            return sideBySide(left: .muted, right: .landing)
        case let .joins(_, join):
            return joinShapes(join, originX: 0, width: signWidth, baseRole: .muted)
        }
    }

    private static func makeTiles(_ tiles: BarPageMap.Tiles) -> [Shape] {
        guard tiles.windowCount > 0 else {
            return [fullBlock(.landing)]
        }
        guard let side = tiles.landing else {
            return [fullBlock(tiles.hasFocused ? .existing : .muted)]
        }
        let existingRole: Role = tiles.hasFocused ? .existing : .muted
        switch side {
        case .left:
            return sideBySide(left: .landing, right: existingRole)
        case .right:
            return sideBySide(left: existingRole, right: .landing)
        case .top:
            return stackedHalves(top: .landing, bottom: existingRole, originX: 0, width: signWidth)
        case .bottom:
            return stackedHalves(top: existingRole, bottom: .landing, originX: 0, width: signWidth)
        }
    }

    private static func fullBlock(_ role: Role) -> Shape {
        Shape(rect: CGRect(x: 0, y: contentY, width: signWidth, height: contentHeight), role: role)
    }

    private static func sideBySide(left: Role, right: Role) -> [Shape] {
        [
            Shape(rect: CGRect(x: 0, y: contentY, width: 10, height: contentHeight), role: left),
            Shape(rect: CGRect(x: 12, y: contentY, width: 10, height: contentHeight), role: right)
        ]
    }

    private static func farApart(left: Role, right: Role) -> [Shape] {
        [
            Shape(rect: CGRect(x: 0, y: contentY, width: 7, height: contentHeight), role: left),
            dot(x: 8),
            dot(x: 12),
            Shape(rect: CGRect(x: 15, y: contentY, width: 7, height: contentHeight), role: right)
        ]
    }

    private static func joinShapes(
        _ join: BarPageMap.Join,
        originX: CGFloat,
        width: CGFloat,
        baseRole: Role
    ) -> [Shape] {
        switch join {
        case .tabbed:
            let tabGap: CGFloat = 1.5
            let tabWidth = (width - tabGap) / 2
            let tabHeight: CGFloat = 4
            let bodyHeight: CGFloat = 11
            return [
                Shape(
                    rect: CGRect(
                        x: originX,
                        y: contentY + contentHeight - tabHeight,
                        width: tabWidth,
                        height: tabHeight
                    ),
                    role: baseRole
                ),
                Shape(
                    rect: CGRect(
                        x: originX + tabWidth + tabGap,
                        y: contentY + contentHeight - tabHeight,
                        width: tabWidth,
                        height: tabHeight
                    ),
                    role: .landing
                ),
                Shape(
                    rect: CGRect(x: originX, y: contentY, width: width, height: bodyHeight),
                    role: baseRole
                )
            ]
        case .stacked:
            // NewWindows.swift inserts stacked arrivals at .visualBottom, so blue is the lower half.
            return stackedHalves(top: baseRole, bottom: .landing, originX: originX, width: width)
        }
    }

    private static func stackedHalves(top: Role, bottom: Role, originX: CGFloat, width: CGFloat) -> [Shape] {
        [
            Shape(rect: CGRect(x: originX, y: contentY + 9, width: width, height: 7), role: top),
            Shape(rect: CGRect(x: originX, y: contentY, width: width, height: 7), role: bottom)
        ]
    }

    private static func dot(x: CGFloat) -> Shape {
        Shape(rect: CGRect(x: x, y: contentY + 7, width: 2, height: 2), role: .muted)
    }

    static func describe(_ map: BarPageMap) -> String {
        switch map {
        case let .columns(columns):
            var parts: [String] = []
            if let sign = describeColumnSign(columns) {
                parts.append(sign)
            }
            let full = columns.joinsWhenFull ? ", joins when full" : ""
            parts.append("Visible Containers \(columns.visibleCount)\(full)")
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
                    parts.append("\(pageDesc), column \(colNum) of \(page.count)")
                } else {
                    parts.append("\(pageDesc), \(page.count) \(page.count == 1 ? "column" : "columns")")
                }
            }
            return parts.joined(separator: ". ")
        case let .tiles(tiles):
            if tiles.windowCount == 0 {
                return "Next window: first window. Dwindle split, empty"
            }
            let summary = "Dwindle split, \(tiles.windowCount) \(tiles.windowCount == 1 ? "window" : "windows")"
            guard let side = tiles.landing else { return summary }
            let place = switch side {
            case .left: "split to the left"
            case .right: "split to the right"
            case .top: "split above"
            case .bottom: "split below"
            }
            return "Next window: \(place). \(summary)"
        }
    }

    private static func describeColumnSign(_ columns: BarPageMap.Columns) -> String? {
        if columns.pages.isEmpty {
            return "Next window: a new column"
        }
        guard let landing = columns.landing else { return nil }
        switch landing {
        case let .newColumn(at: index):
            guard let focused = columns.focused else {
                return "Next window: a new column"
            }
            if index == focused + 1 {
                return "Next window: a new column to the right"
            } else if index == focused {
                return "Next window: a new column to the left"
            } else if index > focused + 1 {
                return "Next window: a new column further right"
            } else {
                return "Next window: a new column further left"
            }
        case let .joins(column: target, join):
            let kind = join == .tabbed ? "a tab" : "stacked"
            guard let focused = columns.focused else {
                return "Next window: \(kind) on another column"
            }
            if target == focused {
                return "Next window: \(kind) on the focused column"
            } else if target < focused {
                return "Next window: \(kind) on a column to the left"
            } else {
                return "Next window: \(kind) on a column to the right"
            }
        }
    }
}
