// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

// The public check cannot tell "never asked" from "refused"; TCC's private one can.
enum ScreenRecordingPreflight {
    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int32

    private static let undecided: Int32 = 2

    static func isUndecided() -> Bool {
        guard let preflight else { return false }
        return preflight("kTCCServiceScreenCapture" as CFString, nil) == undecided
    }

    private static let preflight: Preflight? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/TCC.framework/TCC", RTLD_NOW),
              let symbol = dlsym(handle, "TCCAccessPreflight")
        else { return nil }
        return unsafeBitCast(symbol, to: Preflight.self)
    }()
}
