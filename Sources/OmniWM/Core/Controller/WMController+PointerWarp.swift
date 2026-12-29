// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import OmniWMIPC

extension WMController {
    func stopPointerEdgeBarrier() {
        pointerEdgeBarrier.stop()
        publishPointerEdgeTopology()
        // macOS holds real mouse input back for a moment after the pointer is moved for it.
        if workspaceManager.monitors.count > 1 {
            CGEventSource(stateID: .combinedSessionState)?.localEventsSuppressionInterval = 0.0
        }
    }

    func syncLiveDragPointerHold(active: Bool) {
        guard hasStartedServices, workspaceManager.monitors.count > 1 else { return }
        if active {
            pointerEdgeBarrier.start()
            publishPointerEdgeTopology()
        } else {
            pointerEdgeBarrier.stop()
        }
    }

    func publishPointerEdgeTopology() {
        let monitors = workspaceManager.monitors
        var topology = PointerEdgeTopology()
        topology.isEnabled = isEnabled && pointerEdgeBarrier.isStarted
            && monitors.count > 1 && !mouseEventHandler.isInputSuppressed
        guard topology.isEnabled else {
            pointerEdgeBarrier.publish(topology)
            return
        }
        topology.flipY = NSScreen.screens.first?.frame.maxY ?? 0
        topology.monitors = monitors
        for monitor in monitors {
            for direction in [Direction.left, .right, .up, .down] {
                guard let target = workspaceManager.adjacentMonitor(from: monitor.id, direction: direction) else {
                    continue
                }
                topology.edges[.init(monitorId: monitor.id, direction: direction)] = .init(target: target)
            }
        }
        pointerEdgeBarrier.publish(topology)
    }

    func screen(for monitorId: Monitor.ID) -> NSScreen? {
        guard let monitor = workspaceManager.monitor(byId: monitorId) else { return nil }
        return NSScreen.screens.first(where: { $0.displayId == monitor.displayId })
    }

    func retryDeferredNiriFocusWarp() {
        guard let warp = deferredNiriFocusWarp else { return }
        guard workspaceManager.nativeManagedFocusToken == warp.token,
              workspaceManager.workspace(for: warp.token) == warp.workspaceId,
              workspaceManager.monitorIdShowingWorkspace(warp.workspaceId) != nil
        else {
            deferredNiriFocusWarp = nil
            return
        }
        guard !niriLayoutHandler.hasScrollAnimation(for: warp.workspaceId) else { return }
        finishNiriFocusWarp(in: warp.workspaceId)
    }

    func finishNiriFocusWarp(in workspaceId: WorkspaceDescriptor.ID) {
        guard moveMouseToFocusedWindowEnabled,
              workspaceManager.pendingFocusedToken == nil,
              let token = workspaceManager.nativeManagedFocusToken,
              workspaceManager.workspace(for: token) == workspaceId
        else { return }

        deferredNiriFocusWarp = nil
        guard isManagedWindowDisplayable(token), intentLedger.allowsMouseToFocusedWarp(for: token) else { return }
        moveMouseToWindow(token, preferredFrame: preferredKeyboardFocusFrame(for: token))
    }

    func moveMouseToWindow(_ handle: WindowHandle, preferredFrame: CGRect? = nil) {
        moveMouseToWindow(handle.id, preferredFrame: preferredFrame)
    }

    func moveMouseToWindow(_ token: WindowToken, preferredFrame: CGRect? = nil) {
        guard !axEventHandler.suppressesMouseWarp(for: token) else {
            MouseTrace.record("focus-warp suppressed (pointer-intent) token=\(token)")
            return
        }
        guard let entry = workspaceManager.entry(for: token) else { return }
        guard let frame = preferredFrame ?? entry.axRef.flatMap(AXWindowService.framePreferFast)
            ?? settingsWindowManager.frame(for: token)
        else { return }

        let center = frame.center

        guard NSScreen.screens.contains(where: { $0.frame.contains(center) }) else {
            MouseTrace.record("focus-warp suppressed (off-screen) token=\(token) center=\(TraceFormat.point(center))")
            return
        }

        let mouse = currentMouseLocation()
        guard !frame.contains(mouse) else {
            MouseTrace.record(
                "focus-warp suppressed (cursor-inside) token=\(token) mouse=\(TraceFormat.point(mouse))"
            )
            return
        }

        MouseTrace.record("focus-warp token=\(token) center=\(TraceFormat.point(center))")
        warpMouseCursorPosition(ScreenCoordinateSpace.toWindowServer(point: center))
    }
}
