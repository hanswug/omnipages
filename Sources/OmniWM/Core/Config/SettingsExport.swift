// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation
import OmniWMIPC

struct SettingsExport: Equatable {
    var hotkeysEnabled: Bool
    var focus: Focus
    var monitorRanking: [OutputId]
    var gaps: Gaps

    var niri: Niri

    var workspaceConfigurations: [WorkspaceConfiguration]
    var defaultLayoutType: LayoutType

    var borders: Borders

    var overview: Overview
    var workspaceAutoBackAndForth = false
    var workspaceSwitchWrapAround = true
    var restoreReopenedAppWindows = false

    var hotkeyBindings: [HotkeyBinding]
    var hyperKeyModifiers: HyperKeyModifiers

    var workspaceBar: WorkspaceBar
    var scratchpads: Scratchpads
    var monitorBarSettings: [MonitorBarSettings]

    var appRules: [AppRule]
    var monitorOrientationSettings: [MonitorOrientationSettings]
    var monitorNiriSettings: [MonitorNiriSettings]

    var dwindle: Dwindle
    var monitorDwindleSettings: [MonitorDwindleSettings]

    var monitorGapSettings: [MonitorGapSettings]
    var monitorBorderSettings: [MonitorBorderSettings] = []
    var workspacePaddingPresets: [WorkspacePaddingPreset] = []
    var sizing = Sizing.defaults()
    var centerFloatingWindow = CenterFloatingWindow()

    var ipcEnabled: Bool
    var gestures: Gestures
    var statusBar: StatusBar
    var statusMenu = StatusMenu.defaults()
    var animationsEnabled: Bool
    var animationSpeed: Double
    var hud = true
    var focusBorderFadeIn = false
    var focusBorderFadeInDuration = FocusBorderFadeDuration.defaultValue
    var showSecureInputExplanation = true

    var commandPalette = CommandPalette()

    var tabRailAppIcons = false
    var tabRailMode = TabRailMode.reserved
    var tabRailPosition = TabRailPosition.left

    struct Focus: Codable, Equatable {
        var followsMouse: Bool
        var followsMouseOnlyFullyVisible: Bool = false
        var parkingEdgeMasksEnabled: Bool = true
        var edgeNavigationEnabled: Bool = true
        var edgeNavigationInterval: Double
        var raiseOnMouseFocus: Bool
        var lockModifier: FocusLockModifier
        var moveMouseToFocusedWindow: Bool
        var followsWindowToMonitor: Bool
        var crossesMonitorAtEdge: Bool
        var moveCrossesMonitorAtEdge: Bool
    }

    struct Gaps: Codable, Equatable {
        var size: Double
        var fullscreenUsesOuterGaps: Bool
        var outer: OuterGaps
    }

    struct OuterGaps: Codable, Equatable {
        var left: Double
        var right: Double
        var top: Double
        var bottom: Double
    }

    struct Niri: Codable, Equatable {
        var visibleContainerCount: Int
        var infiniteLoop: Bool
        var defaultContainerPrimarySpan: NiriContainerPrimarySpanOverride?
        var edgeGaps: Bool?
        var moveWindowStacksIntoColumn: Bool?
    }

    struct Dwindle: Codable, Equatable {
        var smartSplit: Bool
        var defaultSplitRatio: Double
        var splitWidthMultiplier: Double
        var useGlobalGaps: Bool
        var moveToRootStable: Bool
    }

    struct Sizing: Codable, Equatable {
        var presets: [Double]?
        var stepPercent: Int?
    }

    struct Overview: Codable, Equatable {
        var enabled: Bool?
        var zoom: Double
        var backdrop: SettingsColor
        var windowBorders: OverviewWindowBorders
        var matchFocusBorder: Bool?
        var invertScrollDirection: Bool?
        var mouseScrollSpeed: Double?
        var mouseButton: Int64?
    }

    struct OverviewWindowBorders: Codable, Equatable {
        var normal: SettingsColor
        var hovered: SettingsColor
        var selected: SettingsColor
    }

    struct Borders: Codable, Equatable {
        var focusFeedback: IPCFocusFeedbackMode
        var width: Double
        var color: SettingsColor
        var darkColor: SettingsColor?
        var gradient: BorderGradient?
        var glow: BorderGlow?
        var floatingColor: SettingsColor?
        var floatingDarkColor: SettingsColor?
        var aboveWindows: Bool?
        var inactiveWindowDimming: InactiveWindowDimming?
    }

    struct Gestures: Codable, Equatable {
        var scrollEnabled: Bool
        var scrollSensitivity: Double
        var scrollModifierKey: ScrollModifierKey
        var fingerCount: ThreeOrFourFingerCount
        var invertDirection: Bool
        var trackpadScrollStyle: TrackpadScrollStyle
        var dwindleGroupDragAcrossDisplays: DwindleGroupDrag? = .group
        var mouseWheelSensitivity: Double? = 1.0
    }

    struct StatusBar: Codable, Equatable {
        var showWorkspaceName: Bool
        var showAppNames: Bool
        var useWorkspaceId: Bool
        var showIcon: Bool? = true
        var showLayout: Bool? = false
        var enabled: Bool? = true
    }

    struct StatusMenu: Codable, Equatable {
        var showControls: Bool?
        var showControlHelp: Bool?
        var showMenuItems: Bool?
        var hiddenControls: [String]?
        var hiddenMenuItems: [String]?

        static func defaults() -> Self {
            Self(
                showControls: true,
                showControlHelp: true,
                showMenuItems: true,
                hiddenControls: [],
                hiddenMenuItems: []
            )
        }
    }

    struct Scratchpads: Codable, Equatable {
        var labels: [String: String]
        var autoHide = false
        var autoMove = false
        var autoMoveSlots: [ScratchpadAutoMove] = []
    }
}

extension SettingsExport.Scratchpads {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        labels = try container.decode([String: String].self, forKey: .labels)
        autoHide = try container.decodeIfPresent(Bool.self, forKey: .autoHide) ?? false
        autoMove = try container.decodeIfPresent(Bool.self, forKey: .autoMove) ?? false
        autoMoveSlots = try container
            .decodeIfPresent([SettingsExport.ScratchpadAutoMove].self, forKey: .autoMoveSlots) ?? []
    }
}

extension SettingsExport.Focus {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        followsMouse = try container.decode(Bool.self, forKey: .followsMouse)
        followsMouseOnlyFullyVisible = try container.decodeIfPresent(Bool.self, forKey: .followsMouseOnlyFullyVisible)
            ?? Self.defaults().followsMouseOnlyFullyVisible
        parkingEdgeMasksEnabled = try container.decodeIfPresent(Bool.self, forKey: .parkingEdgeMasksEnabled)
            ?? Self.defaults().parkingEdgeMasksEnabled
        edgeNavigationEnabled = try container.decodeIfPresent(Bool.self, forKey: .edgeNavigationEnabled)
            ?? Self.defaults().edgeNavigationEnabled
        edgeNavigationInterval = try container.decodeIfPresent(Double.self, forKey: .edgeNavigationInterval)
            ?? Self.defaults().edgeNavigationInterval
        raiseOnMouseFocus = try container.decode(Bool.self, forKey: .raiseOnMouseFocus)
        lockModifier = try container.decode(FocusLockModifier.self, forKey: .lockModifier)
        moveMouseToFocusedWindow = try container.decode(Bool.self, forKey: .moveMouseToFocusedWindow)
        followsWindowToMonitor = try container.decode(Bool.self, forKey: .followsWindowToMonitor)
        crossesMonitorAtEdge = try container.decode(Bool.self, forKey: .crossesMonitorAtEdge)
        moveCrossesMonitorAtEdge = try container.decode(Bool.self, forKey: .moveCrossesMonitorAtEdge)
    }
}
