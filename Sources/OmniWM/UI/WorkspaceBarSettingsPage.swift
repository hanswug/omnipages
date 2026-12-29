// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import SwiftUI

struct WorkspaceBarSettingsPage: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController

    @State private var selectedMonitor: MonitorOverrideTarget.ID?
    @State private var connectedMonitors: [Monitor] = Monitor.current()

    init(settings: SettingsStore, controller: WMController, selectedMonitor: MonitorOverrideTarget.ID? = nil) {
        _settings = Bindable(settings)
        _controller = Bindable(controller)
        _selectedMonitor = State(initialValue: selectedMonitor)
    }

    // What the bar paints when no colour is set: the dark window background.
    static let defaultBackground = SettingsColor(red: 0.12, green: 0.12, blue: 0.12, alpha: 1)

    var body: some View {
        let choices = MonitorOverrideTarget.choices(
            monitors: connectedMonitors,
            layers: [settings.workspaceBar.monitorOverrides]
        )
        let selected = choices.first { $0.id == selectedMonitor }
        Form {
            MonitorScopeSection(
                selection: $selectedMonitor,
                choices: choices,
                rows: settings.workspaceBar.monitorOverrides,
                field: .monitorBarOverrides,
                reset: { monitor in
                    WorkspaceBarPageData.resetAllOverrides(
                        for: monitor,
                        in: &settings.workspaceBar.monitorOverrides
                    )
                    controller.updateWorkspaceBarSettings()
                }
            )

            if let monitor = selected {
                MonitorWorkspaceBarSettingsSection(
                    settings: settings,
                    controller: controller,
                    monitor: monitor,
                    automaticFillWidth: automaticFillWidth(for: monitor.monitor)
                )
            } else {
                GlobalWorkspaceBarSettingsSection(
                    settings: settings,
                    controller: controller,
                    automaticFillWidth: automaticFillWidth(for: nil)
                )
                WorkspaceBarExcludedAppsSection(
                    settings: settings,
                    controller: controller
                )
                WorkspaceBarIconOverridesSection(
                    settings: settings,
                    controller: controller
                )
            }
        }
        .formStyle(.grouped)
        .onAppear { connectedMonitors = Monitor.current() }
        .onReceive(
            NotificationCenter.default
                .publisher(for: NSApplication.didChangeScreenParametersNotification)
        ) { _ in
            connectedMonitors = Monitor.current()
        }
    }

    private func automaticFillWidth(for monitor: Monitor?) -> Double {
        if let target = monitor ?? connectedMonitors.first(where: \.isMain) ?? connectedMonitors.first {
            return Double(WorkspaceBarGeometry.automaticFillLeftOfNotchWidth(on: target))
        }
        return 300
    }
}

private struct GlobalWorkspaceBarSettingsSection: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController
    let automaticFillWidth: Double

    var body: some View {
        Section("Workspace Bar") {
            Toggle("Show Workspace Bar", isOn: binding(\.enabled) { controller.setWorkspaceBarEnabled($0) })
                .id("Show Workspace Bar")
                .settingsField(.workspaceBarEnabled)
            Toggle("Show Workspace Names", isOn: binding(\.showLabels))
                .id("Show Workspace Names")
                .settingsField(.workspaceBarShowLabels)
            Toggle("Show Floating Windows", isOn: binding(\.showFloatingWindows))
                .id("Show Floating Windows")
                .settingsField(.workspaceBarShowFloatingWindows)
            Toggle("One Icon per App", isOn: binding(\.deduplicateAppIcons))
                .id("One Icon per App")
                .settingsField(.workspaceBarDeduplicateAppIcons)
            Toggle("Hide Empty Workspaces", isOn: binding(\.hideEmptyWorkspaces))
                .id("Hide Empty Workspaces")
                .settingsField(.workspaceBarHideEmptyWorkspaces)
            Toggle("Hide in Native Full Screen", isOn: binding(\.hideInNativeFullscreen))
                .id("Hide in Native Full Screen")
                .settingsField(.workspaceBarHideInNativeFullscreen)
        }
        .id("Workspace Bar")

        Section("Position & Layout") {
            Picker("Position", selection: binding(\.position)) {
                ForEach(WorkspaceBarPageData.positions(including: settings.workspaceBar.position)) { position in
                    Text(position.displayName).tag(position)
                }
            }
            .id("Position")
            .settingsField(.workspaceBarPosition)

            LabeledContent("Height") {
                Stepper("\(Int(settings.workspaceBar.height)) pt", value: binding(\.height), in: 20 ... 48, step: 2)
            }
            .id("Height")
            .settingsField(.workspaceBarHeight)

            Picker("Window Level", selection: binding(\.windowLevel)) {
                ForEach(WorkspaceBarWindowLevel.allCases) { level in
                    Text(level.displayName).tag(level)
                }
            }
            .id("Window Level")
            .settingsField(.workspaceBarWindowLevel)

            Toggle("Reserve Layout Space", isOn: binding(\.reserveLayoutSpace))
                .id("Reserve Layout Space")
                .settingsField(.workspaceBarReserveLayoutSpace)

            Toggle("Full Width", isOn: binding(\.fullWidth))
                .id("Full Width")
                .settingsField(.workspaceBarFullWidth)

            Toggle("Full Width Ignores Dock", isOn: binding(\.fullWidthIgnoresDock))
                .id("Full Width Ignores Dock")
                .settingsField(.workspaceBarFullWidthIgnoresDock)

            SettingsSliderRow(
                field: .init(.workspaceBarXOffset),
                label: "X Offset",
                value: binding(\.xOffset),
                range: -200 ... 200,
                step: 5,
                valueText: "\(Int(settings.workspaceBar.xOffset)) pt",
                valueWidth: 56
            )
            .id("X Offset")

            SettingsSliderRow(
                field: .init(.workspaceBarYOffset),
                label: "Y Offset",
                value: binding(\.yOffset),
                range: -200 ... 200,
                step: 5,
                valueText: "\(Int(settings.workspaceBar.yOffset)) pt",
                valueWidth: 56
            )
            .id("Y Offset")
        }
        .id("Position & Layout")

        Section("Notch") {
            Picker("Notch Mode", selection: drawn(\.notchMode, WorkspaceBarPageData.drawn)) {
                ForEach(WorkspaceBarPageData.offeredNotchModes) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .id("Notch Mode")
            .settingsField(.workspaceBarNotchMode)

            Picker("Full-Width Notch Mode", selection: drawn(\.fullWidthNotchMode, WorkspaceBarPageData.drawn)) {
                ForEach(WorkspaceBarPageData.offeredFullWidthNotchModes) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .id("Full-Width Notch Mode")
            .settingsField(.workspaceBarFullWidthNotchMode)

            FillLeftOfNotchWidthRows(
                width: Binding(
                    get: { [settings] in settings.workspaceBar.fillLeftOfNotchWidth ?? .auto },
                    set: { [settings, controller] value in
                        settings.workspaceBar.fillLeftOfNotchWidth = value
                        controller.updateWorkspaceBarSettings()
                    }
                ),
                automaticWidth: automaticFillWidth
            )
            .id("Fill Width")
            .settingsField(.workspaceBarFillLeftOfNotchWidth)
        }
        .id("Notch")

        Section("Auto-Hide & Reveal") {
            Toggle("Auto-Hide", isOn: binding(\.autoHide))
                .id("Auto-Hide")
                .settingsField(.workspaceBarAutoHide)

            SettingsSliderRow(
                field: .init(.workspaceBarAutoHideRevealDelayMilliseconds),
                label: "Reveal Delay",
                value: binding(\.autoHideRevealDelayMilliseconds),
                range: 0 ... 1000,
                step: 25,
                valueText: "\(Int(settings.workspaceBar.autoHideRevealDelayMilliseconds)) ms",
                valueWidth: 56
            )
            .id("Reveal Delay")

            SettingsSliderRow(
                field: .init(.workspaceBarAutoHideHideDelayMilliseconds),
                label: "Hide Delay",
                value: binding(\.autoHideHideDelayMilliseconds),
                range: 0 ... 1000,
                step: 25,
                valueText: "\(Int(settings.workspaceBar.autoHideHideDelayMilliseconds)) ms",
                valueWidth: 56
            )
            .id("Hide Delay")

            Toggle("Edge Reveal", isOn: binding(\.edgeReveal))
                .id("Edge Reveal")
                .settingsField(.workspaceBarEdgeReveal)

            Picker("Reveal Key", selection: binding(\.revealModifier)) {
                ForEach(WorkspaceBarPageData.revealModifiers, id: \.self) { modifier in
                    Text(WorkspaceBarPageData.revealModifierLabel(modifier)).tag(modifier)
                }
            }
            .id("Reveal Key")
            .settingsField(.workspaceBarRevealModifier)

            SettingsSliderRow(
                field: .init(.workspaceBarRevealHoldMilliseconds),
                label: "Reveal Hold Time",
                value: binding(\.revealHoldMilliseconds),
                range: 0 ... 1000,
                step: 25,
                valueText: "\(Int(settings.workspaceBar.revealHoldMilliseconds)) ms",
                valueWidth: 56
            )
            .id("Reveal Hold Time")
        }
        .id("Auto-Hide & Reveal")

        Section("Appearance") {
            Toggle("Transparent Background", isOn: binding(\.transparentBackground))
                .id("Transparent Background")
                .settingsField(.workspaceBarTransparentBackground)

            Toggle("Solid Black Background", isOn: binding(\.solidBlackBackground))
                .id("Solid Black Background")
                .settingsField(.workspaceBarSolidBlackBackground)
        }
        .id("Appearance")

        Section("Colors") {
            BorderColorOverrideRow(
                title: "Background Color",
                color: binding(\.backgroundColor),
                initialColor: WorkspaceBarSettingsPage.defaultBackground,
                inheritance: "Default"
            )
            .settingsField(.workspaceBarBackgroundColor)
            SettingsSliderRow(
                label: "Background Opacity",
                value: binding(\.backgroundOpacity),
                range: 0 ... 1,
                step: 0.05,
                valueText: settings.workspaceBar.backgroundOpacity
                    .formatted(.percent.precision(.fractionLength(0))),
                valueWidth: 56
            )
            .id("Background Opacity")
            .settingsField(.workspaceBarBackgroundOpacity)
            BorderColorOverrideRow(
                title: "Text Color",
                color: binding(\.textColor),
                initialColor: SettingsColor(red: 1, green: 1, blue: 1, alpha: 1),
                inheritance: "Automatic: follows the background"
            )
            .settingsField(.workspaceBarTextColor)
        }
    }

    private func drawn<Value>(
        _ path: ReferenceWritableKeyPath<WorkspaceBarSettings, Value>, _ shown: @escaping (Value) -> Value
    ) -> Binding<Value> {
        let stored = binding(path)
        return Binding(get: { shown(stored.wrappedValue) }, set: { stored.wrappedValue = $0 })
    }

    private func binding<Value>(
        _ path: ReferenceWritableKeyPath<WorkspaceBarSettings, Value>,
        apply: ((Value) -> Void)? = nil
    ) -> Binding<Value> {
        Binding(
            get: { [settings] in settings.workspaceBar[keyPath: path] },
            set: { [settings, controller] value in
                settings.workspaceBar[keyPath: path] = value
                if let apply { apply(value) } else { controller.updateWorkspaceBarSettings() }
            }
        )
    }
}

private struct MonitorWorkspaceBarSettingsSection: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController
    let monitor: MonitorOverrideTarget
    let automaticFillWidth: Double

    private func setOverride<Value>(
        _ keyPath: WritableKeyPath<MonitorBarSettings, Value?>,
        to value: Value?
    ) {
        WorkspaceBarPageData.setOverride(
            keyPath,
            to: value,
            for: monitor,
            in: &settings.workspaceBar.monitorOverrides
        )
        controller.updateWorkspaceBarSettings()
    }

    private func resetOverride<Value>(
        _ keyPath: WritableKeyPath<MonitorBarSettings, Value?>
    ) {
        WorkspaceBarPageData.resetOverride(
            keyPath,
            for: monitor,
            in: &settings.workspaceBar.monitorOverrides
        )
        controller.updateWorkspaceBarSettings()
    }

    var body: some View {
        let existing = monitor.settings(in: settings.workspaceBar.monitorOverrides)
        let row = existing?.id.uuidString
        let ms = existing ?? MonitorBarSettings(monitorName: monitor.name)

        Section("Workspace Bar") {
            OverridableToggle(
                field: .init(.monitorBarOverrides, row: row, leaf: "enabled"),
                label: "Show Workspace Bar",
                value: ms.enabled,
                globalValue: settings.workspaceBar.enabled,
                onChange: { setOverride(\.enabled, to: $0) },
                onReset: { resetOverride(\.enabled) }
            )

            OverridableToggle(
                field: .init(.monitorBarOverrides, row: row, leaf: "showLabels"),
                label: "Show Workspace Names",
                value: ms.showLabels,
                globalValue: settings.workspaceBar.showLabels,
                onChange: { setOverride(\.showLabels, to: $0) },
                onReset: { resetOverride(\.showLabels) }
            )

            OverridableToggle(
                field: .init(.monitorBarOverrides, row: row, leaf: "showFloatingWindows"),
                label: "Show Floating Windows",
                value: ms.showFloatingWindows,
                globalValue: settings.workspaceBar.showFloatingWindows,
                onChange: { setOverride(\.showFloatingWindows, to: $0) },
                onReset: { resetOverride(\.showFloatingWindows) }
            )

            OverridableToggle(
                field: .init(.monitorBarOverrides, row: row, leaf: "deduplicateAppIcons"),
                label: "One Icon per App",
                value: ms.deduplicateAppIcons,
                globalValue: settings.workspaceBar.deduplicateAppIcons,
                onChange: { setOverride(\.deduplicateAppIcons, to: $0) },
                onReset: { resetOverride(\.deduplicateAppIcons) }
            )

            OverridableToggle(
                field: .init(.monitorBarOverrides, row: row, leaf: "hideEmptyWorkspaces"),
                label: "Hide Empty Workspaces",
                value: ms.hideEmptyWorkspaces,
                globalValue: settings.workspaceBar.hideEmptyWorkspaces,
                onChange: { setOverride(\.hideEmptyWorkspaces, to: $0) },
                onReset: { resetOverride(\.hideEmptyWorkspaces) }
            )
        }
        .id("Workspace Bar")

        Section("Position & Layout") {
            OverridablePicker(
                field: .init(.monitorBarOverrides, row: row, leaf: "position"),
                label: "Position",
                value: ms.position,
                globalValue: settings.workspaceBar.position,
                options: WorkspaceBarPageData.positions(including: ms.position ?? settings.workspaceBar.position),
                displayName: \.displayName,
                onChange: { setOverride(\.position, to: $0) },
                onReset: { resetOverride(\.position) }
            )

            OverridableSlider(
                field: .init(.monitorBarOverrides, row: row, leaf: "height"),
                label: "Height",
                value: ms.height,
                globalValue: settings.workspaceBar.height,
                range: 20 ... 48,
                step: 2,
                formatter: { "\(Int($0)) pt" },
                onChange: { setOverride(\.height, to: $0) },
                onReset: { resetOverride(\.height) }
            )

            OverridablePicker(
                field: .init(.monitorBarOverrides, row: row, leaf: "windowLevel"),
                label: "Window Level",
                value: ms.windowLevel,
                globalValue: settings.workspaceBar.windowLevel,
                options: WorkspaceBarWindowLevel.allCases,
                displayName: \.displayName,
                onChange: { setOverride(\.windowLevel, to: $0) },
                onReset: { resetOverride(\.windowLevel) }
            )

            OverridableToggle(
                field: .init(.monitorBarOverrides, row: row, leaf: "reserveLayoutSpace"),
                label: "Reserve Layout Space",
                value: ms.reserveLayoutSpace,
                globalValue: settings.workspaceBar.reserveLayoutSpace,
                onChange: { setOverride(\.reserveLayoutSpace, to: $0) },
                onReset: { resetOverride(\.reserveLayoutSpace) }
            )

            OverridableToggle(
                field: .init(.monitorBarOverrides, row: row, leaf: "fullWidth"),
                label: "Full Width",
                value: ms.fullWidth,
                globalValue: settings.workspaceBar.fullWidth,
                onChange: { setOverride(\.fullWidth, to: $0) },
                onReset: { resetOverride(\.fullWidth) }
            )

            OverridableToggle(
                field: .init(.monitorBarOverrides, row: row, leaf: "fullWidthIgnoresDock"),
                label: "Full Width Ignores Dock",
                value: ms.fullWidthIgnoresDock,
                globalValue: settings.workspaceBar.fullWidthIgnoresDock,
                onChange: { setOverride(\.fullWidthIgnoresDock, to: $0) },
                onReset: { resetOverride(\.fullWidthIgnoresDock) }
            )

            OverridableSlider(
                field: .init(.monitorBarOverrides, row: row, leaf: "xOffset"),
                label: "X Offset",
                value: ms.xOffset,
                globalValue: settings.workspaceBar.xOffset,
                range: -200 ... 200,
                step: 5,
                formatter: { "\(Int($0)) pt" },
                onChange: { setOverride(\.xOffset, to: $0) },
                onReset: { resetOverride(\.xOffset) }
            )

            OverridableSlider(
                field: .init(.monitorBarOverrides, row: row, leaf: "yOffset"),
                label: "Y Offset",
                value: ms.yOffset,
                globalValue: settings.workspaceBar.yOffset,
                range: -200 ... 200,
                step: 5,
                formatter: { "\(Int($0)) pt" },
                onChange: { setOverride(\.yOffset, to: $0) },
                onReset: { resetOverride(\.yOffset) }
            )
        }
        .id("Position & Layout")

        Section("Notch") {
            OverridablePicker(
                field: .init(.monitorBarOverrides, row: row, leaf: "notchMode"),
                label: "Notch Mode",
                value: ms.notchMode.map(WorkspaceBarPageData.drawn),
                globalValue: WorkspaceBarPageData.drawn(settings.workspaceBar.notchMode),
                options: WorkspaceBarPageData.offeredNotchModes,
                displayName: \.displayName,
                onChange: { setOverride(\.notchMode, to: $0) },
                onReset: { resetOverride(\.notchMode) }
            )

            OverridablePicker(
                field: .init(.monitorBarOverrides, row: row, leaf: "fullWidthNotchMode"),
                label: "Full-Width Notch Mode",
                value: ms.fullWidthNotchMode.map(WorkspaceBarPageData.drawn),
                globalValue: WorkspaceBarPageData.drawn(settings.workspaceBar.fullWidthNotchMode),
                options: WorkspaceBarPageData.offeredFullWidthNotchModes,
                displayName: \.displayName,
                onChange: { setOverride(\.fullWidthNotchMode, to: $0) },
                onReset: { resetOverride(\.fullWidthNotchMode) }
            )

            FillLeftOfNotchWidthRows(
                width: Binding(
                    get: { ms.fillLeftOfNotchWidth ?? settings.workspaceBar.fillLeftOfNotchWidth ?? .auto },
                    set: { setOverride(\.fillLeftOfNotchWidth, to: $0) }
                ),
                automaticWidth: automaticFillWidth
            )
            .settingsField(.monitorBarOverrides, row: row, leaf: "fillLeftOfNotchWidth")

            LabeledContent("Fill Width Override") {
                OverrideStatus(
                    label: "Fill Width",
                    isOverridden: ms.fillLeftOfNotchWidth != nil,
                    onReset: { resetOverride(\.fillLeftOfNotchWidth) }
                )
            }
        }
        .id("Notch")

        Section("Auto-Hide") {
            OverridableToggle(
                field: .init(.monitorBarOverrides, row: row, leaf: "autoHide"),
                label: "Auto-Hide",
                value: ms.autoHide,
                globalValue: settings.workspaceBar.autoHide,
                onChange: { setOverride(\.autoHide, to: $0) },
                onReset: { resetOverride(\.autoHide) }
            )
        }
        .id("Auto-Hide")

        Section("Appearance") {
            OverridableSlider(
                field: .init(.monitorBarOverrides, row: row, leaf: "backgroundOpacity"),
                label: "Background Opacity",
                value: ms.backgroundOpacity,
                globalValue: settings.workspaceBar.backgroundOpacity,
                range: 0 ... 1,
                step: 0.05,
                formatter: { $0.formatted(.percent.precision(.fractionLength(0))) },
                onChange: { setOverride(\.backgroundOpacity, to: $0) },
                onReset: { resetOverride(\.backgroundOpacity) }
            )

            OverridableToggle(
                field: .init(.monitorBarOverrides, row: row, leaf: "transparentBackground"),
                label: "Transparent Background",
                value: ms.transparentBackground,
                globalValue: settings.workspaceBar.transparentBackground,
                onChange: { setOverride(\.transparentBackground, to: $0) },
                onReset: { resetOverride(\.transparentBackground) }
            )

            OverridableToggle(
                field: .init(.monitorBarOverrides, row: row, leaf: "solidBlackBackground"),
                label: "Solid Black Background",
                value: ms.solidBlackBackground,
                globalValue: settings.workspaceBar.solidBlackBackground,
                onChange: { setOverride(\.solidBlackBackground, to: $0) },
                onReset: { resetOverride(\.solidBlackBackground) }
            )
        }
        .id("Appearance")
    }
}
