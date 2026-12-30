// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import OmniWMIPC

extension WMController {
    @discardableResult
    func toggleWorkspaceBarVisibility() -> Bool {
        pruneHiddenWorkspaceBarMonitorIds()

        guard let monitor = monitorForInteraction() else { return false }
        let resolved = settings.workspaceBar.resolved(for: monitor)
        guard resolved.enabled else { return false }

        if hiddenWorkspaceBarMonitorIds.contains(monitor.id) {
            hiddenWorkspaceBarMonitorIds.remove(monitor.id)
        } else {
            hiddenWorkspaceBarMonitorIds.insert(monitor.id)
        }

        invalidateAreaCache()
        workspaceManager.invalidateAllLayouts()
        layoutRefreshController.requestRelayout(reason: .monitorSettingsChanged)
        surfaceReconciler.noteWorldChanged()
        return true
    }

    @discardableResult
    func synchronizeWorkspaceBarIconOverrides(
        forceReload: Bool = false,
        forceReloadBundleId: String? = nil
    ) -> Bool {
        guard workspaceBarIconResolver.synchronize(
            overrides: settings.workspaceBar.iconOverrides,
            forceReload: forceReload,
            forceReloadBundleId: forceReloadBundleId
        ) else {
            return false
        }
        workspaceBarIconResolutionRevision += 1
        bar.refreshIcons()
        return true
    }

    func syncWorkspaceBarRevealMonitor() {
        guard hasStartedServices,
              settings.workspaceBar.resolvedRevealModifier != .off,
              workspaceBarRefreshIsEnabled
        else {
            workspaceBarRevealMonitor.stop()
            return
        }

        workspaceBarRevealMonitor.start(
            modifier: settings.workspaceBar.resolvedRevealModifier,
            holdMilliseconds: settings.workspaceBar.resolvedRevealHoldMilliseconds
        )
    }

    func setWorkspaceBarRevealHeld(_ revealed: Bool) {
        guard isWorkspaceBarRevealHeld != revealed else { return }
        bar.refreshAutoHide()
        isWorkspaceBarRevealHeld = revealed
        surfaceReconciler.noteWorldChanged()
    }

    func resetWorkspaceBarReveal() {
        workspaceBarRevealMonitor.resetReveal()
    }

    func pruneHiddenWorkspaceBarMonitorIds() {
        invalidateAreaCache()
        hiddenWorkspaceBarMonitorIds = hiddenWorkspaceBarMonitorIds.filter { monitorId in
            guard let monitor = workspaceManager.monitor(byId: monitorId) else { return false }
            return settings.workspaceBar.resolved(for: monitor).enabled
        }
    }

    func cleanupUIOnStop() {
        niriEdgePictures.reset()
        workspaceBarRevealMonitor.stop()
        bar.cleanup()
    }

    var workspaceBarRefreshIsEnabled: Bool {
        settings.workspaceBar.enabled
    }

    var statusBarRefreshIsEnabled: Bool {
        statusBarController != nil && settings.statusBar.enabled
            && (settings.statusBar.showWorkspaceName || settings.statusBar.showLayout)
    }

    var hasWindowOrLayoutEventSubscribers: Bool {
        ipcApplicationBridge?.hasSubscribers(for: .windowsChanged) == true
            || ipcApplicationBridge?.hasSubscribers(for: .layoutChanged) == true
    }

    var hasWorkspaceBarDataConsumers: Bool {
        workspaceBarRefreshIsEnabled
            || statusBarRefreshIsEnabled
            || ipcApplicationBridge?.hasSubscribers(for: .workspaceBar) == true
            || hasWindowOrLayoutEventSubscribers
    }

    func setWorkspaceBarEnabled(_ enabled: Bool) {
        if settings.workspaceBar.enabled != enabled {
            settings.workspaceBar.enabled = enabled
        }
        pruneHiddenWorkspaceBarMonitorIds()
        bar.setup(controller: self, settings: settings)
        if !enabled {
            bar.cleanup()
        }
        workspaceManager.invalidateAllLayouts()
        layoutRefreshController.requestRelayout(reason: .monitorSettingsChanged)
        surfaceReconciler.noteWorldChanged()
        syncWorkspaceBarRevealMonitor()
    }

    func requestWorkspaceBarRefresh() {
        surfaceReconciler.noteWorldChanged()
    }

    func refreshStatusBar() {
        statusBarController?.refreshWorkspaces()
    }

    func activeStatusBarWorkspaceSummary() -> StatusBarWorkspaceSummary? {
        guard let monitor = monitorForInteraction(),
              let workspace = workspaceManager.activeWorkspace(on: monitor.id)
        else {
            return nil
        }

        let focusedAppName: String? = if let focusedToken = workspaceManager.selectedManagedToken,
                                         workspaceManager.workspace(for: focusedToken) == workspace.id
        {
            resolvedAppInfo(for: focusedToken.pid)?.name
        } else {
            nil
        }

        return StatusBarWorkspaceSummary(
            monitorId: monitor.id,
            workspaceLabel: settings.workspaces.displayName(for: workspace.name),
            workspaceRawName: workspace.name,
            focusedAppName: focusedAppName,
            layout: workspaceManager.activeLayoutKind(for: workspace.id)
        )
    }

    func updateWorkspaceBarSettings(forceIconReload: Bool = false) {
        synchronizeWorkspaceBarIconOverrides(
            forceReload: forceIconReload
        )
        pruneHiddenWorkspaceBarMonitorIds()
        workspaceManager.invalidateNiriCachedPrimarySpans()
        workspaceManager.invalidateAllLayouts()
        layoutRefreshController.requestRelayout(reason: .monitorSettingsChanged)
        surfaceReconciler.noteWorldChanged()
        windowActionHandlerStorage?.refreshOverviewProjection(affectedWorkspaceIds: [])
        syncWorkspaceBarRevealMonitor()
    }

    func updateWorkspaceBarIconOverride(bundleId: String, forceReload: Bool) {
        guard synchronizeWorkspaceBarIconOverrides(
            forceReloadBundleId: forceReload ? bundleId : nil
        ) else {
            return
        }
        surfaceReconciler.noteWorldChanged()
    }

    func refreshUnavailableWorkspaceBarIconOverride(bundleId: String?) {
        guard let bundleId,
              let resolution = workspaceBarIconResolver.overrideResolution(for: bundleId),
              resolution.image == nil,
              case .bundleResource = resolution.source
        else {
            return
        }

        guard synchronizeWorkspaceBarIconOverrides(
            forceReloadBundleId: bundleId
        ) else {
            return
        }
        surfaceReconciler.noteWorldChanged()
    }

    func workspaceBarProjection(
        for monitor: Monitor,
        projection options: WorkspaceBarProjectionOptions
    ) -> WorkspaceBarProjection {
        WorkspaceBarDataSource(
            workspaceManager: workspaceManager,
            appInfoCache: appInfoCache,
            iconResolver: workspaceBarIconResolver,
            settings: settings,
            sizingGeometry: { [weak self] workspaceId in
                self?.hudSizingGeometry(in: workspaceId)
            }
        ).workspaceBarProjection(
            for: monitor,
            options: options,
            focusedToken: workspaceManager.selectedManagedToken
        )
    }

    func focusWorkspaceFromBar(id workspaceId: WorkspaceDescriptor.ID) {
        windowActionHandler.focusWorkspaceFromBar(id: workspaceId, focusOrigin: .pointerSelection)
    }

    func focusWindowFromBar(handle: WindowHandle) {
        windowActionHandler.focusWindowFromBar(handle: handle, focusOrigin: .pointerSelection)
    }

    @discardableResult
    func activateScratchpadFromBar(index: ScratchpadIndex, on monitorId: Monitor.ID?) -> ExternalCommandResult {
        if workspaceManager.revealedScratchpadIndex() != index {
            let hiddenAppHandles = workspaceManager.scratchpadMembers(in: index).compactMap { token in
                workspaceManager.entry(for: token).flatMap {
                    workspaceManager.isAppHidden(pid: $0.pid) ? workspaceManager.handle(for: token) : nil
                }
            }
            if let handle = hiddenAppHandles.first,
               windowActionHandler.revealScratchpadFromBar(
                   handle: handle,
                   index: index,
                   monitorId: monitorId
               )
            {
                return .executed
            }
        }

        if let monitorId {
            _ = workspaceManager.setInteractionMonitor(monitorId)
        }
        return toggleScratchpad(index, on: monitorId, focusOrigin: .pointerSelection)
    }

    func publishWorkspaceDataChanges(from previous: DesiredSurfaceScene, to desired: DesiredSurfaceScene) {
        publishWorkspaceDataChanges(Self.workspaceDataChannels(from: previous, to: desired))
    }

    func publishWorkspaceBarDataChanges(
        from previous: borrowing [DesiredBarSurface], to desired: borrowing [DesiredBarSurface]
    ) {
        guard Self.barsDifferForIPC(previous, desired) else { return }
        publishWorkspaceDataChanges(Self.workspaceBarDataChannels)
    }

    private static let workspaceBarDataChannels: [IPCSubscriptionChannel] = [
        .workspaceBar, .windowsChanged, .layoutChanged
    ]

    func publishManagedFullscreenChange() {
        guard let ipcApplicationBridge, ipcApplicationBridge.hasSubscribers(for: .windowsChanged) else { return }
        Task {
            await ipcApplicationBridge.publishEvent(.windowsChanged)
        }
    }

    private func publishWorkspaceDataChanges(_ channels: consuming [IPCSubscriptionChannel]) {
        if channels.contains(.workspaceBar), statusBarRefreshIsEnabled {
            refreshStatusBar()
        }
        guard !channels.isEmpty, let ipcApplicationBridge else { return }
        Task { [channels = consume channels] in
            for channel in channels {
                await ipcApplicationBridge.publishEvent(channel)
            }
        }
    }

    static func workspaceDataChannels(
        from previous: DesiredSurfaceScene,
        to desired: DesiredSurfaceScene
    ) -> [IPCSubscriptionChannel] {
        if barsDifferForIPC(previous.bars, desired.bars) {
            return workspaceBarDataChannels
        }
        guard !previous.niriColumns.isEmpty || !desired.niriColumns.isEmpty else { return [] }
        return niriColumnDataChannels(from: previous.niriColumns, to: desired.niriColumns)
    }

    private static func barsDifferForIPC(
        _ previous: borrowing [DesiredBarSurface],
        _ desired: borrowing [DesiredBarSurface]
    ) -> Bool {
        guard previous.count == desired.count else { return true }
        for index in previous.indices {
            let lhs = previous[index]
            let rhs = desired[index]
            if lhs.monitor != rhs.monitor
                || lhs.visible != rhs.visible
                || lhs.retainWhileHidden != rhs.retainWhileHidden
                || lhs.snapshot.withoutPageInfo() != rhs.snapshot.withoutPageInfo()
            {
                return true
            }
        }
        return false
    }

    private static func niriColumnDataChannels(
        from previousColumns: borrowing [WorkspaceDescriptor.ID: NiriColumnSummary],
        to desiredColumns: borrowing [WorkspaceDescriptor.ID: NiriColumnSummary]
    ) -> [IPCSubscriptionChannel] {
        guard desiredColumns != previousColumns else { return [] }
        var channels: [IPCSubscriptionChannel] = []
        if desiredColumns.mapValues(\.columnIndexByToken) != previousColumns.mapValues(\.columnIndexByToken) {
            channels.append(.windowsChanged)
        }
        if desiredColumns.mapValues(\.viewport) != previousColumns.mapValues(\.viewport)
            || desiredColumns.mapValues(\.displayModes) != previousColumns.mapValues(\.displayModes)
        {
            channels.append(.layoutChanged)
        }
        return channels
    }

    func isWorkspaceBarEnabled(on monitor: Monitor, resolved: ResolvedBarSettings) -> Bool {
        resolved.enabled && !hiddenWorkspaceBarMonitorIds.contains(monitor.id)
    }

    func isWorkspaceBarConfiguredVisible(on monitor: Monitor, resolved: ResolvedBarSettings) -> Bool {
        guard isWorkspaceBarEnabled(on: monitor, resolved: resolved) else { return false }
        return !resolved.autoHide || isWorkspaceBarRevealHeld
            || resolved.edgeReveal && bar.isPointerRevealed(on: monitor.id)
    }

    func isWorkspaceBarVisible(on monitor: Monitor, resolved: ResolvedBarSettings? = nil) -> Bool {
        let effective = resolved ?? settings.workspaceBar.resolved(for: monitor)
        guard isWorkspaceBarConfiguredVisible(on: monitor, resolved: effective) else { return false }
        return !isWorkspaceBarSuppressedByNativeFullscreen(on: monitor, resolved: effective)
    }

    func canAutoHideWorkspaceBar(on monitor: Monitor, resolved: ResolvedBarSettings) -> Bool {
        resolved.autoHide && isWorkspaceBarEnabled(on: monitor, resolved: resolved)
            && !isWorkspaceBarSuppressedByNativeFullscreen(on: monitor, resolved: resolved)
    }

    private func isWorkspaceBarSuppressedByNativeFullscreen(
        on monitor: Monitor,
        resolved: ResolvedBarSettings
    ) -> Bool {
        guard settings.workspaceBar.resolvedHideInNativeFullscreen || resolved.notchMode == .fillLeftOfNotch else {
            return false
        }
        let topology = workspaceManager.spaceTopology
        guard topology.isPopulated else { return false }
        return topology.isDisplayShowingFullscreenSpace(on: monitor) == true
    }
}
