// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

// What the app asks of a bar. The native bar plugs in here.
//
// In: `apply` hands over, per screen, the workspaces with their windows and the scratchpads
// (`DesiredBarSurface.snapshot`). Padding, new-window rule, visible containers and layout are asked
// for with `WMController.barStatus(on:)`.
// Out: the bar calls the controller, in `WMController+WorkspaceBarActions` (focus, scratchpads),
// `WMController+WorkspaceBarDrop` (drag targets) and the command handler.
// A bar that hides macOS's menu bar holds it through `MenuBarAutohideHold` and gives it back in `cleanup`.
@MainActor
protocol WorkspaceBarPresenting: AnyObject {
    // True when the bar draws where each window sits, so `apply` carries layout targets.
    var needsWindowLayout: Bool { get }
    var needsMouseMoves: Bool { get }

    func setup(controller: WMController, settings: SettingsStore)
    func apply(_ bars: [DesiredBarSurface])
    func cleanup()
    func updateAppearance()
    func refreshIcons()
    func refreshAutoHide()
    func handleAutoHideMouseMoved(at pointer: CGPoint)
    func isPointerRevealed(on monitorId: Monitor.ID) -> Bool
    func visibleBarFrames(on monitorId: Monitor.ID) -> [CGRect]
    // False when the bar has no place to type in; the controller then asks with a prompt.
    func beginRename(workspaceId: WorkspaceDescriptor.ID, monitorId: Monitor.ID) -> Bool
}

@MainActor
protocol CommandPaletteOpening: AnyObject {
    func toggle(wmController: WMController)
}

// A view in a bar that opens the status menu. A click on it while the menu is open only closes it.
@MainActor
protocol StatusMenuButtonProviding: NSView {
    func isStatusMenuButton(for event: NSEvent) -> Bool
}

@MainActor
enum BarStatusButton {
    static func contains(_ event: NSEvent?, in window: NSWindow) -> Bool {
        guard let event, event.window === window,
              let content = window.contentView
        else { return false }
        let point = content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
        var view = content.hitTest(point)
        while let candidate = view {
            if let button = candidate as? any StatusMenuButtonProviding {
                return button.isStatusMenuButton(for: event)
            }
            view = candidate.superview
        }
        return false
    }
}

// Before a bar is installed, as in tests, nothing is drawn and nothing is held.
private final class UninstalledBar: WorkspaceBarPresenting {
    let needsWindowLayout = false
    let needsMouseMoves = false

    func setup(controller _: WMController, settings _: SettingsStore) {}
    func apply(_: [DesiredBarSurface]) {}
    func cleanup() {}
    func updateAppearance() {}
    func refreshIcons() {}
    func refreshAutoHide() {}
    func handleAutoHideMouseMoved(at _: CGPoint) {}
    func isPointerRevealed(on _: Monitor.ID) -> Bool {
        false
    }

    func visibleBarFrames(on _: Monitor.ID) -> [CGRect] {
        []
    }

    func beginRename(workspaceId _: WorkspaceDescriptor.ID, monitorId _: Monitor.ID) -> Bool {
        false
    }
}

// What a bar shows beside its workspaces, for the workspace a screen is on.
struct BarStatus: Equatable {
    var layout: ActiveLayoutKind
    var padding: String?
    var paddings: [String]
    var newWindows: NewWindowRule?
    var visibleContainers: Int
}

extension WMController {
    var bar: any WorkspaceBarPresenting {
        if let nativeBar { return nativeBar }
        let empty = UninstalledBar()
        nativeBar = empty
        return empty
    }

    var palette: (any CommandPaletteOpening)? {
        nativePalette
    }

    // Call before settings are applied.
    func installNativeSurfaces(bar: any WorkspaceBarPresenting, palette: (any CommandPaletteOpening)? = nil) {
        nativeBar = bar
        nativePalette = palette ?? NativePalette()
        // Tab titles and title rules need them, with or without a bar that shows titles.
        AppAXContextRegistry.setWindowTitleNotifications(true)
    }

    func barStatus(on monitor: Monitor) -> BarStatus? {
        guard let workspaceId = workspaceManager.visibleWorkspaceId(on: monitor.id) else { return nil }
        return BarStatus(
            layout: workspaceManager.activeLayoutKind(for: workspaceId),
            padding: paddingName(for: workspaceId, on: monitor),
            paddings: paddingNames(on: monitor),
            newWindows: newWindowRule(shownOn: monitor),
            visibleContainers: visibleContainerCount(shownOn: monitor)
        )
    }
}
