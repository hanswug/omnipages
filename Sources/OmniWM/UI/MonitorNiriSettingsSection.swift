// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import SwiftUI

struct MonitorNiriSettingsSection: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController
    let monitor: MonitorOverrideTarget

    private func updateSetting(_ update: (inout MonitorNiriSettings) -> Void) {
        var ms = monitor.settings(in: settings.niri.monitorOverrides) ?? MonitorNiriSettings(monitorName: monitor.name)
        update(&ms)
        monitor.store(ms.hasOverrides ? ms : nil, in: &settings.niri.monitorOverrides)
        controller.updateMonitorNiriSettings()
    }

    var body: some View {
        let ms = monitor.settings(in: settings.niri.monitorOverrides)
        let row = ms?.id.uuidString

        Section("Niri Layout") {
            OverridableSlider(
                field: .init(
                    .monitorNiriOverrides,
                    row: row,
                    leaf: "visibleContainerCount"
                ),
                label: "Visible Containers",
                value: ms?.visibleContainerCount.map { Double(PagesLock.visibleContainerCount($0)) },
                globalValue: Double(PagesLock.visibleContainerCount(settings.niri.visibleContainerCount)),
                range: 1 ... 5,
                step: 1,
                formatter: { "\(Int($0))" },
                onChange: { newValue in
                    updateSetting { $0.visibleContainerCount = Int(newValue) }
                },
                onReset: {
                    updateSetting { $0.visibleContainerCount = nil }
                }
            )

            OverridableToggle(
                field: .init(.monitorNiriOverrides, row: row, leaf: "infiniteLoop"),
                label: "Infinite Loop Navigation",
                value: ms?.infiniteLoop,
                globalValue: settings.niri.infiniteLoop,
                onChange: { newValue in updateSetting { $0.infiniteLoop = newValue } },
                onReset: { updateSetting { $0.infiniteLoop = nil } }
            )
        }
        .id("Niri Layout")
    }
}
