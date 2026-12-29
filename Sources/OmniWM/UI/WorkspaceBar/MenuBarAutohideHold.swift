// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

extension Notification.Name {
    static let menuBarHidingDidChange = Notification.Name("AppleInterfaceMenuBarHidingChangedNotification")
}

struct MenuBarHideHold: Codable, Equatable {
    var previous: Bool?
    var temporarilyVisible: Bool?

    var applied: Bool {
        temporarilyVisible != true
    }
}

// Earlier releases hid macOS's menu bar and noted what it was set to. One that died doing so left
// it hidden, so every start hands a noted setting back. Nothing hides it any more.
@MainActor
enum MenuBarAutohideHold {
    struct System {
        let preference: @MainActor () -> Bool?
        let apply: @MainActor (Bool?) -> Bool

        static var live: System {
            System(
                preference: { MenuBarInsetSample.autohidePreference },
                apply: { value in
                    CFPreferencesSetValue(
                        MenuBarInsetSample.preferenceKey as CFString,
                        value.map { $0 as CFBoolean },
                        kCFPreferencesAnyApplication,
                        kCFPreferencesCurrentUser,
                        kCFPreferencesAnyHost
                    )
                    guard CFPreferencesSynchronize(
                        kCFPreferencesAnyApplication,
                        kCFPreferencesCurrentUser,
                        kCFPreferencesAnyHost
                    ), SkyLight.shared.setMenuBarAutohideEnabled(value == true) else { return false }
                    DistributedNotificationCenter.default().postNotificationName(
                        .menuBarHidingDidChange,
                        object: nil,
                        userInfo: nil,
                        deliverImmediately: true
                    )
                    return true
                }
            )
        }
    }

    static func handBack(runtimeState: RuntimeStateStore, system: System = .live) {
        guard let hold = runtimeState.menuBarHideHold else { return }
        let current = system.preference()
        // A setting that no longer reads as noted was changed by the user, and stays.
        let unchanged = current == hold.applied
        if unchanged || hold.temporarilyVisible == true {
            guard system.apply(unchanged ? hold.previous : current) else {
                Log.diagnostics.error("Failed to restore the macOS menu bar")
                return
            }
        }
        runtimeState.menuBarHideHold = nil
        runtimeState.flushNow()
    }
}

extension SkyLight {
    func setMenuBarAutohideEnabled(_ enabled: Bool) -> Bool {
        spaces.setMenuBarAutohideEnabled?(getMainConnectionID(), enabled) == .success
    }
}
