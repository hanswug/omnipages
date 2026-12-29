// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension MouseEventHandler {
    nonisolated static let fusionDoubleClickArmRadius: CGFloat = 8

    nonisolated static func takesFusionDoubleClick(_ flags: CGEventFlags) -> Bool {
        flags.isDisjoint(with: relevantModifierFlags)
    }

    nonisolated static func asksAboutFusionDoubleClick(
        clickCount: Int64,
        flags: CGEventFlags,
        armedAt: CGPoint?,
        location: CGPoint
    ) -> Bool {
        guard clickCount == 2, takesFusionDoubleClick(flags), let armedAt else { return false }
        return hypot(location.x - armedAt.x, location.y - armedAt.y) <= fusionDoubleClickArmRadius
    }

    nonisolated static let coveringWindowLayers = 0 ..< Int(CGWindowLevelForKey(.dockWindow))

    nonisolated static func topmostWindowId(at location: CGPoint) -> Int? {
        guard let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] else { return nil }
        return topmostWindowId(
            in: windows,
            at: ScreenCoordinateSpace.toWindowServer(point: location),
            ownPid: ProcessInfo.processInfo.processIdentifier
        )
    }

    nonisolated static func topmostWindowId(in windows: [[String: Any]], at point: CGPoint, ownPid: pid_t) -> Int? {
        for window in windows {
            guard let windowId = window[kCGWindowNumber as String] as? Int,
                  let pid = window[kCGWindowOwnerPID as String] as? pid_t, pid != ownPid,
                  let layer = window[kCGWindowLayer as String] as? Int, coveringWindowLayers.contains(layer),
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.contains(point)
            else { continue }
            return windowId
        }
        return nil
    }

    func armFusionDoubleClick(
        at location: CGPoint,
        modifiers: CGEventFlags,
        clickCount: Int64,
        in strip: inout PressedStrip?
    ) {
        var armed = false
        if clickCount == 1, Self.takesFusionDoubleClick(modifiers), let pressed = strip {
            if pressed.layoutKind == .dwindle {
                let hit = dwindlePressHit(at: location, in: pressed.workspaceId)
                strip?.doubleClick = .dwindle(hit)
                armed = hit?.zone != nil
            } else {
                let candidate = lookUpFusionDoubleClickCandidate(at: location, in: pressed)
                armed = candidate != nil
            }
        }
        let armedAt: CGPoint? = armed ? location : nil
        guard armedAt != inputTapThread.filterSnapshot.fusionDoubleClickArmedAt else { return }
        inputTapThread.updateFilterSnapshot { $0.fusionDoubleClickArmedAt = armedAt }
    }

    func handleFusionDoubleClick(at location: CGPoint, modifiers: CGEventFlags) -> Bool {
        guard Self.takesFusionDoubleClick(modifiers),
              !isInputSuppressed,
              !shouldBlockOwnWindowInput(at: location),
              tapInputs.capturedInteractionButton == nil,
              liveDragSession?.carriedWindow == nil,
              let strip = pressedStrip(at: location)
        else { return false }
        if strip.layoutKind == .dwindle {
            return handleDwindleDoubleClick(at: location, in: strip.workspaceId)
        }
        guard let target = fusionDoubleClickTarget(at: location, in: strip) else { return false }
        clearNativeTitleBarDrag()
        controller?.noteUserAction()
        performFusionDoubleClick(on: target)
        tapInputs.capturedInteractionButton = .left
        return true
    }

    struct FusionDoubleClickCandidate {
        let hit: FusionDoubleClickHit
        let engine: NiriLayoutEngine
        let workspaceId: WorkspaceDescriptor.ID
        let orientation: Monitor.Orientation
    }

    private struct FusionDoubleClickTarget {
        let handle: WindowHandle
        let workspaceId: WorkspaceDescriptor.ID
    }

    private func lookUpFusionDoubleClickCandidate(
        at location: CGPoint,
        in strip: PressedStrip
    ) -> FusionDoubleClickCandidate? {
        guard strip.layoutKind == .niri,
              let controller,
              canHandleManagedMouseInteraction(controller: controller),
              let engine = controller.niriEngine,
              let monitor = controller.workspaceManager.monitor(for: strip.workspaceId)
        else { return nil }
        let orientation = resolvedNiriOrientation(engine: engine, workspaceId: strip.workspaceId, monitor: monitor)
        guard let hit = engine.fusionDoubleClickHit(
                  at: location,
                  in: strip.workspaceId,
                  gap: controller.innerGap(for: monitor),
                  bounds: monitor.visibleFrame
              ),
              controller.workspaceManager.entry(for: hit.window.token)?.mode == .tiling
        else { return nil }
        return FusionDoubleClickCandidate(
            hit: hit, engine: engine, workspaceId: strip.workspaceId, orientation: orientation
        )
    }

    func isTitleBarDoubleClick(on token: WindowToken, at location: CGPoint) -> Bool {
        guard let controller else { return false }
        let window = controller.workspaceManager.withEntry(token) { $0.axRef?.element } ?? nil
        return TitleBarHitTest.isTitleBar(titleBarHitProvider((token.pid, window), location))
    }

    private func fusionDoubleClickTarget(at location: CGPoint, in strip: PressedStrip) -> FusionDoubleClickTarget? {
        guard let candidate = lookUpFusionDoubleClickCandidate(at: location, in: strip),
              let handle = controller?.workspaceManager.handle(for: candidate.hit.window.token),
              candidate.engine.column(of: candidate.hit.window) != nil,
              candidate.hit.zone == .titleBar,
              isTitleBarDoubleClick(on: candidate.hit.window.token, at: location)
        else { return nil }
        return FusionDoubleClickTarget(
            handle: handle,
            workspaceId: candidate.workspaceId
        )
    }

    private func performFusionDoubleClick(on target: FusionDoubleClickTarget) {
        guard let controller else { return }
        let layout = controller.niriLayoutHandler
        let changeStart = layout.layoutChangeStart(in: target.workspaceId)
        defer { layout.recordLayoutChange(since: changeStart) }
        layout.performWindowSizing(on: .window(target.handle)) { engine, window, context, viewport in
            guard let column = engine.findColumn(containing: window, in: context.workspaceId) else { return nil }
            guard engine.toggleColumnFullSpanAndBack(column, context: context, state: &viewport)
            else { return nil }
            return .containerPrimarySpanChanged
        }
    }
}
