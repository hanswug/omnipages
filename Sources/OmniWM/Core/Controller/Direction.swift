// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

enum Direction: String, Codable {
    case left, right, up, down

    var displayName: String {
        switch self {
        case .left: "Left"
        case .right: "Right"
        case .up: "Up"
        case .down: "Down"
        }
    }

    func primaryStep(for orientation: Monitor.Orientation) -> Int? {
        switch orientation {
        case .horizontal:
            switch self {
            case .right: 1
            case .left: -1
            case .up,
                 .down: nil
            }
        case .vertical:
            switch self {
            case .up: 1
            case .down: -1
            case .left,
                 .right: nil
            }
        }
    }

    func secondaryStep(for orientation: Monitor.Orientation) -> Int? {
        switch orientation {
        case .horizontal:
            switch self {
            case .up: 1
            case .down: -1
            case .left,
                 .right: nil
            }
        case .vertical:
            switch self {
            case .right: 1
            case .left: -1
            case .up,
                 .down: nil
            }
        }
    }
}

enum WindowMoveOutcome {
    case movedWithinWorkspace
    case atWorkspaceEdge
    case blocked
}
