// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation

enum BarMenus {
    static func mark(toggles: [(StatusMenuControl, Bool)]) -> [WorkspaceBarMenuItem] {
        var items: [WorkspaceBarMenuItem] = toggles.map { control, isOn in
            .action(control.accessibilityName, .bar(.flip(control)), isChecked: isOn)
        }
        if !items.isEmpty {
            items.append(.separator)
        }
        items += [
            .action("Settings…", .bar(.openSettings)),
            .action("App Rules…", .bar(.openAppRules)),
            .separator,
            .action("Quit OmniPages", .bar(.quit))
        ]
        return items
    }

    static func padding(current: String?, names: [String]) -> [WorkspaceBarMenuItem] {
        var items: [WorkspaceBarMenuItem] = [
            .header("Padding"),
            .action("Off", .bar(.setPadding(nil)), isChecked: current == nil)
        ]
        items += names.map { name in
            .action(name, .bar(.setPadding(name)), isChecked: current == name)
        }
        return items
    }

    static func pageMap(status: BarStatus) -> [WorkspaceBarMenuItem] {
        switch status.layout {
        case .dwindle:
            return [
                .action("Dwindle splits the focused window", .bar(.toggleJoinWhenFull), isEnabled: false)
            ]
        case .niri:
            var items: [WorkspaceBarMenuItem] = []
            if let rule = status.newWindows {
                items.append(.header("New windows go"))
                items += IPCNewWindowPlace.allCases.map { place in
                    .action(
                        placeTitle(place),
                        .bar(.setPlace(place)),
                        isChecked: rule.place == place
                    )
                }
                items.append(.separator)
                items.append(.header("As"))
                items += IPCNewWindowJoin.allCases.map { join in
                    .action(
                        join.displayName,
                        .bar(.setJoin(join)),
                        isEnabled: rule.selectableJoins.contains(join),
                        isChecked: rule.effectiveJoin == join
                    )
                }
                items.append(.separator)
            }
            items.append(.header("Visible Containers"))
            items += (1 ... 5).map { count in
                .action(
                    count == 1 ? "1 column" : "\(count) columns",
                    .bar(.setVisibleContainers(count)),
                    isChecked: status.visibleContainers == count
                )
            }
            if let rule = status.newWindows {
                items.append(.separator)
                items.append(.action(
                    "Join When VC Full",
                    .bar(.toggleJoinWhenFull),
                    isChecked: rule.joinsWhenFull
                ))
            }
            return items
        }
    }

    static func windowList(items: [WorkspaceBarWindowInfo], appName: String) -> [WorkspaceBarMenuItem] {
        var menu: [WorkspaceBarMenuItem] = [.header(appName)]
        menu += items.map { info in
            let base = info.title.isEmpty ? appName : info.title
            let title = info.isAppHidden ? "\(base) (hidden)" : base
            return .action(title, .bar(.focusWindow(info.id)), isChecked: info.isFocused)
        }
        return menu
    }

    private static func placeTitle(_ place: IPCNewWindowPlace) -> String {
        switch place {
        case .first: "First"
        case .last: "Last"
        case .left: "Left"
        case .right: "Right"
        case .focused: "On Focused"
        }
    }
}
