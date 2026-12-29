// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class StatusMenuControlHelpTests: XCTestCase {
    func testControlCatalogHasExactlyTheUniqueSettingIdentifiers() {
        let identifiers = StatusMenuControl.allCases.map(\.id)
        let expectedIdentifiers: Set<String> = [
            "bordersEnabled",
            "workspaceBarEnabled",
            "focusFollowsMouse",
            "focusCrossesMonitorAtEdge",
            "moveMouseToFocusedWindow",
            "focusFollowsWindowToMonitor",
            "moveCrossesMonitorAtEdge",
            "inactiveDimmingEnabled",
            "centerNewFloatingWindows",
            "autoHideScratchpads",
            "autoMoveScratchpads"
        ]

        XCTAssertEqual(Set(identifiers), expectedIdentifiers)
        XCTAssertEqual(identifiers.count, expectedIdentifiers.count)
        XCTAssertEqual(Set(identifiers).count, identifiers.count)
    }

    func testEveryControlHasCompleteDistinctHelpMetadata() {
        for control in StatusMenuControl.allCases {
            XCTAssertFalse(control.icon.isEmpty, "\(control.id) has no icon")
            XCTAssertFalse(control.label.isEmpty, "\(control.id) has no label")
            XCTAssertFalse(control.accessibilityName.isEmpty, "\(control.id) has no accessibility name")
            XCTAssertFalse(control.explanation.isEmpty, "\(control.id) has no explanation")
            XCTAssertNotEqual(control.explanation, control.label, "\(control.id) repeats its label as help")
        }
    }

    func testEveryControlHasTheExpectedPreview() {
        let expectedPreviews: [StatusMenuControl: StatusMenuControlPreview] = [
            .bordersEnabled: .focusedWindow,
            .workspaceBarEnabled: .workspaceBar,
            .focusFollowsMouse: .focusMouse,
            .focusCrossesMonitorAtEdge: .focusEdge,
            .moveMouseToFocusedWindow: .mouseToFocused,
            .focusFollowsWindowToMonitor: .followMonitor,
            .moveCrossesMonitorAtEdge: .moveEdge,
            .inactiveDimmingEnabled: .dimInactiveWindows,
            .centerNewFloatingWindows: .centeredFloat,
            .autoHideScratchpads: .hiddenScratchpad,
            .autoMoveScratchpads: .cascadedScratchpad
        ]

        XCTAssertEqual(expectedPreviews.count, StatusMenuControl.allCases.count)
        for control in StatusMenuControl.allCases {
            XCTAssertEqual(control.preview, expectedPreviews[control], "\(control.id) has the wrong preview")
        }
    }

    func testRoutedPreviewPhaseCyclesDirectionsAtSuccessiveBoundaries() {
        let phases = (0 ... 4).map { cycle in
            StatusMenuControlPreviewPhase(
                timeInterval: Double(cycle) * StatusMenuControlPreviewPhase.cycleDuration
            )
        }

        XCTAssertEqual(phases.map(\.direction), [.right, .down, .left, .up, .right])
        XCTAssertTrue(phases.allSatisfy { $0.progress == 0 })
    }

    func testRoutedPreviewPhaseClampsProgressAndDefinesStaticEnd() {
        XCTAssertEqual(
            StatusMenuControlPreviewPhase(direction: .left, progress: -0.5),
            StatusMenuControlPreviewPhase(direction: .left, progress: 0)
        )
        XCTAssertEqual(
            StatusMenuControlPreviewPhase(direction: .up, progress: 1.5),
            StatusMenuControlPreviewPhase(direction: .up, progress: 1)
        )
        XCTAssertEqual(
            StatusMenuControlPreviewPhase.staticEnd,
            StatusMenuControlPreviewPhase(direction: .right, progress: 1)
        )
    }

    func testRoutedGeometryOwnsFourContainedWindowsPerDisplay() {
        for direction in StatusMenuControlPreviewDirection.allCases {
            let geometry = StatusMenuControlRoutedGeometry(direction: direction)

            XCTAssertEqual(geometry.sourceWindows.count, 4, "\(direction) source window count")
            XCTAssertEqual(geometry.destinationWindows.count, 4, "\(direction) destination window count")
            for window in geometry.sourceWindows {
                XCTAssertTrue(geometry.sourceDisplay.contains(window), "\(direction) source window escapes its display")
            }
            for window in geometry.destinationWindows {
                XCTAssertTrue(
                    geometry.destinationDisplay.contains(window),
                    "\(direction) destination window escapes its display"
                )
            }
        }
    }

    func testRoutedGeometryOrientsDisplaysAndArrowForEveryDirection() {
        for direction in StatusMenuControlPreviewDirection.allCases {
            let geometry = StatusMenuControlRoutedGeometry(direction: direction)

            switch direction {
            case .right:
                XCTAssertLessThan(geometry.sourceDisplay.maxX, geometry.destinationDisplay.minX)
                XCTAssertLessThan(geometry.arrowStart.x, geometry.arrowEnd.x)
                XCTAssertEqual(geometry.arrowStart.y, geometry.arrowEnd.y)
            case .down:
                XCTAssertLessThan(geometry.sourceDisplay.maxY, geometry.destinationDisplay.minY)
                XCTAssertLessThan(geometry.arrowStart.y, geometry.arrowEnd.y)
                XCTAssertEqual(geometry.arrowStart.x, geometry.arrowEnd.x)
            case .left:
                XCTAssertGreaterThan(geometry.sourceDisplay.minX, geometry.destinationDisplay.maxX)
                XCTAssertGreaterThan(geometry.arrowStart.x, geometry.arrowEnd.x)
                XCTAssertEqual(geometry.arrowStart.y, geometry.arrowEnd.y)
            case .up:
                XCTAssertGreaterThan(geometry.sourceDisplay.minY, geometry.destinationDisplay.maxY)
                XCTAssertGreaterThan(geometry.arrowStart.y, geometry.arrowEnd.y)
                XCTAssertEqual(geometry.arrowStart.x, geometry.arrowEnd.x)
            }
        }
    }

    func testDirectionalEdgeExplanationsExplicitlyCoverEveryDirection() {
        for control in [StatusMenuControl.focusCrossesMonitorAtEdge, .moveCrossesMonitorAtEdge] {
            let words = Set(
                control.explanation
                    .lowercased()
                    .components(separatedBy: CharacterSet.letters.inverted)
                    .filter { !$0.isEmpty }
            )

            for direction in ["left", "right", "up", "down"] {
                XCTAssertTrue(words.contains(direction), "\(control.id) omits \(direction)")
            }
        }
    }

    func testFocusFollowsMouseHelpPointsToRaiseBehaviorInSettings() {
        let explanation = StatusMenuControl.focusFollowsMouse.explanation

        XCTAssertTrue(explanation.contains("raises"))
        XCTAssertTrue(explanation.contains("Settings"))
    }

    func testStaleHoverExitCannotClearANewerHover() {
        var selection = StatusMenuHelpSelection()
        selection.hoverEntered(.focusFollowsMouse)
        selection.hoverEntered(.bordersEnabled)
        XCTAssertTrue(selection.presentHovered(.bordersEnabled))

        XCTAssertFalse(selection.hoverExited(.focusFollowsMouse))
        XCTAssertEqual(selection.hoveredControl, .bordersEnabled)
        XCTAssertEqual(selection.presentedControl, .bordersEnabled)
    }

    func testHoverTakesPrecedenceAndFocusBecomesFallbackAfterSettle() {
        var selection = StatusMenuHelpSelection()
        selection.focusChanged(.bordersEnabled, isFocused: true)
        selection.hoverEntered(.workspaceBarEnabled)
        XCTAssertTrue(selection.presentHovered(.workspaceBarEnabled))

        selection.focusChanged(.focusFollowsMouse, isFocused: true)

        XCTAssertEqual(selection.focusedControl, .focusFollowsMouse)
        XCTAssertEqual(selection.presentedControl, .workspaceBarEnabled)
        XCTAssertTrue(selection.hoverExited(.workspaceBarEnabled))
        XCTAssertEqual(selection.presentedControl, .workspaceBarEnabled)

        selection.settleAfterHoverExit()

        XCTAssertEqual(selection.presentedControl, .focusFollowsMouse)
    }

    func testFocusAlonePresentsImmediately() {
        var selection = StatusMenuHelpSelection()

        selection.focusChanged(.moveCrossesMonitorAtEdge, isFocused: true)

        XCTAssertEqual(selection.focusedControl, .moveCrossesMonitorAtEdge)
        XCTAssertEqual(selection.presentedControl, .moveCrossesMonitorAtEdge)
    }

    func testPresentationSchedulesExactHoverDwellBeforePresenting() async throws {
        let sleeper = ManualSleeper()
        let presentation = StatusMenuHelpPresentation { try await sleeper.sleep(for: $0) }

        presentation.hoverChanged(.focusFollowsMouse, isHovered: true)
        let dwell = try XCTUnwrap(presentation.transitionTask)

        XCTAssertEqual(presentation.selection.hoveredControl, .focusFollowsMouse)
        XCTAssertNil(presentation.selection.presentedControl)

        await sleeper.waitForPendingSleeps(1)

        XCTAssertEqual(sleeper.requestedDurations, [.milliseconds(300)])
        XCTAssertEqual(sleeper.pendingCount, 1)
        XCTAssertNil(presentation.selection.presentedControl)

        sleeper.resumeNext()
        await dwell.value

        XCTAssertEqual(presentation.selection.presentedControl, .focusFollowsMouse)
    }

    func testPresentationCancelsFirstDwellDuringRapidHover() async throws {
        let sleeper = ManualSleeper()
        let presentation = StatusMenuHelpPresentation { try await sleeper.sleep(for: $0) }

        presentation.hoverChanged(.focusFollowsMouse, isHovered: true)
        let firstDwell = try XCTUnwrap(presentation.transitionTask)
        await sleeper.waitForPendingSleeps(1)
        presentation.hoverChanged(.bordersEnabled, isHovered: true)
        let secondDwell = try XCTUnwrap(presentation.transitionTask)
        await firstDwell.value
        await sleeper.waitForPendingSleeps(1)

        XCTAssertEqual(sleeper.requestedDurations, [.milliseconds(300), .milliseconds(300)])
        XCTAssertEqual(sleeper.pendingCount, 1)
        XCTAssertEqual(presentation.selection.hoveredControl, .bordersEnabled)
        XCTAssertNil(presentation.selection.presentedControl)

        sleeper.resumeNext()
        await secondDwell.value

        XCTAssertEqual(presentation.selection.presentedControl, .bordersEnabled)
    }

    func testPresentationKeepsHoveredHelpThroughExactExitGrace() async throws {
        let sleeper = ManualSleeper()
        let presentation = StatusMenuHelpPresentation { try await sleeper.sleep(for: $0) }
        presentation.focusChanged(.bordersEnabled, isFocused: true)
        presentation.hoverChanged(.workspaceBarEnabled, isHovered: true)
        let dwell = try XCTUnwrap(presentation.transitionTask)
        await sleeper.waitForPendingSleeps(1)
        sleeper.resumeNext()
        await dwell.value

        presentation.hoverChanged(.workspaceBarEnabled, isHovered: false)
        let exitGrace = try XCTUnwrap(presentation.transitionTask)

        XCTAssertNil(presentation.selection.hoveredControl)
        XCTAssertEqual(presentation.selection.presentedControl, .workspaceBarEnabled)

        await sleeper.waitForPendingSleeps(1)

        XCTAssertEqual(sleeper.requestedDurations, [.milliseconds(300), .milliseconds(150)])
        XCTAssertEqual(sleeper.pendingCount, 1)
        XCTAssertEqual(presentation.selection.presentedControl, .workspaceBarEnabled)

        sleeper.resumeNext()
        await exitGrace.value

        XCTAssertEqual(presentation.selection.presentedControl, .bordersEnabled)
    }

    func testPresentationResetCancelsPendingTransition() async throws {
        for control in [StatusMenuControl.focusFollowsMouse, .moveCrossesMonitorAtEdge] {
            let sleeper = ManualSleeper()
            let presentation = StatusMenuHelpPresentation { try await sleeper.sleep(for: $0) }
            presentation.focusChanged(.bordersEnabled, isFocused: true)
            presentation.hoverChanged(control, isHovered: true)
            XCTAssertEqual(presentation.selection.hoveredControl, control)
            XCTAssertEqual(presentation.selection.focusedControl, .bordersEnabled)
            XCTAssertEqual(presentation.selection.presentedControl, .bordersEnabled)
            let dwell = try XCTUnwrap(presentation.transitionTask)
            await sleeper.waitForPendingSleeps(1)

            presentation.reset()
            await dwell.value

            XCTAssertEqual(sleeper.requestedDurations, [.milliseconds(300)])
            XCTAssertEqual(sleeper.pendingCount, 0)
            XCTAssertNil(presentation.selection.hoveredControl)
            XCTAssertNil(presentation.selection.focusedControl)
            XCTAssertNil(presentation.selection.presentedControl)
        }
    }

    func testMenuPresentationGenerationAdvancesOnOpenAndClose() {
        let fixture = makeStatusMenuModelFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        XCTAssertEqual(fixture.model.menuPresentationGeneration, 0)

        fixture.model.menuWillOpen()

        XCTAssertEqual(fixture.model.menuPresentationGeneration, 1)

        fixture.model.menuDidClose()

        XCTAssertEqual(fixture.model.menuPresentationGeneration, 2)
    }

    func testFocusFollowsMouseTileDoesNotChangeRaisePreference() throws {
        let fixture = makeStatusMenuModelFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        fixture.model.settings.focus.raiseOnMouseFocus = true
        let tile = try XCTUnwrap(fixture.model.toggleTiles.first { $0.control == .focusFollowsMouse })

        tile.isOn.wrappedValue = true
        tile.isOn.wrappedValue = false

        XCTAssertTrue(fixture.model.settings.focus.raiseOnMouseFocus)
    }

    func testDimInactiveTileIsShownByDefaultAndSwitchesTheSetting() throws {
        for _ in [false] {
            let fixture = makeStatusMenuModelFixture()
            defer { try? FileManager.default.removeItem(at: fixture.root) }
            let settings = fixture.model.settings
            let control = StatusMenuControl.inactiveDimmingEnabled
            XCTAssertTrue(settings.statusMenu.isControlVisible(control.rawValue))
            let tile = try XCTUnwrap(fixture.model.toggleTiles.first { $0.control == control })

            let bordersTile = try XCTUnwrap(fixture.model.toggleTiles.first { $0.control == .bordersEnabled })
            XCTAssertEqual(tile.isOn.wrappedValue, settings.borders.focusFeedback == .dim)
            tile.isOn.wrappedValue = true
            XCTAssertEqual(settings.borders.focusFeedback, .dim)
            XCTAssertTrue(tile.isOn.wrappedValue)
            XCTAssertFalse(bordersTile.isOn.wrappedValue)
            bordersTile.isOn.wrappedValue = true
            XCTAssertEqual(settings.borders.focusFeedback, .border)
            XCTAssertFalse(tile.isOn.wrappedValue)
            bordersTile.isOn.wrappedValue = false
            XCTAssertEqual(settings.borders.focusFeedback, .off)
        }
    }

    func testTheFloatAndScratchpadTilesComeLastAndSwitchTheirSettings() throws {
        for _ in [false] {
            let fixture = makeStatusMenuModelFixture()
            defer { try? FileManager.default.removeItem(at: fixture.root) }
            let settings = fixture.model.settings
            let tiles = Array(fixture.model.toggleTiles.suffix(3))
            XCTAssertEqual(
                tiles.map(\.control),
                [.centerNewFloatingWindows, .autoHideScratchpads, .autoMoveScratchpads]
            )
            let floats = tiles[0]
            let hide = tiles[1]
            let move = tiles[2]

            for value in [true, false] {
                floats.isOn.wrappedValue = value
                XCTAssertEqual(settings.centerFloatingWindow.newWindows, value)
                XCTAssertEqual(floats.isOn.wrappedValue, value)
                hide.isOn.wrappedValue = value
                XCTAssertEqual(settings.scratchpadAutoHide, value)
                XCTAssertEqual(hide.isOn.wrappedValue, value)
                move.isOn.wrappedValue = value
                XCTAssertEqual(settings.scratchpadAutoMove, value)
                XCTAssertEqual(move.isOn.wrappedValue, value)
            }
        }
    }

    private struct StatusMenuModelFixture {
        let root: URL
        let controller: WMController
        let model: StatusMenuModel
    }

    private func makeStatusMenuModelFixture() -> StatusMenuModelFixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMStatusMenuHelpTests-\(UUID().uuidString)", isDirectory: true)
        let settings = SettingsStore(
            persistence: SettingsFilePersistence(
                directory: root.appendingPathComponent("config", isDirectory: true),
                startWatching: false,
                deferSaves: false
            ),
            runtimeState: RuntimeStateStore(
                directory: root.appendingPathComponent("state", isDirectory: true),
                deferSaves: false
            ),
            autosaveEnabled: false
        )
        let controller = WMController(
            settings: settings,
            diagnosticsDirectory: root.appendingPathComponent("diagnostics", isDirectory: true)
        )
        return StatusMenuModelFixture(
            root: root,
            controller: controller,
            model: StatusMenuModel(settings: settings, controller: controller)
        )
    }
}
