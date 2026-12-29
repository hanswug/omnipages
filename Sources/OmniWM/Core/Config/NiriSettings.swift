// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import Foundation
import OmniWMIPC

@MainActor @Observable
final class NiriSettings {
    private nonisolated static let defaults = SettingsExport.Niri.defaults()
    @ObservationIgnored var onChange: (() -> Void)?

    var defaultContainerPrimarySpan = NiriSettings.validatedDefaultContainerPrimarySpan(
        NiriSettings.defaults.defaultContainerPrimarySpan?.customSpan
    ) {
        didSet {
            let validated = NiriSettings.validatedDefaultContainerPrimarySpan(defaultContainerPrimarySpan)
            if validated != defaultContainerPrimarySpan {
                defaultContainerPrimarySpan = validated
                return
            }
            onChange?()
        }
    }

    var opensNewWindowsAtAppWidth = NiriSettings.defaults.defaultContainerPrimarySpan == .app {
        didSet { onChange?() }
    }

    var visibleContainerCount = NiriSettings.defaults.visibleContainerCount {
        didSet { onChange?() }
    }

    var infiniteLoop = NiriSettings.defaults.infiniteLoop {
        didSet { onChange?() }
    }

    var edgeGaps = NiriSettings.defaults.edgeGaps ?? true {
        didSet { onChange?() }
    }

    @inline(__always)
    var layoutUsesEdgeGaps: Bool {
        _edgeGaps
    }

    var moveWindowStacksIntoColumn = NiriSettings.defaults.moveWindowStacksIntoColumn ?? true {
        didSet { onChange?() }
    }

    var monitorOverrides: [MonitorNiriSettings] = [] {
        didSet { onChange?() }
    }

    func export() -> SettingsExport.Niri {
        SettingsExport.Niri(
            visibleContainerCount: visibleContainerCount,
            infiniteLoop: infiniteLoop,
            defaultContainerPrimarySpan: defaultContainerPrimarySpan.map { .custom($0) }
                ?? (opensNewWindowsAtAppWidth ? .app : .auto),
            edgeGaps: edgeGaps,
            moveWindowStacksIntoColumn: moveWindowStacksIntoColumn
        )
    }

    func apply(_ niri: SettingsExport.Niri, baseline: SettingsExport.Niri) {
        visibleContainerCount = niri.visibleContainerCount
        infiniteLoop = niri.infiniteLoop
        edgeGaps = niri.edgeGaps ?? baseline.edgeGaps ?? true
        moveWindowStacksIntoColumn = niri.moveWindowStacksIntoColumn ?? baseline.moveWindowStacksIntoColumn ?? true
        defaultContainerPrimarySpan = NiriSettings
            .validatedDefaultContainerPrimarySpan(niri.defaultContainerPrimarySpan?.customSpan)
        opensNewWindowsAtAppWidth = niri.defaultContainerPrimarySpan == .app
    }

    func settings(for monitor: Monitor) -> MonitorNiriSettings? {
        MonitorSettingsStore.get(for: monitor, in: monitorOverrides)
    }

    func visibleContainerCountUntracked(for monitor: Monitor) -> Int {
        let override = MonitorSettingsStore.get(for: monitor, in: _monitorOverrides)
        return PagesLock.visibleContainerCount(override?.visibleContainerCount ?? _visibleContainerCount)
    }

    func update(_ settings: MonitorNiriSettings, for monitor: Monitor) {
        MonitorSettingsStore.update(settings, for: monitor, in: &monitorOverrides)
    }

    func remove(for monitor: Monitor) {
        MonitorSettingsStore.remove(for: monitor, from: &monitorOverrides)
    }

    func resolved(for monitor: Monitor) -> ResolvedNiriSettings {
        resolved(override: settings(for: monitor))
    }

    func resolved(override: MonitorNiriSettings?) -> ResolvedNiriSettings {
        let defaultSpan: Double? = if let spanOverride = override?.defaultContainerPrimarySpan {
            spanOverride.customSpan
        } else {
            defaultContainerPrimarySpan
        }
        return ResolvedNiriSettings(
            visibleContainerCount: PagesLock.visibleContainerCount(
                override?.visibleContainerCount ?? visibleContainerCount
            ),
            defaultContainerPrimarySpan: defaultSpan,
            centerFocusedColumn: PagesLock.centerFocusedColumn,
            alwaysCenterSingleColumn: PagesLock.alwaysCenterSingleColumn,
            singleWindowFit: PagesLock.singleWindowFit,
            infiniteLoop: override?.infiniteLoop ?? infiniteLoop,
            edgeOverscroll: PagesLock.edgeOverscroll,
            fitsVisibleContainerCount: true
        )
    }

    static func validatedDefaultContainerPrimarySpan(_ width: Double?) -> Double? {
        guard let width else { return nil }
        return min(1.0, max(0.05, width))
    }
}
