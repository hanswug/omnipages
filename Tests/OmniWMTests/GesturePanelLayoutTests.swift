// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import SwiftUI
import XCTest

@MainActor
final class GesturePanelLayoutTests: XCTestCase {
    func testMinimumWidthSupportsTrackpadGestureControls() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let settings = SettingsStore(
            persistence: SettingsFilePersistence(directory: directory, startWatching: false, deferSaves: false),
            runtimeState: RuntimeStateStore(directory: directory, deferSaves: false),
            autosaveEnabled: false
        )
        settings.gestures.scrollEnabled = true
        settings.gestures.fingerCount = .three
        try checkLayout(settings: settings, name: "gesture-panel")
    }

    private func checkLayout(
        settings: SettingsStore,
        name: String
    ) throws {
        let controller = NSHostingController(rootView: Form {
            TrackpadGesturesSettingsPanel(settings: settings)
        }.formStyle(.grouped))
        XCTAssertLessThanOrEqual(controller.sizeThatFits(in: CGSize(width: 499, height: 560)).width, 499)
        let hosting = controller.view
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 499, height: 560),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds))
        hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
        XCTAssertGreaterThan(bitmap.pixelsWide, 0)
        if let path = ProcessInfo.processInfo.environment["OMNIWM_GESTURE_PREVIEW_DIR"] {
            let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            let directory = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appendingPathComponent(name + ".png"))
        }
        withExtendedLifetime(window) {}
    }
}
