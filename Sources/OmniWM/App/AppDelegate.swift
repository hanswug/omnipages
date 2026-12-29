// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Observation
import OmniWMIPC

@MainActor @Observable
public final class AppBootstrapState {
    var settings: SettingsStore?
    var controller: WMController?
    public init() {}

    public var isReady: Bool {
        settings != nil && controller != nil
    }

    public func showSettings() {
        guard let settings, let controller else { return }
        controller.settingsWindowController.show(settings: settings, controller: controller)
    }
}

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    public nonisolated(unsafe) weak static var sharedBootstrap: AppBootstrapState?

    override public init() {
        super.init()
    }

    private var statusBarController: StatusBarController?
    private var ipcServer: IPCServerLifecycle?
    private var cliManager: AppCLIManager?
    private var runtimeStateStore: RuntimeStateStore?
    private var launchOverlayController: LaunchOverlayController?
    private var settingsConfigNoticeController: SettingsConfigNoticeController?
    private var launchOverlayFinished = false
    private var launchPermissionsWindowController: LaunchPermissionsWindowController?
    private var didFinishBootstrap = false
    private var terminationPending = false
    private let windowManagerYield = WindowManagerYield { NSApplication.shared.terminate(nil) }

    public func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        Self.sharedBootstrap?.showSettings()
        return false
    }

    public func applicationDidFinishLaunching(_: Notification) {
        NSApplication.shared.setActivationPolicy(.accessory)
        _ = OmniWMBuildInfo.executableSHA256
        bootstrapApplication()
    }

    public func applicationWillTerminate(_: Notification) {
        settingsConfigNoticeController = nil
        statusBarController?.cleanup()
        if let controller = AppDelegate.sharedBootstrap?.controller {
            if !terminationPending { controller.serviceLifecycleManager.stop() }
            controller.workspaceManager.flushPersistedWindowRestoreCatalogNow()
        }
        AppDelegate.sharedBootstrap?.settings?.flushNow()
        stopIPCServer()
        runtimeStateStore?.flushNow()
    }

    func bootstrapApplication() {
        let checker = LaunchConflictChecker()
        LaunchConflictGate.run(
            scan: checker.scan,
            present: { reason in
                self.presentLaunchConflictAlert(reason: reason, rescan: checker.scan)
            },
            onClear: beginPermissionGate,
            onQuit: { NSApplication.shared.terminate(nil) }
        )
    }

    private func beginPermissionGate() {
        guard !didFinishBootstrap, launchPermissionsWindowController == nil else { return }
        windowManagerYield.start()
        WayBackGuard.arm()

        let runtimeState = RuntimeStateStore(directory: OmniWMStoragePaths.live.stateDirectory)
        runtimeStateStore = runtimeState
        LegacyDimmingRestore.run(runtimeState)
        let windowController = LaunchPermissionsWindowController(runtimeState: runtimeState)
        guard windowController.needsPrompt else {
            finishBootstrap(runtimeState: runtimeState)
            return
        }

        launchPermissionsWindowController = windowController
        NSApplication.shared.setActivationPolicy(.regular)
        windowController.show(
            onStart: { [weak self] in
                self?.endPermissionGate()
                self?.finishBootstrap(runtimeState: runtimeState)
            },
            onQuit: { [weak self] in
                self?.endPermissionGate()
                NSApplication.shared.terminate(nil)
            }
        )
    }

    private func endPermissionGate() {
        launchPermissionsWindowController = nil
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    func finishBootstrap(runtimeState: RuntimeStateStore) {
        guard !didFinishBootstrap else { return }
        didFinishBootstrap = true

        let storagePaths = OmniWMStoragePaths.live

        let settings = SettingsStore(
            persistence: SettingsFilePersistence(directory: storagePaths.configDirectory),
            runtimeState: runtimeState
        )
        let menuBarHold = MenuBarAutohideHold(runtimeState: runtimeState)
        let controller = WMController(settings: settings)
        controller.installNativeSurfaces(bar: NativeBar(menuBarHold: menuBarHold))
        controller.applyPersistedSettings(settings)
        startSystemPreferenceObservation(controller)
        let cliManager = AppCLIManager()
        self.cliManager = cliManager

        AppDelegate.sharedBootstrap?.settings = settings
        AppDelegate.sharedBootstrap?.controller = controller

        FatalCapture.install(controllerProvider: { AppDelegate.sharedBootstrap?.controller })
        _ = FatalCapture.consumePending()

        statusBarController = StatusBarController(
            settings: settings,
            controller: controller,
            cliManager: cliManager
        )
        controller.statusBarController = statusBarController
        settingsConfigNoticeController = SettingsConfigNoticeController(
            settings: settings,
            ownedWindowRegistry: controller.ownedWindowRegistry
        )
        observeSettings(settings, controller: controller)
        statusBarController?.setup()
        startIPC(settings: settings, controller: controller)

        beginLaunchPresentation(runtimeState: runtimeState, controller: controller)
    }

    private func startIPC(settings: SettingsStore, controller: WMController) {
        do {
            try setIPCEnabled(settings.ipcEnabled, controller: controller)
        } catch {
            presentInfoAlert(
                title: "IPC Failed to Start",
                message: error.localizedDescription
            )
            settings.recordFailedIPCStart()
        }
    }

    private func observeSettings(_ settings: SettingsStore, controller: WMController) {
        let configDirectory = settings.settingsFileURL.deletingLastPathComponent()
        ConfigAuthoringFiles.install(in: configDirectory)
        settings.onIPCEnabledChanged = { [weak self, weak controller] isEnabled in
            guard let self, let controller else { return }
            do {
                try self.setIPCEnabled(isEnabled, controller: controller)
            } catch {
                self.presentInfoAlert(
                    title: "IPC Failed to Start",
                    message: error.localizedDescription
                )
                if isEnabled {
                    settings.recordFailedIPCStart()
                }
            }
        }
        settings.onExternalSettingsReloaded = { [weak controller] in
            guard let controller else { return }
            controller.applyPersistedSettings(settings)
        }
        controller.observeConfirmedSettingsEdits()
        observeConfigNotices(settings)
    }

    func startIPCServer(controller: WMController) throws {
        if ipcServer != nil {
            stopIPCServer()
        }
        let server = IPCServer(controller: controller)
        try server.start()
        ipcServer = server
    }

    func setIPCEnabled(_ enabled: Bool, controller: WMController) throws {
        if enabled {
            try startIPCServer(controller: controller)
        } else {
            stopIPCServer()
        }
    }

    private func stopIPCServer() {
        ipcServer?.stop()
        ipcServer = nil
    }

    private func presentLaunchConflictAlert(
        reason: LaunchConflictBlockReason,
        rescan: @escaping @MainActor () -> LaunchConflictCheckResult
    ) -> LaunchConflictGateAction {
        let previousApplication = NSWorkspace.shared.frontmostApplication.flatMap { application in
            application.processIdentifier == getpid() ? nil : application
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        switch reason {
        case let .conflicts(conflicts):
            alert.messageText = "Conflicting Window Managers Detected"
            let conflictList = conflicts.map { "• \($0.displayName)" }.joined(separator: "\n")
            alert.informativeText = "OmniPages has not started. Quit these window managers or stop their background services. OmniPages continues automatically once they are gone, or click Check Again:\n\n\(conflictList)"
        case let .unidentifiedProcess(pid):
            alert.messageText = "Couldn’t Identify a Running Process"
            alert.informativeText = "OmniPages has not started because it could not identify process \(pid) (see `ps -p \(pid)`). It retries every second; click Check Again to retry now, or quit OmniPages."
        case .scanUnavailable:
            alert.messageText = "Couldn’t Check Running Processes"
            alert.informativeText = "OmniPages has not started because it could not safely inspect every running process. It retries every second; click Check Again to retry now, or quit OmniPages."
        }
        alert.addButton(withTitle: "Check Again")
        alert.addButton(withTitle: "Quit OmniPages")
        alert.buttons.last?.keyEquivalent = "\u{1b}"
        NSApplication.shared.activate(ignoringOtherApps: true)
        let autoRecheck = LaunchConflictAutoRecheck(scan: rescan) {
            NSApplication.shared.abortModal()
        }
        autoRecheck.start()
        let response = alert.runModal()
        autoRecheck.stop()
        let action: LaunchConflictGateAction = response == .alertSecondButtonReturn ? .quit : .checkAgain
        if action == .checkAgain {
            NSApplication.shared.deactivate()
            if let previousApplication, !previousApplication.isTerminated {
                previousApplication.activate(options: [])
            }
        }
        return action
    }
}

extension AppDelegate {
    private func presentInfoAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        NSApplication.shared.activate(ignoringOtherApps: true)
        _ = alert.runModal()
    }

    private func beginLaunchPresentation(runtimeState: RuntimeStateStore, controller: WMController) {
        let overlay = LaunchOverlayController()
        launchOverlayController = overlay
        overlay.play(
            runtimeState: runtimeState,
            animationsEnabled: controller.motionPolicy.userAnimationsEnabled,
            reducesMotion: controller.motionPolicy.systemReducesMotion
        ) { [weak self] in
            guard let self else { return }
            launchOverlayController = nil
            launchOverlayDidFinish()
        }
    }

    private func observeConfigNotices(_ settings: SettingsStore) {
        settings.onConfigNoticeChanged = { [weak self] in self?.refreshConfigNotice() }
    }

    private func refreshConfigNotice() {
        guard launchOverlayFinished else { return }
        settingsConfigNoticeController?.refresh()
    }

    func launchOverlayDidFinish() {
        launchOverlayFinished = true
        settingsConfigNoticeController?.refresh()
    }

    private func startSystemPreferenceObservation(_ controller: WMController) {
        controller.motionPolicy.systemReducesMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        _ = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main
        ) { [weak controller] _ in
            Task { @MainActor [weak controller] in
                controller?.motionPolicy.systemReducesMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            }
        }
        for name in [
            Notification.Name("NSWorkspaceIconAppearanceConfigurationDidChangeNotification"),
            Notification.Name("NSWorkspaceMenuBarAppearanceDidChangeNotification")
        ] {
            _ = NSWorkspace.shared.notificationCenter.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak controller] _ in
                Task { @MainActor [weak controller] in
                    guard let controller else { return }
                    controller.bar.refreshIcons()
                }
            }
        }
    }

    public func applicationShouldTerminate(_ application: NSApplication) -> NSApplication.TerminateReply {
        guard let controller = AppDelegate.sharedBootstrap?.controller else { return .terminateNow }
        return deferTermination(
            stop: { completion in
                Task { @MainActor in
                    controller.settingsWindowManager.shutdown()
                    controller.serviceLifecycleManager.stopRestoringWindows(forQuit: true, completion: completion)
                }
            },
            reply: {
                controller.workspaceManager.flushPersistedWindowRestoreCatalogNow()
                application.reply(toApplicationShouldTerminate: true)
            }
        )
    }

    func deferTermination(
        stop: @escaping (@escaping @MainActor @Sendable () -> Void) -> Void,
        reply: @escaping @MainActor @Sendable () -> Void
    ) -> NSApplication.TerminateReply {
        guard !terminationPending else { return .terminateLater }
        terminationPending = true
        Task { @MainActor in stop(reply) }
        return .terminateLater
    }
}
