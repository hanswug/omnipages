// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

struct NiriGestureSnapPlan {
    struct Point {
        let viewPos: Double
        let columnIndex: Int
    }

    struct Geometry {
        let areas: ViewportFittingAreas
        let gap: CGFloat
        let gaps: Double
        let viewSpan: Double
        let sizeKeyPath: KeyPath<NiriContainer, CGFloat>
        let viewport: NiriViewportGeometry

        init(
            viewport: NiriViewportGeometry
        ) {
            let areas = ViewportFittingAreas(geometry: viewport)
            self.areas = areas
            self.viewport = viewport
            gap = viewport.gap
            viewSpan = Double(areas.viewSpan)
            gaps = Double(viewport.gap)
            sizeKeyPath = areas.orientation.renderedSpanKeyPath
        }

        func snapPair(
            containerPosition: Double,
            column: NiriContainer
        ) -> (leading: Double, trailing: Double) {
            let containerSpan = Double(column[keyPath: sizeKeyPath])
            let mode = column.effectiveSizingMode

            if mode.isFullscreen {
                return (containerPosition, containerPosition + containerSpan)
            }

            let area = areas.area(for: mode)
            let areaSpan = Double(areas.span(of: area))
            let leadingStrut = Double(areas.origin(of: area))
            let trailingStrut = viewSpan - areaSpan - leadingStrut
            let padding = mode.isMaximized ? 0 : ((areaSpan - containerSpan) / 2.0).clamped(to: 0 ... gaps)

            let leading = containerPosition - padding - leadingStrut
            let trailing = containerPosition + containerSpan + padding + trailingStrut
            return (leading, trailing)
        }
    }

    let geometry: Geometry
    private var points: [Point] = []

    init(geometry: Geometry) {
        self.geometry = geometry
    }

    mutating func appendBoundedPoints(in columns: [NiriContainer], bounds: (leading: Double, trailing: Double)) {
        var containerPosition = 0.0
        for (idx, col) in columns.enumerated() {
            let pair = geometry.snapPair(
                containerPosition: containerPosition,
                column: col
            )
            appendPair(pair, columnIndex: idx, bounds: bounds)

            containerPosition += Double(col[keyPath: geometry.sizeKeyPath]) + geometry.gaps
        }
    }

    private mutating func appendPair(
        _ pair: (leading: Double, trailing: Double),
        columnIndex: Int,
        bounds: (leading: Double, trailing: Double)
    ) {
        if bounds.leading < pair.leading, pair.leading < bounds.trailing {
            appendPoint(pair.leading, columnIndex: columnIndex)
        }

        let trailingViewPos = pair.trailing - geometry.viewSpan
        if bounds.leading < trailingViewPos, trailingViewPos < bounds.trailing {
            appendPoint(trailingViewPos, columnIndex: columnIndex)
        }
    }

    mutating func appendPoint(_ viewPos: Double, columnIndex: Int) {
        guard viewPos.isFinite else { return }
        points.append(Point(viewPos: viewPos, columnIndex: columnIndex))
    }

    mutating func closestPoint(to projectedViewPos: Double) -> Point? {
        points.sort { $0.viewPos < $1.viewPos }
        return points.min(by: { abs($0.viewPos - projectedViewPos) < abs($1.viewPos - projectedViewPos) })
    }
}
