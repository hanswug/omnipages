// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation
import OmniWMIPC

@MainActor @Observable
final class WorkspaceSettings {
    private nonisolated static let defaults = SettingsExport.defaults()
    @ObservationIgnored var onChange: ((_ configuredNamesChanged: Bool) -> Void)?
    @ObservationIgnored var onPaddingChange: (() -> Void)?
    @ObservationIgnored var onFocusBorderFadeDisabled: (() -> Void)?

    var configurations = WorkspaceSettings.defaults.workspaceConfigurations {
        didSet {
            let namesChanged = Self.configuredNamesChanged(from: oldValue, to: _configurations)
            if namesChanged || Self.paddingChanged(from: oldValue, to: _configurations) { onPaddingChange?() }
            onChange?(namesChanged)
        }
    }

    var configurationsUntracked: [WorkspaceConfiguration] {
        _configurations
    }

    var defaultLayoutType = WorkspaceSettings.defaults.defaultLayoutType {
        didSet {
            onChange?(false)
        }
    }

    var autoBackAndForth = WorkspaceSettings.defaults.workspaceAutoBackAndForth {
        didSet { onChange?(false) }
    }

    var switchWrapAround = WorkspaceSettings.defaults.workspaceSwitchWrapAround {
        didSet { onChange?(false) }
    }

    var switchWrapAroundUntracked: Bool {
        _switchWrapAround
    }

    var restoreReopenedAppWindows = WorkspaceSettings.defaults.restoreReopenedAppWindows {
        didSet { onChange?(false) }
    }

    var restoreReopenedAppWindowsUntracked: Bool {
        _restoreReopenedAppWindows
    }

    var focusBorderFadeIn = WorkspaceSettings.defaults.focusBorderFadeIn {
        didSet {
            guard oldValue != focusBorderFadeIn else { return }
            onChange?(false)
            if !focusBorderFadeIn { onFocusBorderFadeDisabled?() }
        }
    }

    var focusBorderFadeInDuration = WorkspaceSettings.defaults.focusBorderFadeInDuration {
        didSet { onChange?(false) }
    }

    func exportBehavior(into export: inout SettingsExport) {
        export.workspaceAutoBackAndForth = autoBackAndForth
        export.workspaceSwitchWrapAround = switchWrapAround
        export.restoreReopenedAppWindows = restoreReopenedAppWindows
        export.focusBorderFadeIn = focusBorderFadeIn
        export.focusBorderFadeInDuration = focusBorderFadeInDuration
    }

    func applyBehavior(from export: SettingsExport) {
        autoBackAndForth = export.workspaceAutoBackAndForth
        switchWrapAround = export.workspaceSwitchWrapAround
        restoreReopenedAppWindows = export.restoreReopenedAppWindows
        focusBorderFadeIn = export.focusBorderFadeIn
        focusBorderFadeInDuration = export.focusBorderFadeInDuration
    }

    func configuredNames() -> [String] {
        configurations.map(\.name)
    }

    private static func configuredNamesChanged(
        from previous: borrowing [WorkspaceConfiguration],
        to current: borrowing [WorkspaceConfiguration]
    ) -> Bool {
        let left = previous.span
        let right = current.span
        return left.count != right.count || left.indices.contains { left[$0].name != right[$0].name }
    }

    private static func paddingChanged(
        from previous: borrowing [WorkspaceConfiguration],
        to current: borrowing [WorkspaceConfiguration]
    ) -> Bool {
        let left = previous.span
        let right = current.span
        guard left.count == right.count else { return true }
        return left.indices.contains {
            left[$0].padding != right[$0].padding || left[$0].visibleContainers != right[$0].visibleContainers
                || left[$0].newWindows != right[$0].newWindows
        }
    }

    nonisolated static func insert<Row>(_ row: Row, into rows: inout [Row], name: (Row) -> String) {
        let newName = name(row)
        let index = rows.firstIndex { WorkspaceIDPolicy.sortsBefore(newName, name($0)) } ?? rows.endIndex
        rows.insert(row, at: index)
    }

    func layoutType(for workspaceName: String) -> LayoutType {
        let layout = Self.layout(for: workspaceName, in: configurations)
        return layout == .defaultLayout ? defaultLayoutType : layout
    }

    private static func layout(
        for workspaceName: String,
        in configurations: borrowing [WorkspaceConfiguration]
    ) -> LayoutType {
        let span = configurations.span
        for index in span.indices where span[index].name == workspaceName {
            return span[index].layoutType
        }
        return .defaultLayout
    }

    func displayName(for workspaceName: String) -> String {
        Self.displayName(for: workspaceName, in: configurations)
    }

    private static func displayName(
        for workspaceName: String,
        in configurations: borrowing [WorkspaceConfiguration]
    ) -> String {
        let span = configurations.span
        for index in span.indices where span[index].name == workspaceName {
            return span[index].effectiveDisplayName
        }
        return workspaceName
    }

    static func normalizedConfigurations(_ configs: [WorkspaceConfiguration]) -> [WorkspaceConfiguration] {
        var seen: Set<String> = []
        let normalized = configs
            .filter { WorkspaceIDPolicy.normalizeRawID($0.name) != nil }
            .filter { seen.insert($0.name).inserted }
            .sorted { WorkspaceIDPolicy.sortsBefore($0.name, $1.name) }

        if normalized.isEmpty {
            return BuiltInSettingsDefaults.workspaceConfigurations
        }

        return normalized
    }
}
