// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

@MainActor
final class WindowManagerYield {
    nonisolated static let rivalBundleIdentifiers = Set(
        ConflictingWindowManager.omniHW.bundleIdentifiers + ConflictingWindowManager.omniWM.bundleIdentifiers
    )

    private var observation: NSKeyValueObservation?
    private var onRival: (@MainActor () -> Void)?

    init(onRival: @escaping @MainActor () -> Void) {
        self.onRival = onRival
    }

    func start() {
        // OmniHW is a menu bar agent, which NSWorkspace's launch notification leaves out.
        observation = NSWorkspace.shared.observe(\.runningApplications, options: [.initial]) { [weak self] _, _ in
            Task { @MainActor in
                self?.check(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
            }
        }
    }

    func check(_ runningBundleIdentifiers: [String]) {
        guard let onRival, runningBundleIdentifiers.contains(where: Self.rivalBundleIdentifiers.contains) else {
            return
        }
        self.onRival = nil
        observation = nil
        onRival()
    }
}
