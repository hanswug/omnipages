// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import OmniWMAutomation
import OmniWMIPC

// Everything one screen's bar shows. The presenter fills it, the view draws it.
struct BarContent: Equatable {
    struct App: Equatable {
        var name: String
        var icon: NSImage?
    }

    var snapshot: WorkspaceBarSnapshot
    var status: BarStatus?
    var map: BarPageMap?
    // Set only while macOS's menu bar is hidden: the Apple and app menu buttons show then.
    var appMenu: App?
    var textColor: SettingsColor?
    var accentColor: SettingsColor?
}

// What a click or a menu entry asks for.
enum BarCommand: Equatable {
    case focusWorkspace(WorkspaceDescriptor.ID)
    case focusWindow(WindowToken)
    case toggleScratchpad(Int)
    case cyclePadding
    // Nil turns padding off.
    case setPadding(String?)
    case setPlace(IPCNewWindowPlace)
    case setJoin(IPCNewWindowJoin)
    case setVisibleContainers(Int)
    case toggleJoinWhenFull
    case flip(StatusMenuControl)
    case openSettings
    case openAppRules
    case quit
    case showAppleMenu
    case showAppMenu
}

// What was clicked, when the answer is a menu.
enum BarMenuTarget: Equatable {
    case mark
    case workspace(WorkspaceDescriptor.ID)
    case window(WorkspaceDescriptor.ID, WindowToken)
    // The windows of an app with several, to pick one.
    case windowList(WorkspaceDescriptor.ID, WindowToken)
    case scratchpad(Int)
    case padding
    case pageMap
}

enum BarDragPhase: Equatable {
    case began(WorkspaceDescriptor.ID, WindowToken)
    case moved
    case ended
}

@MainActor
protocol BarContentViewDelegate: AnyObject {
    func barView(_ view: NSView, perform command: BarCommand, from anchor: NSView)
    func barView(_ view: NSView, showMenuFor target: BarMenuTarget, from anchor: NSView)
    // `location` is in screen coordinates.
    func barView(_ view: NSView, drag phase: BarDragPhase, at location: CGPoint)
}
