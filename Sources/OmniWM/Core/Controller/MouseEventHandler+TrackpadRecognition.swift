// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension MouseEventHandler {
    struct GestureFrameMetrics {
        var cumulativeX: CGFloat
        var cumulativeY: CGFloat
        var rawDeltaX: CGFloat
        var rawDeltaY: CGFloat
        var previousTimestamp: TimeInterval

        func translation(surfaceAspectRatio: CGFloat) -> CGVector {
            CGVector(dx: cumulativeX, dy: cumulativeY * surfaceAspectRatio)
        }

        var reachedRecognitionThreshold: Bool {
            TrackpadGestureIntent.reachedRecognitionThreshold(x: cumulativeX, y: cumulativeY)
        }

        mutating func measureStep(from start: CGPoint, to end: CGPoint) {
            rawDeltaX = (end.x - start.x) * GestureEventSnapshot.normalizedPositionToGestureUnits
            rawDeltaY = (end.y - start.y) * GestureEventSnapshot.normalizedPositionToGestureUnits
        }

        func traceRecognition(timestamp: TimeInterval) {
            TrackpadScrollTrace.record(.recognition(
                x: Double(cumulativeX), y: Double(cumulativeY),
                dx: Double(rawDeltaX), dy: Double(rawDeltaY), interval: timestamp - previousTimestamp
            ))
        }
    }

    func handleGestureEvent(_ snapshot: GestureEventSnapshot) {
        let location = snapshot.location
        let phase = NSEvent.Phase(rawValue: snapshot.phaseRawValue)
        let activeTouchCount = Self.activeTouchCount(in: snapshot.touches)
        state.gestureSurfaceAspectRatio = snapshot.surfaceAspectRatio

        if phase == .ended || phase == .cancelled {
            retainConsumedTrackpadSession()
            defer {
                clearGestureLatches()
                resetGestureState()
            }
            guard gestureFramePreconditionsSatisfied(at: location) else { return }
            if tapInputs.gesturePhase == .committed {
                finishCommittedGestureOnRelease(timestamp: snapshot.timestamp, allowFlick: phase == .ended)
            }
            return
        }

        guard gestureFramePreconditionsSatisfied(at: location) else { return }

        if phase == .began, tapInputs.gesturePhase != .idle {
            abortActiveGestureIfNeeded()
        }

        guard !snapshot.touches.isEmpty else {
            abortActiveGestureIfNeeded()
            return
        }

        let requiredFingers = state.lockedGestureContext?.fingerCount ?? activeTouchCount
        guard let averageTouchPosition = Self.averageGestureTouchPosition(
            requiredFingers: requiredFingers,
            touches: snapshot.touches
        ) else {
            handleGestureFingerCountMismatch(
                activeTouchCount: activeTouchCount,
                requiredFingers: requiredFingers,
                snapshot: snapshot
            )
            return
        }

        if tapInputs.gesturePhase == .idle {
            armGestureIfPossible(
                at: location, activeTouchCount: activeTouchCount,
                average: averageTouchPosition, timestamp: snapshot.timestamp
            )
            state.lockedGestureContext?.contactSession = snapshot.contactSession
            return
        }
        processActiveGestureFrame(
            average: averageTouchPosition, at: snapshot.timestamp, lastBelowThreshold: snapshot.lastBelowThreshold
        )
    }

    private func handleGestureFingerCountMismatch(
        activeTouchCount: Int,
        requiredFingers: Int,
        snapshot: GestureEventSnapshot
    ) {
        if tapInputs.gesturePhase == .committed {
            MouseTrace.record("gesture: \(requiredFingers) -> \(activeTouchCount) fingers, ending")
            TrackpadScrollTrace.record(.termination(
                reason: "finger-count", required: requiredFingers, fingers: activeTouchCount, held: 0
            ))
            if activeTouchCount < requiredFingers {
                finalizeCommittedGestureAfterTouchRelease(timestamp: snapshot.timestamp)
                return
            }
        } else if tapInputs.gesturePhase == .armed {
            TrackpadScrollTrace.record(.termination(
                reason: "uncommitted-finger-count", required: requiredFingers, fingers: activeTouchCount, held: 0
            ))
        }
        abortActiveGestureIfNeeded()
    }

    private func gestureFramePreconditionsSatisfied(at location: CGPoint) -> Bool {
        guard let controller else { return false }
        guard controller.isEnabled,
              controller.settings.effectiveTrackpadGesturesEnabled
        else {
            abortActiveGestureIfNeeded()
            return false
        }
        let isOverviewOpen = controller.isOverviewOpen()
        if state.lockedGestureContext != nil, isOverviewOpen {
            abortActiveGestureIfNeeded()
            state.suppressGestureStartUntilAllTouchesLift = true
            return false
        }
        if !isOverviewOpen, shouldBlockOwnWindowGestureInput(at: location) {
            abortActiveGestureIfNeeded()
            return false
        }
        if isLiveColumnDragActive {
            abortActiveGestureIfNeeded()
            return false
        }
        return true
    }

    private func armGestureIfPossible(
        at location: CGPoint,
        activeTouchCount: Int,
        average: CGPoint,
        timestamp: TimeInterval
    ) {
        guard let context = resolveGestureArmContext(at: location, fingerCount: activeTouchCount) else { return }
        MouseTrace.record("gesture: armed \(activeTouchCount) fingers at \(TraceFormat.point(location))")
        controller?.noteUserAction()
        state.lockedGestureContext = context
        state.gestureStartX = average.x
        state.gestureStartY = average.y
        state.gestureLastAverageX = average.x
        state.gestureLastAverageY = average.y
        state.gestureLastTimestamp = timestamp
        tapInputs.gesturePhase = .armed
    }

    private func resolveGestureArmContext(
        at location: CGPoint,
        fingerCount: Int
    ) -> MouseInputState.LockedGestureContext? {
        guard let controller, let config = trackpadGestureConfig else { return nil }
        guard let monitor = location.monitorApproximation(in: controller.workspaceManager.monitors),
              let workspace = controller.workspaceManager.activeWorkspaceOrFirst(on: monitor.id)
        else { return nil }
        let layoutType = controller.settings.workspaces.layoutType(for: workspace.name)
        let supportsColumnScroll = supportsColumnScroll(layoutType, in: controller)
        guard TrackpadGestureIntent.hasCandidateMode(
            config,
            fingerCount: fingerCount,
            columnContextAvailable: supportsColumnScroll
        ) else { return nil }
        let columnScrollAxis = gestureColumnScrollAxis(
            workspaceId: workspace.id,
            monitor: monitor,
            supportsColumnScroll: supportsColumnScroll
        )
        return .init(
            workspaceId: workspace.id,
            monitorId: monitor.id,
            fingerCount: fingerCount,
            columnScrollAxis: columnScrollAxis
        )
    }

    private func processActiveGestureFrame(
        average: CGPoint, at timestamp: TimeInterval, lastBelowThreshold: CGPoint?
    ) {
        guard let controller else { return }
        guard let lockedContext = state.lockedGestureContext else {
            assertionFailure("Active gesture missing locked context")
            abortActiveGestureIfNeeded()
            return
        }
        guard let monitor = controller.workspaceManager.monitor(byId: lockedContext.monitorId) else {
            abortActiveGestureIfNeeded()
            return
        }

        var metrics = GestureFrameMetrics(
            cumulativeX: (average.x - state.gestureStartX) * GestureEventSnapshot.normalizedPositionToGestureUnits,
            cumulativeY: (average.y - state.gestureStartY) * GestureEventSnapshot.normalizedPositionToGestureUnits,
            rawDeltaX: (average.x - state.gestureLastAverageX) * GestureEventSnapshot.normalizedPositionToGestureUnits,
            rawDeltaY: (average.y - state.gestureLastAverageY) * GestureEventSnapshot.normalizedPositionToGestureUnits,
            previousTimestamp: state.gestureLastTimestamp
        )

        if tapInputs.gesturePhase == .armed {
            guard metrics.reachedRecognitionThreshold else {
                rememberGestureSample(average, at: timestamp)
                return
            }
            guard commitGestureMode(metrics: metrics, lockedContext: lockedContext, timestamp: timestamp) else {
                return
            }
            if let lastBelowThreshold {
                metrics.measureStep(from: lastBelowThreshold, to: average)
            }
        }

        rememberGestureSample(average, at: timestamp)
        dispatchCommittedGestureFrame(
            metrics: metrics, lockedContext: lockedContext, monitor: monitor, timestamp: timestamp
        )
    }

    private func rememberGestureSample(_ average: CGPoint, at timestamp: TimeInterval) {
        state.gestureLastAverageX = average.x
        state.gestureLastAverageY = average.y
        state.gestureLastTimestamp = timestamp
    }

    static func averageGestureTouchPosition(
        requiredFingers: Int,
        touches: [GestureTouchSample]
    ) -> CGPoint? {
        guard requiredFingers > 0 else { return nil }

        var sumX: CGFloat = 0
        var sumY: CGFloat = 0
        var touchCount = 0
        var activeCount = 0

        for touch in touches {
            if touch.phase == .ended || touch.phase == .cancelled {
                continue
            }

            touchCount += 1
            if touchCount > requiredFingers {
                return nil
            }

            guard let normalizedPosition = touch.normalizedPosition else {
                return nil
            }

            sumX += normalizedPosition.x
            sumY += normalizedPosition.y
            activeCount += 1
        }

        guard touchCount == requiredFingers, activeCount > 0 else { return nil }

        return CGPoint(
            x: sumX / CGFloat(activeCount),
            y: sumY / CGFloat(activeCount)
        )
    }
}
