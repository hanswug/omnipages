// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@preconcurrency import ApplicationServices
import Foundation

enum AccessibilityAccess {
    static let remedy =
        "On the System & App Protection Override page, click the info button beside OmniPages and give it Control Your Entire Mac and All Apps. If OmniPages is not listed, add it with +."

    static var isGranted: Bool {
        AXIsProcessTrustedWithOptions(options(prompts: false))
    }

    static func request() {
        _ = AXIsProcessTrustedWithOptions(options(prompts: true))
    }

    static func options(prompts: Bool) -> CFDictionary {
        [
            kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompts,
            kAXTrustedCheckOptionTargetBundleIdentifier as String: kAXTrustedCheckTargetAllApplications
        ] as CFDictionary
    }
}
