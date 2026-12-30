// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

/// When an app quits, macOS brings the app used before it to the front. If all that app has is a
/// hidden scratchpad window, the keys would go to a window nobody sees. The quit and the
/// activation are reported in either order, so each remembers when it happened.
struct HiddenScratchpadFallback {
    static let window: TimeInterval = 1

    var appQuitAt: TimeInterval?
    var hiddenActivationAt: TimeInterval?

    static func isRecent(_ time: TimeInterval?, now: TimeInterval) -> Bool {
        time.map { now - $0 <= window } ?? false
    }
}

extension AXEventHandler {
    func releasesKeyboardInsteadOfActivating(_ entry: borrowing WindowState) -> Bool {
        guard let controller, entry.hiddenState?.isScratchpad == true,
              controller.intentLedger.activeManagedRequest == nil
        else { return false }
        let now = ProcessInfo.processInfo.systemUptime
        hiddenScratchpadFallback.hiddenActivationAt = now
        guard HiddenScratchpadFallback.isRecent(hiddenScratchpadFallback.appQuitAt, now: now),
              let workspaceId = controller.scratchpadTarget()?.workspaceId,
              controller.showsNoWindow(in: workspaceId)
        else { return false }
        releaseKeyboard(in: workspaceId)
        return true
    }

    func releaseKeyboardAfterAppQuit(affecting workspaces: Set<WorkspaceDescriptor.ID>) {
        guard let controller, let workspaceId = controller.scratchpadTarget()?.workspaceId,
              workspaces.contains(workspaceId)
        else { return }
        let now = ProcessInfo.processInfo.systemUptime
        hiddenScratchpadFallback.appQuitAt = now
        guard HiddenScratchpadFallback.isRecent(hiddenScratchpadFallback.hiddenActivationAt, now: now),
              let focused = controller.workspaceManager.selectedManagedToken,
              controller.workspaceManager.hiddenState(for: focused)?.isScratchpad == true,
              controller.intentLedger.activeManagedRequest == nil,
              controller.showsNoWindow(in: workspaceId)
        else { return }
        releaseKeyboard(in: workspaceId)
    }

    func releaseKeyboard(in workspaceId: WorkspaceDescriptor.ID) {
        guard let controller, controller.hasStartedServices, !controller.isLockScreenActive else { return }
        hiddenScratchpadFallback = HiddenScratchpadFallback()
        invalidateActivationObservations()
        _ = controller.resolveAndSetWorkspaceFocusToken(for: workspaceId)
        let intent = controller.intentLedger.registerActivateApp(pid: getpid())
        controller.deadlineWheel.schedule(intentId: intent.id, after: IntentLedger.activationSettleDeadline)
        controller.workspaceNavigationHandler.clearManagedFocusAfterEmptyWorkspaceSwitch()
        controller.windowFocusOperations.takeKeyboard()
    }
}

extension WMController {
    func showsNoWindow(
        in workspaceId: WorkspaceDescriptor.ID,
        excluding tokens: Set<WindowToken> = []
    ) -> Bool {
        workspaceManager.entries(in: workspaceId).allSatisfy {
            tokens.contains($0.token) || !isManagedWindowDisplayable($0.token)
        }
    }
}
