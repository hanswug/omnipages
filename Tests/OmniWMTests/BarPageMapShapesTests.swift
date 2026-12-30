// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import CoreGraphics
@testable import OmniWM
import XCTest

final class BarPageMapShapesTests: XCTestCase {
    func testEmptyWorkspaceShowsFullWidthLandingBlock() {
        let map = BarPageMap.columns(.init(pages: [], focused: nil, visibleCount: 2, landing: .newColumn(at: 0)))
        let result = BarPageMapShapes.make(map)

        assertValid(result)
        XCTAssertEqual(result.shapes, [
            .init(rect: CGRect(x: 0, y: 8, width: 22, height: 16), role: .landing)
        ])
    }

    func testNewColumnDirectlyBesideFocused() {
        let right = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 3],
            focused: 1,
            visibleCount: 3,
            landing: .newColumn(at: 2)
        )))
        assertValid(right)
        XCTAssertEqual(right.shapes, [
            .init(rect: CGRect(x: 0, y: 8, width: 10, height: 16), role: .existing),
            .init(rect: CGRect(x: 12, y: 8, width: 10, height: 16), role: .landing)
        ])

        let left = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 3],
            focused: 1,
            visibleCount: 3,
            landing: .newColumn(at: 1)
        )))
        assertValid(left)
        XCTAssertEqual(left.shapes, [
            .init(rect: CGRect(x: 0, y: 8, width: 10, height: 16), role: .landing),
            .init(rect: CGRect(x: 12, y: 8, width: 10, height: 16), role: .existing)
        ])
    }

    func testNewColumnFurtherAwayShowsBarsAndTwoDots() {
        let farRight = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 2, 2 ..< 4, 4 ..< 5],
            focused: 1,
            visibleCount: 2,
            landing: .newColumn(at: 5)
        )))
        assertValid(farRight)
        XCTAssertEqual(farRight.shapes, [
            .init(rect: CGRect(x: 0, y: 8, width: 7, height: 16), role: .existing),
            .init(rect: CGRect(x: 8, y: 15, width: 2, height: 2), role: .muted),
            .init(rect: CGRect(x: 12, y: 15, width: 2, height: 2), role: .muted),
            .init(rect: CGRect(x: 15, y: 8, width: 7, height: 16), role: .landing)
        ])

        let farLeft = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 2, 2 ..< 4, 4 ..< 5],
            focused: 3,
            visibleCount: 2,
            landing: .newColumn(at: 0)
        )))
        assertValid(farLeft)
        XCTAssertEqual(farLeft.shapes, [
            .init(rect: CGRect(x: 0, y: 8, width: 7, height: 16), role: .landing),
            .init(rect: CGRect(x: 8, y: 15, width: 2, height: 2), role: .muted),
            .init(rect: CGRect(x: 12, y: 15, width: 2, height: 2), role: .muted),
            .init(rect: CGRect(x: 15, y: 8, width: 7, height: 16), role: .existing)
        ])
    }

    func testJoinsFocusedColumnAsTabDrawsFolder() {
        let tabbed = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 3],
            focused: 1,
            visibleCount: 3,
            landing: .joins(column: 1, .tabbed),
            onFocused: true
        )))
        assertValid(tabbed)
        XCTAssertEqual(tabbed.shapes, [
            .init(rect: CGRect(x: 0, y: 20, width: 10.25, height: 4), role: .join),
            .init(rect: CGRect(x: 11.75, y: 20, width: 10.25, height: 4), role: .landing),
            .init(rect: CGRect(x: 0, y: 8, width: 22, height: 11), role: .join)
        ])
    }

    func testJoinsFocusedColumnStackedDrawsTwoHalvesWithBlueBelow() {
        let stacked = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 3],
            focused: 1,
            visibleCount: 3,
            landing: .joins(column: 1, .stacked),
            onFocused: true
        )))
        assertValid(stacked)
        XCTAssertEqual(stacked.shapes, [
            .init(rect: CGRect(x: 0, y: 17, width: 22, height: 7), role: .join),
            .init(rect: CGRect(x: 0, y: 8, width: 22, height: 7), role: .landing)
        ])
    }

    func testJoinsOtherColumnShowsYoursAsABarNextToIt() {
        let rightTab = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 3],
            focused: 0,
            visibleCount: 3,
            landing: .joins(column: 2, .tabbed)
        )))
        assertValid(rightTab)
        XCTAssertEqual(rightTab.shapes, [
            .init(rect: CGRect(x: 0, y: 8, width: 5, height: 16), role: .existing),
            .init(rect: CGRect(x: 6.5, y: 15, width: 2, height: 2), role: .muted),
            .init(rect: CGRect(x: 10, y: 20, width: 5.25, height: 4), role: .existing),
            .init(rect: CGRect(x: 16.75, y: 20, width: 5.25, height: 4), role: .landing),
            .init(rect: CGRect(x: 10, y: 8, width: 12, height: 11), role: .existing)
        ])

        let leftStack = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 3],
            focused: 2,
            visibleCount: 3,
            landing: .joins(column: 0, .stacked)
        )))
        assertValid(leftStack)
        XCTAssertEqual(leftStack.shapes, [
            .init(rect: CGRect(x: 0, y: 17, width: 12, height: 7), role: .existing),
            .init(rect: CGRect(x: 0, y: 8, width: 12, height: 7), role: .landing),
            .init(rect: CGRect(x: 13.5, y: 15, width: 2, height: 2), role: .muted),
            .init(rect: CGRect(x: 17, y: 8, width: 5, height: 16), role: .existing)
        ])
    }

    func testDwindleEmptySingleAndAllLandingSides() {
        let empty = BarPageMapShapes.make(.tiles(.init(windowCount: 0, hasFocused: false, landing: nil)))
        assertValid(empty)
        XCTAssertEqual(empty.shapes, [
            .init(rect: CGRect(x: 0, y: 8, width: 22, height: 16), role: .landing)
        ])

        let noLanding = BarPageMapShapes.make(.tiles(.init(windowCount: 1, hasFocused: true, landing: nil)))
        assertValid(noLanding)
        XCTAssertEqual(noLanding.shapes, [
            .init(rect: CGRect(x: 0, y: 8, width: 22, height: 16), role: .existing)
        ])

        let right = BarPageMapShapes.make(.tiles(.init(windowCount: 2, hasFocused: true, landing: .right)))
        assertValid(right)
        XCTAssertEqual(right.shapes, [
            .init(rect: CGRect(x: 0, y: 8, width: 10, height: 16), role: .existing),
            .init(rect: CGRect(x: 12, y: 8, width: 10, height: 16), role: .landing)
        ])

        let left = BarPageMapShapes.make(.tiles(.init(windowCount: 2, hasFocused: true, landing: .left)))
        assertValid(left)
        XCTAssertEqual(left.shapes, [
            .init(rect: CGRect(x: 0, y: 8, width: 10, height: 16), role: .landing),
            .init(rect: CGRect(x: 12, y: 8, width: 10, height: 16), role: .existing)
        ])

        let bottom = BarPageMapShapes.make(.tiles(.init(windowCount: 2, hasFocused: true, landing: .bottom)))
        assertValid(bottom)
        XCTAssertEqual(bottom.shapes, [
            .init(rect: CGRect(x: 0, y: 17, width: 22, height: 7), role: .existing),
            .init(rect: CGRect(x: 0, y: 8, width: 22, height: 7), role: .landing)
        ])

        let top = BarPageMapShapes.make(.tiles(.init(windowCount: 2, hasFocused: true, landing: .top)))
        assertValid(top)
        XCTAssertEqual(top.shapes, [
            .init(rect: CGRect(x: 0, y: 17, width: 22, height: 7), role: .landing),
            .init(rect: CGRect(x: 0, y: 8, width: 22, height: 7), role: .existing)
        ])
    }

    func testNothingFocusedAndNoLandingFallbacks() {
        let noLanding = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 2], focused: 0, visibleCount: 2, landing: nil
        )))
        assertValid(noLanding)
        XCTAssertEqual(noLanding.shapes, [
            .init(rect: CGRect(x: 0, y: 8, width: 22, height: 16), role: .existing)
        ])

        let neither = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 2], focused: nil, visibleCount: 2, landing: nil
        )))
        assertValid(neither)
        XCTAssertEqual(neither.shapes, [
            .init(rect: CGRect(x: 0, y: 8, width: 22, height: 16), role: .muted)
        ])

        let unfocusedNew = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 2], focused: nil, visibleCount: 2, landing: .newColumn(at: 2)
        )))
        assertValid(unfocusedNew)
        XCTAssertEqual(unfocusedNew.shapes, [
            .init(rect: CGRect(x: 0, y: 8, width: 10, height: 16), role: .muted),
            .init(rect: CGRect(x: 12, y: 8, width: 10, height: 16), role: .landing)
        ])
    }

    func testConstantWidthAndDistinctPicturesAcrossAllLandingCases() {
        let pages = [0 ..< 2, 2 ..< 4, 4 ..< 5]
        let focused = 2
        let columnCases: [(String, BarPageMap)] = [
            ("empty", .columns(.init(pages: [], focused: nil, visibleCount: 2, landing: .newColumn(at: 0)))),
            (
                "direct-left",
                .columns(.init(pages: pages, focused: focused, visibleCount: 2, landing: .newColumn(at: 2)))
            ),
            ("far-left", .columns(.init(pages: pages, focused: focused, visibleCount: 2, landing: .newColumn(at: 0)))),
            (
                "direct-right",
                .columns(.init(pages: pages, focused: focused, visibleCount: 2, landing: .newColumn(at: 3)))
            ),
            ("far-right", .columns(.init(pages: pages, focused: focused, visibleCount: 2, landing: .newColumn(at: 5)))),
            (
                "focused-tab",
                .columns(.init(pages: pages, focused: focused, visibleCount: 2, landing: .joins(column: 2, .tabbed)))
            ),
            (
                "focused-stack",
                .columns(.init(pages: pages, focused: focused, visibleCount: 2, landing: .joins(column: 2, .stacked)))
            ),
            (
                "left-tab",
                .columns(.init(pages: pages, focused: focused, visibleCount: 2, landing: .joins(column: 0, .tabbed)))
            ),
            (
                "left-stack",
                .columns(.init(pages: pages, focused: focused, visibleCount: 2, landing: .joins(column: 0, .stacked)))
            ),
            (
                "right-tab",
                .columns(.init(pages: pages, focused: focused, visibleCount: 2, landing: .joins(column: 4, .tabbed)))
            ),
            (
                "right-stack",
                .columns(.init(pages: pages, focused: focused, visibleCount: 2, landing: .joins(column: 4, .stacked)))
            )
        ]

        let drawn = columnCases.map { ($0.0, BarPageMapShapes.make($0.1)) }
        for (name, result) in drawn {
            assertValid(result)
            XCTAssertEqual(result.size, CGSize(width: 22, height: 32), name)
        }
        for first in drawn.indices {
            for second in drawn.indices where second > first {
                XCTAssertNotEqual(
                    drawn[first].1.shapes,
                    drawn[second].1.shapes,
                    "\(drawn[first].0) and \(drawn[second].0) drew the same sign"
                )
            }
        }

        let treeCases: [(String, BarPageMap)] = [
            ("empty", .tiles(.init(windowCount: 0, hasFocused: false, landing: nil))),
            ("no-landing", .tiles(.init(windowCount: 1, hasFocused: true, landing: nil))),
            ("left", .tiles(.init(windowCount: 2, hasFocused: true, landing: .left))),
            ("right", .tiles(.init(windowCount: 2, hasFocused: true, landing: .right))),
            ("top", .tiles(.init(windowCount: 2, hasFocused: true, landing: .top))),
            ("bottom", .tiles(.init(windowCount: 2, hasFocused: true, landing: .bottom)))
        ]
        let drawnTrees = treeCases.map { ($0.0, BarPageMapShapes.make($0.1)) }
        for (name, result) in drawnTrees {
            assertValid(result)
            XCTAssertEqual(result.size, CGSize(width: 22, height: 32), name)
        }
        for first in drawnTrees.indices {
            for second in drawnTrees.indices where second > first {
                XCTAssertNotEqual(
                    drawnTrees[first].1.shapes,
                    drawnTrees[second].1.shapes,
                    "tree \(drawnTrees[first].0) and \(drawnTrees[second].0) drew the same sign"
                )
            }
        }
    }

    func testLightBarColorsStayReadable() {
        let dark = BarPalette.make(textColor: nil, accentColor: nil)
        let light = BarPalette.make(textColor: SettingsColor(red: 0, green: 0, blue: 0, alpha: 1), accentColor: nil)

        XCTAssertFalse(dark.isLightBar)
        XCTAssertTrue(light.isLightBar)

        let darkOrange = BarPageMapShapes.color(for: .join, palette: dark).usingColorSpace(.sRGB)
        let lightOrange = BarPageMapShapes.color(for: .join, palette: light).usingColorSpace(.sRGB)
        XCTAssertNotEqual(darkOrange, lightOrange)
        XCTAssertLessThan(lightOrange?.brightnessComponent ?? 1, darkOrange?.brightnessComponent ?? 0)

        XCTAssertEqual(BarPageMapShapes.color(for: .existing, palette: light), light.text)
        XCTAssertEqual(BarPageMapShapes.color(for: .landing, palette: light), BarPageMapShapes.landingColor)
    }

    func testOrangeIsOnFocusedWhateverTheNewWindowBecomes() {
        for (landing, blue) in [(2, 12), (1, 0)] as [(Int, CGFloat)] {
            let sign = BarPageMapShapes.make(.columns(.init(
                pages: [0 ..< 3], focused: 1, visibleCount: 3, landing: .newColumn(at: landing), onFocused: true
            )))
            assertValid(sign)
            XCTAssertEqual(sign.shapes.first { $0.role == .landing }?.rect.minX, blue)
            XCTAssertEqual(Set(sign.shapes.map(\.role)), [.join, .landing])
        }
        for join in [BarPageMap.Join.tabbed, .stacked] {
            let sign = BarPageMapShapes.make(.columns(.init(
                pages: [0 ..< 3], focused: 1, visibleCount: 3, landing: .joins(column: 1, join), onFocused: true
            )))
            XCTAssertEqual(Set(sign.shapes.map(\.role)), [.join, .landing])
        }
        for join in [BarPageMap.Join.tabbed, .stacked] {
            let sign = BarPageMapShapes.make(.columns(.init(
                pages: [0 ..< 3], focused: 2, visibleCount: 3, landing: .joins(column: 2, join)
            )))
            XCTAssertEqual(Set(sign.shapes.map(\.role)), [.fallback, .landing])
        }
        let right = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 3], focused: 1, visibleCount: 3, landing: .newColumn(at: 2)
        )))
        XCTAssertEqual(Set(right.shapes.map(\.role)), [.existing, .landing])
    }

    func testDescribeSaysWhenWindowsJoin() {
        let map = BarPageMap.columns(.init(
            pages: [0 ..< 1], focused: 0, visibleCount: 2, landing: .newColumn(at: 1), joinsWhenFull: true
        ))
        XCTAssertEqual(
            BarPageMapShapes.describe(map),
            "Next window: a new column to the right. Visible Containers 2, joins when full. Page 1 of 1, column 1 of 1"
        )
    }

    func testDescribeLeadsWithWhatTheSignShows() {
        let map = BarPageMap.columns(.init(
            pages: [0 ..< 2, 2 ..< 4, 4 ..< 6],
            focused: 2,
            visibleCount: 2,
            landing: .joins(column: 2, .tabbed)
        ))
        XCTAssertEqual(
            BarPageMapShapes.describe(map),
            "Next window: a tab on the focused column. Visible Containers 2. Page 2 of 3, column 1 of 2"
        )

        let tree = BarPageMap.tiles(.init(windowCount: 3, hasFocused: true, landing: .bottom))
        XCTAssertEqual(
            BarPageMapShapes.describe(tree),
            "Next window: split below. Dwindle split, 3 windows"
        )
    }

    private func assertValid(_ result: BarPageMapShapes, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(result.size, CGSize(width: 22, height: 32), file: file, line: line)
        let contentBounds = CGRect(x: 0, y: 8, width: 22, height: 16)
        for (index, shape) in result.shapes.enumerated() {
            XCTAssertGreaterThan(shape.rect.width, 0, file: file, line: line)
            XCTAssertGreaterThan(shape.rect.height, 0, file: file, line: line)
            XCTAssertTrue(
                contentBounds.contains(shape.rect),
                "Shape \(shape.rect) outside \(contentBounds)",
                file: file,
                line: line
            )
            for other in result.shapes.indices where other > index {
                XCTAssertFalse(
                    shape.rect.intersects(result.shapes[other].rect),
                    "Shapes \(shape.rect) and \(result.shapes[other].rect) overlap",
                    file: file,
                    line: line
                )
            }
        }
    }
}
