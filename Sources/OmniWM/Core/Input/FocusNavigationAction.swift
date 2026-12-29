// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation
import OmniWMIPC

enum FocusNavigationAction: Equatable, Hashable {
    case previous
    case windowOrWorkspaceDown
    case windowOrWorkspaceUp
    case columnFirst
    case columnLast
}

extension FocusNavigationAction {
    func actionDisplayName() -> String {
        switch self {
        case .previous: "Focus Previously Focused Window"
        case .columnFirst: "Focus First Column"
        case .columnLast: "Focus Last Column"
        case .windowOrWorkspaceDown: "Focus Window or Workspace Down"
        case .windowOrWorkspaceUp: "Focus Window or Workspace Up"
        }
    }

    func ipcCommandName() -> IPCCommandName? {
        switch self {
        case .previous:
            .focus(.previous)
        case .windowOrWorkspaceDown:
            .focus(.windowOrWorkspaceDown)
        case .windowOrWorkspaceUp:
            .focus(.windowOrWorkspaceUp)
        case .columnFirst:
            .focus(.columnFirst)
        case .columnLast:
            .focus(.columnLast)
        }
    }

    var compatibility: LayoutCompatibility {
        switch self {
        case .previous:
            .shared
        case .windowOrWorkspaceDown,
             .windowOrWorkspaceUp,
             .columnFirst,
             .columnLast:
            .niri
        }
    }
}
