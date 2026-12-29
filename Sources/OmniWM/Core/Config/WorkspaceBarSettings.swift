// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import Foundation
import OmniWMIPC

@MainActor @Observable
final class WorkspaceBarSettings {
    private nonisolated static let defaults = SettingsExport.WorkspaceBar.defaults()
    @ObservationIgnored var onChange: (() -> Void)?

    var enabled = WorkspaceBarSettings.defaults.enabled {
        didSet { onChange?() }
    }

    var showLabels = WorkspaceBarSettings.defaults.showLabels {
        didSet { onChange?() }
    }

    var showFloatingWindows = WorkspaceBarSettings.defaults.showFloatingWindows {
        didSet { onChange?() }
    }

    var windowLevel = WorkspaceBarSettings.defaults.windowLevel {
        didSet { onChange?() }
    }

    var position = WorkspaceBarSettings.defaults.position {
        didSet { onChange?() }
    }

    var notchMode = WorkspaceBarSettings.defaults.notchMode {
        didSet { onChange?() }
    }

    var fillLeftOfNotchWidth = WorkspaceBarSettings.defaults.fillLeftOfNotchWidth {
        didSet { onChange?() }
    }

    var fullWidth = WorkspaceBarSettings.defaults.fullWidth {
        didSet { onChange?() }
    }

    var fullWidthNotchMode = WorkspaceBarSettings.defaults.fullWidthNotchMode {
        didSet { onChange?() }
    }

    var fullWidthIgnoresDock = WorkspaceBarSettings.defaults.fullWidthIgnoresDock {
        didSet { onChange?() }
    }

    var deduplicateAppIcons = WorkspaceBarSettings.defaults.deduplicateAppIcons {
        didSet { onChange?() }
    }

    var hideEmptyWorkspaces = WorkspaceBarSettings.defaults.hideEmptyWorkspaces {
        didSet { onChange?() }
    }

    private(set) var excludedBundleIDs = SettingsExport.WorkspaceBar.normalizedExcludedBundleIDs(
        WorkspaceBarSettings.defaults.excludedBundleIDs
    ) {
        didSet { onChange?() }
    }

    private(set) var iconOverrides = SettingsExport.WorkspaceBar.normalizedIconOverrides(
        WorkspaceBarSettings.defaults.iconOverrides
    ) {
        didSet { onChange?() }
    }

    var reserveLayoutSpace = WorkspaceBarSettings.defaults.reserveLayoutSpace {
        didSet { onChange?() }
    }

    var autoHide = WorkspaceBarSettings.defaults.autoHide {
        didSet { onChange?() }
    }

    var edgeReveal = WorkspaceBarSettings.defaults.edgeReveal {
        didSet { onChange?() }
    }

    var autoHideRevealDelayMilliseconds = WorkspaceBarSettings.defaults.autoHideRevealDelayMilliseconds {
        didSet { onChange?() }
    }

    var autoHideHideDelayMilliseconds = WorkspaceBarSettings.defaults.autoHideHideDelayMilliseconds {
        didSet { onChange?() }
    }

    var revealModifier = WorkspaceBarSettings.defaults.revealModifier {
        didSet { onChange?() }
    }

    var revealHoldMilliseconds = WorkspaceBarSettings.defaults.revealHoldMilliseconds {
        didSet { onChange?() }
    }

    var hideInNativeFullscreen = WorkspaceBarSettings.defaults.hideInNativeFullscreen {
        didSet { onChange?() }
    }

    var height = WorkspaceBarSettings.defaults.height {
        didSet { onChange?() }
    }

    var backgroundOpacity = WorkspaceBarSettings.defaults.backgroundOpacity {
        didSet { onChange?() }
    }

    var transparentBackground = WorkspaceBarSettings.defaults.transparentBackground {
        didSet { onChange?() }
    }

    var solidBlackBackground = WorkspaceBarSettings.defaults.solidBlackBackground {
        didSet { onChange?() }
    }

    var xOffset = WorkspaceBarSettings.defaults.xOffset {
        didSet { onChange?() }
    }

    var yOffset = WorkspaceBarSettings.defaults.yOffset {
        didSet { onChange?() }
    }

    var accentColor = WorkspaceBarSettings.defaults.accentColor {
        didSet { onChange?() }
    }

    var textColor = WorkspaceBarSettings.defaults.textColor {
        didSet { onChange?() }
    }

    var backgroundColor = WorkspaceBarSettings.defaults.backgroundColor {
        didSet { onChange?() }
    }

    var monitorOverrides: [MonitorBarSettings] = [] {
        didSet { onChange?() }
    }
}

extension WorkspaceBarSettings {
    func applyIdentity(_ bar: SettingsExport.WorkspaceBar) {
        enabled = bar.enabled
        showLabels = bar.showLabels
        showFloatingWindows = bar.showFloatingWindows
        windowLevel = bar.windowLevel
        position = bar.position
        notchMode = bar.notchMode
        fillLeftOfNotchWidth = bar.fillLeftOfNotchWidth
        fullWidth = bar.fullWidth
        fullWidthNotchMode = bar.fullWidthNotchMode
        fullWidthIgnoresDock = bar.fullWidthIgnoresDock
        deduplicateAppIcons = bar.deduplicateAppIcons
        hideEmptyWorkspaces = bar.hideEmptyWorkspaces
        excludedBundleIDs = SettingsExport.WorkspaceBar.normalizedExcludedBundleIDs(
            bar.excludedBundleIDs
        )
        iconOverrides = SettingsExport.WorkspaceBar.normalizedIconOverrides(
            bar.iconOverrides
        )
    }

    func applyAppearance(_ bar: SettingsExport.WorkspaceBar, monitorOverrides: [MonitorBarSettings]) {
        reserveLayoutSpace = bar.reserveLayoutSpace
        autoHide = bar.autoHide
        edgeReveal = bar.edgeReveal
        autoHideRevealDelayMilliseconds = WorkspaceBarSettings.validatedAutoHideDelayMilliseconds(
            bar.autoHideRevealDelayMilliseconds
        )
        autoHideHideDelayMilliseconds = WorkspaceBarSettings.validatedAutoHideDelayMilliseconds(
            bar.autoHideHideDelayMilliseconds
        )
        revealModifier = bar.revealModifier
        revealHoldMilliseconds = WorkspaceBarSettings.validatedRevealHoldMilliseconds(
            bar.revealHoldMilliseconds
        )
        hideInNativeFullscreen = bar.hideInNativeFullscreen
        height = bar.height
        backgroundOpacity = bar.backgroundOpacity
        transparentBackground = bar.transparentBackground
        solidBlackBackground = bar.solidBlackBackground
        xOffset = bar.xOffset
        yOffset = bar.yOffset
        accentColor = bar.accentColor
        textColor = bar.textColor
        backgroundColor = bar.backgroundColor
        self.monitorOverrides = monitorOverrides
    }

    func settings(for monitor: Monitor) -> MonitorBarSettings? {
        MonitorSettingsStore.get(for: monitor, in: monitorOverrides)
    }

    func update(_ settings: MonitorBarSettings, for monitor: Monitor) {
        MonitorSettingsStore.update(settings, for: monitor, in: &monitorOverrides)
    }

    func remove(for monitor: Monitor) {
        MonitorSettingsStore.remove(for: monitor, from: &monitorOverrides)
    }

    var resolvedHideInNativeFullscreen: Bool {
        hideInNativeFullscreen
    }

    var resolvedAutoHideRevealDelayMilliseconds: Double {
        autoHideRevealDelayMilliseconds
    }

    var resolvedAutoHideHideDelayMilliseconds: Double {
        autoHideHideDelayMilliseconds
    }

    var resolvedRevealModifier: ModifierChord {
        revealModifier
    }

    var resolvedRevealHoldMilliseconds: Double {
        revealHoldMilliseconds
    }

    func resolved(for monitor: Monitor) -> ResolvedBarSettings {
        resolved(override: settings(for: monitor))
    }

    private func resolved(override: MonitorBarSettings?) -> ResolvedBarSettings {
        let position = override?.position ?? self.position
        let fullWidth = override?.fullWidth ?? self.fullWidth
        let fullWidthNotchMode = override?.fullWidthNotchMode ?? self.fullWidthNotchMode
        let notchMode = WorkspaceBarNotchMode.effective(
            override?.notchMode ?? self.notchMode,
            position: position,
            fullWidth: fullWidth,
            fullWidthNotchMode: fullWidthNotchMode
        )
        return ResolvedBarSettings(
            enabled: enabled && (override?.enabled ?? true),
            showLabels: override?.showLabels ?? showLabels,
            showFloatingWindows: override?.showFloatingWindows ?? showFloatingWindows,
            deduplicateAppIcons: override?.deduplicateAppIcons ?? deduplicateAppIcons,
            hideEmptyWorkspaces: override?.hideEmptyWorkspaces ?? hideEmptyWorkspaces,
            excludedBundleIDs: excludedBundleIDs,
            reserveLayoutSpace: override?.reserveLayoutSpace ?? reserveLayoutSpace,
            autoHide: override?.autoHide ?? autoHide,
            edgeReveal: edgeReveal,
            notchMode: notchMode,
            fillLeftOfNotchWidth: override?.fillLeftOfNotchWidth ?? _fillLeftOfNotchWidth,
            fullWidth: fullWidth,
            fullWidthNotchMode: fullWidthNotchMode,
            fullWidthIgnoresDock: override?.fullWidthIgnoresDock ?? fullWidthIgnoresDock,
            position: position,
            windowLevel: override?.windowLevel ?? windowLevel,
            height: override?.height ?? height,
            backgroundOpacity: override?.backgroundOpacity ?? backgroundOpacity,
            transparentBackground: override?.transparentBackground ?? transparentBackground,
            solidBlackBackground: override?.solidBlackBackground ?? solidBlackBackground,
            xOffset: override?.xOffset ?? xOffset,
            yOffset: override?.yOffset ?? yOffset,
            accentColor: accentColor,
            textColor: textColor,
            backgroundColor: backgroundColor
        )
    }

    @discardableResult
    func addExcludedBundleID(_ rawBundleID: String) -> Bool {
        let bundleID = rawBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bundleID.isEmpty,
              !excludedBundleIDs.contains(where: {
                  $0.caseInsensitiveCompare(bundleID) == .orderedSame
              })
        else {
            return false
        }
        excludedBundleIDs.insert(bundleID)
        return true
    }

    @discardableResult
    func removeExcludedBundleID(_ rawBundleID: String) -> Bool {
        let bundleID = rawBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bundleID.isEmpty else { return false }
        guard let storedBundleID = excludedBundleIDs.first(where: {
            $0.caseInsensitiveCompare(bundleID) == .orderedSame
        }) else {
            return false
        }
        excludedBundleIDs.remove(storedBundleID)
        return true
    }

    func iconOverrideValue(for rawBundleID: String) -> String? {
        let bundleID = rawBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bundleID.isEmpty else { return nil }
        return iconOverrides.first { storedBundleID, _ in
            storedBundleID.caseInsensitiveCompare(bundleID) == .orderedSame
        }?.value
    }

    @discardableResult
    func setIconOverride(_ rawValue: String, for rawBundleID: String) -> Bool {
        let bundleID = rawBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bundleID.isEmpty, !value.isEmpty else { return false }

        if let storedBundleID = iconOverrides.keys.first(where: {
            $0.caseInsensitiveCompare(bundleID) == .orderedSame
        }) {
            guard iconOverrides[storedBundleID] != value else { return false }
            iconOverrides[storedBundleID] = value
            return true
        }

        iconOverrides[bundleID] = value
        return true
    }

    @discardableResult
    func removeIconOverride(for rawBundleID: String) -> Bool {
        let bundleID = rawBundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bundleID.isEmpty else { return false }
        guard let storedBundleID = iconOverrides.keys.first(where: {
            $0.caseInsensitiveCompare(bundleID) == .orderedSame
        }) else {
            return false
        }
        iconOverrides.removeValue(forKey: storedBundleID)
        return true
    }

    static func validatedAutoHideDelayMilliseconds(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1000)
    }

    static func validatedRevealHoldMilliseconds(_ value: Double) -> Double {
        guard value.isFinite else { return defaults.revealHoldMilliseconds }
        return min(max(value, 0), 1000)
    }
}
