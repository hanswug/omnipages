// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation
import OmniWMIPC

enum WindowMovementAction: Equatable, Hashable {
    case downOrToWorkspaceDown
    case upOrToWorkspaceUp
    case consumeOrExpelLeft
    case consumeOrExpelRight
}

extension WindowMovementAction {
    func actionDisplayName() -> String {
        switch self {
        case .downOrToWorkspaceDown: "Move Window Down or to Workspace Down"
        case .upOrToWorkspaceUp: "Move Window Up or to Workspace Up"
        case .consumeOrExpelLeft: "Consume or Expel Window Left"
        case .consumeOrExpelRight: "Consume or Expel Window Right"
        }
    }

    func ipcCommandName() -> IPCCommandName? {
        switch self {
        case .downOrToWorkspaceDown:
            .windowMovement(.downOrToWorkspaceDown)
        case .upOrToWorkspaceUp:
            .windowMovement(.upOrToWorkspaceUp)
        case .consumeOrExpelLeft:
            .windowMovement(.consumeOrExpelLeft)
        case .consumeOrExpelRight:
            .windowMovement(.consumeOrExpelRight)
        }
    }

    var compatibility: LayoutCompatibility {
        switch self {
        case .downOrToWorkspaceDown,
             .upOrToWorkspaceUp,
             .consumeOrExpelLeft,
             .consumeOrExpelRight:
            .niri
        }
    }
}
