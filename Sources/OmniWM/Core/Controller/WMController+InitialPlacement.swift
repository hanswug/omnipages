// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

struct InitialPlacementContext {
    let rung: WorkspacePlacementRung
    let anchor: InitialTabAnchor?

    init(_ rung: WorkspacePlacementRung, captured: borrowing WindowCreatePlacementContext) {
        self.rung = rung
        anchor = captured.initialPlacementAnchor
    }

    func tabAnchor(for window: WindowToken, in workspaceId: WorkspaceDescriptor.ID) -> WindowToken? {
        guard let anchor, anchor.workspaceId == workspaceId,
              anchor.activatingPID == nil || anchor.activatingPID == window.pid else { return nil }
        return anchor.token
    }
}

extension WMController {
    func initialPlacement(
        for token: WindowToken,
        metadata: borrowing ManagedReplacementMetadata,
        context: borrowing InitialPlacementContext
    ) -> NiriInitialPlacement? {
        guard metadata.mode == .tiling,
              context.rung != .existingEntry, context.rung != .structuralReplacement, context.rung != .trackedParent
        else { return nil }
        return newWindowPlacement(for: token, metadata: metadata, context: context)
    }

    func allowsInitialPlacement(for token: WindowToken) -> Bool {
        let topology = workspaceManager.spaceTopology
        return !topology.isWindowOnFullscreenSpace(token.windowId)
            && !topology.isWindowOnKnownInactiveSpace(token.windowId)
            && !workspaceManager.isAppHidden(pid: token.pid)
    }
}
