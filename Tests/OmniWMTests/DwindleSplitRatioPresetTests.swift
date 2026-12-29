// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

final class DwindleSplitRatioPresetTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let presets: [CGFloat] = [0.3, 0.5, 0.7]

    private func makeEngine(
        screen: CGRect,
        innerGap: CGFloat = 0
    ) -> (DwindleLayoutEngine, WorkspaceDescriptor.ID, WindowToken, WindowToken) {
        let engine = DwindleLayoutEngine()
        engine.settings.innerGap = innerGap
        let ws = WorkspaceDescriptor.ID()
        let first = WindowToken(pid: 1, windowId: 1)
        let second = WindowToken(pid: 2, windowId: 2)
        _ = engine.addWindow(token: first, to: ws, activeWindowFrame: nil)
        _ = engine.addWindow(token: second, to: ws, activeWindowFrame: nil)
        _ = engine.calculateLayout(for: ws, screen: screen)
        return (engine, ws, first, second)
    }

    func testForwardCyclesFocusedFirstChildThroughThirdsAndHalf() {
        let (engine, ws, first, second) = makeEngine(screen: screen)
        engine.setSelectedNode(engine.findNode(for: first, in: ws), in: ws)
        XCTAssertEqual(engine.root(for: ws)?.splitOrientation, .horizontal)

        XCTAssertTrue(engine.cycleSplitRatio(forward: true, presets: presets, in: ws))
        var frames = engine.calculateLayout(for: ws, screen: screen)
        XCTAssertEqual(frames[first]?.width ?? 0, 700)
        XCTAssertEqual(frames[second]?.minX ?? 0, 700)
        XCTAssertEqual(frames[second]?.width ?? 0, 300)

        XCTAssertTrue(engine.cycleSplitRatio(forward: true, presets: presets, in: ws))
        frames = engine.calculateLayout(for: ws, screen: screen)
        XCTAssertEqual(frames[first]?.width ?? 0, 300)
        XCTAssertEqual(frames[second]?.width ?? 0, 700)

        XCTAssertTrue(engine.cycleSplitRatio(forward: true, presets: presets, in: ws))
        frames = engine.calculateLayout(for: ws, screen: screen)
        XCTAssertEqual(frames[first]?.width ?? 0, 500)
        XCTAssertEqual(frames[second]?.width ?? 0, 500)
    }

    func testPresetAppliesToFocusedSecondChildShare() {
        let (engine, ws, first, second) = makeEngine(screen: screen)
        engine.setSelectedNode(engine.findNode(for: second, in: ws), in: ws)

        XCTAssertTrue(engine.cycleSplitRatio(forward: true, presets: presets, in: ws))
        XCTAssertEqual(engine.root(for: ws)?.splitRatio ?? 0, 2 - 2 * presets[2])
        var frames = engine.calculateLayout(for: ws, screen: screen)
        XCTAssertEqual(frames[second]?.width ?? 0, 700)
        XCTAssertEqual(frames[first]?.width ?? 0, screen.width * ((2 - 2 * presets[2]) / 2))

        XCTAssertTrue(engine.cycleSplitRatio(forward: false, presets: presets, in: ws))
        XCTAssertTrue(engine.cycleSplitRatio(forward: false, presets: presets, in: ws))
        XCTAssertEqual(engine.root(for: ws)?.splitRatio ?? 0, 1.4)
        frames = engine.calculateLayout(for: ws, screen: screen)
        XCTAssertEqual(frames[second]?.width ?? 0, 300)
    }

    func testVerticalSplitAppliesPresetToFocusedHeight() {
        let (engine, ws, _, second) = makeEngine(screen: screen)
        let third = WindowToken(pid: 3, windowId: 3)
        engine.setSelectedNode(engine.findNode(for: second, in: ws), in: ws)
        _ = engine.addWindow(token: third, to: ws, activeWindowFrame: nil)
        _ = engine.calculateLayout(for: ws, screen: screen)
        XCTAssertEqual(engine.findNode(for: third, in: ws)?.parent?.splitOrientation, .vertical)
        engine.setSelectedNode(engine.findNode(for: third, in: ws), in: ws)

        XCTAssertTrue(engine.cycleSplitRatio(forward: true, presets: presets, in: ws))
        let frames = engine.calculateLayout(for: ws, screen: screen)
        XCTAssertEqual(frames[third]?.height ?? 0, 560)
        XCTAssertEqual(frames[second]?.height ?? 0, 240)
        XCTAssertEqual(frames[third]?.width ?? 0, 500)
    }

    func testAShareBetweenPresetsGoesToTheNextOneInThatDirection() {
        let (engine, ws, first, second) = makeEngine(screen: screen)
        engine.setSelectedNode(engine.findNode(for: first, in: ws), in: ws)
        XCTAssertTrue(engine.resizeFocusedWindow(by: 0.25, in: ws))
        XCTAssertEqual(engine.root(for: ws)?.splitRatio ?? 0, 1.25)

        engine.setSelectedNode(engine.findNode(for: second, in: ws), in: ws)
        XCTAssertTrue(engine.cycleSplitRatio(forward: true, presets: presets, in: ws))
        XCTAssertEqual(engine.root(for: ws)?.splitRatio ?? 0, 1.0)
    }

    func testInnerGapKeepsPresetSharesOnNodeRects() {
        let (engine, ws, first, second) = makeEngine(screen: screen, innerGap: 20)
        engine.setSelectedNode(engine.findNode(for: first, in: ws), in: ws)

        XCTAssertTrue(engine.cycleSplitRatio(forward: true, presets: presets, in: ws))
        let frames = engine.calculateLayout(for: ws, screen: screen)
        let firstFrame = frames[first] ?? .zero
        let secondFrame = frames[second] ?? .zero
        XCTAssertEqual(secondFrame.minX - firstFrame.maxX, 20)
        XCTAssertEqual(firstFrame.width + secondFrame.width + 20, 1000)
        XCTAssertGreaterThan(firstFrame.width, 2 * secondFrame.width)
    }

    func testAPresetBelowTheMinimumIsPassedOverSoThePresetsStartOver() {
        let (engine, ws, first, _) = makeEngine(screen: screen)
        let minimum = CGSize(width: 400, height: 1)
        engine.updateWindowConstraints(
            for: first,
            constraints: WindowSizeConstraints(minSize: minimum, maxSize: .zero, isFixed: false)
        )
        _ = engine.calculateLayout(for: ws, screen: screen)
        engine.setSelectedNode(engine.findNode(for: first, in: ws), in: ws)
        func width() -> CGFloat {
            engine.calculateLayout(for: ws, screen: screen)[first]?.width ?? 0
        }
        let shares: [CGFloat] = [0.25, 0.5, 0.75]

        XCTAssertTrue(engine.cycleSplitRatio(forward: false, presets: shares, in: ws))
        XCTAssertEqual(width(), 400, "a quarter is clamped to the minimum")
        XCTAssertTrue(engine.cycleSplitRatio(forward: false, presets: shares, in: ws))
        XCTAssertEqual(width(), 750, "the quarter would change nothing, so the last preset is next")
    }

    func testPresetsStandingStillReportNoChange() {
        let (engine, ws, first, _) = makeEngine(screen: screen)
        engine.setSelectedNode(engine.findNode(for: first, in: ws), in: ws)

        XCTAssertFalse(engine.cycleSplitRatio(forward: true, presets: [0.5], in: ws))
        XCTAssertFalse(engine.cycleSplitRatio(forward: true, presets: [], in: ws))
        XCTAssertEqual(engine.root(for: ws)?.splitRatio, 1.0)
    }
}
