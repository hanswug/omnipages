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
        let projected = engine.projectedColumns(in: workspaceId)
        let admitted = projected.indices.filter { !projected[$0].windows.isEmpty }
        let visibleCount = engine.pageVisibleCount(in: workspaceId)
        guard !admitted.isEmpty else {
            return .columns(.init(pages: [], focused: nil, visibleCount: visibleCount, landing: .newColumn(at: 0)))
        }
        let cut = engine.pageCut(
            admitted.map { projected[$0] }, visibleCount: visibleCount, geometry: geometry, in: workspaceId
        )
        let state = workspaceManager.niriViewportState(for: workspaceId)
        let active = engine.projectedActiveColumnIndex(state: state, columns: projected, in: workspaceId)
        let target = NiriInsertionTarget(
            workspaceId: workspaceId,
            selectedNodeId: state.selectedNodeId,
            focusedToken: summonAnchorToken(in: workspaceId)
        )
        let landing: BarPageMap.Landing = switch engine.landingSpot(for: target) {
        case let .newColumn(index):
            .newColumn(at: admitted.count { $0 < index })
        case let .joins(column, join):
            .joins(column: admitted.count { $0 < column }, join == .stacked ? .stacked : .tabbed)
        }
        return .columns(.init(
            pages: cut.pages,
            focused: admitted.firstIndex(of: active),
            visibleCount: visibleCount,
            landing: landing
        ))
    }

    private func tilesMap(of workspaceId: WorkspaceDescriptor.ID) -> BarPageMap? {
        guard let engine = dwindleEngine else { return nil }
        guard let root = engine.root(for: workspaceId) else { return .tiles(nil) }
        let focused = engine.selectedNode(in: workspaceId)
        let landing: DwindleLandingSplit? = engine.landingSplit(in: workspaceId)
        func tile(_ node: DwindleNode) -> BarPageMap.Tile? {
            switch node.kind {
            case let .leaf(content):
                guard content != nil else { return nil }
                let side: BarPageMap.Side? = landing.flatMap { landing in
                    guard landing.leaf === node else { return nil }
                    return switch landing.orientation {
                    case .horizontal: landing.newFirst ? .left : .right
                    case .vertical: landing.newFirst ? .bottom : .top
                    }
                }
                return .window(isFocused: node === focused, landing: side)
            case let .split(orientation, ratio):
                let children = node.children.map(tile)
                guard children.count == 2, let first = children[0], let second = children[1] else {
                    return children.compactMap(\.self).first
                }
                return .split(
                    isSideBySide: orientation == .horizontal,
                    firstShare: engine.settings.ratioToFraction(ratio),
                    first: first,
                    second: second
                )
            }
        }
        return .tiles(tile(root))
    }
}
