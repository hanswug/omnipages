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

@MainActor
final class MenuBarAutohideHold {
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

    private let system: System
    private let runtimeState: RuntimeStateStore
    private var request: Bool?

    init(system: System = .live, runtimeState: RuntimeStateStore) {
        self.system = system
        self.runtimeState = runtimeState
        if runtimeState.menuBarHideHold?.temporarilyVisible == true {
            if apply(hiding: false) == nil { restoreCurrentPreference() }
        }
    }

    var hidesMenuBar: Bool {
        request == true
    }

    func update(hiding: Bool) {
        apply(hiding: hiding)
    }

    private func currentHold(matching preference: Bool?) -> MenuBarHideHold? {
        guard let hold = runtimeState.menuBarHideHold, preference == hold.applied else { return nil }
        return hold
    }

    private func saveHold(_ hold: MenuBarHideHold?) {
        runtimeState.menuBarHideHold = hold
        runtimeState.flushNow()
    }

    @discardableResult
    private func restoreCurrentPreference() -> Bool {
        guard system.apply(system.preference()) else {
            Log.diagnostics.error("Failed to restore the macOS menu bar setting")
            return false
        }
        return true
    }

    @discardableResult
    private func apply(hiding: Bool) -> Bool? {
        guard request != hiding else { return nil }
        request = hiding
        let current = system.preference()
        let hold = currentHold(matching: current)
        if hold == nil { saveHold(nil) }
        if hiding {
            guard current != true else { return nil }
            var nextHold = hold ?? MenuBarHideHold(previous: current)
            nextHold.temporarilyVisible = nil
            saveHold(nextHold)
            guard system.apply(true) else {
                Log.diagnostics.error("Failed to hide the macOS menu bar")
                if system.preference() != true {
                    saveHold(hold)
                }
                return false
            }
            if nextHold.previous == true { saveHold(nil) }
            return true
        } else if let hold {
            guard system.apply(hold.previous) else {
                Log.diagnostics.error("Failed to restore the macOS menu bar")
                return false
            }
            saveHold(nil)
            return true
        }
        return nil
    }
}

extension MenuBarAutohideHold {
    static func hidesMenuBar(_ resolved: ResolvedBarSettings) -> Bool {
        resolved.fullWidth && resolved.position == .overlappingMenuBar
    }
}

extension SkyLight {
    func setMenuBarAutohideEnabled(_ enabled: Bool) -> Bool {
        spaces.setMenuBarAutohideEnabled?(getMainConnectionID(), enabled) == .success
    }
}
