// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class SettingsFileWatchTests: XCTestCase {
    @MainActor private struct Fixture {
        let root: URL
        let directory: URL
        let storage: SettingsFilePersistence
        var entry: URL {
            storage.fileURL
        }

        init(_ source: String, watch: Bool = false, deferSaves: Bool = false) throws {
            let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
            root = try SettingsFileAccess.canonicalURL(for: temporary)
            directory = root.appendingPathComponent("config", isDirectory: true)
            storage = SettingsFilePersistence(directory: directory, startWatching: watch, deferSaves: deferSaves)
            try write(SettingsFilePersistence.fileName, source)
        }

        func url(_ path: String) -> URL {
            directory.appendingPathComponent(path).standardizedFileURL
        }

        func write(_ path: String, _ source: String) throws {
            let path = url(path)
            try FileManager.default.createDirectory(
                at: path.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data(source.utf8).write(to: path, options: .atomic)
        }

        func store() -> SettingsStore {
            SettingsStore(persistence: storage, runtimeState: RuntimeStateStore(directory: root))
        }

        func close() {
            storage.observation.stop()
            try? FileManager.default.removeItem(at: root)
        }
    }

    func testLiveWatchesFollowAtomicTargetEditsAndRetargetedLinks() async throws {
        let first = SettingsExport.defaults().gaps.size + 1
        let linked = try Fixture("return {}", watch: true)
        defer { linked.close() }
        try linked.write("../external/first.luau", "return { gaps = { size = \(first) } }")
        try FileManager.default.removeItem(at: linked.entry)
        try FileManager.default.createSymbolicLink(
            at: linked.entry, withDestinationURL: linked.url("../external/first.luau")
        )
        let settings = linked.store()
        XCTAssertEqual(settings.gaps.size, first)
        try await observe(settings, until: { settings.gaps.size == first + 1 }, edit: {
            try linked.write("../external/first.luau", "return { gaps = { size = \(first + 1) } }")
        })
        try await observe(settings, until: { settings.gaps.size == first + 2 }, edit: {
            try linked.write("../other/second.luau", "return { gaps = { size = \(first + 2) } }")
            let replacement = linked.url("replacement")
            try FileManager.default.createSymbolicLink(
                at: replacement,
                withDestinationURL: linked.url("../other/second.luau")
            )
            XCTAssertEqual(rename(replacement.path, linked.entry.path), 0)
        })
    }

    func testDeletingEntryKeepsItsWorkingValuesAndBlocksEditsUntilRestored() async throws {
        let gap = SettingsExport.defaults().gaps.size + 1
        let entry = "return { gaps = { size = \(gap) } }"
        let fixture = try Fixture(entry, watch: true)
        defer { fixture.close() }
        let settings = fixture.store()
        try await observe(settings, until: {
            guard case let .invalidRejected(reason) = settings.configNotice else { return false }
            return reason.contains("missing") && reason.contains("Restore")
        }, edit: {
            try FileManager.default.removeItem(at: fixture.entry)
        })
        settings.gaps.size = gap + 1
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.entry.path))
        XCTAssertEqual(settings.gaps.size, gap)
        XCTAssertTrue(settings.settingsWritesBlocked)
        try await observe(settings, until: { settings.configNotice == nil && !settings.settingsWritesBlocked }, edit: {
            try fixture.write(SettingsFilePersistence.fileName, entry)
        })
        XCTAssertEqual(settings.gaps.size, gap)
    }

    private func observe(
        _ settings: SettingsStore, until ready: @escaping @MainActor () -> Bool, edit: () throws -> Void
    ) async throws {
        let done = expectation(description: "Native file observation applied the expected settings or diagnostic")
        var delivered = false
        let stateChanged: @MainActor () -> Void = {
            if !delivered, ready() {
                delivered = true
                done.fulfill()
            }
        }
        settings.onExternalSettingsReloaded = stateChanged
        settings.onConfigNoticeChanged = stateChanged
        defer {
            settings.onExternalSettingsReloaded = nil
            settings.onConfigNoticeChanged = nil
        }
        try edit()
        await fulfillment(of: [done], timeout: failureBound)
    }
}
