// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

extension WMController {
    func pageMap(on monitor: Monitor) -> BarPageMap? {
        guard let workspaceId = workspaceManager.visibleWorkspaceId(on: monitor.id) else { return nil }
        switch workspaceManager.activeLayoutKind(for: workspaceId) {
        case .niri: return columnsMap(of: workspaceId)
        case .dwindle: return tilesMap(of: workspaceId)
        }
    }

    private func columnsMap(of workspaceId: WorkspaceDescriptor.ID) -> BarPageMap? {
        guard let engine = niriEngine, let geometry = hudSizingGeometry(in: workspaceId) else { return nil }
        let state = workspaceManager.niriViewportState(for: workspaceId)
        let cut = engine.workspacePageCut(in: workspaceId, state: state, geometry: geometry)
        let rule = engine.newWindowRule(in: workspaceId)
        guard !cut.admitted.isEmpty else {
            return .columns(.init(
                pages: [],
                focused: nil,
                visibleCount: cut.visibleCount,
                landing: .newColumn(at: 0),
                joinsWhenFull: rule.joinsWhenFull
            ))
        }
        let target = NiriInsertionTarget(
            workspaceId: workspaceId,
            selectedNodeId: state.selectedNodeId,
            focusedToken: summonAnchorToken(in: workspaceId)
        )
        let landing: BarPageMap.Landing = switch engine.landingSpot(for: target) {
        case let .newColumn(index):
            .newColumn(at: cut.admitted.count { $0 < index })
        case let .joins(column, join):
            .joins(column: cut.admitted.count { $0 < column }, join == .stacked ? .stacked : .tabbed)
        }
        return .columns(.init(
            pages: cut.pages,
            focused: cut.focusedColumn,
            visibleCount: cut.visibleCount,
            landing: landing,
            onFocused: rule.place == .focused,
            joinsWhenFull: rule.joinsWhenFull
        ))
    }

    private func tilesMap(of workspaceId: WorkspaceDescriptor.ID) -> BarPageMap? {
        guard let engine = dwindleEngine else { return nil }
        guard let root = engine.root(for: workspaceId) else {
            return .tiles(.init(windowCount: 0, hasFocused: false, landing: nil))
        }
        let focused = engine.selectedNode(in: workspaceId)
        let landing: DwindleLandingSplit? = engine.landingSplit(in: workspaceId)
        var count = 0
        var hasFocused = false
        var side: BarPageMap.Side?
        func visit(_ node: DwindleNode) {
            switch node.kind {
            case let .leaf(content):
                guard content != nil else { return }
                count += 1
                if node === focused { hasFocused = true }
                if let landing, landing.leaf === node {
                    side = switch landing.orientation {
                    case .horizontal: landing.newFirst ? .left : .right
                    case .vertical: landing.newFirst ? .bottom : .top
                    }
                }
            case .split:
                for child in node.children {
                    visit(child)
                }
            }
        }
        visit(root)
        return .tiles(.init(windowCount: count, hasFocused: hasFocused, landing: side))
    }
}
