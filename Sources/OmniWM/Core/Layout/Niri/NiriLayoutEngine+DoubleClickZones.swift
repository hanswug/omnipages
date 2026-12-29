// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

enum FusionDoubleClickZone: Equatable {
    case titleBar
}

struct FusionDoubleClickHit {
    let window: NiriWindow
    let zone: FusionDoubleClickZone
}

extension NiriLayoutEngine {
    static let doubleClickEdgeInset: CGFloat = 4
    static let doubleClickEdgeOutset: CGFloat = 6
    static let doubleClickTitleBarDepth: CGFloat = 52

    static func fusionDoubleClickZone(
        at point: CGPoint,
        in frame: CGRect,
        gap _: CGFloat,
        bounds: CGRect
    ) -> FusionDoubleClickZone? {
        guard bounds.contains(point),
              frame.contains(point),
              point.x >= frame.minX + doubleClickEdgeInset,
              point.x < frame.maxX - doubleClickEdgeInset,
              point.y >= frame.minY + doubleClickEdgeInset,
              point.y < frame.maxY - doubleClickEdgeInset,
              point.y >= frame.maxY - doubleClickTitleBarDepth
        else { return nil }
        return .titleBar
    }

    func fusionDoubleClickHit(
        at point: CGPoint,
        in workspaceId: WorkspaceDescriptor.ID,
        gap: CGFloat,
        bounds: CGRect
    ) -> FusionDoubleClickHit? {
        for column in projectedColumns(in: workspaceId) {
            for window in column.windows {
                guard isProjectedFocusableWindow(window, in: workspaceId),
                      !window.isFullscreen,
                      let frame = window.renderedFrame ?? window.frame,
                      let zone = Self.fusionDoubleClickZone(at: point, in: frame, gap: gap, bounds: bounds)
                else { continue }
                return FusionDoubleClickHit(window: window, zone: zone)
            }
        }
        return nil
    }
}
