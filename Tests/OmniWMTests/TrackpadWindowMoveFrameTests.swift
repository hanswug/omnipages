// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import XCTest

@MainActor
final class TrackpadWindowMoveFrameTests: XCTestCase {
    enum MoveKind: CaseIterable {
        case horizontal, vertical, dwindle
    }

    static let windowsWithAnOffscreenColumn = 6

    @MainActor
    struct Fixture {
        let base: CrossDisplayDragTests.Fixture
        let kind: MoveKind
        let tokens: [WindowToken]
        let initialFrames: [WindowToken: CGRect]
        let startFrame: CGRect
        let targetFrame: CGRect
        let blocker: DwindleLiveTitleBarDragTests.RefreshBlocker

        var controller: WMController {
            base.controller
        }

        var handler: MouseEventHandler {
            base.handler
        }

        var workspace: WorkspaceDescriptor.ID {
            base.source
        }

        var monitor: Monitor {
            base.monitors[0]
        }

        var moved: WindowToken {
            tokens[0]
        }

        var target: WindowToken {
            tokens.dropFirst().first ?? moved
        }

        func order() -> [[WindowToken]] {
            if kind == .dwindle {
                base.dwindle.root(for: workspace)?.collectAllLeaves().compactMap { $0.tile?.members.map(\.token) } ?? []
            } else {
                base.columns(workspace)
            }
        }

        func finish() {
            blocker.completion.finish()
            blocker.task.cancel()
            controller.hasStartedServices = false
            controller.layoutRefreshController.resetState()
            handler.cleanup()
            controller.axManager.cleanup()
            controller.surfaceReconciler.cleanup()
        }
    }

    func makeMoveFixture(
        _ kind: MoveKind,
        grouped: Bool = false,
        windows: Int = 2,
        adjacentDisplay: Bool = false,
        firstWindowId: Int = 1,
        prepare: (CrossDisplayDragTests.Fixture, [WindowToken]) throws -> Void = { _, _ in }
    ) throws -> Fixture {
        let host = CrossDisplayDragTests()
        let frame = CGRect(x: 137, y: -241, width: 1600, height: 1200)
        let layouts: [LayoutType] = adjacentDisplay ? [.niri, .niri] : [kind == .dwindle ? .dwindle : .niri]
        let base = try host.makeFixture(
            layouts,
            sourceOrientation: kind == .vertical ? .vertical : .horizontal,
            frames: adjacentDisplay ? [frame, frame.offsetBy(dx: frame.width, dy: 0)] : [frame]
        )
        let controller = base.controller
        controller.settings.gestures.scrollEnabled = false
        controller.motionPolicy.animationsEnabled = false
        controller.layoutRefreshController.displayLinkActivationForTests = { _ in true }
        let tokens = (0 ..< (grouped ? 3 : windows)).map {
            host.addWindow(firstWindowId + $0, to: base.source, pid: 965_801, base)
        }
        for token in tokens { base.manager.setCachedConstraints(.unconstrained, for: token) }
        if grouped {
            if kind == .dwindle {
                base.manager.withEngineMutationScope(in: base.source) {
                    XCTAssertTrue(base.dwindle.groupWindow(tokens[2], into: tokens[0], in: base.source))
                    XCTAssertTrue(base.dwindle.activateWindow(tokens[0], in: base.source))
                }
            } else {
                try host.stack(tokens[2], onto: tokens[0], in: base.source, base)
            }
        }
        for column in base.niri.columns(in: base.source) {
            column.width = .proportion(1 / 3)
            column.height = .proportion(1 / 3)
            column.cachedWidth = 0
            column.cachedHeight = 0
        }
        try prepare(base, tokens)
        base.layout()
        XCTAssertTrue(base.manager.confirmManagedFocus(tokens[0], in: base.source, activateWorkspaceOnMonitor: false))
        let plans = base.manager.withBatchedLayoutBuild {
            kind == .dwindle
                ? controller.dwindleLayoutHandler.layoutWithDwindleEngine(activeWorkspaces: [base.source])
                : controller.niriLayoutHandler.layoutWithNiriEngine(activeWorkspaces: [base.source])
        }
        let initial = Dictionary(uniqueKeysWithValues: try XCTUnwrap(plans.first).diff.frameChanges.map {
            ($0.token, $0.frame)
        })
        let start = try XCTUnwrap(initial[tokens[0]])
        let target = try XCTUnwrap(initial[tokens.dropFirst().first ?? tokens[0]])
        for (token, frame) in initial { controller.axManager.confirmFrameWrite(for: token.windowId, frame: frame) }
        let blocker = DwindleLiveTitleBarDragTests().blockRefreshes(controller, workspace: base.source)
        controller.layoutRefreshController.layoutState.didExecuteEffectPlan = true
        let fixture = Fixture(
            base: base, kind: kind, tokens: tokens, initialFrames: initial, startFrame: start, targetFrame: target,
            blocker: blocker
        )
        addTeardownBlock { @MainActor in fixture.finish() }
        return fixture
    }

    private func renderOnDemandFramesWithoutAMovePoint(_ fixture: Fixture) {
        let refresh = fixture.controller.layoutRefreshController
        if fixture.kind == .dwindle {
            refresh.renderDwindleInteractiveResize(for: fixture.workspace)
        } else {
            refresh.renderInteractiveResize(for: fixture.workspace)
        }
    }

    func testOnDemandFramesThatAreNotAMovePointScheduleTheFullScene() throws {
        for kind in MoveKind.allCases {
            let fixture = try makeMoveFixture(kind)
            let reconciler = fixture.controller.surfaceReconciler
            fixture.controller.hasStartedServices = true
            reconciler.reconcileNow()

            renderOnDemandFramesWithoutAMovePoint(fixture)

            XCTAssertEqual(reconciler.pendingReconcileScope, .fullScene, "\(kind)")
        }
    }

    private func offscreenFixture(_ kind: MoveKind) throws -> (fixture: Fixture, hidden: WindowToken) {
        let fixture = try makeMoveFixture(
            kind, grouped: kind == .dwindle, windows: Self.windowsWithAnOffscreenColumn,
            firstWindowId: Int(CGWindowID.max) - Self.windowsWithAnOffscreenColumn
        )
        let hidden = try XCTUnwrap(fixture.tokens.last)
        let controller = fixture.controller
        let refresh = controller.layoutRefreshController
        let relayout = try XCTUnwrap(fixture.base.manager.withBatchedLayoutBuild {
            kind == .dwindle
                ? controller.dwindleLayoutHandler.layoutWithDwindleEngine(activeWorkspaces: [fixture.workspace])
                : controller.niriLayoutHandler.layoutWithNiriEngine(activeWorkspaces: [fixture.workspace])
        }.first)
        let ax = controller.axManager
        var physical = fixture.initialFrames
        for token in fixture.tokens where physical[token] == nil {
            physical[token] = fixture.base.frame(token)
        }
        var parks: [WindowToken: (frame: CGRect, side: HideSide)] = [:]
        for change in relayout.diff.visibilityChanges {
            guard case let .hide(token, side) = change else { continue }
            let seed = try XCTUnwrap(
                kind == .dwindle ? fixture.initialFrames[fixture.moved] : fixture.base.niriNode(token)?.frame
            )
            let origin = try XCTUnwrap(
                refresh.liveFrameHideOrigin(for: seed, monitor: fixture.monitor, side: side, reason: .layoutTransient)
            )
            let frame = CGRect(origin: origin, size: seed.size)
            physical[token] = frame
            parks[token] = (frame, side)
            ax.confirmFrameWrite(for: token.windowId, frame: frame)
            let entry = try XCTUnwrap(controller.workspaceManager.entry(for: token))
            _ = ax.prepareParkFrameApplications([.init(
                pid: token.pid,
                window: try XCTUnwrap(entry.axRef),
                frame: frame
            )])
            if let request = ax.pendingParkFrameRequest(for: token.windowId) {
                XCTAssertEqual(request.frame, frame)
                XCTAssertTrue(ax.processParkFrameApplyResults([
                    WindowAdmissionTestSupport.successfulFrameResult(request: request)
                ]).isEmpty)
            }
        }
        XCTAssertNotNil(parks[hidden])
        refresh.fastFrameProvider = { token, _ in physical[token] }
        let bounds = Dictionary(uniqueKeysWithValues: physical.map {
            (UInt32($0.key.windowId), ScreenCoordinateSpace.toWindowServer(rect: $0.value))
        })
        refresh.windowBoundsProvider = { ids in bounds.filter { ids.contains($0.key) } }
        XCTAssertTrue(refresh.executeLayoutPlan(relayout))
        for (token, park) in parks {
            XCTAssertEqual(controller.workspaceManager.hiddenState(for: token)?.offscreenSide, park.side)
            XCTAssertEqual(ax.verifiedParkFrame(for: token.windowId), park.frame)
        }
        XCTAssertTrue(ax.pendingParkWindowIds.isEmpty)
        return (fixture, hidden)
    }

    private func tracedFrameEvents(for token: WindowToken) -> [Substring] {
        FrameApplyTrace.shared.dump().split(separator: "\n").filter { $0.contains("win=\(token.windowId) ") }
    }

    private func settledParkWasSubmitted(for token: WindowToken) -> Bool {
        tracedFrameEvents(for: token).contains { $0.contains("outcome=sls-park-intent/settled") }
    }

    func testOnDemandFramesThatAreNotAMovePointHideAnOffscreenWindowAgain() throws {
        for kind in MoveKind.allCases {
            let (fixture, hidden) = try offscreenFixture(kind)
            FrameApplyTrace.shared.beginCapture()
            defer { FrameApplyTrace.shared.endCapture() }

            renderOnDemandFramesWithoutAMovePoint(fixture)

            XCTAssertTrue(settledParkWasSubmitted(for: hidden), "\(kind)")
        }
    }
}
