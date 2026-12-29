// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

enum TabRailOwner: Hashable {
    case niriColumn(NodeId)
    case dwindleTile(DwindleTileId)

    var surfaceIdentifier: String {
        switch self {
        case let .niriColumn(id):
            "niri-column-\(id.uuid.uuidString)"
        case let .dwindleTile(id):
            "dwindle-tile-\(id.uuidString)"
        }
    }
}

struct TabRailKey: Hashable {
    let workspaceId: WorkspaceDescriptor.ID
    let owner: TabRailOwner
}
