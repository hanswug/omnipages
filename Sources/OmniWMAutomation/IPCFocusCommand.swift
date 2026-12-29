// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

public enum IPCFocusCommandName: String, CaseIterable, Hashable, Sendable {
    case spatial = "focus"
    case previous = "focus-previous"
    case windowOrWorkspaceDown = "focus-window-or-workspace-down"
    case windowOrWorkspaceUp = "focus-window-or-workspace-up"
    case columnFirst = "focus-column-first"
    case columnLast = "focus-column-last"
}

public enum IPCFocusCommand: Equatable, Sendable {
    case spatial(direction: IPCDirection)
    case previous
    case windowOrWorkspaceDown
    case windowOrWorkspaceUp
    case columnFirst
    case columnLast

    public var name: IPCFocusCommandName {
        switch self {
        case .spatial:
            .spatial
        case .previous:
            .previous
        case .windowOrWorkspaceDown:
            .windowOrWorkspaceDown
        case .windowOrWorkspaceUp:
            .windowOrWorkspaceUp
        case .columnFirst:
            .columnFirst
        case .columnLast:
            .columnLast
        }
    }

    init(name: IPCFocusCommandName, arguments: borrowing IPCCommandArgumentSource)
        throws(IPCCommandRequestConstructionError)
    {
        switch name {
        case .spatial:
            self = try .spatial(direction: arguments.direction())
        case .previous:
            self = try arguments.requireNoArguments(.previous)
        case .windowOrWorkspaceDown:
            self = try arguments.requireNoArguments(.windowOrWorkspaceDown)
        case .windowOrWorkspaceUp:
            self = try arguments.requireNoArguments(.windowOrWorkspaceUp)
        case .columnFirst:
            self = try arguments.requireNoArguments(.columnFirst)
        case .columnLast:
            self = try arguments.requireNoArguments(.columnLast)
        }
    }
}
