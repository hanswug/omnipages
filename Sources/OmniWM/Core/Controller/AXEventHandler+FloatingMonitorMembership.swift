// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

@MainActor
extension AXEventHandler {
    func updateFloatingWindowGeometryAndMonitorMembership(
        entry: borrowing WindowState,
        frame: CGRect,
        sampledDisplays: [Monitor.ID: CGRect]? = nil
    ) {
        guard let controller else { return }
        let token = entry.token
        guard controller.workspaceManager.hiddenState(for: token) == nil else {
            return
        }

        let center = frame.center
        guard WMController.isMeaningfulAdmissionFrame(frame),
              frame.origin.x.isFinite,
              frame.origin.y.isFinite,
              frame.width.isFinite,
              frame.height.isFinite,
              center.x.isFinite,
              center.y.isFinite,
              let targetMonitor = center.monitorApproximation(
                  in: controller.workspaceManager.monitors
              )
        else {
            return
        }

        // A frame only says where a window was put if it was read among the displays we know. When one of them
        // comes or goes, macOS moves windows before we hear of it, and that isn't a move by hand.
        if let sampledDisplays {
            let knownDisplays = controller.workspaceManager.monitors.map { ($0.id, $0.frame) }
            guard sampledDisplays == Dictionary(knownDisplays, uniquingKeysWith: { first, _ in first }) else { return }
        }

        controller.workspaceManager.updateFloatingGeometry(
            frame: frame,
            for: token,
            referenceMonitor: targetMonitor
        )
        guard !controller.workspaceManager.isScratchpadToken(token),
              controller.workspaceManager.monitorId(for: entry.workspaceId) != targetMonitor.id,
              let targetWorkspace = controller.workspaceManager.activeWorkspaceOrFirst(
                  on: targetMonitor.id
              ),
              let handle = controller.workspaceManager.handle(for: token),
              targetWorkspace.id != entry.workspaceId
        else {
            return
        }

        controller.workspaceNavigationHandler.rebindFloatingWindow(
            handle: handle,
            toWorkspaceId: targetWorkspace.id,
            onMonitor: targetMonitor
        )
    }
}
