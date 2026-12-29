// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

enum LayoutReason: Codable, Equatable {
    case standard
    case nativeFullscreen
}

enum HiddenReason: Equatable {
    case workspaceInactive
    case layoutTransient(HideSide)
    case scratchpad
}

struct HiddenState: Equatable {
    static func proportionalPosition(topLeft: CGPoint, in frame: CGRect) -> CGPoint {
        let width = max(1, frame.width)
        let height = max(1, frame.height)
        let x = (topLeft.x - frame.minX) / width
        let y = (frame.maxY - topLeft.y) / height
        return CGPoint(x: min(max(0, x), 1), y: min(max(0, y), 1))
    }

    let proportionalPosition: CGPoint
    let referenceMonitorId: Monitor.ID?
    let reason: HiddenReason

    var workspaceInactive: Bool {
        if case .workspaceInactive = reason {
            return true
        }
        return false
    }

    var offscreenSide: HideSide? {
        if case let .layoutTransient(side) = reason {
            return side
        }
        return nil
    }

    var isScratchpad: Bool {
        if case .scratchpad = reason {
            return true
        }
        return false
    }

    init(
        proportionalPosition: CGPoint,
        referenceMonitorId: Monitor.ID?,
        reason: HiddenReason
    ) {
        self.proportionalPosition = proportionalPosition
        self.referenceMonitorId = referenceMonitorId
        self.reason = reason
    }

    init(
        proportionalPosition: CGPoint,
        referenceMonitorId: Monitor.ID?,
        workspaceInactive: Bool,
        offscreenSide: HideSide? = nil
    ) {
        self.proportionalPosition = proportionalPosition
        self.referenceMonitorId = referenceMonitorId
        if workspaceInactive {
            reason = .workspaceInactive
        } else if let offscreenSide {
            reason = .layoutTransient(offscreenSide)
        } else {
            reason = .scratchpad
        }
    }
}
