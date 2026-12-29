// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation

extension WMController {
    var capturesFocusedTabAnchor: Bool {
        hasNewWindowRules
    }

    func newWindowPlacement(
        for token: WindowToken,
        metadata: borrowing ManagedReplacementMetadata,
        context: borrowing InitialPlacementContext
    ) -> NiriInitialPlacement? {
        guard hasNewWindowRules, allowsInitialPlacement(for: token),
              let placement = newWindowAnchor(for: token, in: metadata.workspaceId, context: context),
              !workspaceManager.hasPreparedAdmissionRestore(for: token, metadata: metadata)
        else { return nil }
        return placement
    }

    func newWindowAnchor(
        for token: WindowToken,
        in workspaceId: WorkspaceDescriptor.ID,
        context: borrowing InitialPlacementContext
    ) -> NiriInitialPlacement? {
        guard hasNewWindowRules, workspaceManager.activeLayoutKind(for: workspaceId) == .niri,
              let anchor = context.tabAnchor(for: token, in: workspaceId)
        else { return nil }
        return NiriInitialPlacement(workspaceId: workspaceId, anchor: anchor)
    }
}
