// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

struct NiriInitialPlacement {
    let workspaceId: WorkspaceDescriptor.ID
    let anchor: WindowToken?
}

struct NiriInsertionTarget {
    let workspaceId: WorkspaceDescriptor.ID
    let selectedNodeId: NodeId?
    let focusedToken: WindowToken?
    var anchor: WindowToken?
    var join: NiriArrivalJoin?
}

extension NiriLayoutEngine {
    func noteInitialPlacement(_ placement: NiriInitialPlacement, for token: WindowToken) {
        initialPlacements[token] = placement
    }

    func hasInitialPlacement(in workspaceId: WorkspaceDescriptor.ID) -> Bool {
        guard !initialPlacements.isEmpty else { return false }
        for placement in initialPlacements.values where placement.workspaceId == workspaceId { return true }
        return false
    }

    func discardInitialPlacement(for token: WindowToken, keeping workspaceId: WorkspaceDescriptor.ID? = nil) {
        if !initialPlacements.isEmpty, let placement = initialPlacements[token], placement.workspaceId != workspaceId {
            initialPlacements.removeValue(forKey: token)
        }
    }

    func syncWindowsWithInitialPlacement(
        _ tokens: [WindowToken],
        target: NiriInsertionTarget,
        unpositionedPlacements: [WindowToken: PersistedNiriPlacement]?,
        allowsInitialPlacement: Bool,
        sizing: (WindowToken) -> NiriContainerSizingState?
    ) {
        assertSanctionedMutation()
        let workspaceId = target.workspaceId
        let state = ensureState(for: workspaceId)
        _ = removeAbsentWindows(tokens, from: state, in: workspaceId)

        if allowsInitialPlacement, let unpositionedPlacements {
            for token in tokens where state.nodesByToken[token] == nil {
                guard let restore = unpositionedPlacements[token] else { continue }
                _ = addSyncedWindow(
                    token, target: target, sizing: sizing(token), restore: restore
                )
            }
        }

        for token in tokens {
            let placement = initialPlacements.removeValue(forKey: token)
            guard state.nodesByToken[token] == nil else { continue }
            var arrivalTarget = target
            if allowsInitialPlacement, let placement, placement.workspaceId == workspaceId,
               !isExcludedFromProjection(token, in: workspaceId)
            {
                arrivalTarget.anchor = placement.anchor
            }

            _ = addSyncedWindow(
                token, target: arrivalTarget, sizing: sizing(token), restore: unpositionedPlacements?[token]
            )
        }
    }
}
