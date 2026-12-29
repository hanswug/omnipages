// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension MouseEventHandler {
    func commitGestureMode(
        metrics: GestureFrameMetrics,
        lockedContext: MouseInputState.LockedGestureContext,
        timestamp: TimeInterval
    ) -> Bool {
        guard let controller, let config = trackpadGestureConfig else {
            abortActiveGestureIfNeeded()
            return false
        }
        let translation = metrics.translation(surfaceAspectRatio: state.gestureSurfaceAspectRatio)
        guard TrackpadGestureIntent.shouldCommitColumnScroll(
            config,
            fingerCount: lockedContext.fingerCount,
            cumulativeTranslation: translation,
            columnScrollAxis: lockedContext.columnScrollAxis,
            columnContextAvailable: controller.niriEngine != nil
        ) else {
            state.suppressGestureStartUntilAllTouchesLift = true
            resetGestureState()
            return false
        }
        MouseTrace.record("gesture: committed columnScroll with \(lockedContext.fingerCount) fingers")
        metrics.traceRecognition(timestamp: timestamp)
        tapInputs.gesturePhase = .committed
        return true
    }

    func dispatchCommittedGestureFrame(
        metrics: GestureFrameMetrics,
        lockedContext: MouseInputState.LockedGestureContext,
        monitor: Monitor,
        timestamp: TimeInterval
    ) {
        guard let controller, let engine = controller.niriEngine else {
            abortActiveGestureIfNeeded()
            return
        }
        let horizontal = lockedContext.columnScrollAxis == .horizontal
        let orientation: Monitor.Orientation = horizontal ? .horizontal : .vertical
        let primaryDelta = horizontal ? metrics.rawDeltaX : metrics.rawDeltaY
        var deltaUnits = primaryDelta * CGFloat(controller.settings.gestures.scrollSensitivity)
        if controller.settings.gestures.invertDirection {
            deltaUnits = -deltaUnits
        }
        applyTrackpadViewportScrollDelta(
            deltaUnits,
            engine: engine,
            wsId: lockedContext.workspaceId,
            monitor: monitor,
            orientation: orientation,
            timestamp: timestamp
        )
    }

    func finishCommittedGestureOnRelease(timestamp: TimeInterval, allowFlick: Bool) {
        guard let lockedContext = state.lockedGestureContext else {
            assertionFailure("Committed gesture missing locked context")
            return
        }
        if let engine = controller?.niriEngine {
            finalizeOrCancelCommittedGesture(
                using: lockedContext,
                engine: engine,
                shouldFocusSelection: allowFlick,
                timestamp: timestamp
            )
        } else {
            cancelCommittedGestureViewportState(for: lockedContext.workspaceId)
        }
    }

    func finalizeOrCancelCommittedGesture(
        using lockedContext: MouseInputState.LockedGestureContext,
        engine: NiriLayoutEngine,
        shouldFocusSelection: Bool,
        timestamp: TimeInterval? = nil
    ) {
        guard let controller else { return }
        let wsId = lockedContext.workspaceId
        guard let monitor = controller.workspaceManager.monitor(byId: lockedContext.monitorId) else {
            cancelCommittedGestureViewportState(for: wsId)
            return
        }

        let geometry = controller.niriInteractionGeometry(for: wsId, on: monitor)
        let orientation: Monitor.Orientation = lockedContext.columnScrollAxis == .horizontal
            ? .horizontal
            : .vertical
        let viewportSpan = orientation == .horizontal
            ? geometry.workingFrame.width
            : geometry.workingFrame.height

        guard let sample = controller.workspaceManager.animationDriver.sampleGestureEnd(
            in: wsId,
            isTrackpad: true,
            viewportWidth: Double(viewportSpan),
            timestamp: timestamp
        ) else { return }

        let baseOffset = Double(controller.workspaceManager.niriViewportState(for: wsId).viewOffset)
        let settings = engine.effectiveSettings(in: wsId)

        var selectedWindow: NiriWindow?
        controller.workspaceManager.withNiriViewportState(for: wsId) { endState in
            selectedWindow = engine.endProjectedGesture(
                state: &endState,
                context: NiriInteractionContext(
                    workspaceId: wsId,
                    motion: controller.motionPolicy.snapshot(),
                    workingFrame: geometry.workingFrame,
                    gaps: geometry.innerGap,
                    orientation: orientation
                ),
                currentOffset: baseOffset + sample.relativeOffset,
                projectedOffset: baseOffset + sample.relativeProjectedOffset,
                snapToColumn: controller.settings.gestures.trackpadScrollStyle == .snap,
                centerMode: settings.centerFocusedColumn,
                alwaysCenterSingleColumn: settings.alwaysCenterSingleColumn,
                viewFrame: monitor.frame,
                scale: geometry.scale
            )
        }
        completeTrackpadViewportGesture(
            selectedWindow, engine: engine, workspaceId: wsId, orientation: orientation, focus: shouldFocusSelection
        )
    }

    private func completeTrackpadViewportGesture(
        _ selectedWindow: NiriWindow?, engine: NiriLayoutEngine, workspaceId wsId: WorkspaceDescriptor.ID,
        orientation: Monitor.Orientation, focus shouldFocusSelection: Bool
    ) {
        guard let controller else { return }
        if let selectedWindow {
            rememberViewportFocusAnchor(selectedWindow, engine: engine, wsId: wsId)
            if shouldFocusSelection {
                focusViewportSelectionAfterGesture(selectedWindow, in: wsId, orientation: orientation)
            }
        }
        if controller.workspaceManager.animationDriver.hasMotion(in: wsId) {
            controller.layoutRefreshController.startScrollAnimation(for: wsId)
        } else {
            controller.layoutRefreshController.requestImmediateRelayout(reason: .interactiveGesture)
        }
    }

    func finalizeCommittedGestureAfterTouchRelease(timestamp: TimeInterval) {
        retainConsumedTrackpadSession()
        finishCommittedGestureOnRelease(timestamp: timestamp, allowFlick: true)
        state.suppressGestureStartUntilAllTouchesLift = true
        tapInputs.consumeTrackpadScrollUntilAllTouchesLift = true
        resetGestureState()
        tapInputs.suppressTrackpadMomentumScroll = true
    }

    func cancelCommittedGestureViewportState(
        for wsId: WorkspaceDescriptor.ID,
        requestRelayout: Bool = true
    ) {
        guard let controller else { return }
        let driver = controller.workspaceManager.animationDriver
        let semanticOffset = controller.workspaceManager.niriViewportState(for: wsId).viewOffset
        guard let liveOffset = driver.liveViewOffset(in: wsId, semanticOffset: semanticOffset) else { return }
        controller.workspaceManager.withNiriViewportState(for: wsId) { vstate in
            vstate.jumpOffset(to: liveOffset)
            vstate.fullscreenViewportRestore = nil
            vstate.activatePrevColumnOnRemoval = nil
        }
        if requestRelayout {
            controller.layoutRefreshController.requestImmediateRelayout(reason: .interactiveGesture)
        }
    }

    func abortActiveGestureIfNeeded() {
        if tapInputs.gesturePhase == .committed {
            retainConsumedTrackpadSession()
            if let lockedContext = state.lockedGestureContext {
                if let engine = controller?.niriEngine {
                    finalizeOrCancelCommittedGesture(
                        using: lockedContext,
                        engine: engine,
                        shouldFocusSelection: false
                    )
                } else {
                    cancelCommittedGestureViewportState(for: lockedContext.workspaceId)
                }
            } else {
                assertionFailure("Committed gesture missing locked context")
            }
            state.suppressGestureStartUntilAllTouchesLift = true
            tapInputs.consumeTrackpadScrollUntilAllTouchesLift = true
        }
        resetGestureState()
    }

    func resetGestureState(settleViewportGesture: Bool = true) {
        if settleViewportGesture,
           let lockedContext = state.lockedGestureContext,
           controller?.workspaceManager.animationDriver.hasGesture(in: lockedContext.workspaceId) == true
        {
            cancelCommittedGestureViewportState(for: lockedContext.workspaceId)
        }
        tapInputs.gesturePhase = .idle
        state.gestureStartX = 0.0
        state.gestureStartY = 0.0
        state.gestureLastAverageX = 0.0
        state.gestureLastAverageY = 0.0
        state.gestureLastTimestamp = 0
        state.lockedGestureContext = nil
        state.viewportGestureSessionID = nil
    }
}
