// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension MouseEventHandler {
    var isTrackpadSwipeSessionActive: Bool {
        tapInputs.gesturePhase != .idle
    }

    var isViewportGestureActive: Bool {
        switch tapInputs.gesturePhase {
        case .idle:
            false
        case .armed:
            state.lockedGestureContext != nil
        case .committed:
            true
        }
    }

    var isInteractiveGestureActive: Bool {
        isViewportGestureActive
            || state.nativeTitleBarDrag?.dwindleResizeWorkspaceId != nil
            || state.nativeTitleBarDrag?.dwindleLiveDrag == true
            || liveDragSession?.carriedWindow?.layout == .dwindle
            || isLiveColumnDragActive
    }

    func handleExpiredViewportGesture(
        in workspaceId: WorkspaceDescriptor.ID,
        sessionID: AnimationDriver.GestureSessionID
    ) {
        terminateViewportGesture(
            in: workspaceId,
            sessionID: sessionID,
            disposition: .viewportAlreadySettled
        )
    }

    @discardableResult
    func terminateViewportGesture(
        in workspaceId: WorkspaceDescriptor.ID,
        sessionID: AnimationDriver.GestureSessionID,
        disposition: ViewportGestureTerminationDisposition
    ) -> Bool {
        guard tapInputs.gesturePhase == .committed,
              state.lockedGestureContext?.workspaceId == workspaceId,
              state.viewportGestureSessionID == sessionID
        else { return false }
        let liveSessionID = controller?.workspaceManager.animationDriver.gestureSessionID(in: workspaceId)
        guard liveSessionID == sessionID || disposition == .viewportAlreadySettled && liveSessionID == nil else {
            return false
        }
        retainConsumedTrackpadSession()
        switch disposition {
        case .settleLiveOffset:
            cancelCommittedGestureViewportState(for: workspaceId)
        case .settleLiveOffsetWithoutRelayout:
            cancelCommittedGestureViewportState(for: workspaceId, requestRelayout: false)
        case .viewportAlreadySettled:
            break
        }
        if disposition != .viewportAlreadySettled {
            state.suppressGestureStartUntilAllTouchesLift = true
            tapInputs.consumeTrackpadScrollUntilAllTouchesLift = true
            tapInputs.suppressTrackpadMomentumScroll = true
        }
        resetGestureState(settleViewportGesture: false)
        return true
    }

    func handleInputSuppressionBegan() {
        state.latestFocusFollowsMouseSample = nil
        clearNativeTitleBarDrag()
        cancelActiveMouseInteraction()
        dropPendingTapEvents()
        resetMouseWheelTrackers()
        abortActiveGestureIfNeeded()
        clearGestureLatches()
        clearConsumedTrackpadSessions()
    }

    func handleAppVisibilityChanged() {
        state.latestFocusFollowsMouseSample = nil
        clearNativeTitleBarDrag()
        cancelActiveMouseInteraction()
        dropPendingTapEvents()
        resetMouseWheelTrackers()
        abortActiveGestureIfNeeded()
        clearGestureLatches()
    }

    func resetMouseWheelTrackers() {
        state.horizontalWheelTracker.reset()
        state.verticalWheelTracker.reset()
    }

    func cancelActiveMouseInteraction() {
        cancelLiveCrossDisplayMove()
        cancelLiveDwindleTabPull()
        cancelLiveDwindleDrag()
        cancelLiveColumnDrag()
    }

    func recoverAfterTapDisable() {
        cancelActiveMouseInteraction()
        let pressedButtons = pressedMouseButtonsProvider()
        if pressedButtons & MouseButton.left.pressedMask == 0 {
            finishNativeTitleBarDragIfNeeded(button: .left)
        }
        if let button = tapInputs.capturedInteractionButton, pressedButtons & button.pressedMask == 0 {
            tapInputs.capturedInteractionButton = nil
        }
        if let button = tapInputs.capturedOtherMouseButton, pressedButtons & (1 << Int(button)) == 0 {
            tapInputs.capturedOtherMouseButton = nil
        }
    }

    func finishDwindleResize() {
        guard let controller, let engine = controller.dwindleEngine else { return }
        guard let workspaceId = engine.interactiveResize?.workspaceId else { return }
        guard engine.interactiveResize?.didChange == true else {
            engine.clearInteractiveResize()
            return
        }
        controller.workspaceManager.recordLayoutOperation(.splitRatioChanged, in: workspaceId, source: .mouse) {
            _ = engine.interactiveResizeEnd()
        }
        if controller.hasStartedServices {
            controller.layoutRefreshController.requestImmediateRelayout(reason: .interactiveGesture)
        }
    }

    func settleNiriResize(_ token: WindowToken, in workspaceId: WorkspaceDescriptor.ID) {
        guard let controller else { return }
        controller.workspaceManager.recordLayoutOperation(
            .interactiveResizeEnded(token: token),
            in: workspaceId,
            source: .mouse
        )
        if controller.workspaceManager.animationDriver.hasMotion(in: workspaceId) {
            controller.layoutRefreshController.startScrollAnimation(for: workspaceId)
        } else if controller.hasStartedServices {
            controller.layoutRefreshController.requestImmediateRelayout(reason: .interactiveGesture)
        }
    }
}
