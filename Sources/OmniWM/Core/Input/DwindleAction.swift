// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation
import OmniWMIPC

enum DwindleAction: Equatable, Hashable {
    case moveToRoot
    case toggleSplit
    case swapSplit
    case resizeAlongAxis(DwindleOrientation, Bool)
    case resizeFocusedWindow(Bool)
    case resizeInDirection(Direction)
}

extension DwindleAction {
    func actionDisplayName() -> String {
        switch self {
        case .moveToRoot: "Move to Root"
        case .toggleSplit: "Toggle Split"
        case .swapSplit: "Swap Split"
        case .resizeAlongAxis(.horizontal, true): "Wider"
        case .resizeAlongAxis(.horizontal, false): "Narrower"
        case .resizeAlongAxis(.vertical, true): "Taller"
        case .resizeAlongAxis(.vertical, false): "Shorter"
        case .resizeFocusedWindow(true): "Grow Focused Window"
        case .resizeFocusedWindow(false): "Shrink Focused Window"
        case let .resizeInDirection(direction): Self.resizeDisplayName(toward: direction)
        }
    }

    private static func resizeDisplayName(toward direction: Direction) -> String {
        switch direction {
        case .left: "Resize Left"
        case .right: "Resize Right"
        case .up: "Resize Up"
        case .down: "Resize Down"
        }
    }

    func ipcCommandName() -> IPCCommandName? {
        switch self {
        case .moveToRoot:
            .dwindle(.moveToRoot)
        case .toggleSplit:
            .dwindle(.toggleSplit)
        case .swapSplit:
            .dwindle(.swapSplit)
        case .resizeAlongAxis:
            .dwindle(.resize)
        case .resizeFocusedWindow:
            .dwindle(.resizeFocused)
        case .resizeInDirection:
            .dwindle(.resizeDirection)
        }
    }

    var compatibility: LayoutCompatibility {
        switch self {
        case .resizeAlongAxis:
            .shared
        case .moveToRoot,
             .toggleSplit,
             .swapSplit,
             .resizeFocusedWindow,
             .resizeInDirection:
            .dwindle
        }
    }
}
