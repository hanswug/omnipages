// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class PagesLockTests: XCTestCase {
    func testTheEngineSeesOnlyTheLockedValuesWhateverTheSettingsSay() throws {
        let (controller, _, monitor) = try makeController()
        let engine = try XCTUnwrap(controller.niriEngine)

        for effective in [engine.globalResolvedSettings(), engine.effectiveSettings(for: monitor.id)] {
            XCTAssertEqual(effective.centerFocusedColumn, PagesLock.centerFocusedColumn)
            XCTAssertEqual(effective.alwaysCenterSingleColumn, PagesLock.alwaysCenterSingleColumn)
            XCTAssertEqual(effective.singleWindowFit, PagesLock.singleWindowFit)
            XCTAssertEqual(effective.edgeOverscroll, PagesLock.edgeOverscroll)
            XCTAssertTrue(effective.fitsVisibleContainerCount)
        }
        XCTAssertEqual(engine.shrinkToFit, PagesLock.shrinkToFit)
        XCTAssertTrue(engine.policies.fitsVisibleContainerCount)
        XCTAssertFalse(engine.policies.keepsStripEndsOnScreen)
        XCTAssertEqual(engine.effectiveSettings(for: monitor.id).visibleContainerCount, overrideCount)
    }

    func testTheKeptSizesOptionsAreOffWhateverTheSettingsSay() throws {
        let (controller, _, _) = try makeController()
        let engine = try XCTUnwrap(controller.niriEngine)
        XCTAssertFalse(engine.policies.keepsSizeOnUnstack)
        XCTAssertFalse(engine.policies.keepsSizesOnDisplayMove)
    }

    func testNewColumnsAreAlwaysAutoWhateverTheSettingsSay() throws {
        let (controller, settings, monitor) = try makeController()
        let engine = try XCTUnwrap(controller.niriEngine)
        settings.niri.defaultContainerPrimarySpan = changedSpan
        controller.updateNiriConfig(defaultContainerPrimarySpan: changedSpan)
        let globalCount = PagesLock.visibleContainerCount(settings.niri.visibleContainerCount)

        XCTAssertEqual(engine.resolvedContainerResetPrimarySpan(for: monitor.id).proportion, 1 / CGFloat(overrideCount))
        XCTAssertEqual(engine.resolvedContainerResetPrimarySpan(for: nil).proportion, 1 / CGFloat(globalCount))
        XCTAssertNil(engine.resolvedContainerResetPrimarySpan(for: nil).presetWidthIdx)
        XCTAssertEqual(settings.niri.defaultContainerPrimarySpan, changedSpan)
        XCTAssertTrue(settings.niri.opensNewWindowsAtAppWidth)
        XCTAssertEqual(settings.niri.settings(for: monitor)?.defaultContainerPrimarySpan, .app)
    }

    func testDwindleKeepsSingleWindowFitAtFillGloballyAndPerDisplay() throws {
        let (controller, _, monitor) = try makeController()
        controller.dwindleLayoutHandler.updateDwindleConfig()

        XCTAssertEqual(controller.resolvedDwindleSettings(for: monitor).singleWindowFit, PagesLock.singleWindowFit)
        XCTAssertEqual(try XCTUnwrap(controller.dwindleEngine).settings.singleWindowFit, PagesLock.singleWindowFit)
    }

    func testTheBarShowsTheDisplayOverrideCount() throws {
        let (_, settings, monitor) = try makeController()
        XCTAssertEqual(settings.niri.visibleContainerCountUntracked(for: monitor), overrideCount)
    }

    func testANewInstallShowsTwoWindowsSideBySide() {
        let defaults = SettingsExport.Niri.defaults()
        XCTAssertEqual(defaults.visibleContainerCount, 2)
    }

    private let overrideCount = 3
    private let storedSpan = 0.7
    private let changedSpan = 0.6

    private func makeController() throws -> (WMController, SettingsStore, Monitor) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMPagesLockTests-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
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
        settings.niri.defaultContainerPrimarySpan = storedSpan
        settings.niri.opensNewWindowsAtAppWidth = true
        let frame = CGRect(x: 0, y: 0, width: 1600, height: 900)
        let monitor = Monitor(
            id: .init(displayId: 9_303), displayId: 9_303, frame: frame, visibleFrame: frame,
            hasNotch: false, name: "Lock"
        )
        var override = MonitorNiriSettings(monitorName: monitor.name)
        override.visibleContainerCount = overrideCount
        override.defaultContainerPrimarySpan = .app
        settings.niri.update(override, for: monitor)
        settings.workspaces.configurations = [
            WorkspaceConfiguration(
                name: "1",
                monitorAssignment: .specificDisplay(OutputId(from: monitor)),
                layoutType: .niri
            )
        ]
        let controller = WMController(settings: settings)
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        controller.workspaceManager.applySettings()
        controller.applyPersistedSettings(settings, startServices: false)
        controller.syncMonitorsToNiriEngine()
        return (controller, settings, monitor)
    }
}
