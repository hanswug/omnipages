// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

extension WindowToken {
    @MainActor
    init(ownWindow window: NSWindow) {
        self.init(pid: getpid(), windowId: window.windowNumber)
    }
}

// Settings behaves like macOS's own: a float on the workspace you're on, and it comes to you.
// The window is ours, so no accessibility callbacks tell us about it; this admits it to the
// window manager and reports what happens to it, so commands pressed over it act on it.
@MainActor
final class SettingsWindowManager: NSObject, NSWindowDelegate {
    struct PendingWindow {
        weak var window: NSWindow?
        let workspace: WorkspaceDescriptor.ID?
        let shouldClose: () -> Bool
    }

    struct ManagementStopRestoration {
        let token: WindowToken
        let window: NSWindow
        let frame: CGRect?
    }

    private struct RegisteredWindow {
        let token: WindowToken
        let window: NSWindow
        let entry: WindowState
    }

    unowned let controller: WMController
    private(set) var windows: [WindowToken: NSWindow] = [:]
    var liveResizeStarts: [WindowToken: CGRect] = [:]
    var applyingFrames: Set<WindowToken> = []
    private var closeGuards: [WindowToken: () -> Bool] = [:]
    private(set) var pending: PendingWindow?
    private(set) var isShuttingDown = false
    var activateApplication: () -> Void = { NSApp.activate() }
    var focusWithoutRaising: (WindowToken) -> Void = { token in
        WindowFocusDispatcher.shared.drain()
        MainThreadAXSpanTrace.measure(.privateFocus, pid: token.pid, windowId: token.windowId) {
            OmniWM.focusWindow(pid: token.pid, windowId: UInt32(token.windowId))
        }
    }

    init(controller: WMController) {
        self.controller = controller
    }

    @discardableResult
    func show(_ window: NSWindow, shouldClose: @escaping () -> Bool) -> Bool {
        guard controller.hasStartedServices, !isShuttingDown else {
            pending = PendingWindow(
                window: window, workspace: controller.activeWorkspace()?.id, shouldClose: shouldClose
            )
            return false
        }
        pending = nil
        let existing = WindowToken(ownWindow: window)
        if windows[existing] === window {
            // Like macOS's own Settings: it comes to the workspace you're on, not you to it.
            if let here = controller.activeWorkspace()?.id,
               controller.workspaceManager.workspace(for: existing) != here
            {
                // A minimized window isn't moved, and macOS reports the restore only later.
                if window.isMiniaturized { window.deminiaturize(nil) }
                controller.workspaceManager.setWindowMinimized(false, token: existing, source: .service)
                controller.workspaceNavigationHandler.moveWindowsFromBar([existing], toWorkspaceId: here)
            }
            return navigate(to: existing)
        }
        guard let token = admit(window, shouldClose: shouldClose),
              let workspace = controller.workspaceManager.workspace(for: token) else { return false }
        focusAdmitted(token, in: workspace)
        return true
    }

    func admitPending() {
        guard let waiting = pending else { return }
        pending = nil
        guard controller.hasStartedServices, !isShuttingDown, let window = waiting.window,
              window.isVisible || window.isMiniaturized
        else { return }
        let workspace = waiting.workspace.flatMap { controller.workspaceManager.descriptor(for: $0)?.id }
        guard let token = admit(window, to: workspace, shouldClose: waiting.shouldClose),
              let admittedWorkspace = controller.workspaceManager.workspace(for: token) else { return }
        if window.isKeyWindow, navigate(to: token) { return }
        controller.layoutRefreshController.requestRelayout(
            reason: .axWindowChanged, affectedWorkspaceIds: [admittedWorkspace]
        )
    }

    @discardableResult
    func admit(
        _ window: NSWindow,
        to workspace: WorkspaceDescriptor.ID? = nil,
        shouldClose: (() -> Bool)? = nil
    ) -> WindowToken? {
        guard let workspace = workspace ?? controller.activeWorkspace()?.id else { return nil }
        let metadata = HostedWindowMetadata(
            appId: HostedWindowMetadata.settingsAppID, title: window.title, minimumSize: window.minSize,
            icon: HostedWindowMetadata.settingsIcon, admitsFloating: true
        )
        guard let token = register(window, metadata: metadata, to: workspace) else { return nil }
        controller.workspaceManager.updateFloatingGeometry(frame: window.frame, for: token)
        let placed = controller.placeArrivingFloat(token, frame: window.frame, in: workspace)
        if placed != window.frame { setFloatingFrame(placed, for: token) }
        controller.workspaceManager.setWindowMinimized(window.isMiniaturized, token: token, source: .service)
        controller.ownedWindowRegistry.setManagedFocusRecoverySuppressed(false, for: window)
        closeGuards[token] = shouldClose
        return token
    }

    // Takes the window into the workspace and listens to it. Tests register their own kind of window here.
    @discardableResult
    func register(
        _ window: NSWindow, metadata: HostedWindowMetadata, to workspace: WorkspaceDescriptor.ID
    ) -> WindowToken? {
        let token = WindowToken(ownWindow: window)
        guard !isShuttingDown, windows[token] == nil else { return nil }
        windows[token] = window
        guard controller.workspaceManager.addHostedWindow(
            token: token, metadata: metadata, to: workspace, initialFrame: window.frame
        ) != nil else {
            windows.removeValue(forKey: token)
            return nil
        }
        window.delegate = self
        return token
    }

    private func focusAdmitted(_ token: WindowToken, in workspace: WorkspaceDescriptor.ID) {
        controller.layoutRefreshController.requestRelayout(reason: .axWindowChanged, affectedWorkspaceIds: [workspace])
        _ = controller.focusWindow(token)
    }

    private func navigate(to token: WindowToken) -> Bool {
        if windows[token]?.isMiniaturized == true { windows[token]?.deminiaturize(nil) }
        guard let handle = controller.workspaceManager.handle(for: token) else { return false }
        return controller.windowActionHandler.navigateToWindow(handle: handle)
    }

    func isManagedOwnedFocusTarget(activeRequest: ManagedFocusRequest?) -> Bool {
        let keyToken = NSApp?.keyWindow.map { WindowToken(ownWindow: $0) }
        guard let token = keyToken ?? activeRequest?.token ?? controller.workspaceManager.nativeManagedFocusToken,
              token.pid == getpid(), windows[token] != nil
        else { return false }
        return controller.isOwnedWindow(windowNumber: token.windowId)
    }

    func frame(for token: WindowToken) -> CGRect? {
        windows[token]?.frame
    }

    func window(withWindowNumber windowNumber: Int) -> NSWindow? {
        windows[WindowToken(pid: getpid(), windowId: windowNumber)]
    }

    @discardableResult
    func setFrame(_ frame: CGRect, for token: WindowToken, components: AXFrameComponents = .all) -> Bool {
        guard let window = windows[token] else { return false }
        var target = window.frame
        if components.contains(.position) {
            target.origin = CGPoint(x: frame.minX, y: frame.maxY - target.height)
        }
        if components.contains(.size) {
            let top = target.maxY
            target.size = frame.size
            target.origin.y = top - target.height
        }
        if window.frame != target {
            applyingFrames.insert(token)
            defer { applyingFrames.remove(token) }
            window.setFrame(target, display: true)
        }
        return true
    }

    @discardableResult
    func setFloatingFrame(_ frame: CGRect, for token: WindowToken) -> Bool {
        setFrame(frame, for: token)
    }

    @discardableResult
    func setHidden(_ hidden: Bool, for token: WindowToken) -> Bool {
        guard let window = windows[token] else { return false }
        let hidden = hidden || window.isMiniaturized
            || controller.workspaceManager.isWindowSuppressedByMacOS(token)
        if hidden, window.isVisible {
            window.orderOut(nil)
        } else if !hidden, !window.isVisible {
            window.orderFront(nil)
        }
        return true
    }

    @discardableResult
    func restoreIfMinimized(_ token: WindowToken) -> Bool {
        guard let window = windows[token] else { return false }
        if window.isMiniaturized { window.deminiaturize(nil) }
        return !window.isMiniaturized
    }

    @discardableResult
    func orderFront(_ token: WindowToken) -> Bool {
        guard let window = windows[token] else { return false }
        window.orderFront(nil)
        return true
    }

    @discardableResult
    func focus(_ token: WindowToken, raisesWindow: Bool = true) -> Bool {
        guard let window = windows[token], controller.workspaceManager.entry(for: token) != nil,
              restoreIfMinimized(token) else { return false }
        if raisesWindow {
            window.makeKeyAndOrderFront(nil)
            activateApplication()
        } else {
            window.makeKey()
        }
        focusWithoutRaising(token)
        return true
    }

    @discardableResult
    func close(_ token: WindowToken) -> Bool {
        guard let window = windows[token] else { return false }
        window.performClose(nil)
        return true
    }

    func shutdown() {
        guard !isShuttingDown else { return }
        isShuttingDown = true
        if let request = controller.intentLedger.activeManagedRequest, windows[request.token] != nil {
            controller.cancelManagedFocusRequest(request)
        }
        for window in Array(windows.values) {
            window.close()
        }
    }

    // MARK: - Management stop and resume

    func prepareManagementStop() -> [ManagementStopRestoration] {
        let manager = controller.workspaceManager
        return windows.compactMap { token, window in
            guard let entry = manager.entry(for: token), entry.target.hostedMetadata != nil,
                  entry.layoutReason != .nativeFullscreen,
                  manager.nativeFullscreenRecord(for: token) == nil,
                  !manager.spaceTopology.isWindowOnFullscreenSpace(entry.windowId),
                  !manager.spaceTopology.isWindowOnKnownInactiveSpace(entry.windowId)
            else { return nil }
            let hidden = manager.hiddenState(for: token)
            let frame = window.frame
            if hidden == nil, StopWindowGeometry.isOnscreen(frame, monitors: manager.monitors) {
                return ManagementStopRestoration(token: token, window: window, frame: frame)
            }
            let monitor = manager.monitor(for: entry.workspaceId)
                ?? (hidden?.referenceMonitorId ?? entry.floatingState?.referenceMonitorId)
                .flatMap { manager.monitor(byId: $0) }
                ?? manager.monitors.first(where: \.isMain) ?? manager.monitors.first
            let placement = StopWindowGeometry.placement(
                floating: entry.mode == .floating ? entry.floatingState : nil,
                hidden: hidden, monitor: monitor
            )
            return ManagementStopRestoration(
                token: token, window: window,
                frame: StopWindowGeometry.destination(for: frame, in: monitor?.visibleFrame, placement: placement)
            )
        }
    }

    func restoreForManagementStop(_ restorations: [ManagementStopRestoration]) {
        liveResizeStarts.removeAll()
        let manager = controller.workspaceManager
        for restoration in restorations {
            let token = restoration.token
            guard windows[token] === restoration.window, manager.entry(for: token)?.target.hostedMetadata != nil
            else { continue }
            guard let frame = restoration.frame, setFrame(frame, for: token) else {
                Log.diagnostics.error("Settings stop restoration has no connected monitor: window=\(token.windowId)")
                continue
            }
            let window = restoration.window
            manager.observeHostedWindowGeometry(frame: window.frame, for: token)
            manager.setWindowMinimized(window.isMiniaturized, token: token, source: .service)
            manager.setHiddenState(nil, for: token)
            if !window.isMiniaturized { setHidden(false, for: token) }
        }
    }

    func reconcileManagementResume() {
        guard controller.hasStartedServices else { return }
        let manager = controller.workspaceManager
        for (token, window) in windows {
            guard let entry = manager.entry(for: token), entry.target.hostedMetadata != nil else { continue }
            manager.setWindowMinimized(window.isMiniaturized, token: token, source: .service)
            guard manager.hiddenState(for: token) == nil else { continue }
            manager.observeHostedWindowGeometry(frame: window.frame, for: token)
            if entry.mode == .floating, !window.isMiniaturized {
                controller.axEventHandler.updateFloatingWindowGeometryAndMonitorMembership(
                    entry: entry, frame: window.frame
                )
            }
        }
    }

    // MARK: - NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        closeGuards[WindowToken(ownWindow: sender)]?() ?? true
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        guard let registered = registeredWindow(in: notification), controller.hasStartedServices,
              !applyingFrames.contains(registered.token), registered.entry.mode == .tiling else { return }
        liveResizeStarts[registered.token] = registered.window.frame
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard let registered = registeredWindow(in: notification),
              let start = liveResizeStarts[registered.token] else { return }
        defer { liveResizeStarts.removeValue(forKey: registered.token) }
        observeNativeGeometry(registered.window, token: registered.token)
        let entry = registered.entry
        guard controller.hasStartedServices, entry.mode == .tiling else { return }
        if !controller.mouseEventHandler.adoptHostedNativeResize(entry, from: start, to: registered.window.frame) {
            controller.layoutRefreshController.requestRelayout(
                reason: .axWindowChanged, affectedWorkspaceIds: [entry.workspaceId]
            )
        }
    }

    func windowDidResize(_ notification: Notification) {
        guard let registered = registeredWindow(in: notification) else { return }
        observeNativeGeometry(registered.window, token: registered.token)
    }

    func windowDidMove(_ notification: Notification) {
        guard let registered = registeredWindow(in: notification) else { return }
        observeNativeGeometry(registered.window, token: registered.token)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard controller.hasStartedServices,
              let registered = registeredWindow(in: notification), registered.window.isKeyWindow else { return }
        let token = registered.token
        let entry = registered.entry
        if let request = controller.intentLedger.activeManagedRequest, request.token != token {
            guard isDirectFocusEvent(for: registered.window) else { return }
            controller.cancelManagedFocusRequest(request)
        }
        let request = controller.intentLedger.activeManagedRequest(for: token)
        guard controller.workspaceManager.canConfirmManagedFocus(
            token, in: entry.workspaceId, requestId: request?.requestId
        ) else { return }
        let monitorId = controller.workspaceManager.monitorId(for: entry.workspaceId)
        let isActive = monitorId.map { controller.workspaceManager.activeWorkspace(on: $0)?.id == entry.workspaceId }
            ?? false
        controller.axEventHandler.handleManagedAppActivation(
            entry: entry, isWorkspaceActive: isActive, appFullscreen: false,
            source: .focusedWindowChanged, activeRequestId: request?.requestId, bindCurrentPidRequest: false
        )
    }

    func windowDidMiniaturize(_ notification: Notification) {
        updateMinimized(true, notification: notification)
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        updateMinimized(false, notification: notification)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let token = windows.first(where: { $0.value === window })?.key
        else { return }
        windows.removeValue(forKey: token)
        closeGuards.removeValue(forKey: token)
        applyingFrames.remove(token)
        liveResizeStarts.removeValue(forKey: token)
        guard let entry = controller.workspaceManager.entry(for: token),
              entry.target.hostedMetadata != nil else { return }
        guard controller.hasStartedServices, !isShuttingDown else {
            controller.workspaceManager.removeHostedWindow(token)
            return
        }
        controller.axEventHandler.retireManagedWindow(
            entry, reason: .destroyed(shouldRecoverFocus: true, allowsPreferredRecoveryToken: true)
        )
    }

    // MARK: - Helpers

    private func registeredWindow(in notification: Notification) -> RegisteredWindow? {
        guard !isShuttingDown, let window = notification.object as? NSWindow else { return nil }
        let token = WindowToken(ownWindow: window)
        guard windows[token] === window,
              let entry = controller.workspaceManager.entry(for: token), entry.target.hostedMetadata != nil
        else { return nil }
        return RegisteredWindow(token: token, window: window, entry: entry)
    }

    private func isDirectFocusEvent(for window: NSWindow) -> Bool {
        guard let event = NSApp?.currentEvent, event.window === window else { return false }
        switch event.type {
        case .leftMouseDown,
             .rightMouseDown,
             .otherMouseDown,
             .keyDown:
            return true
        default:
            return false
        }
    }

    private func observeNativeGeometry(_ window: NSWindow, token: WindowToken) {
        guard controller.hasStartedServices, !applyingFrames.contains(token),
              let entry = controller.workspaceManager.entry(for: token), entry.target.hostedMetadata != nil,
              controller.workspaceManager.hiddenState(for: token) == nil
        else { return }
        controller.workspaceManager.observeHostedWindowGeometry(frame: window.frame, for: token)
        if entry.mode == .floating {
            controller.axEventHandler.updateFloatingWindowGeometryAndMonitorMembership(
                entry: entry, frame: window.frame
            )
            return
        }
        guard !window.inLiveResize, liveResizeStarts[token] == nil else { return }
        controller.layoutRefreshController.requestRelayout(
            reason: .axWindowChanged, affectedWorkspaceIds: [entry.workspaceId]
        )
    }

    private func updateMinimized(_ minimized: Bool, notification: Notification) {
        guard let registered = registeredWindow(in: notification) else { return }
        let token = registered.token
        if minimized { liveResizeStarts.removeValue(forKey: token) }
        if controller.hasStartedServices {
            controller.axEventHandler.updateWindowMinimizedState(minimized, token: token, source: .service)
        } else {
            controller.workspaceManager.setWindowMinimized(minimized, token: token, source: .service)
        }
        _ = setHidden(minimized || controller.workspaceManager.hiddenState(for: token) != nil, for: token)
    }
}
