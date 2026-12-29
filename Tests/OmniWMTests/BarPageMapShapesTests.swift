// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

final class BarPageMapShapesTests: XCTestCase {
    func testEmptyWorkspaceShowsOnlyLandingBar() {
        let map = BarPageMap.columns(.init(pages: [], focused: nil, visibleCount: 2, landing: .newColumn(at: 0)))
        let result = BarPageMapShapes.make(map)

        assertValid(result)
        XCTAssertEqual(result.size, CGSize(width: 2, height: 32))
        XCTAssertEqual(result.shapes, [
            .init(rect: CGRect(x: 0, y: 8, width: 2, height: 16), role: .landing)
        ])
    }

    func testFiveColumnsOnSinglePageWithLandingBeforeFocused() {
        let map = BarPageMap.columns(.init(
            pages: [0 ..< 5],
            focused: 2,
            visibleCount: 5,
            landing: .newColumn(at: 2)
        ))
        let result = BarPageMapShapes.make(map)

        assertValid(result)
        let columns = result.shapes.filter { $0.role == .here || $0.role == .onPage }
        XCTAssertEqual(columns.count, 5)
        XCTAssertEqual(columns[2].role, .here)

        let landing = result.shapes.first { $0.role == .landing }
        XCTAssertEqual(landing?.rect.size, CGSize(width: 2, height: 16))
        XCTAssertEqual(landing?.rect.minX, columns[1].rect.maxX + 2)
        XCTAssertEqual(columns[2].rect.minX, (landing?.rect.minX ?? 0) + 4)
    }

    func testNewColumnAfterLastOnLastPageStandsAfterLastColumn() {
        let map = BarPageMap.columns(.init(
            pages: [0 ..< 2, 2 ..< 4],
            focused: 3,
            visibleCount: 2,
            landing: .newColumn(at: 4)
        ))
        let result = BarPageMapShapes.make(map)

        assertValid(result)
        let stubs = result.shapes.filter { $0.role == .stub }
        XCTAssertEqual(stubs.count, 1)
        XCTAssertEqual(stubs[0].rect, CGRect(x: 0, y: 11, width: 2, height: 10))

        let landing = result.shapes.first { $0.role == .landing }
        XCTAssertEqual(landing?.rect.maxX, result.size.width)
        XCTAssertEqual(landing?.rect.width, 2)
    }

    func testNewColumnOnEarlierAndLaterPagesUsesOuterStubEdges() {
        let earlier = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 2, 2 ..< 4, 4 ..< 6],
            focused: 2,
            visibleCount: 2,
            landing: .newColumn(at: 0)
        )))
        assertValid(earlier)
        let earlierLanding = earlier.shapes.first { $0.role == .landing }
        let earlierFirstStub = earlier.shapes.first { $0.role == .stub }
        XCTAssertEqual(earlierLanding?.rect.minX, 0)
        XCTAssertEqual(earlierFirstStub?.rect.minX, 4)

        let later = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 2, 2 ..< 4, 4 ..< 6],
            focused: 2,
            visibleCount: 2,
            landing: .newColumn(at: 6)
        )))
        assertValid(later)
        let laterLanding = later.shapes.first { $0.role == .landing }
        let laterLastStub = later.shapes.last { $0.role == .stub }
        XCTAssertEqual(laterLanding?.rect.maxX, later.size.width)
        XCTAssertEqual(laterLanding?.rect.minX, (laterLastStub?.rect.minX ?? 0) + 4)
    }

    func testStackedAndTabbedJoinsOnDrawnPage() {
        let stacked = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 2],
            focused: 0,
            visibleCount: 2,
            landing: .joins(column: 1, .stacked)
        )))
        assertValid(stacked)
        XCTAssertTrue(stacked.shapes.contains(.init(rect: CGRect(x: 9, y: 8, width: 7, height: 6), role: .landing)))
        XCTAssertTrue(stacked.shapes.contains(.init(rect: CGRect(x: 9, y: 14, width: 7, height: 1), role: .cut)))

        let tabbed = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 2],
            focused: 0,
            visibleCount: 2,
            landing: .joins(column: 0, .tabbed)
        )))
        assertValid(tabbed)
        XCTAssertTrue(tabbed.shapes.contains(.init(rect: CGRect(x: 0, y: 21, width: 7, height: 3), role: .landing)))
        XCTAssertTrue(tabbed.shapes.contains(.init(rect: CGRect(x: 0, y: 20, width: 7, height: 1), role: .cut)))
    }

    func testDwindleEmptyTreeAndSplitsAndLandingSides() {
        let empty = BarPageMapShapes.make(.tiles(nil))
        assertValid(empty)
        XCTAssertEqual(empty.size, CGSize(width: 28, height: 32))
        XCTAssertEqual(empty.shapes, [
            .init(rect: CGRect(x: 0, y: 8, width: 28, height: 16), role: .landing)
        ])

        for side in [BarPageMap.Side.left, .right, .top, .bottom] {
            let tree = BarPageMap.Tile.split(
                isSideBySide: true,
                firstShare: 0.5,
                first: .window(isFocused: false, landing: nil),
                second: .split(
                    isSideBySide: false,
                    firstShare: 0.5,
                    first: .window(isFocused: true, landing: side),
                    second: .window(isFocused: false, landing: nil)
                )
            )
            let result = BarPageMapShapes.make(.tiles(tree))
            assertValid(result)
            XCTAssertEqual(result.size, CGSize(width: 28, height: 32))
            XCTAssertEqual(result.shapes.filter { $0.role == .here }.count, 1)
            XCTAssertEqual(result.shapes.filter { $0.role == .onPage }.count, 2)
            XCTAssertEqual(result.shapes.filter { $0.role == .landing }.count, 1)
            XCTAssertEqual(result.shapes.filter { $0.role == .cut }.count, 1)
        }
    }

    private func assertValid(_ result: BarPageMapShapes, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(result.size.height, 32, file: file, line: line)
        XCTAssertGreaterThan(result.size.width, 0, file: file, line: line)
        let bounds = CGRect(origin: .zero, size: result.size)
        for shape in result.shapes {
            XCTAssertEqual(shape.rect.origin.x, shape.rect.origin.x.rounded(), file: file, line: line)
            XCTAssertEqual(shape.rect.origin.y, shape.rect.origin.y.rounded(), file: file, line: line)
            XCTAssertEqual(shape.rect.size.width, shape.rect.size.width.rounded(), file: file, line: line)
            XCTAssertEqual(shape.rect.size.height, shape.rect.size.height.rounded(), file: file, line: line)
            XCTAssertGreaterThan(shape.rect.width, 0, file: file, line: line)
            XCTAssertGreaterThan(shape.rect.height, 0, file: file, line: line)
            XCTAssertTrue(bounds.contains(shape.rect), "Shape \(shape.rect) outside \(bounds)", file: file, line: line)
        }
    }
}

@MainActor
final class BarPageMapTruthTests: XCTestCase {
    private let shapes: [[Range<Int>]] = [
        [0 ..< 3], [0 ..< 2, 2 ..< 3], [0 ..< 1, 1 ..< 2, 2 ..< 3], [0 ..< 2, 2 ..< 4, 4 ..< 6],
        [0 ..< 2, 2 ..< 3, 3 ..< 4, 4 ..< 7], [0 ..< 5, 5 ..< 10]
    ]

    // Every spot any new-window rule can name, seen from every column.
    func testDifferentLandingSpotsNeverDrawTheSamePicture() {
        for pages in shapes {
            let count = pages.last?.upperBound ?? 0
            for focused in 0 ..< count {
                var spots: [BarPageMap.Landing] = []
                for index in Set([0, count, focused, focused + 1]).sorted() {
                    spots.append(.newColumn(at: index))
                }
                for column in Set([0, count - 1, focused - 1, focused, focused + 1]).sorted()
                    where (0 ..< count).contains(column)
                {
                    spots += [.joins(column: column, .tabbed), .joins(column: column, .stacked)]
                }
                let pictures = spots.map { spot in
                    BarPageMapShapes.make(.columns(.init(
                        pages: pages, focused: focused, visibleCount: 2, landing: spot
                    ))).shapes
                }
                for first in spots.indices {
                    for second in spots.indices where second > first {
                        XCTAssertNotEqual(
                            pictures[first], pictures[second],
                            "\(pages) focused \(focused): \(spots[first]) and \(spots[second])"
                        )
                    }
                }
            }
        }
    }

    func testAColumnRightAfterThisPageStandsBeforeTheNextPagesStub() throws {
        let drawn = BarPageMapShapes.make(.columns(.init(
            pages: [0 ..< 2, 2 ..< 3], focused: 1, visibleCount: 2, landing: .newColumn(at: 2)
        ))).shapes
        let landing = try XCTUnwrap(drawn.first { $0.role == .landing })
        let stub = try XCTUnwrap(drawn.first { $0.role == .stub })

        XCTAssertLessThan(landing.rect.maxX, stub.rect.minX)
    }
}
