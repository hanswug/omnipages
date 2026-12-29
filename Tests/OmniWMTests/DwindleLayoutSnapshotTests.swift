// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
@testable import OmniWM
import XCTest

/// Undo in Dwindle keeps one of these per step: it has to tell whether the tree moved and to put it back.
@MainActor
final class DwindleLayoutSnapshotTests: XCTestCase {
    private let workspaceId = WorkspaceDescriptor.ID()
    private let tokens = (1 ... 3).map { WindowToken(pid: 91_000, windowId: 91_100 + $0) }

    private func makeEngine() throws -> DwindleLayoutEngine {
        let engine = DwindleLayoutEngine()
        for token in tokens {
            engine.addWindow(token: token, to: workspaceId, activeWindowFrame: nil)
        }
        return engine
    }

    func testAChangedSplitIsNoticedAndRestoredInPlace() throws {
        let engine = try makeEngine()
        let root = try XCTUnwrap(engine.root(for: workspaceId))
        let saved = try XCTUnwrap(engine.layoutSnapshot(in: workspaceId, focused: tokens[0]))
        XCTAssertTrue(saved.matches(root))
        XCTAssertEqual(saved.focused, tokens[0])
        XCTAssertEqual(saved.members.map(\.token).sorted { $0.windowId < $1.windowId }, tokens)

        let orientation = try XCTUnwrap(root.splitOrientation)
        let ratio = try XCTUnwrap(root.splitRatio)
        root.kind = .split(orientation: orientation, ratio: ratio * 1.25)
        XCTAssertFalse(saved.matches(root))
        XCTAssertTrue(saved.canRestoreInPlace(root))

        saved.restoreInPlace(root)
        XCTAssertEqual(root.splitRatio, ratio)
        XCTAssertTrue(saved.matches(root))
    }

    func testATreeThatGainedOrLostAWindowCannotBeRestoredInPlace() throws {
        let engine = try makeEngine()
        let saved = try XCTUnwrap(engine.layoutSnapshot(in: workspaceId))
        engine.removeWindow(token: tokens[2], from: workspaceId)
        let root = try XCTUnwrap(engine.root(for: workspaceId))
        XCTAssertFalse(saved.matches(root))
        XCTAssertFalse(saved.canRestoreInPlace(root))
    }
}
