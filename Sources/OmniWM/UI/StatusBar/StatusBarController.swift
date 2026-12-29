// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import QuartzCore

@MainActor
final class StatusBarController: NSObject {
    private var statusItem: NSStatusItem?
    private var menuHost: StatusMenuHost?

    private let settings: SettingsStore
    private let cliManager: AppCLIManager?
    private let statusItemDefaults: UserDefaults
    private let recordingPulseKey = "omniwm.recordingPulse"
    private weak var controller: WMController?

    var settingsMenuModel: StatusMenuModel? {
        menuHost?.model
    }

    var statusButton: NSStatusBarButton? {
        statusItem?.button
    }

    init(
        settings: SettingsStore,
        controller: WMController,
        cliManager: AppCLIManager? = nil,
        statusItemDefaults: UserDefaults = .standard
    ) {
        self.settings = settings
        self.cliManager = cliManager
        self.statusItemDefaults = statusItemDefaults
        self.controller = controller
        super.init()
    }

    func setup() {
        guard menuHost == nil else { return }
        installOwnedStatusItems()
    }

    static let maxStatusBarAppNameLength = 15

    private func installOwnedStatusItems() {
        guard menuHost == nil, let controller else { return }

        StatusItemPersistence.repairOwnedRestoreState(
            defaults: statusItemDefaults,
            screenFrames: NSScreen.screens.map(\.frame)
        )

        let model = StatusMenuModel(settings: settings, controller: controller)
        model.ipcMenuEnabled = cliManager != nil
        model.cliManager = cliManager
        let host = StatusMenuHost(model: model, controller: controller)
        host.isExemptWindow = { BarStatusButton.contains(NSApp.currentEvent, in: $0) }
        menuHost = host

        if settings.statusBar.enabled { installStatusItem() }
    }

    nonisolated static func labeledImagePosition(
        showIcon: Bool,
        hasStateIcon: Bool,
        showLayout: Bool = false
    ) -> NSControl.ImagePosition {
        showIcon || hasStateIcon || showLayout ? .imageLeft : .noImage
    }

    @objc private func handleClick(_ button: NSStatusBarButton) {
        routeClick(anchor: button)
    }

    func routeClick(
        anchor: NSView,
        edge: PopupAttachment.Edge = .below
    ) {
        guard let window = anchor.window else { return }
        menuHost?.toggle(
            anchorFrame: window.convertToScreen(anchor.convert(anchor.bounds, to: nil)),
            screen: window.screen,
            edge: edge
        )
    }

    func dismissPanel() {
        menuHost?.dismiss()
    }

    func openSettings(section: SettingsSection, anchor: String? = nil) {
        guard let controller else { return }
        SettingsWindowController.shared.show(
            settings: settings,
            controller: controller,
            section: section,
            anchor: anchor
        )
    }

    func handleTraceCaptureStateChange() {
        refreshWorkspaces()
    }

    private func updateButtonAppearance(
        _ button: NSStatusBarButton,
        controller: WMController?,
        summary: WMController.StatusBarWorkspaceSummary?,
        hasStateIcon: Bool
    ) {
        button.wantsLayer = true
        button.contentTintColor = nil
        let icon = StatusIconKey(
            profile: controller?.traceCaptureStatus.profile,
            secureInput: controller?.isSecureInputIndicated == true,
            layout: settings.statusBar.showLayout ? summary?.layout : nil,
            showIcon: settings.statusBar.showIcon,
            hasStateIcon: hasStateIcon
        )
        if icon.profile == .problem {
            applyRecordingPulse(to: button, animationsEnabled: controller?.motionPolicy.animationsEnabled != false)
        } else {
            button.layer?.removeAnimation(forKey: recordingPulseKey)
            button.layer?.opacity = 1
        }
        let image = Self.statusImage(icon)
        if button.image !== image { button.image = image }
        button.toolTip = Self.statusToolTip(icon)
        updateButtonAccessibility(button, controller: controller, summary: summary)
    }

    private func applyRecordingPulse(to button: NSStatusBarButton, animationsEnabled: Bool) {
        guard animationsEnabled else {
            button.layer?.removeAnimation(forKey: recordingPulseKey)
            button.layer?.opacity = 1
            return
        }
        guard button.layer?.animation(forKey: recordingPulseKey) == nil else { return }
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1.0
        pulse.toValue = 0.3
        pulse.duration = 0.7
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        button.layer?.add(pulse, forKey: recordingPulseKey)
    }

    static func truncatedStatusBarAppName(_ appName: String) -> String {
        guard appName.count > maxStatusBarAppNameLength else { return appName }
        return String(appName.prefix(maxStatusBarAppNameLength)) + "\u{2026}"
    }

    private func updateButtonAccessibility(
        _ button: NSStatusBarButton,
        controller: WMController?,
        summary: WMController.StatusBarWorkspaceSummary?
    ) {
        let workspaceLabel = settings.statusBar.showWorkspaceName ? summary.map {
            settings.statusBar.useWorkspaceId ? $0.workspaceRawName : $0.workspaceLabel
        } : nil
        let focusedAppName = settings.statusBar.showWorkspaceName && settings.statusBar.showAppNames
            ? summary?.focusedAppName : nil
        button.setAccessibilityLabel("OmniPages")
        button.setAccessibilityValue(
            Self.statusButtonAccessibilityValue(
                workspaceLabel: workspaceLabel,
                focusedAppName: focusedAppName,
                isRecording: controller?.isTraceCaptureActive == true,
                isSecureInputActive: controller?.isSecureInputIndicated == true,
                layout: settings.statusBar.showLayout ? summary?.layout : nil
            )
        )
        button.setAccessibilityHelp("Press to open OmniPages controls.")
    }

    func refreshWorkspaces() {
        guard let button = statusButton else { return }

        let controller = controller
        let summary = settings.statusBar.showWorkspaceName || settings.statusBar.showLayout
            ? controller?.activeStatusBarWorkspaceSummary()
            : nil
        let hasStateIcon = controller?.traceCaptureStatus.profile != nil || controller?.isSecureInputIndicated == true
        updateButtonAppearance(button, controller: controller, summary: summary, hasStateIcon: hasStateIcon)

        guard let summary else {
            button.title = ""
            button.imagePosition = .imageOnly
            return
        }

        let workspaceLabel = settings.statusBar.showWorkspaceName
            ? (settings.statusBar.useWorkspaceId ? summary.workspaceRawName : summary.workspaceLabel) : nil
        let focusedAppName = settings.statusBar.showWorkspaceName && settings.statusBar.showAppNames
            ? summary.focusedAppName : nil
        let title = Self.statusButtonTitle(
            workspaceLabel: workspaceLabel,
            focusedAppName: focusedAppName
        )
        button.title = title
        button.imagePosition = Self.labeledImagePosition(
            showIcon: settings.statusBar.showIcon,
            hasStateIcon: hasStateIcon,
            showLayout: settings.statusBar.showLayout
        )
    }

    func cleanup() {
        cleanupOwnedStatusItems()
    }

    private func cleanupOwnedStatusItems() {
        dismissPanel()
        menuHost = nil
        removeStatusItem()
    }
}

extension StatusBarController {
    func applyStatusItemVisibility() {
        guard menuHost != nil, settings.statusBar.enabled != (statusItem != nil) else { return }
        if settings.statusBar.enabled { installStatusItem() } else { removeStatusItem() }
    }

    private func installStatusItem() {
        guard statusItem == nil else { return }
        let ownedStatusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        StatusItemPersistence.configureMandatoryItem(ownedStatusItem, as: .main)
        statusItem = ownedStatusItem

        guard let button = statusButton else { return }
        button.image = OmniWMBrandMark.statusItemImage(pointSize: Self.statusIconPointSize)
        button.target = self
        button.action = #selector(handleClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.setAccessibilityElement(true)
        refreshWorkspaces()
    }

    private func removeStatusItem() {
        guard let item = statusItem else { return }
        NSStatusBar.system.removeStatusItem(item)
        statusItem = nil
    }
}

extension StatusBarController {
    struct StatusIconKey: Equatable {
        let profile: TraceCaptureProfile?
        let secureInput: Bool
        let layout: ActiveLayoutKind?
        let showIcon: Bool
        let hasStateIcon: Bool
    }

    static func statusImage(_ icon: StatusIconKey) -> NSImage? {
        let base = statusBaseImage(icon)
        guard icon.hasStateIcon, let layout = icon.layout else { return base }
        return statusButtonImage(icon: base, layout: layout)
    }

    static func statusToolTip(_ icon: StatusIconKey) -> String? {
        switch icon.profile {
        case .problem: return "OmniPages — recording diagnostics (auto-stops in 10 min)"
        case .performance: return "OmniPages — measuring performance (auto-stops in 10 min)"
        case nil: break
        }
        if icon.secureInput { return "Secure Input is on: Option shortcuts are paused" }
        return icon.layout.map(layoutDisplayName)
    }

    private static func statusBaseImage(_ icon: StatusIconKey) -> NSImage? {
        switch icon.profile {
        case .problem:
            return stateSymbol(
                "record.circle.fill", color: .systemRed,
                description: "OmniPages, recording diagnostics"
            )
        case .performance:
            return stateSymbol(
                "gauge.with.dots.needle.67percent", color: .systemBlue,
                description: "OmniPages, measuring performance"
            )
        case nil: break
        }
        if icon.secureInput {
            let image = OmniWMBrandMark.secureInputStatusImage(pointSize: statusIconPointSize, tint: .labelColor)
            image.accessibilityDescription = "OmniPages, Secure Input is on"
            return image
        }
        if let layout = icon.layout { return icon.showIcon ? brandedLayoutImage(layout) : layoutGlyph(layout) }
        return OmniWMBrandMark.statusItemImage(pointSize: statusIconPointSize)
    }

    private static func stateSymbol(_ name: String, color: NSColor, description: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: description)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(paletteColors: [color]))
        image?.isTemplate = false
        return image
    }
}
