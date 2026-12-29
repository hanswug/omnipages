// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Darwin
import Foundation

enum SettingsFileVersion: Equatable, Sendable {
    case target(SettingsFileAccess.Fingerprint)
    case unresolved(link: SettingsFileAccess.Fingerprint?, error: Int)

    init(at fileURL: URL) {
        do {
            self = try .target(SettingsFileAccess.fileFingerprint(at: fileURL))
        } catch {
            self = .unresolved(
                link: try? SettingsFileAccess.fileFingerprint(at: fileURL, followingLinks: false),
                error: (error as NSError).code
            )
        }
    }

    var targetFingerprint: SettingsFileAccess.Fingerprint? {
        if case let .target(fingerprint) = self { return fingerprint }
        return nil
    }
}
