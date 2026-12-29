// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private let presenter: HostedWindowPresenter
    private let navigation = SettingsNavigationModel()

    init(presenter: HostedWindowPresenter = HostedWindowPresenter()) {
        self.presenter = presenter
    }

    var window: NSWindow? {
        presenter.window
    }

    func show(
        settings: SettingsStore,
        controller: WMController,
        section: SettingsSection? = nil,
        anchor: String? = nil,
        itemID: String? = nil,
        appRuleDraft: AppRuleDraft? = nil
    ) {
        if let section {
            navigation.request(SettingsRoute(section: section, anchor: anchor, itemID: itemID))
        }
        if let appRuleDraft { navigation.presentRuleDraft(appRuleDraft) }

        if let window = presenter.window,
           controller.settingsWindowManager.show(window, shouldClose: closeGuard(for: window))
        {
            return
        }

        presenter.present(
            title: "OmniPages Settings",
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            contentSize: NSSize(width: 1040, height: 792),
            minSize: NSSize(width: 760, height: 560),
            configure: { [weak self] window in
                window.delegate = self
                settings.formulaConfirmation.canPresent = { [weak window] in
                    guard let window else { return false }
                    return window.isKeyWindow || window.attachedSheet?.isKeyWindow == true
                }
            },
            onWillClose: { [weak self] in
                settings.formulaConfirmation.canPresent = nil
                settings.formulaConfirmation.discard()
                self?.navigation.ruleEditorState.isDirty = false
            },
            onPresented: { [weak self] window in
                guard let self else { return }
                controller.settingsWindowManager.show(window, shouldClose: closeGuard(for: window))
            },
            content: {
                SettingsView(
                    settings: settings,
                    controller: controller,
                    navigation: navigation
                )
            }
        )
    }

    private func closeGuard(for window: NSWindow) -> () -> Bool {
        { [weak self, weak window] in
            guard let self, let window else { return true }
            return windowShouldClose(window)
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard navigation.ruleEditorState.isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Discard unsaved changes?"
        alert
            .informativeText =
            "You have unsaved changes to this app rule. Closing the window will discard them."
        alert.addButton(withTitle: "Discard")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return false }
        navigation.ruleEditorState.isDirty = false
        return true
    }
}
