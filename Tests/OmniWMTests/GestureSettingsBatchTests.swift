// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class GestureSettingsBatchTests: XCTestCase {
    func testAvailabilityCallbacksSeeFinalStateOnlyWhenAggregateChanges() {
        withSettings { settings in
            let gestures = settings.gestures
            var candidate = gestures.export()
            var availability: [Bool] = []
            var availabilitySnapshots: [SettingsExport.Gestures] = []
            var changes = 0
            let originalOnChange = gestures.onChange
            gestures.onChange = {
                changes += 1
                originalOnChange?()
            }
            settings.onTrackpadGestureAvailabilityChanged = {
                availability.append($0)
                availabilitySnapshots.append(gestures.export())
            }

            candidate.scrollEnabled = false
            candidate.scrollSensitivity = 2
            gestures.apply(candidate)
            let disabled = candidate

            candidate.scrollEnabled = true
            candidate.fingerCount = .four
            candidate.scrollSensitivity = 3
            gestures.apply(candidate)
            let enabled = candidate

            candidate.scrollEnabled = false
            candidate.scrollSensitivity = 4
            gestures.apply(candidate)

            XCTAssertEqual(availability, [false, true, false])
            XCTAssertEqual(availabilitySnapshots, [disabled, enabled, candidate])
            XCTAssertEqual(changes, 3)
        }
    }

    func testNoOpAndEquivalentNormalizedApplicationsPublishNothing() {
        withSettings { settings in
            let gestures = settings.gestures
            var changes = 0
            var availability: [Bool] = []
            let originalOnChange = gestures.onChange
            gestures.onChange = {
                changes += 1
                originalOnChange?()
            }
            settings.onTrackpadGestureAvailabilityChanged = { availability.append($0) }

            gestures.apply(gestures.export())
            var equivalent = gestures.export()
            equivalent.scrollSensitivity = .nan
            equivalent.mouseWheelSensitivity = .infinity
            gestures.apply(equivalent)

            XCTAssertEqual(changes, 0)
            XCTAssertTrue(availability.isEmpty)
        }
    }

    func testDirectEditsStillPublishImmediatelyAfterAnApplication() {
        withSettings { settings in
            let gestures = settings.gestures
            gestures.apply(gestures.export())
            var changes = 0
            var availability: [Bool] = []
            let originalOnChange = gestures.onChange
            gestures.onChange = {
                changes += 1
                originalOnChange?()
            }
            settings.onTrackpadGestureAvailabilityChanged = { availability.append($0) }

            gestures.scrollEnabled = false
            gestures.fingerCount = .four
            gestures.scrollEnabled = true
            gestures.scrollEnabled = true

            XCTAssertEqual(changes, 3)
            XCTAssertEqual(availability, [false, true])
        }
    }

    func testWholeExportStillPublishesOneAggregateAvailabilityChange() {
        withSettings { settings in
            var export = settings.toExport()
            export.gestures.scrollEnabled = false
            var availability: [Bool] = []
            settings.onTrackpadGestureAvailabilityChanged = { availability.append($0) }

            settings.applyExport(export)
            XCTAssertEqual(availability, [false])

            export.gestures.scrollEnabled = true
            settings.applyExport(export)
            XCTAssertEqual(availability, [false, true])
        }
    }

    private func withSettings(_ body: (SettingsStore) -> Void) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let settings = SettingsStore(
            persistence: SettingsFilePersistence(directory: directory, startWatching: false, deferSaves: false),
            runtimeState: RuntimeStateStore(directory: directory, deferSaves: false),
            autosaveEnabled: false
        )
        body(settings)
    }
}
