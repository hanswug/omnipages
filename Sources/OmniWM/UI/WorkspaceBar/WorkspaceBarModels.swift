// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

struct WorkspaceBarItem: Identifiable, Equatable {
    let id: WorkspaceDescriptor.ID
    let name: String
    let rawName: String
    let isFocused: Bool
    let tiledWindows: [WorkspaceBarWindowItem]
    let floatingWindows: [WorkspaceBarWindowItem]
    var activePage: Int?

    init(
        id: WorkspaceDescriptor.ID,
        name: String,
        rawName: String,
        isFocused: Bool,
        tiledWindows: [WorkspaceBarWindowItem],
        floatingWindows: [WorkspaceBarWindowItem],
        activePage: Int? = nil
    ) {
        self.id = id
        self.name = name
        self.rawName = rawName
        self.isFocused = isFocused
        self.tiledWindows = tiledWindows
        self.floatingWindows = floatingWindows
        self.activePage = activePage
    }

    var windows: [WorkspaceBarWindowItem] {
        tiledWindows + floatingWindows
    }
}

struct WorkspaceBarProjection: Equatable {
    let items: [WorkspaceBarItem]
    let scratchpads: [WorkspaceBarScratchpadItem]
    var layoutWindowTargets = false
}

struct WorkspaceBarColumnMembership: Equatable, Sendable {
    let index: Int
    let isActiveTab: Bool
    let page: Int?

    init(index: Int, isActiveTab: Bool, page: Int? = nil) {
        self.index = index
        self.isActiveTab = isActiveTab
        self.page = page
    }
}

struct WorkspaceBarWindowItem: Identifiable, Equatable, @unchecked Sendable {
    let id: WindowToken
    let handle: WindowHandle
    let windowId: Int
    let appName: String
    let bundleId: String?
    let icon: NSImage?
    let isFocused: Bool
    let windowCount: Int
    let hiddenWindowCount: Int
    let allWindows: [WorkspaceBarWindowInfo]
    var column: WorkspaceBarColumnMembership?

    var isAppHidden: Bool {
        hiddenWindowCount == windowCount
    }

    static func == (lhs: WorkspaceBarWindowItem, rhs: WorkspaceBarWindowItem) -> Bool {
        lhs.id == rhs.id
            && lhs.handle === rhs.handle
            && lhs.windowId == rhs.windowId
            && lhs.appName == rhs.appName
            && lhs.bundleId == rhs.bundleId
            && lhs.icon === rhs.icon
            && lhs.isFocused == rhs.isFocused
            && lhs.windowCount == rhs.windowCount
            && lhs.hiddenWindowCount == rhs.hiddenWindowCount
            && lhs.allWindows == rhs.allWindows
            && lhs.column == rhs.column
    }
}

struct WorkspaceBarWindowInfo: Identifiable, Equatable, @unchecked Sendable {
    let id: WindowToken
    let handle: WindowHandle
    let windowId: Int
    let title: String
    let isFocused: Bool
    let isAppHidden: Bool
}

enum WorkspaceBarScratchpadPresentation: Equatable {
    case expanded
    case compact
}

struct WorkspaceBarScratchpadItem: Identifiable, Equatable {
    let index: Int
    let label: String?
    let windows: [WorkspaceBarWindowItem]
    let isVisible: Bool
    let isRevealed: Bool
    let presentation: WorkspaceBarScratchpadPresentation

    init(
        index: Int,
        label: String?,
        windows: [WorkspaceBarWindowItem],
        isVisible: Bool,
        isRevealed: Bool? = nil,
        presentation: WorkspaceBarScratchpadPresentation = .expanded
    ) {
        self.index = index
        self.label = label
        self.windows = windows
        self.isVisible = isVisible
        self.isRevealed = isRevealed ?? isVisible
        self.presentation = presentation
    }

    var id: Int {
        index
    }

    var name: String {
        label ?? String(index)
    }

    var isFocused: Bool {
        windows.contains(where: \.isFocused)
    }

    var windowCount: Int {
        windows.reduce(0) { $0 + $1.windowCount }
    }

    func presented(as presentation: WorkspaceBarScratchpadPresentation) -> Self {
        Self(
            index: index,
            label: label,
            windows: windows,
            isVisible: isVisible,
            isRevealed: isRevealed,
            presentation: presentation
        )
    }
}

struct WorkspaceBarSnapshot: Equatable {
    let projection: WorkspaceBarProjection
    let showLabels: Bool
    let backgroundOpacity: Double
    let transparentBackground: Bool
    let solidBlackBackground: Bool
    let barHeight: CGFloat
    let orientation: WorkspaceBarOrientation
    let secureInputActive: Bool

    init(
        projection: WorkspaceBarProjection,
        showLabels: Bool = false,
        backgroundOpacity: Double,
        transparentBackground: Bool = false,
        solidBlackBackground: Bool = false,
        barHeight: CGFloat,
        orientation: WorkspaceBarOrientation = .horizontal,
        secureInputActive: Bool = false
    ) {
        self.projection = projection
        self.showLabels = showLabels
        self.backgroundOpacity = backgroundOpacity
        self.transparentBackground = transparentBackground
        self.solidBlackBackground = solidBlackBackground
        self.barHeight = barHeight
        self.orientation = orientation
        self.secureInputActive = secureInputActive
    }

    var items: [WorkspaceBarItem] {
        projection.items
    }

    var scratchpads: [WorkspaceBarScratchpadItem] {
        projection.scratchpads
    }

    enum BackgroundStyle: Equatable {
        case transparent
        case solidBlack
        case material
    }

    var backgroundStyle: BackgroundStyle {
        if solidBlackBackground { return .solidBlack }
        if transparentBackground { return .transparent }
        return .material
    }
}

extension WorkspaceBarSnapshot {
    func windowItem(workspaceId: WorkspaceDescriptor.ID, token: WindowToken) -> WorkspaceBarWindowItem? {
        items.first { $0.id == workspaceId }?.windows.first { $0.id == token }
    }

    // IPC listeners do not carry page state, so channel diffing strips it while screen rendering keeps it.
    func withoutPageInfo() -> WorkspaceBarSnapshot {
        WorkspaceBarSnapshot(
            projection: projection.withoutPageInfo(),
            showLabels: showLabels,
            backgroundOpacity: backgroundOpacity,
            transparentBackground: transparentBackground,
            solidBlackBackground: solidBlackBackground,
            barHeight: barHeight,
            orientation: orientation,
            secureInputActive: secureInputActive
        )
    }
}

extension WorkspaceBarProjection {
    fileprivate func withoutPageInfo() -> WorkspaceBarProjection {
        WorkspaceBarProjection(
            items: items.map { $0.withoutPageInfo(keepColumn: layoutWindowTargets) },
            scratchpads: scratchpads,
            layoutWindowTargets: layoutWindowTargets
        )
    }
}

extension WorkspaceBarItem {
    fileprivate func withoutPageInfo(keepColumn: Bool) -> WorkspaceBarItem {
        WorkspaceBarItem(
            id: id,
            name: name,
            rawName: rawName,
            isFocused: isFocused,
            tiledWindows: tiledWindows.map { $0.withoutPageInfo(keepColumn: keepColumn) },
            floatingWindows: floatingWindows.map { $0.withoutPageInfo(keepColumn: keepColumn) },
            activePage: nil
        )
    }
}

extension WorkspaceBarWindowItem {
    fileprivate func withoutPageInfo(keepColumn: Bool) -> WorkspaceBarWindowItem {
        var copy = self
        if keepColumn {
            if let column {
                copy.column = WorkspaceBarColumnMembership(index: column.index, isActiveTab: column.isActiveTab)
            }
        } else {
            copy.column = nil
        }
        return copy
    }
}
