// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import SwiftUI

struct MonitorSettingsTab: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController

    @State private var selectedMonitor: Monitor.ID?
    @State private var connectedMonitors: [Monitor] = []

    private var sortedMonitors: [Monitor] {
        MonitorSettingsTabModel.sortedMonitors(connectedMonitors)
    }

    private var displayLabels: [Monitor.ID: MonitorDisplayLabel] {
        MonitorSettingsTabModel.displayLabels(for: sortedMonitors)
    }

    private var effectiveSelectedMonitorID: Monitor.ID? {
        MonitorSettingsTabModel.normalizedSelection(selectedMonitor, monitors: sortedMonitors)
    }

    private var selectedConnectedMonitor: Monitor? {
        guard let monitorID = effectiveSelectedMonitorID else { return nil }
        return sortedMonitors.first(where: { $0.id == monitorID })
    }

    var body: some View {
        Form {
            Section("Display") {
                let labels = displayLabels
                Picker("Configure Display", selection: $selectedMonitor) {
                    ForEach(sortedMonitors, id: \.id) { monitor in
                        Text(labels[monitor.id]?.numberedName ?? monitor.name).tag(Optional(monitor.id))
                    }
                }
                .id("Configure Display")
            }
            .id("Display")
            behaviorSections
            MonitorRolesSection(
                settings: settings.monitors,
                connectedMonitors: connectedMonitors,
                displayLabels: displayLabels,
                onRankingChanged: controller.updateWorkspaceConfig
            )
        }
        .formStyle(.grouped)
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
        .onAppear {
            refreshConnectedMonitors()
        }
        .onReceive(
            NotificationCenter.default
                .publisher(for: NSApplication.didChangeScreenParametersNotification)
        ) { _ in
            refreshConnectedMonitors()
        }
    }

    @ViewBuilder
    private var behaviorSections: some View {
        Section("Cross-Monitor Behavior") {
            Toggle("Focus Across Monitor at Edge", isOn: Bindable(settings.focus).crossesMonitorAtEdge)
                .id("Focus Across Monitor at Edge")
                .settingsField(.focusCrossesMonitorAtEdge)
            Toggle("Move Window Across Monitor at Edge", isOn: Bindable(settings.focus).moveCrossesMonitorAtEdge)
                .id("Move Window Across Monitor at Edge")
                .settingsField(.focusMoveCrossesMonitorAtEdge)
            Toggle("Follow Window to Monitor", isOn: Bindable(settings.focus).followsWindowToMonitor)
                .id("Follow Window to Monitor")
                .settingsField(.focusFollowsWindowToMonitor)
        }
        .id("Cross-Monitor Behavior")

        Section("Monitor Orientation") {
            if let monitor = selectedConnectedMonitor,
               let displayLabel = displayLabels[monitor.id]
            {
                SelectedMonitorDetails(
                    settings: settings,
                    controller: controller,
                    monitor: monitor,
                    displayLabel: displayLabel
                )
                .id(OutputId(from: monitor))
            } else {
                Text("No monitors detected.")
                    .foregroundStyle(.secondary)
            }
        }
        .id("Monitor Orientation")
    }

    private func refreshConnectedMonitors() {
        let monitors = Monitor.current()
        selectedMonitor = MonitorSettingsTabModel.refreshedSelection(selectedConnectedMonitor, monitors: monitors)
        connectedMonitors = monitors
    }
}

private struct MonitorBadgeRow: View {
    let displayLabel: MonitorDisplayLabel
    let isMain: Bool

    var body: some View {
        HStack(spacing: 6) {
            if let duplicateBadge = displayLabel.badgeText {
                MonitorBadge(text: duplicateBadge)
            }

            if isMain {
                MonitorBadge(text: "Main")
            }
        }
    }
}

private struct MonitorBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Color.secondary.opacity(0.12), in: Capsule())
    }
}

private struct SelectedMonitorDetails: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController
    let monitor: Monitor
    let displayLabel: MonitorDisplayLabel

    private var orientationOverride: Monitor.Orientation? {
        settings.monitors.orientationSettings(for: monitor)?.orientation
    }

    var body: some View {
        let stored = settings.monitors.orientationSettings(for: monitor)
        let rowIndex = stored.flatMap { settings.monitors.orientationOverrides.firstIndex(of: $0) }
        LabeledContent("Monitor") {
            HStack(spacing: 8) {
                Text(displayLabel.name)
                    .fontWeight(.medium)
                    .lineLimit(2)
                    .multilineTextAlignment(.trailing)

                MonitorBadgeRow(displayLabel: displayLabel, isMain: monitor.isMain)
            }
        }

        LabeledContent("Auto-detected") {
            Text(monitor.autoOrientation.displayName)
                .foregroundStyle(.secondary)
        }

        LabeledContent("Current") {
            Text((stored?.orientation ?? monitor.autoOrientation).displayName)
                .fontWeight(.medium)
        }

        Picker("Orientation Override", selection: Binding(
            get: { orientationOverride },
            set: { newValue in
                updateOrientation(newValue)
            }
        )) {
            Text("Auto").tag(nil as Monitor.Orientation?)
            Text("Horizontal").tag(Monitor.Orientation.horizontal as Monitor.Orientation?)
            Text("Vertical").tag(Monitor.Orientation.vertical as Monitor.Orientation?)
        }
        .id("Orientation Override")
        .settingsField(.monitorOrientationOverrides, index: rowIndex, leaf: "orientation")
        .pickerStyle(.segmented)

        if stored?.orientation != nil {
            Button("Reset to Auto") {
                updateOrientation(nil)
            }
            .id("Reset to Auto")
            .settingsField(.monitorOrientationOverrides, index: rowIndex, leaf: "orientation")
        }

        SettingsCaption("Vertical monitors scroll windows top-to-bottom instead of left-to-right.")
    }

    private func updateOrientation(_ orientation: Monitor.Orientation?) {
        var overrides = settings.monitors.orientationOverrides
        if let orientation {
            MonitorSettingsStore.update(
                MonitorOrientationSettings(monitorName: monitor.name, orientation: orientation),
                for: monitor,
                in: &overrides
            )
        } else {
            MonitorSettingsStore.remove(for: monitor, from: &overrides)
        }
        settings.monitors.orientationOverrides = overrides
        controller.updateMonitorOrientations()
    }
}
