// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

struct SettingsSearchEntry: Identifiable {
    let title: String
    let route: SettingsRoute
    var keywords: [String] = []
    var id: String {
        "\(route.section.rawValue).\(route.tab ?? "").\(route.anchor ?? "").\(route.itemID ?? "").\(title)"
    }

    var context: String {
        [route.section.displayName, route.tab.map(SettingsSearchIndex.tabTitle)].compactMap { $0 }
            .joined(separator: " › ")
    }
}

enum SettingsSearchIndex {}

extension SettingsSearchIndex {
    private static let settings: [SettingsSearchEntry] = [
        setting("Favorites", section: .commandPalette, anchor: "Favorites"),
        setting("Startup", section: .general, anchor: "Startup"),
        setting("Start at Login", section: .general, anchor: "Start at Login"),
        setting("Open Login Items Settings...", section: .general, anchor: "Open Login Items Settings..."),
        setting("About OmniPages", section: .general, anchor: "About OmniPages"),
        setting("Appearance", section: .appearance, tab: "app", anchor: "Appearance"),
        setting("Tab Rails", section: .appearance, tab: "app", anchor: "Tab Rails"),
        setting("Tab Rail Position", section: .appearance, tab: "app", anchor: "Tab Rail Position"),
        setting("Show app icons in tab rails", section: .appearance, tab: "app", anchor: "Show app icons in tab rails"),
        setting("Enable Animations", section: .appearance, tab: "app", anchor: "Enable Animations"),
        setting("Tiling Animation Speed", section: .appearance, tab: "app", anchor: "Tiling Animation Speed"),
        setting("Window Borders", section: .appearance, tab: "borders", anchor: "Window Borders"),
        setting("Border Width", section: .appearance, tab: "borders", anchor: "Border Width"),
        setting("Border Color", section: .appearance, tab: "borders", anchor: "Border Color"),
        setting(
            "Draw Border Above Windows",
            section: .appearance,
            tab: "borders",
            anchor: "Draw Border Above Windows"
        ),
        setting(
            "Floating Window Border Color",
            section: .appearance,
            tab: "borders",
            anchor: "Floating Window Border Color"
        ),
        setting(
            "Dark Mode Floating Window Border Color",
            section: .appearance,
            tab: "borders",
            anchor: "Dark Mode Floating Window Border Color"
        ),
        setting("Gradient Border", section: .appearance, tab: "borders", anchor: "Gradient Border"),
        setting("Gradient Direction", section: .appearance, tab: "borders", anchor: "Gradient Direction"),
        setting("Gradient Start", section: .appearance, tab: "borders", anchor: "Gradient Start"),
        setting("Gradient End", section: .appearance, tab: "borders", anchor: "Gradient End"),
        setting("Glow", section: .appearance, tab: "borders", anchor: "Glow"),
        setting("Glow Radius", section: .appearance, tab: "borders", anchor: "Glow Radius"),
        setting("Glow Opacity", section: .appearance, tab: "borders", anchor: "Glow Opacity"),
        setting("Fade In Focus Border", section: .appearance, tab: "borders", anchor: "Fade In Focus Border"),
        setting("Dim Inactive Windows", section: .appearance, tab: "borders", anchor: "Dim Inactive Windows"),
        setting("Strength", section: .appearance, tab: "borders", anchor: "Dim Inactive Windows"),
        setting("Fade Duration", section: .appearance, tab: "borders", anchor: "Fade In Focus Border"),
        setting("About", section: .appearance, tab: "borders", anchor: "About"),
        setting("Reset", section: .appearance, tab: "borders", anchor: "Reset"),
        setting("Customize", section: .appearance, tab: "borders", anchor: "Customize"),
        setting("Status Bar", section: .menuBar, tab: "status", anchor: "Status Bar"),
        setting("Show OmniPages in Menu Bar", section: .menuBar, tab: "status", anchor: "Show OmniPages in Menu Bar"),
        setting("Show Workspace", section: .menuBar, tab: "status", anchor: "Show Workspace"),
        setting("Show Layout", section: .menuBar, tab: "status", anchor: "Show Layout"),
        setting("Use Workspace Number", section: .menuBar, tab: "status", anchor: "Use Workspace Number"),
        setting("Show Focused App", section: .menuBar, tab: "status", anchor: "Show Focused App"),
        setting("Show Menu Bar Icon", section: .menuBar, tab: "status", anchor: "Show Menu Bar Icon"),
        setting("Status Menu", section: .menuBar, tab: "statusMenu", anchor: "Show Controls"),
        setting("Show Controls", section: .menuBar, tab: "statusMenu", anchor: "Show Controls"),
        setting("Show Control Help", section: .menuBar, tab: "statusMenu", anchor: "Show Control Help"),
        setting("Show OmniPages Items", section: .menuBar, tab: "statusMenu", anchor: "Show OmniPages Items"),
        setting("Controls Grid", section: .menuBar, tab: "statusMenu", anchor: "Show Controls"),
        setting("Status Menu Items", section: .menuBar, tab: "statusMenu", anchor: "Show OmniPages Items"),
        setting("Workspace Bar", section: .workspaceBar, anchor: "Workspace Bar"),
        setting("Show Workspace Bar", section: .workspaceBar, anchor: "Show Workspace Bar"),
        setting("Show Workspace Names", section: .workspaceBar, anchor: "Show Workspace Names"),
        setting("Show Floating Windows", section: .workspaceBar, anchor: "Show Floating Windows"),
        setting("One Icon per App", section: .workspaceBar, anchor: "One Icon per App"),
        setting("Hide Empty Workspaces", section: .workspaceBar, anchor: "Hide Empty Workspaces"),
        setting("Hide in Native Full Screen", section: .workspaceBar, anchor: "Hide in Native Full Screen"),
        setting("Position & Layout", section: .workspaceBar, anchor: "Position & Layout"),
        setting("Position", section: .workspaceBar, anchor: "Position"),
        setting("Height", section: .workspaceBar, anchor: "Height"),
        setting("Window Level", section: .workspaceBar, anchor: "Window Level"),
        setting("Reserve Layout Space", section: .workspaceBar, anchor: "Reserve Layout Space"),
        setting("Full Width", section: .workspaceBar, anchor: "Full Width"),
        setting("Full Width Ignores Dock", section: .workspaceBar, anchor: "Full Width Ignores Dock"),
        setting("X Offset", section: .workspaceBar, anchor: "X Offset"),
        setting("Y Offset", section: .workspaceBar, anchor: "Y Offset"),
        setting("Notch", section: .workspaceBar, anchor: "Notch"),
        setting("Notch Mode", section: .workspaceBar, anchor: "Notch Mode"),
        setting("Full-Width Notch Mode", section: .workspaceBar, anchor: "Full-Width Notch Mode"),
        setting("Fill Width", section: .workspaceBar, anchor: "Fill Width"),
        setting("Auto-Hide & Reveal", section: .workspaceBar, anchor: "Auto-Hide & Reveal"),
        setting("Auto-Hide", section: .workspaceBar, anchor: "Auto-Hide"),
        setting("Reveal Delay", section: .workspaceBar, anchor: "Reveal Delay"),
        setting("Hide Delay", section: .workspaceBar, anchor: "Hide Delay"),
        setting("Edge Reveal", section: .workspaceBar, anchor: "Edge Reveal"),
        setting("Reveal Key", section: .workspaceBar, anchor: "Reveal Key"),
        setting("Reveal Hold Time", section: .workspaceBar, anchor: "Reveal Hold Time"),
        setting("Appearance", section: .workspaceBar, anchor: "Appearance"),
        setting("Transparent Background", section: .workspaceBar, anchor: "Transparent Background"),
        setting("Solid Black Background", section: .workspaceBar, anchor: "Solid Black Background"),
        setting("Background Opacity", section: .workspaceBar, anchor: "Background Opacity"),
        setting("Excluded Apps", section: .workspaceBar, anchor: "Excluded Apps"),
        setting("App Icon Overrides", section: .workspaceBar, anchor: "App Icon Overrides"),
        setting("Layout", section: .layouts, tab: "spacing", anchor: "Layout"),
        setting("Inner Gaps", section: .layouts, tab: "spacing", anchor: "Inner Gaps"),
        setting("Outer Margins", section: .layouts, tab: "spacing", anchor: "Outer Margins"),
        setting("Left", section: .layouts, tab: "spacing", anchor: "Left"),
        setting("Right", section: .layouts, tab: "spacing", anchor: "Right"),
        setting("Top", section: .layouts, tab: "spacing", anchor: "Top"),
        setting("Bottom", section: .layouts, tab: "spacing", anchor: "Bottom"),
        setting("Keep Outer Margins in Full Screen", section: .layouts, tab: "spacing", anchor: "Outer Margins"),
        setting("Padding Presets", section: .layouts, tab: "spacing", anchor: "Padding Presets"),
        setting("Add Padding Preset", section: .layouts, tab: "spacing", anchor: "Add Padding Preset"),
        setting("Size Presets", section: .layouts, tab: "sizing", anchor: "Size Presets"),
        setting("Add Preset", section: .layouts, tab: "sizing", anchor: "Add Preset"),
        setting("Reset Presets", section: .layouts, tab: "sizing", anchor: "Reset Presets"),
        setting("Resize Step", section: .layouts, tab: "sizing", anchor: "Resize Step"),
        setting("Niri Layout", section: .layouts, tab: "niri", anchor: "Niri Layout"),
        setting("Visible Containers", section: .layouts, tab: "niri", anchor: "Visible Containers"),
        setting("Infinite Loop Navigation", section: .layouts, tab: "niri", anchor: "Infinite Loop Navigation"),
        setting("Gaps at Screen Edges", section: .layouts, tab: "niri", anchor: "Gaps at Screen Edges"),
        setting(
            "Stack Moved Window Into Adjacent Column",
            section: .layouts,
            tab: "niri",
            anchor: "Stack Moved Window Into Adjacent Column"
        ),
        setting("Undo", section: .layouts, tab: "niri", anchor: "Undo"),
        setting("Redo", section: .layouts, tab: "niri", anchor: "Redo"),
        setting("Dwindle Layout", section: .layouts, tab: "dwindle", anchor: "Dwindle Layout"),
        setting("Smart Split", section: .layouts, tab: "dwindle", anchor: "Smart Split"),
        setting("Move to Root: Stable", section: .layouts, tab: "dwindle", anchor: "Move to Root: Stable"),
        setting("Default Split Ratio", section: .layouts, tab: "dwindle", anchor: "Default Split Ratio"),
        setting("Split Width Multiplier", section: .layouts, tab: "dwindle", anchor: "Split Width Multiplier"),
        setting("Use Global Gap Settings", section: .layouts, tab: "dwindle", anchor: "Use Global Gap Settings"),
        setting("Dwindle Gaps", section: .layouts, tab: "dwindle", anchor: "Dwindle Gaps"),
        setting("Inner Gap", section: .layouts, tab: "dwindle", anchor: "Dwindle Gaps"),
        setting("Default Layout", section: .workspaces, anchor: "Default Layout"),
        setting("Layout Algorithm", section: .workspaces, anchor: "Layout Algorithm"),
        setting("Wrap Around", section: .workspaces, anchor: "Wrap Around"),
        setting("Restore Windows of Reopened Apps", section: .workspaces, anchor: "Restore Windows of Reopened Apps"),
        setting(
            "Hide When a Tiled Window Takes Focus",
            section: .workspaces,
            anchor: "Hide When a Tiled Window Takes Focus"
        ),
        setting("Delete Workspace", section: .workspaces, anchor: "Delete Workspace"),
        setting("Cancel", section: .workspaces, anchor: "Cancel"),
        setting("Display Name (optional)", section: .workspaces, anchor: "Display Name (optional)"),
        setting("Layout", section: .workspaces, anchor: "Layout"),
        setting("Home Monitor", section: .workspaces, anchor: "Home Monitor"),
        setting("Cross-Monitor Behavior", section: .monitors, tab: "behavior", anchor: "Cross-Monitor Behavior"),
        setting(
            "Focus Across Monitor at Edge",
            section: .monitors,
            tab: "behavior",
            anchor: "Focus Across Monitor at Edge"
        ),
        setting(
            "Move Window Across Monitor at Edge",
            section: .monitors,
            tab: "behavior",
            anchor: "Move Window Across Monitor at Edge"
        ),
        setting("Follow Window to Monitor", section: .monitors, tab: "behavior", anchor: "Follow Window to Monitor"),
        setting("Monitor Orientation", section: .monitors, tab: "behavior", anchor: "Monitor Orientation"),
        setting("Orientation Override", section: .monitors, tab: "behavior", anchor: "Orientation Override"),
        setting("Reset to Auto", section: .monitors, tab: "behavior", anchor: "Reset to Auto"),
        setting("Overview", section: .overview, anchor: "Overview"),
        setting("Enable Overview", section: .overview, anchor: "Enable Overview"),
        setting("Layout", section: .overview, anchor: "Layout"),
        setting("Zoom", section: .overview, anchor: "Zoom"),
        setting("Input", section: .overview, anchor: "Input"),
        setting("Invert Scrolling Direction", section: .overview, anchor: "Invert Scrolling Direction"),
        setting("Mouse Wheel Speed", section: .overview, anchor: "Mouse Wheel Speed"),
        setting("Toggle Overview Mouse Button", section: .overview, anchor: "Toggle Overview Mouse Button"),
        setting("Appearance", section: .overview, anchor: "Appearance"),
        setting(
            "Selected Border Matches Focus Border",
            section: .overview,
            anchor: "Selected Border Matches Focus Border"
        ),
        setting("macOS Gestures", section: .mouseTrackpad, tab: "trackpad", anchor: "macOS Gestures"),
        setting("Open Trackpad Settings", section: .mouseTrackpad, tab: "trackpad", anchor: "Open Trackpad Settings"),
        setting("Mouse Move & Resize", section: .mouseTrackpad, tab: "mouse", anchor: "Mouse Move & Resize"),
        setting(
            "Dwindle Group Across Displays",
            section: .mouseTrackpad,
            tab: "mouse",
            anchor: "Dwindle Group Across Displays"
        ),
        setting("Focus Follows Mouse", section: .mouseTrackpad, tab: "mouse", anchor: "Focus Follows Mouse"),
        setting(
            "Enable Focus Follows Mouse",
            section: .mouseTrackpad,
            tab: "mouse",
            anchor: "Enable Focus Follows Mouse"
        ),
        setting(
            "Raise Window When Focus Follows Mouse",
            section: .mouseTrackpad,
            tab: "mouse",
            anchor: "Raise Window When Focus Follows Mouse"
        ),
        setting("Focus Lock Modifier", section: .mouseTrackpad, tab: "mouse", anchor: "Focus Lock Modifier"),
        setting(
            "Only Focus Fully Visible Niri Windows", section: .mouseTrackpad, tab: "mouse",
            anchor: "Only Focus Fully Visible Niri Windows"
        ),
        setting("Niri Edge Navigation", section: .mouseTrackpad, tab: "mouse", anchor: "Niri Edge Navigation"),
        setting("Edge navigation interval", section: .mouseTrackpad, tab: "mouse", anchor: "Edge navigation interval"),
        setting("Controls", section: .hotkeys, anchor: "Controls"),
        setting("Input Monitoring", section: .hotkeys, anchor: "Input Monitoring"),
        setting(
            "Automatically Show Secure Input Explanation",
            section: .hotkeys,
            anchor: "Automatically Show Secure Input Explanation"
        ),
        setting("Reset to Defaults", section: .hotkeys, anchor: "Reset to Defaults"),
        setting("Shortcuts", section: .hotkeys, anchor: "Shortcuts"),
        setting("Filter Shortcuts", section: .hotkeys, anchor: "Filter Shortcuts"),
        setting("OK", section: .hotkeys, anchor: "OK"),
        setting("Reset Hotkeys", section: .hotkeys, anchor: "Reset Hotkeys"),
        setting("Cancel", section: .hotkeys, anchor: "Cancel")
    ]
}

extension SettingsSearchIndex {
    static func results(for query: String) -> [SettingsSearchEntry] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        return entries.filter { entry in
            let text = ([entry.title, entry.context] + entry.keywords).joined(separator: " ")
            return words.allSatisfy { text.localizedStandardContains($0) }
        }
    }

    static let entries: [SettingsSearchEntry] = SettingsSection.allCases.map { section in
        SettingsSearchEntry(
            title: section.displayName,
            route: SettingsRoute(section: section),
            keywords: aliases(for: section)
        )
    } + settings + advancedSettings

    private static func setting(
        _ title: String,
        section: SettingsSection,
        tab: String? = nil,
        anchor: String? = nil,
        itemID: String? = nil
    ) -> SettingsSearchEntry {
        SettingsSearchEntry(
            title: title,
            route: SettingsRoute(section: section, tab: tab, anchor: anchor, itemID: itemID)
        )
    }

    private static let advancedSettings: [SettingsSearchEntry] = [
        setting("Settings File", section: .advanced, anchor: "Configuration Files"),
        setting("IPC", section: .advanced, anchor: "Automation"),
        setting("Command-Line Tools", section: .advanced, anchor: "Command-Line Tools")
    ]

    static func tabTitle(_ tab: String) -> String {
        switch tab {
        case "behavior": "Behavior"
        case "status": "macOS Status Item"
        case "statusMenu": "Status Menu"
        default: tab.capitalized
        }
    }

    private static func aliases(for section: SettingsSection) -> [String] {
        switch section {
        case .general: ["startup", "login"]
        case .appearance: ["theme", "dark", "light", "animations", "corners", "borders", "glow"]
        case .menuBar: ["status bar", "menu bar", "icons", "status menu", "controls"]
        case .layouts: ["spacing", "gaps", "margins", "sizing", "presets", "niri", "dwindle", "columns", "tiling"]
        case .monitors: ["monitors", "displays", "screens", "routing"]
        case .appRules: ["app rules", "float", "tile", "bundle", "match"]
        case .commandPalette: ["palette", "spotlight", "alfred"]
        case .hotkeys: ["hotkeys", "keyboard", "shortcuts", "hyper", "commands"]
        case .advanced: ["config", "luau", "ipc", "cli"]
        default: [section.rawValue]
        }
    }
}
