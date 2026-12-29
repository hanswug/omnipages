// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import OmniWMAutomation
import OmniWMIPC

// What a command that switches or cycles stands at now. Only what the app holds itself: nothing that
// asks a window, so nothing here can be slow or a guess.
@MainActor
enum PaletteStates {
    static func states(for items: [CommandPaletteCommandItem], controller: WMController) -> [String: String] {
        let monitor = controller.monitorForInteraction()
        let status = monitor.flatMap(controller.barStatus(on:))
        var states: [String: String] = [:]
        for item in items {
            states[item.id] = state(item.spec.command, monitor: monitor, status: status, controller: controller)
        }
        return states
    }

    private static func state(
        _ command: HotkeyCommand, monitor: Monitor?, status: BarStatus?, controller: WMController
    ) -> String? {
        switch command {
        case .presentation(.workspaceBar):
            guard let monitor else { return nil }
            let resolved = controller.settings.workspaceBar.resolved(for: monitor)
            return onOff(controller.isWorkspaceBarEnabled(on: monitor, resolved: resolved))
        case .inactiveDimming(.cycleFocusFeedback):
            return controller.settings.borders.focusFeedback.rawValue.capitalized
        case .workspace(.toggleLayout):
            guard let status else { return nil }
            return status.layout == .dwindle ? "Dwindle" : "Niri"
        case .workspace(.padding(.cycle)):
            guard let status else { return nil }
            return status.padding ?? "Off"
        case let .workspace(.newWindows(action)):
            guard status?.layout == .niri, let rule = status?.newWindows else { return nil }
            return switch action {
            case .cyclePlace: rule.place.rawValue.capitalized
            case .cycleJoin: rule.effectiveJoin.displayName
            case .toggleJoinWhenFull: onOff(rule.joinsWhenFull)
            case .setPlace,
                 .setJoin: nil
            }
        case let .sizing(.setVisibleContainers(count)):
            guard status?.layout == .niri, status?.visibleContainers == count else { return nil }
            return "Current"
        default:
            return nil
        }
    }

    private static func onOff(_ isOn: Bool) -> String {
        isOn ? "On" : "Off"
    }
}
