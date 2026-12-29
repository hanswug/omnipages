// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation

extension MouseEventHandler {
    func supportsColumnScroll(_ layoutType: LayoutType, in controller: WMController) -> Bool {
        switch layoutType {
        case .niri,
             .defaultLayout:
            controller.niriEngine != nil
        case .dwindle:
            false
        }
    }

    func gestureColumnScrollAxis(
        workspaceId: WorkspaceDescriptor.ID,
        monitor: Monitor,
        supportsColumnScroll: Bool
    ) -> SwipeAxis {
        guard let engine = controller?.niriEngine, supportsColumnScroll else { return .horizontal }
        return resolvedNiriOrientation(engine: engine, workspaceId: workspaceId, monitor: monitor) == .horizontal
            ? .horizontal
            : .vertical
    }
}
