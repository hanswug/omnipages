// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

extension ResizeEdge {
    private static let diagonalAccessibilityDescription = "Resize diagonally"

    @MainActor
    var cursor: NSCursor {
        let hasLeft = contains(.left)
        let hasRight = contains(.right)
        let hasTop = contains(.top)
        let hasBottom = contains(.bottom)

        if (hasTop && hasLeft) || (hasBottom && hasRight) {
            return Self.makeDiagonalNWSECursor()
        }
        if (hasTop && hasRight) || (hasBottom && hasLeft) {
            return Self.makeDiagonalNESWCursor()
        }

        if hasLeft || hasRight {
            return NSCursor.columnResize
        }
        if hasTop || hasBottom {
            return NSCursor.rowResize
        }

        return NSCursor.arrow
    }

    @MainActor
    private static func makeDiagonalNWSECursor() -> NSCursor {
        if let image = NSImage(
            systemSymbolName: "arrow.up.left.and.arrow.down.right",
            accessibilityDescription: diagonalAccessibilityDescription
        ) {
            return NSCursor(image: image, hotSpot: NSPoint(x: 8, y: 8))
        }
        return NSCursor.crosshair
    }

    @MainActor
    private static func makeDiagonalNESWCursor() -> NSCursor {
        if let image = NSImage(
            systemSymbolName: "arrow.up.right.and.arrow.down.left",
            accessibilityDescription: diagonalAccessibilityDescription
        ) {
            return NSCursor(image: image, hotSpot: NSPoint(x: 8, y: 8))
        }
        return NSCursor.crosshair
    }
}
