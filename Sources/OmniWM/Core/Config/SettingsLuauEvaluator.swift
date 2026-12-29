// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

typealias SettingsFileVersions = [URL: SettingsFileVersion]

extension Dictionary where Key == URL, Value == SettingsFileVersion {
    var isCurrent: Bool {
        allSatisfy { SettingsFileVersion(at: $0.key) == $0.value }
    }
}

struct SettingsLuauInput: Sendable {
    let result: Result<LuauTableDocument, any Error>
}

struct SettingsLuauLoad {
    let result: Result<SettingsLuauDocument, any Error>

    init(_ input: SettingsLuauInput) {
        self.init(.success(input))
    }

    init(_ read: Result<SettingsLuauInput, any Error>) {
        result = read.flatMap { input in Result { try SettingsLuauDocument(input) } }
    }
}

actor SettingsLuauEvaluator {
    static let shared = SettingsLuauEvaluator()
    private let queue = DispatchSerialQueue(label: "com.barut.OmniWM.settings.luau", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    func read(_ url: URL, fingerprint: SettingsFileAccess.Fingerprint) -> Result<SettingsLuauInput, any Error> {
        Result {
            let target = try SettingsFileAccess.settingsTarget(for: url)
            let contents = try SettingsFileAccess.readContents(
                at: target,
                maximumBytes: SettingsReaderLimits.sourceBytes
            )
            guard contents.fingerprint == fingerprint else { throw POSIXError(.ESTALE) }
            return try evaluate(contents.data)
        }
    }

    func evaluate(_ data: Data) throws -> SettingsLuauInput {
        try Task.checkCancellation()
        return SettingsLuauDocument.read(data)
    }
}
