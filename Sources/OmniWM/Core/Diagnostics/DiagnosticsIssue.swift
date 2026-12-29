// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

enum DiagnosticsIssueSeverity: Equatable {
    case warning
    case critical
}

enum DockEdge: String, Equatable {
    case left
    case right
    case bottom

    var displayName: String {
        switch self {
        case .left: "Left"
        case .right: "Right"
        case .bottom: "Bottom"
        }
    }

    var localizedName: String {
        switch self {
        case .left:
            "left"
        case .right:
            "right"
        case .bottom:
            "bottom"
        }
    }
}

struct DiagnosticsIssue: Identifiable, Equatable {
    enum Kind: Equatable {
        case accessibilityNotGranted
        case hotkeyRegistration(command: String, reason: HotkeyRegistrationFailureReason)
        case hotkeyCoFireAdvisory(actionID: String, command: String, chord: String, advisory: String)
        case hotkeySidedHyper(actionID: String, command: String, chord: String, side: String)
        case fixedDock(monitorName: String, edge: DockEdge, inset: CGFloat, displayId: CGDirectDisplayID)
        case horizontalDisplayArrangement(
            firstName: String,
            secondName: String,
            firstDisplayId: CGDirectDisplayID,
            secondDisplayId: CGDirectDisplayID
        )
        case settingsPersistenceBlocked(reason: String)
        case settingsInvalidRejected(reason: String)
    }

    let kind: Kind
    let configFileURL: URL?

    init(kind: Kind, configFileURL: URL? = nil) {
        self.kind = kind
        self.configFileURL = configFileURL
    }

    var id: String {
        switch kind {
        case .accessibilityNotGranted: "accessibility"
        case let .hotkeyRegistration(command, _): "hotkey:\(command)"
        case let .hotkeyCoFireAdvisory(actionID, _, _, _): "hotkey-advisory:\(actionID)"
        case let .hotkeySidedHyper(actionID, _, _, _): "hotkey-sided-hyper:\(actionID)"
        case let .fixedDock(_, edge, _, displayId): "fixedDock:\(displayId):\(edge.rawValue)"
        case let .horizontalDisplayArrangement(_, _, first, second): "displayArrangement:\(first):\(second)"
        case .settingsPersistenceBlocked: "settings-persistence-blocked"
        case .settingsInvalidRejected: "settings-invalid-rejected"
        }
    }

    var severity: DiagnosticsIssueSeverity {
        switch kind {
        case .accessibilityNotGranted,
             .settingsPersistenceBlocked:
            .critical
        case .hotkeyRegistration,
             .hotkeyCoFireAdvisory,
             .hotkeySidedHyper,
             .fixedDock,
             .horizontalDisplayArrangement,
             .settingsInvalidRejected:
            .warning
        }
    }

    var title: String {
        switch kind {
        case .accessibilityNotGranted: "Permission to control all apps required"
        case let .hotkeyRegistration(command, _): "Hotkey unavailable: \(command)"
        case let .hotkeyCoFireAdvisory(_, command, _, _): "Hotkey may conflict: \(command)"
        case let .hotkeySidedHyper(_, command, _, _): "Hyper shortcut may not fire: \(command)"
        case let .fixedDock(monitorName, _, _, _): "Fixed Dock detected on \(monitorName)"
        case .horizontalDisplayArrangement: "Unsupported vertical display overlap detected"
        case .settingsPersistenceBlocked: "Settings writes blocked"
        case .settingsInvalidRejected: "Invalid settings left untouched"
        }
    }

    var message: String {
        switch kind {
        case .accessibilityNotGranted:
            "OmniPages needs permission to control all apps, to observe and manage windows."
        case let .hotkeyRegistration(_, reason):
            switch reason {
            case .duplicateBinding: "Two OmniPages commands are bound to this shortcut."
            case .systemReserved: "macOS or another app already uses this shortcut."
            case .requiresInputMonitoring: "This shortcut needs Input Monitoring permission."
            }
        case let .hotkeyCoFireAdvisory(_, _, _, advisory):
            advisory
        case let .hotkeySidedHyper(_, command, chord, side):
            "\(command) is restricted to \(side)-side modifiers (\(chord)). The Hyper key sends generic modifiers, "
                + "not specific left/right keys, so this shortcut won't trigger from Hyper "
                + "(only from physically holding all four \(side) modifier keys at once)."
        case let .fixedDock(_, edge, inset, _):
            "The Dock appears to reserve \(Int(inset.rounded())) px on the \(edge.displayName.lowercased()) edge. "
                + "Parked windows can be clamped to the Dock boundary and leave a visible strip."
        case let .horizontalDisplayArrangement(firstName, secondName, _, _):
            "\(firstName) and \(secondName) overlap vertically in the display arrangement. "
                + "Horizontally parked windows can bleed onto the neighboring display."
        case let .settingsPersistenceBlocked(reason):
            "OmniPages left \(configPath) untouched and blocked configuration writes: \(reason)"
        case let .settingsInvalidRejected(reason):
            "OmniPages could not decode \(configPath) and left the file untouched: \(reason) The active settings were not changed."
        }
    }

    private var configPath: String {
        (configFileURL ?? SettingsFilePersistence.fileURL).path
    }

    var localizedTitle: String {
        switch kind {
        case .accessibilityNotGranted: "Permission to control all apps required"
        case let .hotkeyRegistration(command, _):
            "Hotkey unavailable: \(localizedCommand(command))"
        case let .hotkeyCoFireAdvisory(actionID, command, _, _):
            "Hotkey may conflict: \(localizedCommand(command, actionID: actionID))"
        case let .hotkeySidedHyper(actionID, command, _, _):
            "Hyper shortcut may not fire: \(localizedCommand(command, actionID: actionID))"
        case let .fixedDock(monitorName, _, _, _):
            "Fixed Dock detected on \(monitorName)"
        case .horizontalDisplayArrangement:
            "Unsupported vertical display overlap detected"
        case .settingsPersistenceBlocked: "Settings writes blocked"
        case .settingsInvalidRejected: "Invalid settings left untouched"
        }
    }

    var localizedMessage: String {
        switch kind {
        case .accessibilityNotGranted:
            return "OmniPages needs permission to control all apps, to observe and manage windows."
        case let .hotkeyRegistration(_, reason):
            switch reason {
            case .duplicateBinding:
                return "Two OmniPages commands are bound to this shortcut."
            case .systemReserved:
                return "macOS or another app already uses this shortcut."
            case .requiresInputMonitoring:
                return "This shortcut needs Input Monitoring permission."
            }
        case let .hotkeyCoFireAdvisory(actionID, _, _, advisory):
            if actionID == "openCommandPalette" {
                return "The Command Palette shortcut (Control+Option+Space) matches an enabled macOS system shortcut. macOS documents this chord for “Select next source in Input menu,” so both can fire together. Reassign this hotkey or clear the matching macOS shortcut in System Settings → Keyboard → Keyboard Shortcuts → Input Sources."
            } else {
                return advisory
            }
        case let .hotkeySidedHyper(actionID, command, chord, side):
            let localizedSide = side == "Left"
                ? "left"
                : "right"
            return "\(localizedCommand(command, actionID: actionID)) is restricted to \(localizedSide)-side modifiers (\(chord)). The Hyper key sends generic modifiers, not specific left/right keys, so this shortcut won't trigger from Hyper (only from physically holding all four \(localizedSide) modifier keys at once)."
        case let .fixedDock(_, edge, inset, _):
            return "The Dock appears to reserve \(Int(inset.rounded())) px on the \(edge.localizedName) edge. Parked windows can be clamped to the Dock boundary and leave a visible strip."
        case let .horizontalDisplayArrangement(firstName, secondName, _, _):
            return "\(firstName) and \(secondName) overlap vertically in the display arrangement. Horizontally parked windows can bleed onto the neighboring display."
        case let .settingsPersistenceBlocked(reason):
            return "OmniPages left \(configPath) untouched and blocked configuration writes: \(reason)"
        case let .settingsInvalidRejected(reason):
            return "OmniPages could not decode \(configPath) and left the file untouched: \(reason) The active settings were not changed."
        }
    }

    private func localizedCommand(_ title: String, actionID: String? = nil) -> String {
        if let actionID, let specTitle = ActionCatalog.spec(for: actionID)?.title {
            return specTitle
        }
        return title
    }
}
