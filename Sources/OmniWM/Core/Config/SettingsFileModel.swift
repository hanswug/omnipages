// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

struct SettingsFileModel: Codable, Equatable {
    var general: General
    var focus: SettingsExport.Focus
    var monitors: Monitors?
    var gaps: SettingsExport.Gaps
    var niri: SettingsExport.Niri
    var dwindle: SettingsExport.Dwindle
    var sizing: SettingsExport.Sizing
    var borders: SettingsExport.Borders
    var overview: SettingsExport.Overview
    var workspaceBar: SettingsExport.WorkspaceBar
    var gestures: SettingsExport.Gestures
    var statusBar: SettingsExport.StatusBar
    var statusMenu: SettingsExport.StatusMenu
    var commandPalette: SettingsExport.CommandPalette
    var scratchpads: SettingsExport.Scratchpads
    var appearance: Appearance
    var hotkeys: [HotkeyBinding]
    var workspaces: [WorkspaceConfiguration]
    var appRules: [AppRule]
    var monitorBarOverrides: [MonitorBarSettings]
    var monitorOrientationOverrides: [MonitorOrientationSettings]
    var monitorNiriOverrides: [MonitorNiriSettings]
    var monitorDwindleOverrides: [MonitorDwindleSettings]
    var monitorGapOverrides: [MonitorGapSettings]
    var monitorBorderOverrides: [MonitorBorderSettings]
    var workspacePaddingPresets: [WorkspacePaddingPreset]
    var centerFloatingWindow: SettingsExport.CenterFloatingWindow

    struct General: Codable, Equatable {
        var hotkeysEnabled: Bool
        var hyperKeyModifiers: HyperKeyModifiers
        var defaultLayoutType: LayoutType
        var ipcEnabled: Bool
        var animationsEnabled: Bool
        var animationSpeed: Double?
        var hud: Bool?
        var focusBorderFadeIn: Bool?
        var focusBorderFadeInDuration: Double?
        var showSecureInputExplanation: Bool?
        var workspaceAutoBackAndForth: Bool?
        var workspaceSwitchWrapAround: Bool?
        var restoreReopenedAppWindows: Bool?
    }

    struct Monitors: Codable, Equatable {
        var ranking: [OutputId]
    }

    struct Appearance: Codable, Equatable {
        var tabRailAppIcons: Bool
        var tabRailMode: TabRailMode
        var tabRailPosition: TabRailPosition
    }
}

extension SettingsFileModel.General {
    fileprivate init(export: SettingsExport) {
        self.init(
            hotkeysEnabled: export.hotkeysEnabled,
            hyperKeyModifiers: export.hyperKeyModifiers,
            defaultLayoutType: export.defaultLayoutType,
            ipcEnabled: export.ipcEnabled,
            animationsEnabled: export.animationsEnabled,
            animationSpeed: AnimationSpeed.normalized(export.animationSpeed),
            hud: export.hud,
            focusBorderFadeIn: export.focusBorderFadeIn,
            focusBorderFadeInDuration: FocusBorderFadeDuration.normalized(export.focusBorderFadeInDuration),
            showSecureInputExplanation: export.showSecureInputExplanation,
            workspaceAutoBackAndForth: export.workspaceAutoBackAndForth,
            workspaceSwitchWrapAround: export.workspaceSwitchWrapAround,
            restoreReopenedAppWindows: export.restoreReopenedAppWindows
        )
    }

    func applyWorkspaceBehavior(to export: inout SettingsExport) {
        export.workspaceAutoBackAndForth = workspaceAutoBackAndForth ?? false
        export.workspaceSwitchWrapAround = workspaceSwitchWrapAround ?? true
        export.restoreReopenedAppWindows = restoreReopenedAppWindows ?? false
        export.focusBorderFadeIn = focusBorderFadeIn ?? false
        export.focusBorderFadeInDuration = FocusBorderFadeDuration.normalized(
            focusBorderFadeInDuration ?? FocusBorderFadeDuration.defaultValue
        )
    }
}

extension SettingsFileModel.Appearance {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tabRailAppIcons = try container.decodeIfPresent(Bool.self, forKey: .tabRailAppIcons) ?? false
        tabRailMode = try container.decodeIfPresent(TabRailMode.self, forKey: .tabRailMode) ?? .reserved
        tabRailPosition = try container.decodeIfPresent(TabRailPosition.self, forKey: .tabRailPosition) ?? .left
    }

    func apply(to export: inout SettingsExport) {
        export.tabRailAppIcons = tabRailAppIcons
        export.tabRailMode = tabRailMode
        export.tabRailPosition = tabRailPosition
    }
}

extension SettingsFileModel {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        general = try container.decode(General.self, forKey: .general)
        KeySymbolMapper.setHyperKeyModifiers(general.hyperKeyModifiers)
        focus = try container.decode(SettingsExport.Focus.self, forKey: .focus)
        focus.edgeNavigationInterval = FocusSettings.normalizedEdgeNavigationInterval(focus.edgeNavigationInterval)
        monitors = try container.decodeIfPresent(Monitors.self, forKey: .monitors)
        gaps = try container.decode(SettingsExport.Gaps.self, forKey: .gaps)
        niri = try container.decode(SettingsExport.Niri.self, forKey: .niri)
        niri.edgeGaps = niri.edgeGaps ?? true
        niri.moveWindowStacksIntoColumn = niri.moveWindowStacksIntoColumn ?? true
        dwindle = try container.decode(SettingsExport.Dwindle.self, forKey: .dwindle)
        sizing = try Self.decodeOptionalTable(.sizing, from: container) ?? .defaults()
        borders = try container.decode(SettingsExport.Borders.self, forKey: .borders)
        overview = try container.decode(SettingsExport.Overview.self, forKey: .overview)
        workspaceBar = try container.decode(SettingsExport.WorkspaceBar.self, forKey: .workspaceBar)
        gestures = try container.decode(SettingsExport.Gestures.self, forKey: .gestures)
        statusBar = try container.decode(SettingsExport.StatusBar.self, forKey: .statusBar)
        statusMenu = try Self.decodeStatusMenu(from: container)
        commandPalette = try Self.decodeOptionalTable(.commandPalette, from: container) ?? .init()
        scratchpads = try container.decode(SettingsExport.Scratchpads.self, forKey: .scratchpads)
        appearance = try container.decode(Appearance.self, forKey: .appearance)
        hotkeys = try Self.decodeHotkeys(from: container)
        workspaces = try container.decode([WorkspaceConfiguration].self, forKey: .workspaces)
        appRules = try container.decode([AppRule].self, forKey: .appRules)
        monitorBarOverrides = try container
            .decodeIfPresent([MonitorBarSettings].self, forKey: .monitorBarOverrides) ?? []
        monitorOrientationOverrides = try container.decodeIfPresent(
            [MonitorOrientationSettings].self,
            forKey: .monitorOrientationOverrides
        ) ?? []
        monitorNiriOverrides = try container
            .decodeIfPresent([MonitorNiriSettings].self, forKey: .monitorNiriOverrides) ?? []
        monitorDwindleOverrides = try container.decodeIfPresent(
            [MonitorDwindleSettings].self,
            forKey: .monitorDwindleOverrides
        ) ?? []
        monitorGapOverrides = try container
            .decodeIfPresent([MonitorGapSettings].self, forKey: .monitorGapOverrides) ?? []
        monitorBorderOverrides = try Self.decodeOptionalTable(.monitorBorderOverrides, from: container) ?? []
        workspacePaddingPresets = try Self.decodeOptionalTable(.workspacePaddingPresets, from: container) ?? []
        centerFloatingWindow = try Self.decodeOptionalTable(.centerFloatingWindow, from: container) ?? .init()
    }
}

extension SettingsFileModel {
    init(export: SettingsExport) {
        general = General(export: export)
        focus = export.focus
        focus.edgeNavigationInterval = FocusSettings.normalizedEdgeNavigationInterval(focus.edgeNavigationInterval)
        monitors = export.monitorRanking.isEmpty ? nil : Monitors(ranking: export.monitorRanking)
        gaps = export.gaps
        niri = export.niri
        dwindle = export.dwindle
        sizing = export.sizing
        borders = export.borders
        overview = export.overview
        workspaceBar = export.workspaceBar
        gestures = export.gestures
        statusBar = export.statusBar
        statusMenu = export.statusMenu
        commandPalette = export.commandPalette
        scratchpads = export.scratchpads
        appearance = Appearance(
            tabRailAppIcons: export.tabRailAppIcons,
            tabRailMode: export.tabRailMode,
            tabRailPosition: export.tabRailPosition
        )
        hotkeys = export.hotkeyBindings
        workspaces = export.workspaceConfigurations
        appRules = export.appRules
        monitorBarOverrides = export.monitorBarSettings
        monitorOrientationOverrides = export.monitorOrientationSettings
        monitorNiriOverrides = export.monitorNiriSettings
        monitorDwindleOverrides = export.monitorDwindleSettings
        monitorGapOverrides = export.monitorGapSettings
        monitorBorderOverrides = export.monitorBorderSettings
        workspacePaddingPresets = export.workspacePaddingPresets
        centerFloatingWindow = export.centerFloatingWindow
    }

    func toSettingsExport() -> SettingsExport {
        var export = SettingsExport(
            hotkeysEnabled: general.hotkeysEnabled,
            focus: focus,
            monitorRanking: monitors?.ranking ?? [],
            gaps: gaps,
            niri: niri,
            workspaceConfigurations: workspaces,
            defaultLayoutType: general.defaultLayoutType,
            borders: borders,
            overview: overviewForExport(),
            hotkeyBindings: hotkeys,
            hyperKeyModifiers: general.hyperKeyModifiers,
            workspaceBar: workspaceBar,
            scratchpads: scratchpads,
            monitorBarSettings: monitorBarOverrides,
            appRules: appRules,
            monitorOrientationSettings: monitorOrientationOverrides,
            monitorNiriSettings: monitorNiriOverrides,
            dwindle: dwindle,
            monitorDwindleSettings: monitorDwindleOverrides,
            monitorGapSettings: monitorGapOverrides,
            monitorBorderSettings: monitorBorderOverrides,
            ipcEnabled: general.ipcEnabled,
            gestures: gesturesForExport(),
            statusBar: statusBarForExport(),
            statusMenu: statusMenuForExport(),
            animationsEnabled: general.animationsEnabled,
            animationSpeed: AnimationSpeed.normalized(general.animationSpeed ?? 1),
            hud: general.hud ?? true,
            showSecureInputExplanation: general.showSecureInputExplanation ?? true,
            commandPalette: commandPalette
        )
        general.applyWorkspaceBehavior(to: &export)
        appearance.apply(to: &export)
        export.workspacePaddingPresets = workspacePaddingPresets
        export.sizing = sizing
        export.centerFloatingWindow = centerFloatingWindow
        return export
    }

    private func overviewForExport() -> SettingsExport.Overview {
        var overview = overview
        overview.enabled = overview.enabled ?? true
        overview.matchFocusBorder = overview.matchFocusBorder ?? true
        overview.invertScrollDirection = overview.invertScrollDirection ?? false
        overview.mouseScrollSpeed = overview.mouseScrollSpeed ?? 1
        return overview
    }

    private static func decodeHotkeys(
        from container: KeyedDecodingContainer<CodingKeys>
    ) throws -> [HotkeyBinding] {
        let persisted = try container.decode([PersistedHotkeyBinding].self, forKey: .hotkeys)
        return try HotkeyBindingRegistry.resolve(persisted)
    }

    private static func decodeStatusMenu(
        from container: KeyedDecodingContainer<CodingKeys>
    ) throws -> SettingsExport.StatusMenu {
        try container.decodeIfPresent(SettingsExport.StatusMenu.self, forKey: .statusMenu) ?? .defaults()
    }

    private static func decodeOptionalTable<Table: Decodable>(
        _ key: CodingKeys,
        from container: KeyedDecodingContainer<CodingKeys>
    ) throws -> Table? {
        try container.decodeIfPresent(Table.self, forKey: key)
    }

    private func statusMenuForExport() -> SettingsExport.StatusMenu {
        var statusMenu = statusMenu
        let defaults = SettingsExport.StatusMenu.defaults()
        statusMenu.showControls = statusMenu.showControls ?? defaults.showControls
        statusMenu.showControlHelp = statusMenu.showControlHelp ?? defaults.showControlHelp
        statusMenu.showMenuItems = statusMenu.showMenuItems ?? defaults.showMenuItems
        statusMenu.hiddenControls = statusMenu.hiddenControls ?? defaults.hiddenControls
        statusMenu.hiddenMenuItems = statusMenu.hiddenMenuItems ?? defaults.hiddenMenuItems
        return statusMenu
    }

    private func statusBarForExport() -> SettingsExport.StatusBar {
        var statusBar = statusBar
        statusBar.showIcon = statusBar.showIcon ?? true
        statusBar.showLayout = statusBar.showLayout ?? false
        statusBar.enabled = statusBar.enabled ?? true
        return statusBar
    }

    private func gesturesForExport() -> SettingsExport.Gestures {
        var gestures = gestures
        gestures.dwindleGroupDragAcrossDisplays = gestures.dwindleGroupDragAcrossDisplays ?? .group
        return gestures
    }
}
