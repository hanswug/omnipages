// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import OmniWMAutomation
import OmniWMIPC

// The bar: one panel per screen around a BarContentView. It draws what `apply` hands over
// and sends every click back to the controller.
@MainActor
final class NativeBar: WorkspaceBarPresenting, BarContentViewDelegate {
    private struct Screen {
        let monitor: Monitor
        let panel: WorkspaceBarPanel
        let background: BarBackgroundView
        let view: BarContentView
    }

    var panelFactory: @MainActor () -> WorkspaceBarPanel = { WorkspaceBarPanel.defaultPanel() }
    // Off for tests: a ghost is a window on screen.
    var showsDragGhost = true
    var orderPanel: @MainActor (WorkspaceBarPanel, Bool) -> Void = { panel, visible in
        if visible { panel.orderFrontRegardless() } else { panel.orderOut(nil) }
    }

    private(set) weak var controller: WMController?
    private weak var settings: SettingsStore?
    private static let surfacePolicy = SurfacePolicy(
        kind: .workspaceBar,
        hitTestPolicy: .interactive,
        capturePolicy: .included,
        suppressesManagedFocusRecovery: false
    )
    private let menuBarHold: MenuBarAutohideHold?
    private var screens: [Monitor.ID: Screen] = [:]
    private let menus = WorkspaceBarMenuPresenter()
    private let dragController = WorkspaceBarDragController()
    private var renamePanel: WorkspaceBarRenamePanel?
    private var menuMonitorId: Monitor.ID?
    private var renameMonitorId: Monitor.ID?
    private var autoHide = WorkspaceBarAutoHideState()
    private let autoHideDelays = WorkspaceBarAutoHideDelays()

    let needsWindowLayout = false

    var needsMouseMoves: Bool {
        !autoHide.targets.isEmpty
    }

    init(menuBarHold: MenuBarAutohideHold?) {
        self.menuBarHold = menuBarHold
    }

    func setup(controller: WMController, settings: SettingsStore) {
        self.controller = controller
        self.settings = settings
        configureDrag(controller: controller)
        // A build that hid the menu bar may have died holding it.
        if screens.isEmpty { menuBarHold?.update(hiding: false) }
    }

    func apply(_ bars: [DesiredBarSurface]) {
        guard let controller, let settings else { return }
        var stale = Set(screens.keys)
        var hidesMenuBar = false
        for bar in bars {
            let resolved = settings.workspaceBar.resolved(for: bar.monitor)
            guard controller.isWorkspaceBarEnabled(on: bar.monitor, resolved: resolved) else { continue }
            hidesMenuBar = hidesMenuBar || MenuBarAutohideHold.hidesMenuBar(resolved)
            // Upright bars aren't drawn yet.
            guard bar.isRetained, !bar.snapshot.orientation.isVertical else { continue }
            stale.remove(bar.monitor.id)
            update(screen(for: bar.monitor), with: bar, resolved: resolved)
        }
        for monitorId in stale {
            remove(monitorId)
        }
        menuBarHold?.update(hiding: hidesMenuBar)
        dragController.barsDidUpdate()
        // The views keep the frames they were last given, rebuilt ones too.
        showDrag()
        rebuildAutoHideTargets()
    }

    func cleanup() {
        autoHideDelays.cancelAll()
        autoHide.replaceTargets([])
        dragController.cancel()
        menus.cancel()
        renamePanel?.dismiss()
        for monitorId in Array(screens.keys) {
            remove(monitorId)
        }
        menuBarHold?.update(hiding: false)
    }

    // Colours and icons come with the next `apply`.
    func updateAppearance() {
        controller?.requestWorkspaceBarRefresh()
    }

    func refreshIcons() {
        controller?.requestWorkspaceBarRefresh()
    }

    func visibleBarFrames(on monitorId: Monitor.ID) -> [CGRect] {
        guard let panel = screens[monitorId]?.panel, panel.isVisible else { return [] }
        return [panel.frame]
    }

    func contentView(on monitorId: Monitor.ID) -> BarContentView? {
        screens[monitorId]?.view
    }

    // MARK: Drawing

    private func screen(for monitor: Monitor) -> Screen {
        if let existing = screens[monitor.id], existing.monitor == monitor { return existing }
        remove(monitor.id)
        let panel = panelFactory()
        panel.targetScreen = NSScreen.screens.first { $0.displayId == monitor.displayId }
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.onPress = { [weak self] in self?.cancelDrag() }
        let background = BarBackgroundView()
        let view = BarContentView()
        view.delegate = self
        view.autoresizingMask = [.width, .height]
        background.addSubview(view)
        panel.contentView = background
        SurfaceCoordinator.shared.register(
            window: panel,
            id: Self.surfaceId(monitor.id),
            policy: Self.surfacePolicy
        )
        let screen = Screen(monitor: monitor, panel: panel, background: background, view: view)
        screens[monitor.id] = screen
        return screen
    }

    private func remove(_ monitorId: Monitor.ID) {
        guard let screen = screens.removeValue(forKey: monitorId) else { return }
        SurfaceCoordinator.shared.unregister(id: Self.surfaceId(monitorId))
        screen.panel.orderOut(nil)
        screen.panel.close()
    }

    private static func surfaceId(_ monitorId: Monitor.ID) -> String {
        "native-bar-\(String(describing: monitorId))"
    }

    private func update(_ screen: Screen, with bar: DesiredBarSurface, resolved: ResolvedBarSettings) {
        guard let controller else { return }
        let monitor = bar.monitor
        let geometry = WorkspaceBarGeometry.resolve(monitor: monitor, resolved: resolved, isVisible: true)
        screen.view.maximumWidth = monitor.visibleFrame.width - 16
        screen.view.update(content(for: bar, resolved: resolved, controller: controller))
        let length = resolved.fullWidth ? 0 : screen.view.preferredWidth
        let frame = geometry.frame(fittingLength: length, monitor: monitor, resolved: resolved)
        screen.background.fill = BarBackgroundView.fill(for: resolved)
        screen.background.cornerRadius = resolved.fullWidth || resolved.solidBlackBackground
            ? 0 : WorkspaceBarGeometry.cornerRadius
        screen.panel.level = resolved.windowLevel.nsWindowLevel
        if screen.panel.frame != frame {
            screen.panel.setFrame(frame, display: true)
        }
        let width = min(screen.view.preferredWidth, frame.width)
        screen.view.frame = CGRect(x: ((frame.width - width) / 2).rounded(), y: 0, width: width, height: frame.height)
        orderPanel(screen.panel, bar.visible)
    }

    func content(
        for bar: DesiredBarSurface,
        resolved: ResolvedBarSettings,
        controller: WMController
    ) -> BarContent {
        let app: BarContent.App? = MenuBarAutohideHold.hidesMenuBar(resolved)
            ? NSWorkspace.shared.menuBarOwningApplication.map {
                BarContent.App(name: $0.localizedName ?? "", icon: $0.icon)
            }
            : nil
        return BarContent(
            snapshot: bar.snapshot,
            status: controller.barStatus(on: bar.monitor),
            map: controller.pageMap(on: bar.monitor),
            appMenu: app,
            textColor: resolved.textColor ?? Self.readableText(on: resolved.backgroundColor),
            accentColor: resolved.accentColor
        )
    }

    // Black on a light bar. Nil keeps the white the bar has on a dark one.
    static func readableText(on background: SettingsColor?) -> SettingsColor? {
        guard let background,
              0.299 * background.red + 0.587 * background.green + 0.114 * background.blue > 0.6
        else { return nil }
        return SettingsColor(red: 0, green: 0, blue: 0, alpha: 1)
    }

    // MARK: Clicks

    private func monitorId(of view: NSView) -> Monitor.ID? {
        screens.first { $0.value.view === view }?.key
    }

    func barView(_ view: NSView, perform command: BarCommand, from anchor: NSView) {
        guard let controller, let monitorId = monitorId(of: view) else { return }
        perform(command, on: monitorId, controller: controller, anchor: anchor)
    }

    private func perform(_ command: BarCommand, on monitorId: Monitor.ID, controller: WMController, anchor: NSView?) {
        func run(_ command: HotkeyCommand) {
            _ = controller.commandHandler.performCommand(command, source: .shell(monitorId))
        }
        switch command {
        case let .focusWorkspace(workspaceId):
            controller.focusWorkspaceFromBar(id: workspaceId)
        case let .focusWindow(token):
            guard let handle = controller.workspaceManager.handle(for: token) else { return }
            controller.focusWindowFromBar(handle: handle)
        case let .toggleScratchpad(slot):
            guard let index = ScratchpadIndex(slot) else { return }
            _ = controller.activateScratchpadFromBar(index: index, on: monitorId)
        case .cyclePadding:
            run(.workspace(.padding(.cycle)))
        case let .setPadding(name):
            guard let monitor = controller.workspaceManager.monitor(byId: monitorId) else { return }
            let position = name.flatMap { controller.paddingNames(on: monitor).firstIndex(of: $0) }.map { $0 + 1 }
            guard name == nil || position != nil else { return }
            run(.workspace(.padding(.set(position: position ?? 0))))
        case let .setPlace(place):
            run(.workspace(.newWindows(.setPlace(place))))
        case let .setJoin(join):
            run(.workspace(.newWindows(.setJoin(join))))
        case .toggleJoinWhenFull:
            run(.workspace(.newWindows(.toggleJoinWhenFull)))
        case let .setVisibleContainers(count):
            run(.sizing(.setVisibleContainers(count)))
        case let .flip(control):
            guard let tile = statusModel(controller).toggleTiles.first(where: { $0.control == control }) else { return }
            tile.isOn.wrappedValue.toggle()
        case .openSettings:
            statusModel(controller).openSettings()
        case .openAppRules:
            statusModel(controller).openAppRules()
        case .quit:
            statusModel(controller).quit()
        case .showAppleMenu:
            showApplicationMenu(.apple, on: monitorId, anchor: anchor)
        case .showAppMenu:
            showApplicationMenu(.application, on: monitorId, anchor: anchor)
        }
    }

    private func statusModel(_ controller: WMController) -> StatusMenuModel {
        StatusMenuModel(settings: controller.settings, controller: controller)
    }

    private func showApplicationMenu(_ content: MenuContent, on monitorId: Monitor.ID, anchor: NSView?) {
        guard let controller, let anchor, let window = anchor.window,
              let monitor = controller.workspaceManager.monitor(byId: monitorId),
              let app = content == .apple
              ? NSWorkspace.shared.frontmostApplication : NSWorkspace.shared.menuBarOwningApplication
        else { return }
        MenuAnywhereController.shared.showNativeMenu(
            for: app,
            content: content,
            anchor: window.convertToScreen(anchor.convert(anchor.bounds, to: nil)),
            edge: controller.settings.workspaceBar.resolved(for: monitor).position.popupEdge,
            visibleFrame: monitor.visibleFrame
        )
    }

    // MARK: Menus

    static let markSwitches: [StatusMenuControl] = [
        .bordersEnabled, .workspaceBarEnabled, .inactiveDimmingEnabled,
        .centerNewFloatingWindows, .autoHideScratchpads, .autoMoveScratchpads
    ]

    func menuItems(for target: BarMenuTarget, on monitorId: Monitor.ID) -> [WorkspaceBarMenuItem] {
        guard let controller, let monitor = controller.workspaceManager.monitor(byId: monitorId),
              let snapshot = screens[monitorId]?.view.content?.snapshot
        else { return [] }
        switch target {
        case .mark:
            let tiles = statusModel(controller).toggleTiles
            return BarMenus.mark(toggles: Self.markSwitches.compactMap { control in
                tiles.first { $0.control == control }.map { (control, $0.isOn.wrappedValue) }
            })
        case let .workspace(workspaceId):
            guard let target = controller.workspaceBarWorkspaceMenuTarget(for: workspaceId) else { return [] }
            return WorkspaceBarMenuBuilder.workspaceMenu(for: target, facts: controller.workspaceBarMenuFacts())
        case let .window(workspaceId, token):
            guard let window = snapshot.windowItem(workspaceId: workspaceId, token: token) else { return [] }
            let targets = window.allWindows.compactMap { info in
                controller.workspaceBarWindowMenuTarget(
                    for: info.id, title: info.title.isEmpty ? window.appName : info.title
                )
            }
            return WorkspaceBarMenuBuilder.windowMenu(for: targets, facts: controller.workspaceBarMenuFacts())
        case let .windowList(workspaceId, token):
            guard let window = snapshot.windowItem(workspaceId: workspaceId, token: token) else { return [] }
            return BarMenus.windowList(items: window.allWindows, appName: window.appName)
        case let .scratchpad(index):
            guard let item = snapshot.scratchpads.first(where: { $0.index == index }),
                  let target = controller.workspaceBarScratchpadMenuTarget(for: item, barMonitorId: monitorId)
            else { return [] }
            return WorkspaceBarMenuBuilder.scratchpadMenu(for: target)
        case .padding:
            guard let status = controller.barStatus(on: monitor) else { return [] }
            return BarMenus.padding(current: status.padding, names: status.paddings)
        case .pageMap:
            guard let status = controller.barStatus(on: monitor) else { return [] }
            return BarMenus.pageMap(status: status)
        }
    }

    func barView(_ view: NSView, showMenuFor target: BarMenuTarget, from anchor: NSView) {
        guard let controller, let monitorId = monitorId(of: view) else { return }
        let items = menuItems(for: target, on: monitorId)
        guard !items.isEmpty else { return }
        controller.focusPolicyEngine.beginLease(
            owner: .nativeMenu, reason: "workspace_bar_menu", suppressesFocusFollowsMouse: true, duration: nil
        )
        menuMonitorId = monitorId
        refreshAutoHide()
        let location = CGPoint(x: 0, y: anchor.isFlipped ? anchor.bounds.maxY : 0)
        let action = menus.present(items, at: location, in: anchor)
        menuMonitorId = nil
        refreshAutoHide()
        controller.focusPolicyEngine.endLease(owner: .nativeMenu)
        switch action {
        case let .bar(command)?:
            perform(command, on: monitorId, controller: controller, anchor: anchor)
        case let .renameWorkspace(workspaceId)?:
            _ = beginRename(workspaceId: workspaceId, monitorId: monitorId)
        case let action?:
            controller.performWorkspaceBarMenuAction(action, barMonitorId: monitorId)
        case nil:
            break
        }
    }

    func beginRename(workspaceId: WorkspaceDescriptor.ID, monitorId: Monitor.ID) -> Bool {
        guard let controller, let screen = screens[monitorId], screen.panel.isVisible,
              let monitor = controller.workspaceManager.monitor(byId: monitorId),
              let rawName = controller.workspaceManager.descriptor(for: workspaceId)?.name,
              let visibleFrame = screen.panel.screen?.visibleFrame
        else { return false }
        let panel = renamePanel ?? WorkspaceBarRenamePanel(
            ownedWindowRegistry: controller.ownedWindowRegistry,
            focusPolicyEngine: controller.focusPolicyEngine
        )
        renamePanel = panel
        panel.onVisibilityChanged = { [weak self] in self?.refreshAutoHide() }
        panel.isExemptWindow = { [weak self] window in
            self?.screens.values.contains { $0.panel === window } == true
        }
        let pill = screen.view.dropWorkspaces().first { $0.id == workspaceId }?.frame ?? screen.view.bounds
        let anchor = screen.panel.convertToScreen(screen.view.convert(pill, to: nil))
        renameMonitorId = monitorId
        panel.show(
            currentName: controller.settings.workspaces.configurations
                .first { $0.name == rawName }?.displayName ?? "",
            placeholder: rawName,
            attachment: PopupAttachment(
                sourceFrame: screen.panel.frame,
                edge: controller.settings.workspaceBar.resolved(for: monitor).position.popupEdge,
                alignment: CGPoint(x: anchor.midX, y: anchor.midY)
            ),
            visibleFrame: visibleFrame
        ) { [weak controller] name in
            _ = controller?.setWorkspaceDisplayName(
                name.trimmingCharacters(in: .whitespacesAndNewlines),
                forWorkspaceNamed: rawName
            )
        }
        return true
    }

    // MARK: Dragging

    private func configureDrag(controller: WMController) {
        dragController.onDraggingChanged = { [weak self] in
            self?.refreshAutoHide()
            self?.showDrag()
        }
        dragController.geometryProvider = { [weak self] in
            self?.dropGeometry() ?? WorkspaceBarDropGeometry(workspaces: [])
        }
        dragController.commit = { [weak controller] action, source in
            controller?.commitWorkspaceBarDrop(action, source: source) ?? false
        }
        dragController.makeGhost = { [weak self, weak controller] icon in
            guard self?.showsDragGhost == true else { return nil }
            return controller.map { WorkspaceBarDragGhost(icon: icon, ownedWindowRegistry: $0.ownedWindowRegistry) }
        }
        dragController.sourceIsValid = { [weak controller] source in
            guard let controller else { return false }
            return source.tokens
                .allSatisfy { controller.workspaceManager.entry(for: $0)?.workspaceId == source.workspaceId }
        }
    }

    func barView(_ view: NSView, drag phase: BarDragPhase, at location: CGPoint) {
        switch phase {
        case let .began(workspaceId, token):
            guard let controller, let monitorId = monitorId(of: view),
                  let item = screens[monitorId]?.view.content?.snapshot.items.first(where: { $0.id == workspaceId }),
                  let window = item.windows.first(where: { $0.id == token })
            else { return }
            let tokens = window.allWindows.map(\.id).filter { controller.canDragWorkspaceBarWindow($0) }
            guard !tokens.isEmpty else { return }
            dragController.begin(
                source: WorkspaceBarDragSource(
                    tokens: tokens,
                    workspaceId: workspaceId,
                    isFloating: item.floatingWindows.contains { $0.id == token }
                ),
                icon: window.icon,
                at: location
            )
        case .moved:
            dragController.update(at: location)
        case .ended:
            dragController.end(at: location)
            // The mouse is up: nothing stays marked, whether or not the move shows yet.
            dragController.presentation.clear()
        }
        showDrag()
    }

    func cancelDrag() {
        dragController.cancel()
    }

    private func showDrag() {
        for screen in screens.values {
            screen.view.dragSources = dragController.presentation.sourceTokens
            screen.view.dropHighlights = dragController.presentation.highlights
        }
    }

    // Where a dragged icon can go, in screen coordinates.
    func dropGeometry() -> WorkspaceBarDropGeometry {
        guard let controller else { return WorkspaceBarDropGeometry(workspaces: []) }
        var workspaces: [WorkspaceBarDropGeometry.Workspace] = []
        for screen in screens.values {
            guard let snapshot = screen.view.content?.snapshot else { continue }
            func onScreen(_ rect: CGRect) -> CGRect {
                screen.panel.convertToScreen(screen.view.convert(rect, to: nil))
            }
            for target in screen.view.dropWorkspaces() {
                guard let item = snapshot.items.first(where: { $0.id == target.id }) else { continue }
                let layout = controller.workspaceBarDropLayout(for: item.id)
                var frames: [WindowToken: CGRect] = [:]
                for icon in target.icons {
                    frames[icon.token] = onScreen(icon.frame)
                }
                let pill = onScreen(target.frame)
                workspaces.append(WorkspaceBarDropGeometry.Workspace(
                    id: item.id,
                    name: item.name,
                    layout: layout.layout,
                    // The whole height of the bar, so the pointer needn't be exact.
                    hitFrame: CGRect(
                        x: pill.minX - 1, y: screen.panel.frame.minY,
                        width: pill.width + 2, height: screen.panel.frame.height
                    ),
                    icons: item.tiledWindows.compactMap { window in
                        frames[window.id].map { frame in
                            WorkspaceBarDropGeometry.Icon(
                                tokens: window.allWindows.map(\.id),
                                frame: frame,
                                appName: window.appName,
                                placement: window.windowCount == 1 && !window.isAppHidden
                                    ? layout.placements[window.id] : nil
                            )
                        }
                    },
                    columnCount: layout.columnCount
                ))
            }
        }
        return WorkspaceBarDropGeometry(workspaces: workspaces)
    }

    // MARK: Auto-hide at the screen edge

    func isPointerRevealed(on monitorId: Monitor.ID) -> Bool {
        autoHide.revealed.contains(monitorId)
    }

    private func rebuildAutoHideTargets() {
        guard let controller else { return }
        let targets = screens.values.compactMap { screen -> WorkspaceBarAutoHideTarget? in
            let resolved = controller.settings.workspaceBar.resolved(for: screen.monitor)
            guard resolved.edgeReveal, controller.canAutoHideWorkspaceBar(on: screen.monitor, resolved: resolved)
            else { return nil }
            return WorkspaceBarAutoHideTarget(monitor: screen.monitor, frames: [screen.panel.frame], resolved: resolved)
        }
        autoHide.replaceTargets(targets)
        controller.mouseEventHandler.reconcileMouseMoveSubscription()
        if needsMouseMoves {
            refreshAutoHide()
        } else {
            handleAutoHideMouseMoved(at: controller.currentMouseLocation())
        }
    }

    func refreshAutoHide() {
        guard let controller, needsMouseMoves else { return }
        for index in autoHide.targets.indices {
            let id = autoHide.targets[index].id
            guard let screen = screens[id] else { continue }
            let isPinned = dragController.isDragging || menuMonitorId == id
                || (renamePanel?.isVisible == true && renameMonitorId == id)
            autoHide.setPresentation(at: index, isVisible: screen.panel.isVisible, isPinned: isPinned)
        }
        handleAutoHideMouseMoved(at: controller.currentMouseLocation())
    }

    func handleAutoHideMouseMoved(at pointer: CGPoint) {
        guard needsMouseMoves || !autoHide.revealed.isEmpty || !autoHideDelays.pendingIds.isEmpty else { return }
        let desired = autoHide.desired(pointer: pointer)
        var changed = false
        for id in desired.union(autoHide.revealed).union(autoHideDelays.pendingIds) {
            let reveals = desired.contains(id)
            guard reveals != autoHide.revealed.contains(id) else {
                autoHideDelays.cancel(id)
                continue
            }
            let delay = autoHideDelay(revealing: reveals, on: id)
            guard delay <= 0 else {
                autoHideDelays.schedule(revealing: reveals, for: id, afterMilliseconds: delay) { [weak self] in
                    self?.finishAutoHideDelay(for: id)
                }
                continue
            }
            autoHideDelays.cancel(id)
            autoHide.setRevealed(reveals, for: id)
            changed = true
        }
        if changed { controller?.requestWorkspaceBarRefresh() }
    }

    private func autoHideDelay(revealing: Bool, on id: Monitor.ID) -> Double {
        guard let settings = controller?.settings.workspaceBar, let isVisible = autoHide.isVisible(on: id)
        else { return 0 }
        guard revealing else { return settings.resolvedAutoHideHideDelayMilliseconds }
        return isVisible ? 0 : settings.resolvedAutoHideRevealDelayMilliseconds
    }

    private func finishAutoHideDelay(for id: Monitor.ID) {
        guard let controller else { return }
        let reveals = autoHide.desired(pointer: controller.currentMouseLocation()).contains(id)
        guard reveals != autoHide.revealed.contains(id) else { return }
        autoHide.setRevealed(reveals, for: id)
        controller.requestWorkspaceBarRefresh()
    }
}

// The bar's own colour, or what the settings ask for instead.
final class BarBackgroundView: NSView {
    enum Fill: Equatable {
        case none
        case color(NSColor)
    }

    var fill = Fill.none {
        didSet {
            if fill != oldValue { needsDisplay = true }
        }
    }

    var cornerRadius = WorkspaceBarGeometry.cornerRadius {
        didSet {
            if cornerRadius != oldValue { needsDisplay = true }
        }
    }

    static func fill(for resolved: ResolvedBarSettings) -> Fill {
        if resolved.solidBlackBackground { return .color(.black) }
        if resolved.transparentBackground { return .none }
        let color = resolved.backgroundColor.map {
            NSColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: $0.alpha)
        } ?? NSColor.windowBackgroundColor
        return .color(color.withAlphaComponent(color.alphaComponent * resolved.backgroundOpacity))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard case let .color(color) = fill else { return }
        color.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius).fill()
    }
}
