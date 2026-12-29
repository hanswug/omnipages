// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

@MainActor
enum WorkspaceRenameModal {
    static func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        let frontmostApp = NSWorkspace.shared.frontmostApplication
        let wasActive = NSApp.isActive
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if !wasActive {
            if let frontmostApp,
               frontmostApp.processIdentifier != NSRunningApplication.current.processIdentifier,
               !frontmostApp.isTerminated,
               frontmostApp.activate(options: [])
            {
                return response
            }
            NSApp.deactivate()
        }
        return response
    }
}

@MainActor
enum WorkspaceRenamePrompt {
    static let title = "Rename Workspace"
    static let confirmTitle = "Save"
    static let cancelTitle = "Cancel"

    static func requestName(currentName: String?, rawName: String) -> String? {
        let nameField = NSTextField(string: currentName ?? "")
        nameField.frame = NSRect(x: 0, y: 0, width: 300, height: 24)
        nameField.placeholderString = rawName
        nameField.setAccessibilityLabel(title)

        let alert = NSAlert()
        alert.messageText = title
        alert.accessoryView = nameField
        alert.addButton(withTitle: confirmTitle)
        alert.addButton(withTitle: cancelTitle).keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = nameField

        guard WorkspaceRenameModal.run(alert) == .alertFirstButtonReturn else { return nil }
        return nameField.stringValue
    }
}
