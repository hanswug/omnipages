// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation
import OmniWMIPC

struct PhysicalHotkeyTrigger: Equatable, Hashable, Sendable {
    let keyCode: UInt32
    let modifiers: UInt32
    let isRepeat: Bool
}

struct HotkeyInvocation: Equatable, Sendable {
    let command: HotkeyCommand
    let trigger: PhysicalHotkeyTrigger?

    init(command: HotkeyCommand, trigger: PhysicalHotkeyTrigger? = nil) {
        self.command = command
        self.trigger = trigger
    }
}

enum LayoutCompatibility: String {
    case shared = "Shared"
    case niri = "Niri"
    case dwindle = "Dwindle"

    var localizedDisplayName: String {
        Self.localizedNames[self] ?? rawValue
    }

    private static let localizedNames: [LayoutCompatibility: String] = [
        .shared: "Shared",
        .niri: "Niri",
        .dwindle: "Dwindle"
    ]
}

enum HotkeyCommand: Equatable, Hashable {
    case focus(Direction)
    case move(Direction)
    case monitorFocus(IPCMonitorFocusCommand)
    case fullscreen(IPCFullscreenCommand)
    case moveColumn(Direction)

    case openCommandPalette
    case overviewShortcut(OverviewShortcut)

    case raiseAllFloatingWindows
    case toggleFloatingFocus
    case rescueOffscreenWindows
    case windowState(IPCWindowStateCommand)

    case openSettings
    case renameWorkspace

    case presentation(IPCPresentationCommand)
    case inactiveDimming(IPCInactiveDimmingCommand)
    case openApp(String)
    case focusNavigation(FocusNavigationAction)
    case windowMovement(WindowMovementAction)
    case column(ColumnAction)
    case workspace(WorkspaceAction)
    case sizing(SizingAction)
    case dwindle(DwindleAction)
    case scratchpad(ScratchpadAction)

    var isPresentationLocal: Bool {
        switch self {
        case .overviewShortcut: true
        default: false
        }
    }

    var displayName: String {
        return ActionCatalog.title(for: self) ?? String(describing: self)
    }

    var layoutCompatibility: LayoutCompatibility {
        switch self {
        case let .sizing(action): action.compatibility
        case let .workspace(action): action.compatibility
        default: ActionCatalog.layoutCompatibility(for: self) ?? .shared
        }
    }
}
