// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

extension SettingsStore {
    func toExport() -> SettingsExport {
        var export = SettingsExport(
            hotkeysEnabled: hotkeysEnabled,
            focus: focus.export(),
            monitorRanking: monitors.ranking,
            gaps: gaps.export(),
            niri: niri.export(),
            workspaceConfigurations: workspaces.configurations,
            defaultLayoutType: workspaces.defaultLayoutType,
            borders: borders.export(),
            overview: overview.export(),
            hotkeyBindings: hotkeyBindings,
            hyperKeyModifiers: hyperKeyModifiers,
            workspaceBar: workspaceBar.export(),
            scratchpads: scratchpadsExport(),
            monitorBarSettings: workspaceBar.monitorOverrides,
            appRules: appRules,
            monitorOrientationSettings: monitors.orientationOverrides,
            monitorNiriSettings: niri.monitorOverrides,
            dwindle: dwindle.export(),
            monitorDwindleSettings: dwindle.monitorOverrides,
            monitorGapSettings: gaps.monitorOverrides.filter(\.hasOverrides),
            monitorBorderSettings: borders.monitorOverrides,
            workspacePaddingPresets: gaps.paddingPresets,
            ipcEnabled: ipcEnabled,
            gestures: gestures.export(),
            statusBar: statusBar.export(),
            statusMenu: statusMenu.export(),
            animationsEnabled: animationsEnabled,
            animationSpeed: animationSpeed,
            hud: hud,
            showSecureInputExplanation: showSecureInputExplanation,
            commandPalette: commandPalette.export()
        )
        workspaces.exportBehavior(into: &export)
        exportAppearance(into: &export)
        export.centerFloatingWindow = centerFloatingWindow
        export.sizing = sizing.export()
        return export
    }

    private func exportAppearance(into export: inout SettingsExport) {
        export.tabRailAppIcons = tabRailAppIcons
        export.tabRailMode = tabRailMode
        export.tabRailPosition = tabRailPosition
    }

    func applyServiceSettings(_ export: SettingsExport) {
        ipcEnabled = export.ipcEnabled
        gestures.apply(export.gestures)
        statusBar.apply(export.statusBar)
        statusMenu.apply(export.statusMenu)
        animationsEnabled = export.animationsEnabled
        animationSpeed = export.animationSpeed
        hud = export.hud
        showSecureInputExplanation = export.showSecureInputExplanation
        commandPalette.apply(export.commandPalette)

        tabRailAppIcons = export.tabRailAppIcons
        tabRailMode = export.tabRailMode
        tabRailPosition = export.tabRailPosition
    }
}
