// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

enum WorkspaceBarPageData {
    static let offeredPositions: [WorkspaceBarPosition] = [
        .overlappingMenuBar,
        .belowMenuBar,
        .bottom
    ]

    static let offeredNotchModes: [WorkspaceBarNotchMode] = [
        .off,
        .moveBelowMenuBar,
        .rightOfNotch,
        .fillLeftOfNotch
    ]

    static let offeredFullWidthNotchModes: [WorkspaceBarFullWidthNotchMode] = [
        .off,
        .moveBelowMenuBar
    ]

    static let revealModifiers: [ModifierChord] = [
        .off,
        .option,
        .control,
        .command,
        .shift,
        .controlOption,
        .optionCommand,
        .optionShift,
        .controlCommand,
        .controlShift,
        .commandShift,
        .controlOptionCommand,
        .controlOptionShift,
        .optionCommandShift,
        .controlCommandShift,
        .controlOptionCommandShift
    ]

    static func positions(including current: WorkspaceBarPosition) -> [WorkspaceBarPosition] {
        including(current, in: offeredPositions)
    }

    // A saved value the native bar doesn't draw looks on screen like "Off", so the page says that.
    // The file keeps it until another is picked.
    static func drawn(_ mode: WorkspaceBarNotchMode) -> WorkspaceBarNotchMode {
        offeredNotchModes.contains(mode) ? mode : .off
    }

    static func drawn(_ mode: WorkspaceBarFullWidthNotchMode) -> WorkspaceBarFullWidthNotchMode {
        offeredFullWidthNotchModes.contains(mode) ? mode : .off
    }

    static func revealModifierLabel(_ modifier: ModifierChord) -> String {
        switch modifier {
        case .off: "Off"
        case .option: "Option (⌥)"
        case .control: "Control (⌃)"
        case .command: "Command (⌘)"
        case .shift: "Shift (⇧)"
        case .controlOption: "Control + Option (⌃⌥)"
        case .optionCommand: "Option + Command (⌥⌘)"
        case .optionShift: "Option + Shift (⌥⇧)"
        case .controlCommand: "Control + Command (⌃⌘)"
        case .controlShift: "Control + Shift (⌃⇧)"
        case .commandShift: "Command + Shift (⌘⇧)"
        case .controlOptionCommand: "Control + Option + Command (⌃⌥⌘)"
        case .controlOptionShift: "Control + Option + Shift (⌃⌥⇧)"
        case .optionCommandShift: "Option + Command + Shift (⌥⌘⇧)"
        case .controlCommandShift: "Control + Command + Shift (⌃⌘⇧)"
        case .controlOptionCommandShift: "Control + Option + Command + Shift (⌃⌥⌘⇧)"
        }
    }

    static func hasOverrides(_ settings: MonitorBarSettings) -> Bool {
        settings.enabled != nil
            || settings.showLabels != nil
            || settings.showFloatingWindows != nil
            || settings.deduplicateAppIcons != nil
            || settings.hideEmptyWorkspaces != nil
            || settings.reserveLayoutSpace != nil
            || settings.autoHide != nil
            || settings.notchMode != nil
            || settings.fillLeftOfNotchWidth != nil
            || settings.fullWidth != nil
            || settings.fullWidthNotchMode != nil
            || settings.fullWidthIgnoresDock != nil
            || settings.position != nil
            || settings.windowLevel != nil
            || settings.height != nil
            || settings.backgroundOpacity != nil
            || settings.transparentBackground != nil
            || settings.solidBlackBackground != nil
            || settings.xOffset != nil
            || settings.yOffset != nil
    }

    static func setOverride<Value>(
        _ keyPath: WritableKeyPath<MonitorBarSettings, Value?>,
        to value: Value?,
        for target: MonitorOverrideTarget,
        in rows: inout [MonitorBarSettings]
    ) {
        var row = target.settings(in: rows) ?? MonitorBarSettings(monitorName: target.name)
        row[keyPath: keyPath] = value
        target.store(hasOverrides(row) ? row : nil, in: &rows)
    }

    static func resetOverride<Value>(
        _ keyPath: WritableKeyPath<MonitorBarSettings, Value?>,
        for target: MonitorOverrideTarget,
        in rows: inout [MonitorBarSettings]
    ) {
        setOverride(keyPath, to: nil, for: target, in: &rows)
    }

    static func resetAllOverrides(
        for target: MonitorOverrideTarget,
        in rows: inout [MonitorBarSettings]
    ) {
        target.store(nil, in: &rows)
    }

    private static func including<T: Equatable>(_ current: T, in offered: [T]) -> [T] {
        offered.contains(current) ? offered : offered + [current]
    }
}
