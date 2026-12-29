// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import SwiftUI

struct NiriSettingsTab: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController

    @State private var selectedMonitor: MonitorOverrideTarget.ID?
    @State private var connectedMonitors: [Monitor] = Monitor.current()

    var body: some View {
        let choices = MonitorOverrideTarget.choices(
            monitors: connectedMonitors,
            layers: [settings.niri.monitorOverrides]
        )
        let selected = choices.first { $0.id == selectedMonitor }
        Form {
            MonitorScopeSection(
                selection: $selectedMonitor,
                choices: choices,
                rows: settings.niri.monitorOverrides,
                field: .monitorNiriOverrides,
                reset: { monitor in
                    monitor.store(nil, in: &settings.niri.monitorOverrides)
                    controller.updateMonitorNiriSettings()
                }
            )

            if let monitor = selected {
                MonitorNiriSettingsSection(
                    settings: settings,
                    controller: controller,
                    monitor: monitor
                )
            } else {
                GlobalNiriSettingsSection(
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
}

private struct GlobalNiriSettingsSection: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController
    @State private var windowTilingSettingsProbe = WindowTilingSettingsProbe()

    var body: some View {
        Section("Niri Layout") {
            SettingsSliderRow(
                field: .init(.niriVisibleContainerCount),
                label: "Visible Containers",
                value: Binding(
                    get: { Double(PagesLock.visibleContainerCount(settings.niri.visibleContainerCount)) },
                    set: { settings.niri.visibleContainerCount = Int($0) }
                ),
                range: 1 ... 5,
                step: 1,
                valueText: "\(PagesLock.visibleContainerCount(settings.niri.visibleContainerCount))",
                valueWidth: 32
            )
            .id("Visible Containers")
            .onChange(of: settings.niri.visibleContainerCount) {
                controller.applyNiriVisibleContainerSettings()
            }

            SettingsCaption(PagesLockedText.visibleContainers)

            Toggle("Infinite Loop Navigation", isOn: Bindable(settings.niri).infiniteLoop)
                .id("Infinite Loop Navigation")
                .settingsField(.niriInfiniteLoop)
                .onChange(of: settings.niri.infiniteLoop) { _, newValue in
                    controller.updateNiriConfig(infiniteLoop: newValue)
                }

            Toggle("Gaps at Screen Edges", isOn: Bindable(settings.niri).edgeGaps)
                .id("Gaps at Screen Edges")
                .settingsField(.niriEdgeGaps)
                .onChange(of: settings.niri.edgeGaps) { _, _ in
                    controller.updateMonitorGapSettings()
                }

            Toggle(
                "Stack Moved Window Into Adjacent Column",
                isOn: Bindable(settings.niri).moveWindowStacksIntoColumn
            )
            .id("Stack Moved Window Into Adjacent Column")
            .settingsField(.niriMoveWindowStacksIntoColumn)
        }
        .id("Niri Layout")

        Section("Undo and Redo") {
            if !windowTilingSettingsProbe.enabledSettings.isEmpty {
                windowTilingNote
            }

            LayoutHistoryHotkeyRow(actionId: "undo", anchor: "Undo", settings: settings, controller: controller)
                .onAppear { windowTilingSettingsProbe.refresh() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    windowTilingSettingsProbe.refresh()
                }

            LayoutHistoryHotkeyRow(actionId: "redo", anchor: "Redo", settings: settings, controller: controller)

            SettingsCaption(
                "Undo takes back the last change to the windows in this workspace, such as a move, a stack, a resize or tabs, up to 20 changes. Redo puts it back."
            )
        }
    }
}

extension GlobalNiriSettingsSection {
    private var windowTilingNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(
                "macOS window tiling interferes with dragging. Turn off these settings in Desktop & Dock:",
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            ForEach(windowTilingSettingsProbe.enabledSettings, id: \.preferenceKey) { setting in
                Text(verbatim: "• \(setting.localizedName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button("Open Desktop & Dock Settings", action: windowTilingSettingsProbe.openDesktopAndDockSettings)
                .accessibilityHint("Opens macOS Desktop & Dock settings, where window tiling can be turned off.")
        }
    }
}
