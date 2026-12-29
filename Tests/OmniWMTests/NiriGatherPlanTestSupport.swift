// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM

extension NiriGatherPlan {
    func patch(in workspaceId: WorkspaceDescriptor.ID) -> WorkspacePatch? {
        workspaces.first { $0.workspaceId == workspaceId }
    }

    func selection(in workspaceId: WorkspaceDescriptor.ID) -> NodeId? {
        patch(in: workspaceId)?.selectedNodeId
    }

    func activeColumnIndex(in workspaceId: WorkspaceDescriptor.ID) -> Int? {
        patch(in: workspaceId)?.activeColumnIndex
    }
}
