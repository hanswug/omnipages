// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMIPC

extension SettingsExport {
    static func defaults() -> SettingsExport {
        SettingsExport(
            hotkeysEnabled: true,
            focus: Focus.defaults(),
            monitorRanking: [],
            gaps: Gaps.defaults(),
            niri: Niri.defaults(),
            workspaceConfigurations: BuiltInSettingsDefaults.workspaceConfigurations,
            defaultLayoutType: .niri,
            borders: Borders.defaults(),
            overview: Overview.defaults(),
            hotkeyBindings: HotkeyBindingRegistry.defaults(),
            hyperKeyModifiers: .default,
            workspaceBar: WorkspaceBar.defaults(),
            scratchpads: Scratchpads(labels: [:]),
            monitorBarSettings: [],
            appRules: BuiltInSettingsDefaults.appRules,
            monitorOrientationSettings: [],
            monitorNiriSettings: [],
            dwindle: Dwindle.defaults(),
            monitorDwindleSettings: [],
            monitorGapSettings: [],
            ipcEnabled: false,
            gestures: Gestures.defaults(),
            statusBar: StatusBar.defaults(),
            statusMenu: StatusMenu.defaults(),
            animationsEnabled: true,
            animationSpeed: 1,
            tabRailAppIcons: false,
            tabRailMode: .reserved,
            tabRailPosition: .left
        )
    }
}

extension SettingsExport.Focus {
    static func defaults() -> Self {
        Self(
            followsMouse: false,
            edgeNavigationInterval: 1.5,
            raiseOnMouseFocus: false,
            lockModifier: .off,
            moveMouseToFocusedWindow: false,
            followsWindowToMonitor: false,
            crossesMonitorAtEdge: false,
            moveCrossesMonitorAtEdge: false
        )
    }
}

extension SettingsExport.Gaps {
    static func defaults() -> Self {
        Self(
            size: 16,
            fullscreenUsesOuterGaps: false,
            outer: SettingsExport.OuterGaps(left: 0, right: 0, top: 0, bottom: 0)
        )
    }
}

extension SettingsExport.Niri {
    static func defaults() -> Self {
        Self(
            visibleContainerCount: 2,
            infiniteLoop: false,
            defaultContainerPrimarySpan: 0.5,
            edgeGaps: true,
            moveWindowStacksIntoColumn: true
        )
    }
}

extension SettingsExport.Dwindle {
    static func defaults() -> Self {
        Self(
            smartSplit: false,
            defaultSplitRatio: 1.0,
            splitWidthMultiplier: 1.0,
            useGlobalGaps: true,
            moveToRootStable: true
        )
    }
}

extension SettingsExport.Sizing {
    static func defaults() -> Self {
        Self(
            presets: BuiltInSettingsDefaults.sizePresets,
            stepPercent: BuiltInSettingsDefaults.resizeStepPercent
        )
    }
}

extension SettingsExport.Overview {
    static func defaults() -> Self {
        Self(
            enabled: true,
            zoom: 1.0,
            backdrop: SettingsColor(red: 0.05, green: 0.05, blue: 0.08, alpha: 0),
            windowBorders: SettingsExport.OverviewWindowBorders(
                normal: SettingsColor(red: 0.3, green: 0.3, blue: 0.35, alpha: 0.5),
                hovered: SettingsColor(red: 0.4, green: 0.6, blue: 1.0, alpha: 1.0),
                selected: SettingsColor(red: 0.3, green: 0.8, blue: 0.4, alpha: 1.0)
            ),
            matchFocusBorder: true,
            invertScrollDirection: false,
            mouseScrollSpeed: 1.0
        )
    }
}

extension SettingsExport.Borders {
    static func defaults() -> Self {
        Self(
            focusFeedback: .border,
            width: 5.0,
            color: SettingsColor(
                red: 0.084585202284378935,
                green: 1.0,
                blue: 0.97930003794467602,
                alpha: 1.0
            ),
            darkColor: nil,
            gradient: nil,
            glow: nil,
            floatingColor: nil,
            floatingDarkColor: nil,
            aboveWindows: false,
            inactiveWindowDimming: .default
        )
    }
}

extension SettingsExport.Gestures {
    static func defaults() -> Self {
        Self(
            scrollEnabled: true,
            scrollSensitivity: 5.0,
            scrollModifierKey: .optionShift,
            fingerCount: .three,
            invertDirection: true,
            trackpadScrollStyle: .snap,
            dwindleGroupDragAcrossDisplays: .group,
            mouseWheelSensitivity: 1.0
        )
    }
}

extension SettingsExport.StatusBar {
    static func defaults() -> Self {
        Self(
            showWorkspaceName: false,
            showAppNames: false,
            useWorkspaceId: false
        )
    }
}
