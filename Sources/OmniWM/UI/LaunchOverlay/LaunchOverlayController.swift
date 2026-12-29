// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import QuartzCore

// Config notices wait for the completion, so every path ends
// in finish(): nothing to show, the time running out, or the display going away.
@MainActor
final class LaunchOverlayController {
    private var panel: LaunchOverlayPanel?
    private var displayId: CGDirectDisplayID?
    private var screenObserver: NSObjectProtocol?
    private var completion: (() -> Void)?
    private var didFinish = false

    static func shouldPlay(playedVersion: String?, currentVersion: String, animationsEnabled: Bool) -> Bool {
        animationsEnabled && playedVersion != currentVersion
    }

    func play(
        runtimeState: RuntimeStateStore,
        animationsEnabled: Bool,
        reducesMotion: Bool,
        completion: @escaping () -> Void
    ) {
        let version = OmniWMBuildInfo.version
        let isDue = Self.shouldPlay(
            playedVersion: runtimeState.launchOverlayPlayedVersion,
            currentVersion: version,
            animationsEnabled: animationsEnabled
        )
        let screen = isDue ? NSScreen.screens.first : nil
        if screen != nil {
            runtimeState.launchOverlayPlayedVersion = version
        }
        play(screen: screen, still: reducesMotion, completion: completion)
    }

    func play(screen: NSScreen?, still: Bool, completion: @escaping () -> Void) {
        self.completion = completion
        guard let screen else {
            finish()
            return
        }

        let panel = LaunchOverlayPanel(screen: screen)
        OwnedWindowRegistry.shared.register(
            panel,
            surfaceId: "launch-overlay-\(screen.displayId ?? 0)",
            policy: SurfacePolicy(
                kind: .launchOverlay,
                hitTestPolicy: .passthrough,
                capturePolicy: .excluded,
                suppressesManagedFocusRecovery: false
            )
        )
        panel.orderFrontRegardless()
        self.panel = panel
        observeScreens(showingOn: screen.displayId)
        panel.overlay.startAnimation(at: CACurrentMediaTime(), still: still)

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(LaunchChoreography.totalDuration))
            self?.finish()
        }
    }

    private func observeScreens(showingOn displayId: CGDirectDisplayID?) {
        self.displayId = displayId
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.screensChanged(to: NSScreen.screens.compactMap(\.displayId))
            }
        }
    }

    // Parameter changes also come for the Dock and menu bar; only a display
    // that is gone ends the opening early.
    func screensChanged(to displayIds: [CGDirectDisplayID]) {
        guard let displayId, !displayIds.contains(displayId) else { return }
        finish()
    }

    private func finish() {
        guard !didFinish else { return }
        didFinish = true
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        if let panel {
            panel.overlay.teardown()
            OwnedWindowRegistry.shared.unregister(panel)
            panel.orderOut(nil)
            self.panel = nil
        }
        let completion = completion
        self.completion = nil
        completion?()
    }
}
