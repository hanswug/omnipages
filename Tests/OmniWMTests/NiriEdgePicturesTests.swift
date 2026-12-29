// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import XCTest

@MainActor
final class NiriEdgePicturesTests: XCTestCase {
    private let workspaceId = WorkspaceDescriptor.ID()
    private let token = WindowToken(pid: 123, windowId: 456)
    private let displayFrame = CGRect(x: 0, y: 0, width: 1200, height: 800)

    private final class Surface: NiriEdgePictureSurface {
        let windowId: UInt32?
        let isVisibleForCapture = true
        var geometry: NiriEdgePictureGeometry?
        var activation: (@MainActor () -> Void)?
        var destroyed = false
        var hidden = false

        init(windowId: UInt32? = nil) {
            self.windowId = windowId
        }

        func update(
            geometry: NiriEdgePictureGeometry,
            content _: NiriPictureContent,
            activate: @escaping @MainActor () -> Void
        ) {
            self.geometry = geometry
            hidden = false
            activation = activate
        }

        func setOrderingTarget(_: Int?) {}
        func hide() {
            hidden = true
        }

        func destroy() {
            destroyed = true
        }
    }

    func testCaptureOnceUpdatesCropAndSelectsExactWindow() throws {
        var completions: [@MainActor (CGImage?) -> Void] = []
        var surfaces: [Surface] = []
        var selected: (WindowToken, WorkspaceDescriptor.ID)?
        let presenter = NiriEdgePictures(
            capture: { _, completion in completions.append(completion)
                return Task {}
            },
            makeSurface: { let surface = Surface()
                surfaces.append(surface)
                return surface
            },
            activate: { selected = ($0, $1) }
        )
        let frame = topFrame
        presenter.reconcile(plan(pictured: [token: frame]))
        XCTAssertEqual(completions.count, 1)
        XCTAssertTrue(surfaces.isEmpty)
        completions[0](try image())
        let surface = try XCTUnwrap(surfaces.first)
        XCTAssertEqual(surface.geometry?.visibleFrame, frame.intersection(displayFrame))
        XCTAssertEqual(surface.geometry?.pictureFrame, CGRect(origin: .zero, size: frame.size))
        let moved = frame.offsetBy(dx: 0, dy: -frame.height / 4)
        presenter.reconcile(plan(pictured: [token: moved]))
        XCTAssertEqual(completions.count, 1)
        XCTAssertEqual(surfaces.count, 1)
        XCTAssertEqual(surface.geometry?.frame, moved)
        surface.activation?()
        XCTAssertEqual(selected?.0, token)
        XCTAssertEqual(selected?.1, workspaceId)
        presenter.reset()
    }

    func testPortraitPreviewsSurviveUnverifiedAndRefusedRevealsAtBothEdges() throws {
        let captured = try image()
        let bottomFrame = topFrame.offsetBy(dx: 0, dy: displayFrame.minY - topFrame.midY)
        for frame in [topFrame, bottomFrame] {
            let surface = Surface()
            let presenter = NiriEdgePictures(
                capture: { _, completion in completion(captured)
                    return nil
                },
                makeSurface: { surface }, activate: { _, _ in }
            )
            let parked = plan(pictured: [token: frame])
            let native = frame.offsetBy(dx: 0, dy: displayFrame.midY - frame.midY)
            let reveal = plan(revealed: [token: native])
            presenter.reconcile(parked)
            presenter.reconcile(reveal)
            presenter.frameApplicationEnded(token: token, targetFrame: frame, confirmedFrame: frame)
            presenter.frameApplicationEnded(token: token, targetFrame: native, applied: false)
            presenter.frameApplicationEnded(token: token, targetFrame: native)
            XCTAssertFalse(surface.hidden)
            presenter.reconcile(parked)
            presenter.frameApplicationEnded(token: token, targetFrame: native, confirmedFrame: native)
            XCTAssertFalse(surface.hidden)
            presenter.reconcile(reveal)
            let retargeted = native.offsetBy(dx: 0, dy: FrameTolerance.frameWrite / 2)
            presenter.reconcile(plan(revealed: [token: retargeted]))
            presenter.frameApplicationEnded(token: token, targetFrame: native, confirmedFrame: native)
            XCTAssertTrue(surface.hidden)
            XCTAssertFalse(surface.destroyed)
        }
    }

    func testPortraitPictureAndItsRevealClipAtTheMenuInset() throws {
        let surface = Surface(windowId: UInt32(exactly: token.windowId))
        let still = try image()
        let presenter = NiriEdgePictures(
            capture: { _, complete in
                complete(still)
                return nil
            },
            makeSurface: { surface }, activate: { _, _ in }
        )
        let menuInset = displayFrame.height / 16
        let visible = CGRect(
            origin: displayFrame.origin,
            size: CGSize(width: displayFrame.width, height: displayFrame.height - menuInset)
        )
        presenter.reconcile(plan(pictured: [token: topFrame], visibleFrame: visible))
        XCTAssertEqual(surface.geometry?.panelFrame, topFrame.intersection(visible))
        let presentation = try XCTUnwrap(presenter.presentation(for: token))
        XCTAssertEqual(presentation.displayFrame, visible)
        XCTAssertTrue(presentation.clipsToSourceDisplay)
        let native = topFrame.offsetBy(dx: 0, dy: displayFrame.maxY - topFrame.maxY)
        presenter.reconcile(plan(revealed: [token: native], visibleFrame: visible))
        XCTAssertEqual(surface.geometry?.panelFrame, native.intersection(visible))
        let inside = native.offsetBy(dx: 0, dy: -menuInset)
        presenter.reconcile(plan(revealed: [token: inside], visibleFrame: visible))
        XCTAssertEqual(surface.geometry?.requiresDisplayClip, false)
    }

    func testPortraitPreviewWaitsForTheNativeWindowAndCancelsOnHorizontal() throws {
        let surface = Surface()
        let still = try image()
        let neighbor = displayFrame.offsetBy(dx: 0, dy: displayFrame.height)
        var selected: WindowToken?
        let presenter = NiriEdgePictures(
            capture: { _, finish in finish(still)
                return nil
            },
            makeSurface: { surface }, displayFrames: { [self] in [displayFrame, neighbor] },
            activate: { token, _ in selected = token }
        )
        defer { presenter.reset() }
        let overflow = topFrame
        let edge = plan(pictured: [token: overflow], orientation: .vertical, scale: 2)
        presenter.reconcile(edge)
        XCTAssertEqual(surface.geometry?.panelFrame, overflow.intersection(displayFrame))
        surface.activation?()
        XCTAssertEqual(selected, token)
        let target = overflow.offsetBy(dx: 0, dy: displayFrame.maxY - overflow.maxY)
        let reveal = plan(revealed: [token: target], orientation: .vertical, scale: 2)
        presenter.reconcile(reveal)
        presenter.frameApplicationEnded(token: token, targetFrame: target, applied: false, confirmedFrame: target)
        XCTAssertFalse(surface.hidden)
        presenter.frameApplicationEnded(token: token, targetFrame: target)
        XCTAssertFalse(surface.hidden)
        let overlapping = target.offsetBy(dx: 0, dy: FrameTolerance.frameWrite / 2)
        XCTAssertTrue(axFrameMatches(overlapping, target: target, components: .all))
        presenter.frameApplicationEnded(token: token, targetFrame: target, confirmedFrame: overlapping)
        presenter.observeNativeReveal(token, frame: overlapping, generation: .zero)
        XCTAssertFalse(surface.hidden)
        presenter.reconcile(edge)
        presenter.observeNativeReveal(token, frame: target, generation: .zero)
        presenter.frameApplicationEnded(token: token, targetFrame: target, confirmedFrame: target)
        XCTAssertFalse(surface.hidden)
        presenter.reconcile(reveal)
        presenter.observeNativeReveal(
            token, frame: target.offsetBy(dx: 0, dy: -FrameTolerance.frameWrite / 2), generation: .zero
        )
        XCTAssertTrue(surface.hidden)

        presenter.reconcile(edge)
        presenter.reconcile(reveal)
        let accepted = target.insetBy(dx: 0, dy: FrameTolerance.frameWrite * 2)
        presenter.frameApplicationEnded(token: token, targetFrame: target, confirmedFrame: accepted)
        XCTAssertTrue(surface.hidden)
        XCTAssertNil(presenter.pictures[token])
        presenter.reconcile(edge)
        presenter.reconcile(plan(pictured: [token: overflow], orientation: .horizontal, scale: 2))
        XCTAssertTrue(surface.destroyed)
    }

    func testUnverifiedFrameWaitsForTheCleanNativeObservation() async throws {
        let controller = WindowAdmissionTestSupport.controller(prefix: "OmniWMNiriEdgePicturesTests")
        let manager = controller.workspaceManager
        let owner = Monitor(
            id: .init(displayId: 901), displayId: 901, frame: displayFrame, visibleFrame: displayFrame,
            hasNotch: false, name: "Source"
        )
        manager.applyMonitorConfigurationChange([owner])
        let workspace = try XCTUnwrap(manager.workspaceId(for: "1", createIfMissing: true))
        manager.assignWorkspaceToMonitor(workspace, monitorId: owner.id)
        XCTAssertTrue(manager.setActiveWorkspace(workspace, on: owner.id))
        let window = WindowToken(pid: 962_001, windowId: 962_100)
        _ = WindowAdmissionTestSupport.track(window, in: workspace, controller: controller)
        let expectedWindow = try XCTUnwrap(manager.entry(for: window)?.axRef)
        let surface = Surface()
        let still = try image()
        let handler = controller.axEventHandler
        let presenter = NiriEdgePictures(
            capture: { _, complete in
                complete(still)
                return nil
            },
            makeSurface: { surface },
            activate: { _, _ in }
        )
        presenter.onPresentationEvent = { [weak handler] event in
            if case .lastRevealCleared = event {
                handler?.frameObservations.watchesNiriReveal = false
            }
        }
        controller.niriEdgePictures = presenter
        defer { presenter.reset() }
        let picturedFrame = topFrame
        let edge = plan(pictured: [window: picturedFrame], orientation: .vertical, scale: 2)
        presenter.reconcile(edge)
        let target = picturedFrame.offsetBy(dx: 0, dy: displayFrame.maxY - picturedFrame.maxY)
        let reveal = plan(revealed: [window: target], orientation: .vertical, scale: 2)
        let windowId = UInt32(window.windowId)
        handler.frameObservations.query = { id in
            XCTAssertEqual(id, windowId)
            return WindowServerInfo(
                id: id, pid: window.pid, level: 0,
                frame: ScreenCoordinateSpace.toWindowServer(rect: target), isOrderedIn: true
            )
        }
        handler.handleFrameChanged(windowId: windowId)
        let earlierObservation = try XCTUnwrap(handler.frameObservations.byWindowId[windowId])
        presenter.reconcile(reveal, observingRevealsWith: handler)
        XCTAssertTrue(handler.frameObservations.watchesNiriReveal)
        controller.serviceLifecycleManager.handleFrameApplySucceeded(AXFrameApplyResult(
            pid: window.pid, windowId: window.windowId, expectedWindow: expectedWindow,
            targetFrame: target, currentFrameHint: nil,
            writeResult: AXFrameWriteResult(
                observedFrame: nil, writeOrder: .sizeThenPosition,
                sizeError: .success, positionError: .success, failureReason: nil
            )
        ))
        await earlierObservation.task.value
        XCTAssertFalse(surface.hidden)

        handler.handleFrameChanged(windowId: windowId)
        await (try XCTUnwrap(handler.frameObservations.byWindowId[windowId])).task.value
        XCTAssertTrue(surface.hidden)
        XCTAssertNil(presenter.pictures[window])
        XCTAssertFalse(handler.frameObservations.watchesNiriReveal)
    }

    func testParkedPortraitPictureRecoversAfterAnEmptyCaptureWithoutScrolling() throws {
        let surface = Surface()
        let still = try image()
        var completions: [@MainActor (CGImage?) -> Void] = []
        var scheduled: [@MainActor () -> Void] = []
        let presenter = NiriEdgePictures(
            capture: { _, finish in
                completions.append(finish)
                return Task {}
            },
            scheduleStillRetry: { _, action in
                scheduled.append(action)
                return Task {}
            },
            makeSurface: { surface },
            activate: { _, _ in }
        )
        defer { presenter.reset() }
        let frame = topFrame
        let edge = plan(pictured: [token: frame], orientation: .vertical, scale: 2)
        presenter.reconcile(edge)
        XCTAssertNil(surface.geometry)
        XCTAssertTrue(scheduled.isEmpty)
        try XCTUnwrap(completions.first)(nil)
        try XCTUnwrap(scheduled.first)()
        try XCTUnwrap(completions.dropFirst().first)(still)
        XCTAssertEqual(scheduled.count, 1)
        XCTAssertEqual(surface.geometry?.visibleFrame, frame.intersection(displayFrame))
        XCTAssertNil(presenter.pictures[token]?.captureRetry)
    }

    func testStillRetryExhaustsAndIgnoresCallbacksAfterRetirement() throws {
        var captures = 0
        var scheduled: [(delay: Duration, action: @MainActor () -> Void)] = []
        let presenter = NiriEdgePictures(
            capture: { _, finish in
                captures += 1
                finish(nil)
                return nil
            },
            scheduleStillRetry: { delay, action in
                scheduled.append((delay, action))
                return Task {}
            },
            makeSurface: { Surface() },
            activate: { _, _ in }
        )
        defer { presenter.reset() }
        let edge = plan(pictured: [token: topFrame], orientation: .vertical, scale: 2)
        presenter.reconcile(edge)
        for (index, delay) in NiriEdgePictures.stillRetryDelays.enumerated() {
            let retry = try XCTUnwrap(scheduled.dropFirst(index).first)
            XCTAssertEqual(retry.delay, delay)
            retry.action()
        }
        let exhaustedCaptures = 1 + NiriEdgePictures.stillRetryDelays.count
        XCTAssertEqual(captures, exhaustedCaptures)
        XCTAssertEqual(scheduled.count, NiriEdgePictures.stillRetryDelays.count)
        XCTAssertNil(presenter.pictures[token]?.captureRetry)
        XCTAssertNil(presenter.pictures[token]?.surface)
        presenter.reconcile(edge)
        XCTAssertEqual(captures, exhaustedCaptures)
        presenter.remove(token)
        presenter.reconcile(edge)
        XCTAssertEqual(captures, exhaustedCaptures + 1)
        let retiredRetry = try XCTUnwrap(scheduled.last?.action)
        presenter.reconcile(plan(orientation: .vertical, scale: 2))
        retiredRetry()
        XCTAssertEqual(captures, exhaustedCaptures + 1)
        XCTAssertNil(presenter.pictures[token])
    }

    func testRetiredCaptureCannotPublishIntoNewPicture() throws {
        var completions: [@MainActor (CGImage?) -> Void] = []
        var surfaces: [Surface] = []
        let presenter = NiriEdgePictures(
            capture: { _, completion in completions.append(completion)
                return Task {}
            },
            makeSurface: { let surface = Surface()
                surfaces.append(surface)
                return surface
            },
            activate: { _, _ in }
        )
        presenter.reconcile(plan(pictured: [token: topFrame]))
        presenter.remove(token)
        presenter.reconcile(plan(pictured: [token: topFrame]))
        XCTAssertEqual(completions.count, 2)
        completions[0](try image())
        XCTAssertTrue(surfaces.isEmpty)
        completions[1](try image())
        XCTAssertEqual(surfaces.count, 1)
        presenter.retainWorkspaces([])
        XCTAssertTrue(try XCTUnwrap(surfaces.first).destroyed)
    }

    func testFailureDoesNotRetryAndHorizontalOrEmptyPlanRetires() throws {
        var captureCount = 0
        var surfaces: [Surface] = []
        let captured = try image()
        let presenter = NiriEdgePictures(
            capture: { _, completion in
                captureCount += 1
                completion(captureCount == 1 ? nil : captured)
                return nil
            },
            makeSurface: { let surface = Surface()
                surfaces.append(surface)
                return surface
            },
            activate: { _, _ in }
        )
        presenter.reconcile(plan(pictured: [token: topFrame]))
        presenter.reconcile(plan(pictured: [token: topFrame]))
        XCTAssertEqual(captureCount, 1)
        XCTAssertTrue(surfaces.isEmpty)
        presenter.reconcile(plan())
        presenter.reconcile(plan(pictured: [token: topFrame]))
        presenter.reconcile(plan(pictured: [token: topFrame], orientation: .horizontal))
        XCTAssertEqual(captureCount, 2)
        XCTAssertTrue(try XCTUnwrap(surfaces.first).destroyed)
    }

    func testChangedContextRetiresBeforeCaptureCanPublish() throws {
        var completion: (@MainActor (CGImage?) -> Void)?
        var surfaceCount = 0
        let presenter = NiriEdgePictures(
            capture: { _, ready in completion = ready
                return Task {}
            },
            makeSurface: { surfaceCount += 1
                return Surface()
            },
            activate: { _, _ in }
        )
        presenter.reconcile(plan(pictured: [token: topFrame]))
        var checkedToken: WindowToken?
        presenter.retainCurrentContexts { currentToken, _, _, _ in
            checkedToken = currentToken
            return false
        }
        XCTAssertEqual(checkedToken, token)
        try XCTUnwrap(completion)(image())
        XCTAssertEqual(surfaceCount, 0)
    }

    func testPictureAllowsGesturesButStillOwnsClicks() {
        let registry = OwnedWindowRegistry(surfaceCoordinator: SurfaceCoordinator())
        let controller = WindowAdmissionTestSupport.controller(
            prefix: "NiriEdgePicturesTests", ownedWindowRegistry: registry
        )
        registry.registerWindowNumber(
            surfaceId: "picture", policy: SurfacePolicy(
                kind: .niriEdgePicture, hitTestPolicy: .interactive,
                capturePolicy: .excluded, suppressesManagedFocusRecovery: false
            ), windowNumber: token.windowId, frameProvider: { self.displayFrame }, visibilityProvider: { true }
        )
        let point = displayFrame.center
        XCTAssertFalse(controller.mouseEventHandler.shouldBlockOwnWindowGestureInput(at: point))
        XCTAssertTrue(registry.contains(point: point, excluding: [.parkingEdgeMask]))
        XCTAssertTrue(registry.contains(windowNumber: token.windowId))
        XCTAssertFalse(registry.isCaptureEligible(windowNumber: token.windowId))
        XCTAssertTrue(controller.mouseEventHandler.shouldBlockOwnWindowInput(
            at: point, windowIdUnderPointer: token.windowId
        ))
        let coveringWindowId = token.windowId + 1
        XCTAssertFalse(controller.mouseEventHandler.shouldBlockOwnWindowInput(
            at: point, windowIdUnderPointer: coveringWindowId
        ))
    }

    func testPictureStaysBelowFloatingWindowsAndOnItsOwnSpace() {
        let window = NiriEdgePictureWindow()
        defer { window.destroy() }
        XCTAssertEqual(window.level, .normal)
        XCTAssertFalse(window.isFloatingPanel)
        XCTAssertFalse(window.collectionBehavior.contains(.canJoinAllSpaces))
        XCTAssertFalse(window.collectionBehavior.contains(.fullScreenAuxiliary))
    }

    private var topFrame: CGRect {
        CGRect(
            x: displayFrame.width / 4,
            y: displayFrame.maxY - displayFrame.height / 4,
            width: displayFrame.width / 2,
            height: displayFrame.height / 2
        )
    }

    private func plan(
        pictured: [WindowToken: CGRect] = [:],
        revealed: [WindowToken: CGRect] = [:],
        orientation: Monitor.Orientation = .vertical, scale: CGFloat = 1, visibleFrame: CGRect? = nil
    ) -> WorkspaceLayoutPlan {
        var diff = WorkspaceLayoutDiff()
        diff.edgeHiddenFrames = pictured
        diff.frameChanges = revealed.map { LayoutFrameChange(token: $0.key, frame: $0.value, forceApply: false) }
        return WorkspaceLayoutPlan(
            workspaceId: workspaceId,
            monitor: LayoutMonitorSnapshot(
                monitorId: Monitor.ID(displayId: 1), displayId: 1,
                frame: displayFrame, visibleFrame: visibleFrame ?? displayFrame, workingFrame: displayFrame,
                fullscreenLayoutFrame: displayFrame, scale: scale, orientation: orientation
            ),
            sessionPatch: WorkspaceSessionPatch(workspaceId: workspaceId, viewportState: nil), diff: diff
        )
    }

    private func image() throws -> CGImage {
        let components = 4
        let bitsPerComponent = 8
        let context = try XCTUnwrap(CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: bitsPerComponent,
            bytesPerRow: components, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        return try XCTUnwrap(context.makeImage())
    }
}
