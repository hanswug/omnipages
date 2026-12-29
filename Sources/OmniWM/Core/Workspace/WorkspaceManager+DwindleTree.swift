// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

extension WorkspaceManager {
    func dwindleTreeAccess(for workspaceId: WorkspaceDescriptor.ID) -> DwindleTreeAccess {
        guard activeLayoutKind(for: workspaceId) == .dwindle, let engine = dwindleEngine else { return .unavailable }
        let installed = engine.windowCount(in: workspaceId)
        guard installed == windowQueries.tokens(in: workspaceId, mode: .tiling).count else { return .unavailable }
        return installed <= DwindleLayoutEngine.treeMemberLimit ? .ready(engine) : .tooLarge
    }
}
