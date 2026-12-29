// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

// The command palette: one floating panel around a PaletteView. Giving the keyboard back and running a
// command on the window it came from is `CommandPaletteFocusSession` and `CommandPaletteActionExecutor`;
// this only decides when.
@MainActor
final class NativePalette: NSObject, CommandPaletteOpening, NSWindowDelegate, PaletteViewDelegate {
    static let size = NSSize(width: 640, height: 430)
    private static let minimumSize = NSSize(width: 480, height: 240)

    enum DismissReason {
        case cancel
        case selection
        case deactivation
    }

    // Off for tests: these put a window on screen and take the keyboard.
    var present: @MainActor (NSPanel) -> Void = { panel in
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    var openShortcutSettings: @MainActor (WMController, String) -> Void = { controller, id in
        controller.settingsWindowController.show(
            settings: controller.settings, controller: controller, section: .hotkeys, itemID: id
        )
    }

    private(set) var isVisible = false
    private(set) var panel: NSPanel?
    private(set) var view: PaletteView?
    private let environment: CommandPaletteEnvironment
    private let ownedWindowRegistry: OwnedWindowRegistry
    private let focusSession: CommandPaletteFocusSession
    private let actionExecutor: CommandPaletteActionExecutor
    private weak var wmController: WMController?
    private var list: PaletteList?
    // Where it was left, for as long as the app runs.
    private var lastFrame: NSRect?

    init(
        environment: CommandPaletteEnvironment = .init(),
        ownedWindowRegistry: OwnedWindowRegistry = .shared
    ) {
        self.environment = environment
        self.ownedWindowRegistry = ownedWindowRegistry
        let focusSession = CommandPaletteFocusSession(environment: environment)
        self.focusSession = focusSession
        actionExecutor = CommandPaletteActionExecutor(environment: environment, focusSession: focusSession)
        super.init()
    }

    func toggle(wmController: WMController) {
        if isVisible {
            dismiss(reason: .cancel)
        } else {
            show(wmController: wmController)
        }
    }

    private func show(wmController: WMController) {
        actionExecutor.cancelPendingCommand()
        self.wmController = wmController
        // Before anything of ours can take the keyboard.
        focusSession.begin(wmController: wmController)
        let items = Self.listedItems(wmController)
        list = PaletteList(items: items, states: PaletteStates.states(for: items, controller: wmController))

        let (panel, view) = surface()
        place(panel)
        view.query = ""
        reload(selecting: nil)
        isVisible = true
        wmController.focusPolicyEngine.beginLease(owner: .commandPalette, reason: "command_palette", duration: nil)
        present(panel)
        view.focusSearchField()
    }

    static func listedItems(_ controller: WMController) -> [CommandPaletteCommandItem] {
        CommandPaletteSearch.buildCommandItems(from: controller)
    }

    // Only `.cancel` takes the keyboard back: after a click elsewhere it stays where the user put it,
    // and a command that runs brings it back itself.
    func dismiss(reason: DismissReason) {
        guard isVisible else { return }
        isVisible = false
        wmController?.focusPolicyEngine.endLease(owner: .commandPalette)
        lastFrame = panel?.frame
        panel?.orderOut(nil)
        let restoreTarget = reason == .cancel ? focusSession.restoreFocusTarget : nil
        focusSession.clear()
        wmController = nil
        list = nil
        if let restoreTarget {
            _ = focusSession.focus(target: restoreTarget)
        }
    }

    func windowDidResignKey(_: Notification) {
        dismiss(reason: .deactivation)
    }

    private func surface() -> (NSPanel, PaletteView) {
        if let panel, let view { return (panel, view) }
        let frame = NSRect(origin: .zero, size: Self.size)
        let panel = NonactivatingPanel(
            contentRect: frame,
            styleMask: [.titled, .fullSizeContentView, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.delegate = self
        panel.title = "Command Palette"
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true
        }
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.moveToActiveSpace]
        panel.contentMinSize = Self.minimumSize
        let view = PaletteView(frame: frame)
        view.delegate = self
        panel.contentView = view
        ownedWindowRegistry.register(panel)
        self.panel = panel
        self.view = view
        return (panel, view)
    }

    // The screen with the pointer: where it was left there, else a little above the middle.
    private func place(_ panel: NSPanel) {
        guard let screen = NSScreen.screen(containing: NSEvent.mouseLocation) ?? NSScreen.main else { return }
        panel.setFrame(
            Self.frame(last: lastFrame, screen: screen.frame, visible: screen.visibleFrame), display: false
        )
    }

    static func frame(last: NSRect?, screen: NSRect, visible: NSRect) -> NSRect {
        let size = NSSize(
            width: min(last?.width ?? Self.size.width, visible.width),
            height: min(last?.height ?? Self.size.height, visible.height)
        )
        let origin = if let last, screen.contains(NSPoint(x: last.midX, y: last.maxY - 20)) {
            NSPoint(x: last.minX, y: last.maxY - size.height)
        } else {
            NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2 + 80)
        }
        return NSRect(
            x: min(max(origin.x, visible.minX), visible.maxX - size.width),
            y: min(max(origin.y, visible.minY), visible.maxY - size.height),
            width: size.width,
            height: size.height
        )
    }

    private func reload(selecting id: String?) {
        guard let list, let view, let settings = wmController?.settings else { return }
        view.show(list.entries(query: view.query, pinned: settings.commandPalette.pinned), selecting: id)
    }

    // MARK: PaletteViewDelegate

    func paletteView(_: PaletteView, didType _: String) {
        reload(selecting: nil)
    }

    func paletteViewCancel(_: PaletteView) {
        dismiss(reason: .cancel)
    }

    func paletteView(_: PaletteView, run id: String) {
        guard isVisible, let wmController,
              let item = list?.items.first(where: { $0.id == id }),
              item.isLayoutCompatible
        else { return }
        let command = item.spec.command
        if command == .openCommandPalette {
            dismiss(reason: .cancel)
            return
        }
        let target = command == .openSettings ? nil : focusSession.restoreFocusTarget
        dismiss(reason: .selection)
        actionExecutor.perform(.command(wmController, command, target))
    }

    func paletteView(_: PaletteView, togglePin id: String) {
        guard let settings = wmController?.settings else { return }
        settings.commandPalette.togglePin(id)
        reload(selecting: id)
    }

    func paletteView(_: PaletteView, menuFor id: String) -> NSMenu? {
        guard let list, let settings = wmController?.settings,
              let item = list.items.first(where: { $0.id == id })
        else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector, enabled: Bool = true) {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            entry.target = self
            entry.representedObject = id
            entry.isEnabled = enabled
        }
        let shown = list.shownPins(settings.commandPalette.pinned)
        if let index = shown.firstIndex(of: id) {
            add("Unpin", #selector(togglePinFromMenu))
            add("Move Up", #selector(moveUpFromMenu), enabled: index > 0)
            add("Move Down", #selector(moveDownFromMenu), enabled: index < shown.count - 1)
        } else {
            add("Pin", #selector(togglePinFromMenu))
        }
        menu.addItem(.separator())
        add("Change Shortcut…", #selector(changeShortcut), enabled: item.spec.visibility != .unassignable)
        return menu
    }

    @objc private func togglePinFromMenu(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let view else { return }
        paletteView(view, togglePin: id)
    }

    @objc private func moveUpFromMenu(_ sender: NSMenuItem) {
        movePin(sender, by: -1)
    }

    @objc private func moveDownFromMenu(_ sender: NSMenuItem) {
        movePin(sender, by: 1)
    }

    private func movePin(_ sender: NSMenuItem, by step: Int) {
        guard let id = sender.representedObject as? String, let list, let settings = wmController?.settings
        else { return }
        settings.commandPalette.movePin(id, by: step, among: list.shownPins(settings.commandPalette.pinned))
        reload(selecting: id)
    }

    @objc private func changeShortcut(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, let wmController else { return }
        dismiss(reason: .selection)
        openShortcutSettings(wmController, id)
    }
}
