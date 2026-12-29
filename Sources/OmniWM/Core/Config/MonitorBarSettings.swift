// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

struct MonitorBarSettings: MonitorSettingsType {
    let id: UUID
    var monitorName: String
    var monitorDisplayUUID: String?
    var monitorDisplayId: CGDirectDisplayID?

    var enabled: Bool?
    var showLabels: Bool?
    var showFloatingWindows: Bool?
    var deduplicateAppIcons: Bool?
    var hideEmptyWorkspaces: Bool?
    var reserveLayoutSpace: Bool?
    var autoHide: Bool?
    var notchMode: WorkspaceBarNotchMode?
    var fillLeftOfNotchWidth: WorkspaceBarFillWidth?
    var fullWidth: Bool?
    var fullWidthNotchMode: WorkspaceBarFullWidthNotchMode?
    var fullWidthIgnoresDock: Bool?
    var position: WorkspaceBarPosition?
    var windowLevel: WorkspaceBarWindowLevel?
    var height: Double?
    var backgroundOpacity: Double?
    var transparentBackground: Bool?
    var solidBlackBackground: Bool?
    var xOffset: Double?
    var yOffset: Double?

    init(
        id: UUID = UUID(),
        monitorName: String,
        monitorDisplayUUID: String? = nil,
        monitorDisplayId: CGDirectDisplayID? = nil,
        enabled: Bool? = nil,
        showLabels: Bool? = nil,
        showFloatingWindows: Bool? = nil,
        deduplicateAppIcons: Bool? = nil,
        hideEmptyWorkspaces: Bool? = nil,
        reserveLayoutSpace: Bool? = nil,
        autoHide: Bool? = nil,
        notchMode: WorkspaceBarNotchMode? = nil,
        fillLeftOfNotchWidth: WorkspaceBarFillWidth? = nil,
        fullWidth: Bool? = nil,
        fullWidthNotchMode: WorkspaceBarFullWidthNotchMode? = nil,
        fullWidthIgnoresDock: Bool? = nil,
        position: WorkspaceBarPosition? = nil,
        windowLevel: WorkspaceBarWindowLevel? = nil,
        height: Double? = nil,
        backgroundOpacity: Double? = nil,
        transparentBackground: Bool? = nil,
        solidBlackBackground: Bool? = nil,
        xOffset: Double? = nil,
        yOffset: Double? = nil
    ) {
        self.id = id
        self.monitorName = monitorName
        self.monitorDisplayUUID = DisplayUUID.canonical(monitorDisplayUUID)
        self.monitorDisplayId = monitorDisplayId
        self.enabled = enabled
        self.showLabels = showLabels
        self.showFloatingWindows = showFloatingWindows
        self.deduplicateAppIcons = deduplicateAppIcons
        self.hideEmptyWorkspaces = hideEmptyWorkspaces
        self.reserveLayoutSpace = reserveLayoutSpace
        self.autoHide = autoHide
        self.notchMode = notchMode
        self.fillLeftOfNotchWidth = fillLeftOfNotchWidth
        self.fullWidth = fullWidth
        self.fullWidthNotchMode = fullWidthNotchMode
        self.fullWidthIgnoresDock = fullWidthIgnoresDock
        self.position = position
        self.windowLevel = windowLevel
        self.height = height
        self.backgroundOpacity = backgroundOpacity
        self.transparentBackground = transparentBackground
        self.solidBlackBackground = solidBlackBackground
        self.xOffset = xOffset
        self.yOffset = yOffset
    }

    private enum CodingKeys: String, CodingKey {
        case id, monitorName, monitorDisplayUUID, monitorDisplayId
        case enabled, showLabels, showFloatingWindows, deduplicateAppIcons
        case autoHide
        case hideEmptyWorkspaces, reserveLayoutSpace, notchMode, fillLeftOfNotchWidth, position
        case windowLevel
        case fullWidth, fullWidthNotchMode, fullWidthIgnoresDock
        case height, backgroundOpacity, transparentBackground, solidBlackBackground, xOffset, yOffset
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        monitorName = try container.decode(String.self, forKey: .monitorName)
        monitorDisplayUUID = try DisplayUUID.decode(from: container, forKey: .monitorDisplayUUID)
        monitorDisplayId = try container.decodeIfPresent(CGDirectDisplayID.self, forKey: .monitorDisplayId)
        enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled)
        showLabels = try container.decodeIfPresent(Bool.self, forKey: .showLabels)
        showFloatingWindows = try container.decodeIfPresent(Bool.self, forKey: .showFloatingWindows)
        deduplicateAppIcons = try container.decodeIfPresent(Bool.self, forKey: .deduplicateAppIcons)
        hideEmptyWorkspaces = try container.decodeIfPresent(Bool.self, forKey: .hideEmptyWorkspaces)
        reserveLayoutSpace = try container.decodeIfPresent(Bool.self, forKey: .reserveLayoutSpace)
        autoHide = try container.decodeIfPresent(Bool.self, forKey: .autoHide)
        notchMode = try container.decodeIfPresent(WorkspaceBarNotchMode.self, forKey: .notchMode)
        fillLeftOfNotchWidth = try container.decodeIfPresent(WorkspaceBarFillWidth.self, forKey: .fillLeftOfNotchWidth)
        fullWidth = try container.decodeIfPresent(Bool.self, forKey: .fullWidth)
        fullWidthNotchMode = try container.decodeIfPresent(
            WorkspaceBarFullWidthNotchMode.self,
            forKey: .fullWidthNotchMode
        )
        fullWidthIgnoresDock = try container.decodeIfPresent(Bool.self, forKey: .fullWidthIgnoresDock)
        position = try container.decodeIfPresent(WorkspaceBarPosition.self, forKey: .position)
        windowLevel = try container.decodeIfPresent(WorkspaceBarWindowLevel.self, forKey: .windowLevel)
        height = try container.decodeIfPresent(Double.self, forKey: .height)
        backgroundOpacity = try container.decodeIfPresent(Double.self, forKey: .backgroundOpacity)
        transparentBackground = try container.decodeIfPresent(Bool.self, forKey: .transparentBackground)
        solidBlackBackground = try container.decodeIfPresent(Bool.self, forKey: .solidBlackBackground)
        xOffset = try container.decodeIfPresent(Double.self, forKey: .xOffset)
        yOffset = try container.decodeIfPresent(Double.self, forKey: .yOffset)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(monitorName, forKey: .monitorName)
        try DisplayUUID.encode(
            monitorDisplayUUID,
            displayId: monitorDisplayId,
            to: &container,
            uuidKey: .monitorDisplayUUID,
            displayIdKey: .monitorDisplayId
        )
        try container.encodeIfPresent(enabled, forKey: .enabled)
        try container.encodeIfPresent(showLabels, forKey: .showLabels)
        try container.encodeIfPresent(showFloatingWindows, forKey: .showFloatingWindows)
        try container.encodeIfPresent(deduplicateAppIcons, forKey: .deduplicateAppIcons)
        try container.encodeIfPresent(hideEmptyWorkspaces, forKey: .hideEmptyWorkspaces)
        try container.encodeIfPresent(reserveLayoutSpace, forKey: .reserveLayoutSpace)
        try container.encodeIfPresent(autoHide, forKey: .autoHide)
        try container.encodeIfPresent(notchMode, forKey: .notchMode)
        try container.encodeIfPresent(fillLeftOfNotchWidth, forKey: .fillLeftOfNotchWidth)
        try container.encodeIfPresent(fullWidth, forKey: .fullWidth)
        try container.encodeIfPresent(fullWidthNotchMode, forKey: .fullWidthNotchMode)
        try container.encodeIfPresent(fullWidthIgnoresDock, forKey: .fullWidthIgnoresDock)
        try container.encodeIfPresent(position, forKey: .position)
        try container.encodeIfPresent(windowLevel, forKey: .windowLevel)
        try container.encodeIfPresent(height, forKey: .height)
        try container.encodeIfPresent(backgroundOpacity, forKey: .backgroundOpacity)
        try container.encodeIfPresent(transparentBackground, forKey: .transparentBackground)
        try container.encodeIfPresent(solidBlackBackground, forKey: .solidBlackBackground)
        try container.encodeIfPresent(xOffset, forKey: .xOffset)
        try container.encodeIfPresent(yOffset, forKey: .yOffset)
    }
}

struct ResolvedBarSettings: Equatable {
    let enabled: Bool
    let showLabels: Bool
    let showFloatingWindows: Bool
    let deduplicateAppIcons: Bool
    let hideEmptyWorkspaces: Bool
    let excludedBundleIDs: Set<String>
    let reserveLayoutSpace: Bool
    var autoHide = false
    var edgeReveal = true
    let notchMode: WorkspaceBarNotchMode
    var fillLeftOfNotchWidth: WorkspaceBarFillWidth?
    var fullWidth = false
    var fullWidthNotchMode = WorkspaceBarFullWidthNotchMode.rightOfNotch
    var fullWidthIgnoresDock = false
    let position: WorkspaceBarPosition
    let windowLevel: WorkspaceBarWindowLevel
    let height: Double
    let backgroundOpacity: Double
    let transparentBackground: Bool
    let solidBlackBackground: Bool
    let xOffset: Double
    let yOffset: Double
    let accentColor: SettingsColor?
    let textColor: SettingsColor?
    var backgroundColor: SettingsColor?
}
