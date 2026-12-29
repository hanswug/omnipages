// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

extension NiriViewportPrecisionTests {
    func testSettledRetinaColumnsUseWholePointEdgesWithoutChangingTheGaps() throws {
        let handler = NiriLayoutHandler(controller: nil)
        for (width, gap, count) in [(2544, 8, 3), (1266, 9, 2)] {
            let fixture = makeFixture(
                width: CGFloat(width), gap: CGFloat(gap), visibleCount: count, columnCount: count
            )
            let screen = fixture.workingFrame
            let monitor = LayoutMonitorSnapshot(
                monitorId: .init(displayId: 1), displayId: 1, frame: screen, visibleFrame: screen,
                workingFrame: screen, fullscreenLayoutFrame: screen, scale: 2, orientation: .horizontal
            )
            let frames = try fixture.renderedFrames(scale: 2)
            let windows = fixture.windows.map {
                LayoutWindowSnapshot(
                    token: $0.token,
                    constraints: .unconstrained,
                    hiddenState: nil,
                    layoutReason: .standard
                )
            }
            var context = NiriLayoutDiffContext(
                engine: fixture.engine, workspaceId: fixture.workspaceId,
                canRestoreHiddenWorkspaceWindows: true, reassertHidden: true
            )
            func targets(_ input: [CGRect]) -> [CGRect] {
                let diff = handler.layoutDiff(
                    windows: windows, frames: Dictionary(uniqueKeysWithValues: zip(windows.map(\.token), input)),
                    hiddenHandles: [:], context: context
                )
                XCTAssertEqual(diff.frameChanges.map(\.frame), input)
                return diff.frameChanges.map(\.applicationFrame)
            }
            XCTAssertEqual(targets(frames), frames)
            context.settledContext = (monitor, fixture.state)
            let settled = targets(frames)
            XCTAssertEqual(settled.first?.minX, fixture.gap)
            XCTAssertEqual(settled.last?.maxX, screen.maxX - fixture.gap)
            for frame in settled {
                XCTAssertEqual(frame.minX, frame.minX.rounded())
                XCTAssertEqual(frame.width, frame.width.rounded())
            }
            for (left, right) in zip(settled, settled.dropFirst()) {
                XCTAssertEqual(right.minX - left.maxX, fixture.gap)
            }
            func vertical(_ frame: CGRect) -> CGRect {
                CGRect(x: frame.minY, y: frame.minX - screen.midX, width: frame.height, height: frame.width)
            }
            let portrait = vertical(screen)
            let rotated = LayoutMonitorSnapshot(
                monitorId: monitor.monitorId, displayId: monitor.displayId, frame: portrait, visibleFrame: portrait,
                workingFrame: portrait, fullscreenLayoutFrame: portrait, scale: 2, orientation: .vertical
            )
            context.settledContext = (rotated, fixture.state)
            XCTAssertEqual(targets(frames.map(vertical)), settled.map(vertical))
        }
    }
}
