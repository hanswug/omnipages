// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

// A switch arms the way back itself, but OmniPages is also just opened from
// Finder. The script arms a trial then too, unless OmniPages was kept.
enum WayBackGuard {
    static func script(in bundle: Bundle) -> URL? {
        guard bundle.bundleIdentifier == "com.hanswug.omnipages" else { return nil }
        return bundle.url(forResource: "way-back", withExtension: "sh")
    }

    static func arm(bundle: Bundle = .main) {
        guard let script = script(in: bundle) else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [script.path, "guard"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            Log.ipc.error("Failed to arm the way back: \(error.localizedDescription)")
        }
    }
}
