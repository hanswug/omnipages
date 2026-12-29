// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import CoreGraphics
@testable import OmniWM
import XCTest

@MainActor
final class TrackpadWorkspaceGestureTests: XCTestCase {
    private static let recoveringDeviceSenderId: UInt64 = 0x637

    func testOpeningOverviewStopsColumnGestureUntilLift() throws {
        for committed in [false, true] {
            let fixture = try makeFixture(scrollGestureEnabled: true)
            try addColumnGestureWindows(to: fixture)
            let controller = fixture.controller
            let handler = controller.mouseEventHandler
            controller.setAnimationsEnabled(false)
            defer {
                if controller.isOverviewOpen() { controller.windowActionHandler.toggleOverview() }
            }

            sendFrame(fixture, phase: .began, fingers: 3, x: 0.8, y: 0.5, at: 100)
            if committed {
                sendFrame(fixture, phase: .changed, fingers: 3, x: 0.74, y: 0.5, at: 100.01)
                XCTAssertTrue(handler.isViewportGestureActive)
            }
            XCTAssertEqual(handler.tapInputs.gesturePhase, committed ? .committed : .armed)

            controller.windowActionHandler.toggleOverview()
            XCTAssertTrue(controller.isOverviewOpen())
            sendFrame(fixture, phase: .changed, fingers: 3, x: 0.7, y: 0.5, at: 100.015)
            XCTAssertEqual(handler.tapInputs.gesturePhase, .idle)
            XCTAssertTrue(handler.state.suppressGestureStartUntilAllTouchesLift)
            XCTAssertFalse(handler.isViewportGestureActive)

            controller.windowActionHandler.toggleOverview()
            sendFrame(fixture, phase: .changed, fingers: 3, x: 0.64, y: 0.5, at: 100.02)
            XCTAssertEqual(handler.tapInputs.gesturePhase, .idle)
            XCTAssertFalse(handler.isViewportGestureActive)

            sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: 100.03)
            XCTAssertFalse(handler.state.suppressGestureStartUntilAllTouchesLift)

            sendFrame(fixture, phase: .began, fingers: 3, x: 0.8, y: 0.5, at: 101)
            sendFrame(fixture, phase: .changed, fingers: 3, x: 0.74, y: 0.5, at: 101.01)
            XCTAssertTrue(handler.isViewportGestureActive)
            sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: 101.02)
        }
    }

    private final class GestureLivenessClock {
        var time: TimeInterval

        init(time: TimeInterval) {
            self.time = time
        }
    }

    func testHorizontalDiscreteWheelEventAdvancesOneColumnAndRequestsFocus() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        try addColumnGestureWindows(to: fixture)
        let engine = try XCTUnwrap(fixture.controller.niriEngine)
        let manager = fixture.controller.workspaceManager
        let columns = engine.columns(in: fixture.ws1)
        let first = try XCTUnwrap(columns[0].windowNodes.first)
        let second = try XCTUnwrap(columns[1].windowNodes.first)
        manager.withNiriViewportState(for: fixture.ws1) { state in
            state.selectedNodeId = first.id
            state.activeColumnIndex = 0
        }
        let event = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil,
            units: .line,
            wheelCount: 2,
            wheel1: 0,
            wheel2: 1,
            wheel3: 0
        ))
        let payload = MouseEventHandler.scrollPayload(
            event, at: CGPoint(x: 800, y: 450),
            modifiersRawValue: CGEventFlags([.maskAlternate, .maskShift]).rawValue
        )
        XCTAssertFalse(payload.payload.isContinuous)
        fixture.controller.mouseEventHandler.handleScrollWheelFromTap(payload.payload)
        XCTAssertEqual(manager.niriViewportState(for: fixture.ws1).selectedNodeId, second.id)
        XCTAssertEqual(manager.pendingFocusedToken, second.token)
    }

    func testContinuousWheelHandlerAppliesSensitivityBeforeAdvancingColumns() throws {
        let defaultSensitivity = try XCTUnwrap(SettingsExport.Gestures.defaults().mouseWheelSensitivity)
        let fasterSensitivity = 4.0
        let delta = niriWheelScrollTickAmount / CGFloat(fasterSensitivity)

        for horizontal in [true, false] {
            for sensitivity in [defaultSensitivity, fasterSensitivity] {
                let fixture = try makeFixture(scrollGestureEnabled: true)
                try addColumnGestureWindows(to: fixture)
                let controller = fixture.controller
                controller.settings.gestures.mouseWheelSensitivity = sensitivity
                let manager = controller.workspaceManager
                let columns = try XCTUnwrap(controller.niriEngine).columns(in: fixture.ws1)
                let first = try XCTUnwrap(columns[0].windowNodes.first)
                let second = try XCTUnwrap(columns[1].windowNodes.first)
                manager.withNiriViewportState(for: fixture.ws1) { state in
                    state.selectedNodeId = first.id
                    state.activeColumnIndex = 0
                }
                let pendingFocusBeforeScroll = manager.pendingFocusedToken
                controller.mouseEventHandler.handleScrollWheelFromTap(MouseScrollIntake(
                    location: CGPoint(x: 800, y: 450),
                    deltaX: horizontal ? delta : 0,
                    deltaY: horizontal ? 0 : delta,
                    momentumPhase: 0, phase: 0,
                    modifiersRawValue: controller.settings.gestures.scrollModifierKey.cgEventFlag.rawValue,
                    isContinuous: true
                ))

                let advancesColumn = sensitivity == fasterSensitivity
                XCTAssertEqual(
                    manager.niriViewportState(for: fixture.ws1).selectedNodeId,
                    advancesColumn ? second.id : first.id
                )
                XCTAssertEqual(manager.pendingFocusedToken, advancesColumn ? second.token : pendingFocusBeforeScroll)
                let state = controller.mouseEventHandler.state
                let tracker = horizontal ? state.horizontalWheelTracker : state.verticalWheelTracker
                XCTAssertEqual(tracker.accumulator, advancesColumn ? 0 : delta * CGFloat(defaultSensitivity))
            }
        }
    }

    func testParkingEdgesAllowGestureFramesAndDrainQueuedInputWhileOtherOwnedSurfacesBlock() throws {
        for kind in [SurfaceKind.parkingEdgeMask, .utility] {
            let fixture = try makeFixture(scrollGestureEnabled: true)
            try addColumnGestureWindows(to: fixture)
            let controller = fixture.controller
            let handler = controller.mouseEventHandler
            controller.setAnimationsEnabled(false)
            let frame = ParkingEdgeMaskKey.Side.left.frame(in: fixture.monitor.frame)
            let location = frame.center
            let surfaceId = "gesture-edge-input-test"
            controller.ownedWindowRegistry.registerWindowNumber(
                surfaceId: surfaceId,
                policy: SurfacePolicy(
                    kind: kind, hitTestPolicy: .interactive, capturePolicy: .excluded,
                    suppressesManagedFocusRecovery: false
                ),
                windowNumber: 999_302, frameProvider: { frame }, visibilityProvider: { true }
            )
            controller.eventIntake.open(sink: controller.eventInterpreter)
            defer {
                controller.eventIntake.close()
                controller.ownedWindowRegistry.unregister(surfaceId: surfaceId)
            }
            XCTAssertTrue(handler.shouldBlockOwnWindowInput(at: location))
            XCTAssertFalse(handler.dispatchMouseDown(at: location, modifiers: []))
            handler.receiveTapMouseMoved(at: location, modifiersRawValue: 0)
            sendFrame(fixture, phase: .began, fingers: 3, x: 0.8, y: 0.5, at: 100, location: location)
            let allowsGesture = kind == .parkingEdgeMask
            XCTAssertEqual(handler.state.latestFocusFollowsMouseSample?.location, allowsGesture ? location : nil)
            XCTAssertEqual(handler.tapInputs.gesturePhase, allowsGesture ? .armed : .idle)
            sendFrame(fixture, phase: .changed, fingers: 3, x: 0.74, y: 0.5, at: 100.1, location: location)
            XCTAssertEqual(handler.isViewportGestureActive, allowsGesture)
            sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: 100.2, location: location)
        }
    }

    func testParkingEdgesAllowWheelClaimAndExecutionWhileOtherOwnedSurfacesBlock() throws {
        for kind in [SurfaceKind.parkingEdgeMask, .utility] {
            let fixture = try makeFixture(scrollGestureEnabled: true)
            try addColumnGestureWindows(to: fixture)
            let controller = fixture.controller
            let manager = controller.workspaceManager
            let columns = try XCTUnwrap(controller.niriEngine).columns(in: fixture.ws1)
            let first = try XCTUnwrap(columns[0].windowNodes.first)
            let second = try XCTUnwrap(columns[1].windowNodes.first)
            manager.withNiriViewportState(for: fixture.ws1) { state in
                state.selectedNodeId = first.id
                state.activeColumnIndex = 0
            }
            let frame = ParkingEdgeMaskKey.Side.left.frame(in: fixture.monitor.frame)
            let surfaceId = "wheel-edge-input-test"
            controller.ownedWindowRegistry.registerWindowNumber(
                surfaceId: surfaceId,
                policy: SurfacePolicy(
                    kind: kind, hitTestPolicy: .interactive, capturePolicy: .excluded,
                    suppressesManagedFocusRecovery: false
                ),
                windowNumber: 999_303, frameProvider: { frame }, visibilityProvider: { true }
            )
            controller.eventIntake.open(sink: controller.eventInterpreter)
            defer {
                controller.eventIntake.close()
                controller.ownedWindowRegistry.unregister(surfaceId: surfaceId)
            }
            let payload = MouseScrollIntake(
                location: frame.center, deltaX: 120, deltaY: 0, momentumPhase: 0, phase: 0,
                modifiersRawValue: controller.settings.gestures.scrollModifierKey.cgEventFlag.rawValue
            )
            let allowsWheel = kind == .parkingEdgeMask
            XCTAssertEqual(controller.mouseEventHandler.receiveTapScrollWheel(payload), allowsWheel)
            controller.eventIntake.drainNow()
            XCTAssertEqual(
                manager.niriViewportState(for: fixture.ws1).selectedNodeId,
                allowsWheel ? second.id : first.id
            )
        }
    }

    func testScrollModifierChoicesClaimOnlyMatchingVerticalWheelEventsAndAdvanceOneColumn() throws {
        let event = try XCTUnwrap(CGEvent(
            scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
            wheel1: 1, wheel2: 0, wheel3: 0
        ))
        for modifier in ScrollModifierKey.allCases {
            let fixture = try makeFixture(scrollGestureEnabled: true)
            try addColumnGestureWindows(to: fixture)
            let controller = fixture.controller
            let manager = controller.workspaceManager
            let columns = try XCTUnwrap(controller.niriEngine).columns(in: fixture.ws1)
            let first = try XCTUnwrap(columns[0].windowNodes.first)
            let second = try XCTUnwrap(columns[1].windowNodes.first)
            manager.withNiriViewportState(for: fixture.ws1) { state in
                state.selectedNodeId = first.id
                state.activeColumnIndex = 0
            }
            controller.settings.gestures.scrollModifierKey = modifier
            controller.eventIntake.open(sink: controller.eventInterpreter)
            defer { controller.eventIntake.close() }
            let required = modifier.cgEventFlag
            let flags: [CGEventFlags] = [.maskAlternate, .maskControl, .maskCommand, .maskShift]
            let mismatches = flags.map { CGEventFlags(rawValue: required.rawValue ^ $0.rawValue) }
            let pendingFocusBeforeMismatch = manager.pendingFocusedToken
            for mismatch in mismatches {
                let payload = MouseEventHandler.scrollPayload(
                    event, at: CGPoint(x: 800, y: 450), modifiersRawValue: mismatch.rawValue
                )
                XCTAssertFalse(controller.mouseEventHandler.receiveTapScrollWheel(payload.payload), modifier.rawValue)
                controller.eventIntake.drainNow()
                XCTAssertEqual(manager.niriViewportState(for: fixture.ws1).selectedNodeId, first.id)
                XCTAssertEqual(manager.pendingFocusedToken, pendingFocusBeforeMismatch)
            }
            let payload = MouseEventHandler.scrollPayload(
                event, at: CGPoint(x: 800, y: 450), modifiersRawValue: required.rawValue
            )
            XCTAssertTrue(controller.mouseEventHandler.receiveTapScrollWheel(payload.payload), modifier.rawValue)
            controller.eventIntake.drainNow()
            XCTAssertEqual(manager.niriViewportState(for: fixture.ws1).selectedNodeId, second.id)
            XCTAssertEqual(manager.pendingFocusedToken, second.token)
        }
    }

    func testCoalescedDiscreteWheelEventsKeepBothTicksAndFocusOnlyFinalColumn() throws {
        var focusedWindowIds: [UInt32] = []
        var raiseCount = 0
        let fixture = try makeFixture(
            scrollGestureEnabled: true,
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in },
                focusSpecificWindow: { _, windowId, _ in focusedWindowIds.append(windowId) },
                raiseWindow: { _ in raiseCount += 1 }
            )
        )
        try addColumnGestureWindows(to: fixture)
        let controller = fixture.controller
        let manager = controller.workspaceManager
        let columns = try XCTUnwrap(controller.niriEngine).columns(in: fixture.ws1)
        let first = try XCTUnwrap(columns[0].windowNodes.first)
        let last = try XCTUnwrap(columns[2].windowNodes.first)
        manager.withNiriViewportState(for: fixture.ws1) { state in
            state.selectedNodeId = first.id
            state.activeColumnIndex = 0
        }
        controller.eventIntake.open(sink: controller.eventInterpreter)
        defer { controller.eventIntake.close() }
        for delta: Int32 in [1, 10] {
            let event = try XCTUnwrap(CGEvent(
                scrollWheelEvent2Source: nil, units: .line, wheelCount: 1,
                wheel1: delta, wheel2: 0, wheel3: 0
            ))
            let payload = MouseEventHandler.scrollPayload(
                event, at: CGPoint(x: 800, y: 450),
                modifiersRawValue: CGEventFlags([.maskAlternate, .maskShift]).rawValue
            )
            XCTAssertTrue(controller.mouseEventHandler.receiveTapScrollWheel(
                payload.payload, traceMetadata: payload.traceMetadata
            ))
        }
        XCTAssertTrue(focusedWindowIds.isEmpty)
        controller.eventIntake.drainNow()
        XCTAssertEqual(manager.niriViewportState(for: fixture.ws1).selectedNodeId, last.id)
        XCTAssertEqual(manager.pendingFocusedToken, last.token)
        XCTAssertEqual(focusedWindowIds, [UInt32(last.token.windowId)])
        XCTAssertEqual(raiseCount, 0)
        let request = try XCTUnwrap(controller.intentLedger.activeManagedRequest)
        XCTAssertTrue(controller.intentLedger.defersRetryRaise(for: request))
    }

    private struct Fixture {
        let controller: WMController
        let monitor: Monitor
        let ws1: WorkspaceDescriptor.ID
        let ws2: WorkspaceDescriptor.ID
        let ws3: WorkspaceDescriptor.ID
    }

    private func makeSettings() -> SettingsStore {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrackpadWorkspaceGestureTests-\(UUID().uuidString)", isDirectory: true)
        return SettingsStore(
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
    }

    private func makeFixture(
        scrollGestureEnabled: Bool = false,
        columnFingers: ThreeOrFourFingerCount = .three,
        enableNiri: Bool = true,
        windowFocusOperations: WindowFocusOperations = WindowFocusOperations(
            activateApp: { _ in },
            focusSpecificWindow: { _, _, _ in },
            raiseWindow: { _ in }
        )
    ) throws -> Fixture {
        let controller = WMController(
            settings: makeSettings(),
            windowFocusOperations: windowFocusOperations
        )
        controller.layoutRefreshController.displayLinkActivationForTests = { _ in true }
        controller.settings.gestures.scrollEnabled = scrollGestureEnabled
        controller.settings.gestures.fingerCount = columnFingers
        let monitor = Monitor(
            id: .init(displayId: 9_901),
            displayId: 9_901,
            frame: CGRect(x: 0, y: 0, width: 1600, height: 900),
            visibleFrame: CGRect(x: 0, y: 0, width: 1600, height: 900),
            hasNotch: false,
            name: "Test"
        )
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        if enableNiri {
            controller.enableNiriLayout()
        }
        let ws1 = try XCTUnwrap(controller.workspaceManager.workspaceId(for: "1", createIfMissing: true))
        let ws2 = try XCTUnwrap(controller.workspaceManager.workspaceId(for: "2", createIfMissing: true))
        let ws3 = try XCTUnwrap(controller.workspaceManager.workspaceId(for: "3", createIfMissing: true))
        XCTAssertTrue(controller.workspaceManager.setActiveWorkspace(ws1, on: monitor.id))
        return Fixture(controller: controller, monitor: monitor, ws1: ws1, ws2: ws2, ws3: ws3)
    }

    private func activeWorkspace(_ fixture: Fixture) -> WorkspaceDescriptor.ID? {
        fixture.controller.workspaceManager.activeWorkspaceOrFirst(on: fixture.monitor.id)?.id
    }

    private func addManagedWindow(
        to workspaceId: WorkspaceDescriptor.ID,
        controller: WMController,
        pid: pid_t,
        windowId: Int
    ) -> WindowToken {
        controller.workspaceManager.addWindow(
            AXWindowRef(element: AXUIElementCreateApplication(pid), windowId: windowId),
            pid: pid,
            windowId: windowId,
            to: workspaceId
        )
    }

    @discardableResult
    private func addColumnGestureWindows(to fixture: Fixture, sameApp: Bool = false) throws -> [WindowToken] {
        let engine = try XCTUnwrap(fixture.controller.niriEngine)
        let windows = (0 ..< 3).map { index in
            let token = addManagedWindow(
                to: fixture.ws1,
                controller: fixture.controller,
                pid: pid_t(sameApp ? 7_001 : 7_001 + index),
                windowId: 7_101 + index
            )
            _ = engine.addWindow(token: token, to: fixture.ws1, afterSelection: nil)
            return token
        }
        for column in engine.columns(in: fixture.ws1) {
            column.cachedWidth = 700
        }
        return windows
    }

    private static let columnGestureSampleInterval: TimeInterval = 0.01

    private func beginCommittedColumnGesture(
        _ fixture: Fixture,
        location: CGPoint = CGPoint(x: 800, y: 450)
    ) -> TimeInterval {
        var time: TimeInterval = 100
        sendFrame(fixture, phase: .began, fingers: 3, x: 0.8, y: 0.5, at: time, location: location)
        for step in 1 ... 4 {
            time += Self.columnGestureSampleInterval
            sendFrame(
                fixture,
                phase: .changed,
                fingers: 3,
                x: 0.8 - 0.03 * CGFloat(step),
                y: 0.5,
                at: time,
                location: location
            )
        }
        XCTAssertTrue(fixture.controller.mouseEventHandler.isViewportGestureActive)
        for _ in 0 ..< 20 {
            time += Self.columnGestureSampleInterval
            sendFrame(
                fixture,
                phase: .changed,
                fingers: 3,
                x: 0.68,
                y: 0.5,
                at: time,
                location: location
            )
        }
        return time
    }

    private func configureSecondMonitor(
        _ fixture: Fixture,
        workspaceNames: Set<String> = ["6", "7"]
    ) throws -> (monitor: Monitor, workspaceIds: [WorkspaceDescriptor.ID]) {
        let monitor = Monitor(
            id: .init(displayId: 2),
            displayId: 2,
            frame: CGRect(x: 1600, y: 0, width: 1600, height: 900),
            visibleFrame: CGRect(x: 1600, y: 0, width: 1600, height: 900),
            hasNotch: false,
            name: "TestB"
        )
        let controller = fixture.controller
        controller.settings.workspaces.configurations = controller.settings.workspaces.configurations
            .map { configuration in
                var configuration = configuration
                configuration.monitorAssignment = workspaceNames.contains(configuration.name)
                    ? .specificDisplay(OutputId(from: monitor))
                    : .specificDisplay(OutputId(from: fixture.monitor))
                return configuration
            }
        controller.workspaceManager.applyMonitorConfigurationChange([fixture.monitor, monitor])
        controller.workspaceManager.applySettings()
        let workspaceIds = try workspaceNames.sorted().map { name in
            try XCTUnwrap(controller.workspaceManager.workspaceId(for: name, createIfMissing: true))
        }
        return (monitor, workspaceIds)
    }

    private func withBlockedLayoutRefreshes<T>(
        _ fixture: Fixture,
        _ body: () throws -> T
    ) throws -> T {
        try LayoutRefreshTestSupport.withBlocked(
            fixture.controller, in: fixture.ws1, reason: .workspaceTransition, body
        )
    }

    private func touches(_ count: Int, x: CGFloat, y: CGFloat) -> [MouseEventHandler.GestureTouchSample] {
        (0 ..< count).map { _ in
            MouseEventHandler.GestureTouchSample(phase: .moved, normalizedPosition: CGPoint(x: x, y: y))
        }
    }

    private func sendFrame(
        _ fixture: Fixture,
        phase: NSEvent.Phase,
        fingers: Int,
        x: CGFloat,
        y: CGFloat,
        at timestamp: TimeInterval,
        location: CGPoint = CGPoint(x: 800, y: 450),
        senderId: UInt64? = 0x637,
        slot: Int = 0
    ) {
        let handler = fixture.controller.mouseEventHandler
        var contacts = handler.state.contactSessions
        if contacts.generation == 0 { contacts.generation = 1 }
        if fingers > 0, phase == .began || contacts.sessions[slot] == 0 {
            contacts.sessions[slot] += 1
            handler.updateContactSessions(contacts)
        }
        let contact = MultitouchContactSession(
            generation: contacts.generation, slot: slot, session: contacts.sessions[slot], senderId: senderId
        )
        let snapshot = MouseEventHandler.GestureEventSnapshot(
            location: location,
            phaseRawValue: phase.rawValue,
            timestamp: timestamp,
            touches: phase == .ended || phase == .cancelled ? [] : touches(fingers, x: x, y: y),
            contactSession: contact
        )
        fixture.controller.mouseEventHandler.receiveTapGestureEvent(snapshot)
    }

    func testTerminalFrameClearsLatchesWhenPreconditionsFail() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        var time: TimeInterval = 100
        sendFrame(fixture, phase: .began, fingers: 3, x: 0.2, y: 0.5, at: time)
        time += 0.01
        sendFrame(fixture, phase: .changed, fingers: 3, x: 0.24, y: 0.5, at: time)
        XCTAssertEqual(fixture.controller.mouseEventHandler.tapInputs.gesturePhase, .committed)

        fixture.controller.isEnabled = false
        time += 0.01
        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time)

        let handler = fixture.controller.mouseEventHandler
        XCTAssertEqual(handler.tapInputs.gesturePhase, .idle)
        XCTAssertFalse(handler.state.suppressGestureStartUntilAllTouchesLift)
        XCTAssertFalse(handler.tapInputs.consumeTrackpadScrollUntilAllTouchesLift)
        XCTAssertEqual(activeWorkspace(fixture), fixture.ws1)

        fixture.controller.isEnabled = true
        time += 0.01
        sendFrame(fixture, phase: .began, fingers: 3, x: 0.2, y: 0.5, at: time)
        XCTAssertEqual(handler.tapInputs.gesturePhase, .armed)
        time += 0.01
        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time)
    }

    func testClaimedSessionConsumesScrollAfterEligibilityChanges() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        defer {
            fixture.controller.isEnabled = true
        }
        var time: TimeInterval = 100
        sendFrame(fixture, phase: .began, fingers: 3, x: 0.2, y: 0.5, at: time)
        time += 0.01
        sendFrame(fixture, phase: .changed, fingers: 3, x: 0.24, y: 0.5, at: time)
        XCTAssertTrue(fixture.controller.mouseEventHandler.isTrackpadSwipeSessionActive)

        fixture.controller.isEnabled = false
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: CGScrollPhase.changed.rawValue))
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 2, phase: 0))

        time += 0.01
        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time)
        let handler = fixture.controller.mouseEventHandler
        XCTAssertFalse(handler.isTrackpadSwipeSessionActive)
        XCTAssertFalse(handler.state.suppressGestureStartUntilAllTouchesLift)
        XCTAssertFalse(handler.tapInputs.consumeTrackpadScrollUntilAllTouchesLift)
    }

    func testClaimedSessionConsumesPhaseLessScrollEvents() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        let handler = fixture.controller.mouseEventHandler

        sendFrame(fixture, phase: .began, fingers: 3, x: 0.5, y: 0.2, at: 100)

        XCTAssertTrue(handler.isTrackpadSwipeSessionActive)
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
    }

    func testRapidSuccessiveSwipesRejectStaleFocusHandoff() throws {
        var focusedWindowIds: [UInt32] = []
        let fixture = try makeFixture(
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in },
                focusSpecificWindow: { _, windowId, _ in focusedWindowIds.append(windowId) },
                raiseWindow: { _ in }
            )
        )
        fixture.controller.layoutRefreshController.resetState()
        let manager = fixture.controller.workspaceManager
        let ws2Token = addManagedWindow(
            to: fixture.ws2,
            controller: fixture.controller,
            pid: 7_002,
            windowId: 7_102
        )
        let ws3Token = addManagedWindow(
            to: fixture.ws3,
            controller: fixture.controller,
            pid: 7_003,
            windowId: 7_103
        )
        XCTAssertTrue(manager.rememberFocus(ws2Token, in: fixture.ws2))
        XCTAssertTrue(manager.rememberFocus(ws3Token, in: fixture.ws3))

        try withBlockedLayoutRefreshes(fixture) {
            fixture.controller.workspaceNavigationHandler.switchWorkspaceRelative(isNext: true)
            fixture.controller.workspaceNavigationHandler.switchWorkspaceRelative(isNext: true)

            let actions = try XCTUnwrap(
                fixture.controller.layoutRefreshController.layoutState.pendingRefresh?.postLayoutActions
            )
            XCTAssertEqual(actions.count, 2)
            XCTAssertFalse(actions[0].isCurrent(using: manager))
            XCTAssertTrue(actions[1].isCurrent(using: manager))
            for action in actions {
                action.runIfCurrent(using: manager)
            }

            XCTAssertEqual(activeWorkspace(fixture), fixture.ws3)
            XCTAssertEqual(focusedWindowIds, [UInt32(ws3Token.windowId)])
        }
    }

    func testEmptyWorkspaceTargetClearsManagedFocusAfterLayout() throws {
        var activatedPIDs: [pid_t] = []
        let fixture = try makeFixture(
            windowFocusOperations: WindowFocusOperations(
                activateApp: { activatedPIDs.append($0) },
                focusSpecificWindow: { _, _, _ in },
                raiseWindow: { _ in }
            )
        )
        fixture.controller.layoutRefreshController.resetState()
        let manager = fixture.controller.workspaceManager
        XCTAssertFalse(manager.nativeFocusOwner.isExternal)

        try withBlockedLayoutRefreshes(fixture) {
            fixture.controller.workspaceNavigationHandler.switchWorkspaceRelative(isNext: true)
            let action = try XCTUnwrap(
                fixture.controller.layoutRefreshController.layoutState.pendingRefresh?.postLayoutActions.first
            )
            XCTAssertTrue(action.isCurrent(using: manager))
            XCTAssertTrue(activatedPIDs.isEmpty)
            action.runIfCurrent(using: manager)

            XCTAssertEqual(activeWorkspace(fixture), fixture.ws2)
            XCTAssertEqual(manager.nativeFocusOwner, .none)
            XCTAssertNil(manager.pendingFocusedToken)
            XCTAssertEqual(activatedPIDs, [getpid()])
        }
    }

    func testEmptyWorkspaceTargetClearsManagedFocusWhenLayoutIsInvalidated() throws {
        var activatedPIDs: [pid_t] = []
        let fixture = try makeFixture(
            windowFocusOperations: WindowFocusOperations(
                activateApp: { activatedPIDs.append($0) },
                focusSpecificWindow: { _, _, _ in },
                raiseWindow: { _ in }
            )
        )
        fixture.controller.layoutRefreshController.resetState()
        let manager = fixture.controller.workspaceManager
        let token = addManagedWindow(to: fixture.ws1, controller: fixture.controller, pid: 7_010, windowId: 7_110)
        XCTAssertTrue(manager.confirmManagedFocus(token, in: fixture.ws1, activateWorkspaceOnMonitor: false))
        XCTAssertEqual(manager.nativeFocusOwner, .managed(token))

        try withBlockedLayoutRefreshes(fixture) {
            fixture.controller.workspaceNavigationHandler.switchWorkspaceRelative(isNext: true)
            manager.invalidateLayout(for: [fixture.ws2])
            let action = try XCTUnwrap(
                fixture.controller.layoutRefreshController.layoutState.pendingRefresh?.postLayoutActions.first
            )
            XCTAssertFalse(action.isCurrent(using: manager))
            action.runIfCurrent(using: manager)

            XCTAssertEqual(activeWorkspace(fixture), fixture.ws2)
            XCTAssertEqual(manager.nativeFocusOwner, .none)
            XCTAssertNil(manager.pendingFocusedToken)
            XCTAssertEqual(activatedPIDs, [getpid()])
        }
    }

    func testRapidSwipeThroughEmptyWorkspaceRejectsStaleClear() throws {
        var activatedPIDs: [pid_t] = []
        var focusedWindowIds: [UInt32] = []
        let fixture = try makeFixture(
            windowFocusOperations: WindowFocusOperations(
                activateApp: { activatedPIDs.append($0) },
                focusSpecificWindow: { _, windowId, _ in focusedWindowIds.append(windowId) },
                raiseWindow: { _ in }
            )
        )
        fixture.controller.layoutRefreshController.resetState()
        let manager = fixture.controller.workspaceManager
        let ws1Token = addManagedWindow(to: fixture.ws1, controller: fixture.controller, pid: 7_011, windowId: 7_111)
        let ws3Token = addManagedWindow(to: fixture.ws3, controller: fixture.controller, pid: 7_013, windowId: 7_113)
        XCTAssertTrue(manager.confirmManagedFocus(ws1Token, in: fixture.ws1, activateWorkspaceOnMonitor: false))
        XCTAssertTrue(manager.rememberFocus(ws3Token, in: fixture.ws3))

        try withBlockedLayoutRefreshes(fixture) {
            fixture.controller.workspaceNavigationHandler.switchWorkspaceRelative(isNext: true)
            fixture.controller.workspaceNavigationHandler.switchWorkspaceRelative(isNext: true)

            let actions = try XCTUnwrap(
                fixture.controller.layoutRefreshController.layoutState.pendingRefresh?.postLayoutActions
            )
            XCTAssertEqual(actions.count, 2)
            XCTAssertFalse(actions[0].isCurrent(using: manager))
            XCTAssertTrue(actions[1].isCurrent(using: manager))
            for action in actions {
                action.runIfCurrent(using: manager)
            }

            XCTAssertEqual(activeWorkspace(fixture), fixture.ws3)
            XCTAssertEqual(focusedWindowIds, [UInt32(ws3Token.windowId)])
            XCTAssertEqual(manager.pendingFocusedToken, ws3Token)
            XCTAssertEqual(manager.nativeFocusOwner, .managed(ws1Token))
            XCTAssertFalse(activatedPIDs.contains(getpid()))
        }
    }

    func testSharedCountHorizontalSwipeRoutesToColumnScroll() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        var time: TimeInterval = 100
        sendFrame(fixture, phase: .began, fingers: 3, x: 0.2, y: 0.5, at: time)
        for step in 1 ... 4 {
            time += 0.01
            sendFrame(fixture, phase: .changed, fingers: 3, x: 0.2 + 0.02 * CGFloat(step), y: 0.5, at: time)
        }
        XCTAssertTrue(fixture.controller.mouseEventHandler.isViewportGestureActive)
        XCTAssertTrue(fixture.controller.mouseEventHandler.isTrackpadSwipeSessionActive)
        time += 0.01
        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time)
        XCTAssertEqual(activeWorkspace(fixture), fixture.ws1)
    }

    func testSwipeAxisFollowsThePhysicalDirectionOnTheSurface() async throws {
        for (degrees, expectsColumnScroll) in [(40.0, true), (50.0, false)] {
            let fixture = try makeFixture(scrollGestureEnabled: true)
            fixture.controller.setAnimationsEnabled(false)
            let pad = CGSize(width: 156, height: 96)
            let harness = try await installRecoveringMultitouchSource(
                fixture,
                surfaceAspectRatio: pad.height / pad.width
            )
            let generation = try XCTUnwrap(harness.source.diagnosticsSnapshot().activeGeneration)
            let contact = MultitouchContactSession(
                generation: generation, slot: 0, session: 1, senderId: Self.recoveringDeviceSenderId
            )
            let radians = degrees * .pi / 180
            let steps = 4
            let units = MouseEventHandler.GestureEventSnapshot.normalizedPositionToGestureUnits
            let fullTravel = Double(TrackpadGestureIntent.recognitionThreshold * 2 / units * pad.width)
            for step in 0 ... steps {
                let travel = fullTravel * Double(step) / Double(steps)
                let touch = MultitouchGestureSource.RawTouch(
                    x: Float(0.3 + travel * cos(radians) / pad.width),
                    y: Float(0.3 + travel * sin(radians) / pad.height)
                )
                harness.source.handleRawFrame(
                    MultitouchGestureSource.RawFrame(
                        touches: [touch, touch, touch],
                        timestamp: 100 + 0.01 * Double(step)
                    ),
                    generation: generation,
                    location: CGPoint(x: 800, y: 450),
                    contactSession: contact
                )
            }
            if expectsColumnScroll {
                XCTAssertEqual(
                    fixture.controller.mouseEventHandler.tapInputs.gesturePhase,
                    .committed,
                    "\(degrees) degrees"
                )
            } else {
                XCTAssertEqual(
                    fixture.controller.mouseEventHandler.tapInputs.gesturePhase,
                    .idle,
                    "\(degrees) degrees"
                )
            }
            await cleanupRecoveringMultitouchSource(fixture, harness: harness)
        }
    }

    func testSharedCountHorizontalSwipeAppliesAndFinalizesNiriViewport() throws {
        var finalOffsets: [TrackpadScrollStyle: CGFloat] = [:]
        var finalIndexes: [TrackpadScrollStyle: Int] = [:]
        var momentumViewportScale: CGFloat?

        for style in TrackpadScrollStyle.allCases {
            var focusedWindowIds: [UInt32] = []
            var submittedWindowIds: [UInt32] = []
            var raiseCount = 0
            let fixture = try makeFixture(
                scrollGestureEnabled: true,
                windowFocusOperations: WindowFocusOperations(
                    activateApp: { _ in },
                    focusSpecificWindow: { _, windowId, _ in focusedWindowIds.append(windowId) },
                    submitFocusSpecificWindow: { _, windowId, _ in submittedWindowIds.append(windowId) },
                    raiseWindow: { _ in raiseCount += 1 }
                )
            )
            fixture.controller.settings.gestures.trackpadScrollStyle = style
            let windows = try addColumnGestureWindows(to: fixture)
            let manager = fixture.controller.workspaceManager
            let driver = manager.animationDriver
            let semanticOffset = manager.niriViewportState(for: fixture.ws1).viewOffset
            if style == .momentum {
                let geometry = fixture.controller.shownNiriGeometry(on: fixture.monitor, scale: 2)
                momentumViewportScale = geometry.workingFrame.width / fixture.monitor.visibleFrame.width
            }

            var time = beginCommittedColumnGesture(fixture)

            XCTAssertTrue(driver.trackpadGestureActive(in: fixture.ws1))
            XCTAssertNotEqual(
                driver.liveViewOffset(in: fixture.ws1, semanticOffset: semanticOffset),
                semanticOffset
            )

            time += Self.columnGestureSampleInterval
            sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time)
            XCTAssertFalse(driver.hasGesture(in: fixture.ws1))
            XCTAssertTrue(driver.hasMotion(in: fixture.ws1))
            XCTAssertEqual(fixture.controller.mouseEventHandler.tapInputs.gesturePhase, .idle)
            XCTAssertEqual(activeWorkspace(fixture), fixture.ws1)
            let finalState = manager.niriViewportState(for: fixture.ws1)
            finalOffsets[style] = finalState.viewOffset
            finalIndexes[style] = finalState.activeColumnIndex
            XCTAssertTrue(focusedWindowIds.isEmpty)
            XCTAssertEqual(raiseCount, 0)
            let landingWindow = windows[finalState.activeColumnIndex]
            XCTAssertEqual(submittedWindowIds, [UInt32(landingWindow.windowId)])
            let ledger = fixture.controller.intentLedger
            let request = try XCTUnwrap(ledger.activeManagedRequest)
            XCTAssertEqual(request.origin, .viewportGesture)
            XCTAssertEqual(ManagedFocusOrigin.pointerHover.merged(with: request.origin), .viewportGesture)
            XCTAssertTrue(request.origin.preservesViewportOnActivation)
            XCTAssertFalse(request.origin.allowsMouseToFocusedWarp)
            XCTAssertTrue(ledger.defersRetryRaise(for: request))
        }

        let snapOffset = try XCTUnwrap(finalOffsets[.snap])
        let momentumOffset = try XCTUnwrap(finalOffsets[.momentum])
        XCTAssertEqual(finalIndexes[.snap], 2)
        XCTAssertEqual(finalIndexes[.momentum], 0)
        XCTAssertLessThan(snapOffset, 0)
        let expectedOffset = try 300 * XCTUnwrap(momentumViewportScale)
        XCTAssertEqual(
            momentumOffset,
            expectedOffset,
            accuracy: CGFloat.rounding(operations: 6, at: 0.8) / (3 * 0.03) * expectedOffset
                + CGFloat.rounding(operations: 16, at: expectedOffset)
        )
        XCTAssertNotEqual(snapOffset, momentumOffset)
    }

    func testSnapReleaseFocusesTheLandingTileWithoutRaisingItThroughAScratchpad() throws {
        for animates in [true, false] {
            var focused: [UInt32] = []
            var samples: [Set<UInt32>] = []
            let fixture = try makeFixture(
                scrollGestureEnabled: true,
                windowFocusOperations: WindowFocusOperations(
                    activateApp: { _ in },
                    focusSpecificWindow: { _, id, _ in focused.append(id) },
                    submitFocusSpecificWindow: { _, id, _ in focused.append(id) },
                    raiseWindow: { _ in XCTFail("Raised the covered tile") },
                    hasOverlappingWindowsAbove: { _, candidates, landing in
                        samples.append(candidates)
                        return landing != nil
                    },
                    enqueueRetryRaise: { _, _, _, _, _ in
                        XCTFail("Queued a raise through the scratchpad")
                        return true
                    }
                )
            )
            let controller = fixture.controller
            let manager = controller.workspaceManager
            controller.settings.gestures.trackpadScrollStyle = .snap
            controller.motionPolicy.animationsEnabled = animates
            controller.warpMouseCursorPosition = { _ in XCTFail("Gesture focus warped the mouse") }
            let windows = try addColumnGestureWindows(to: fixture)
            let geometry = controller.niriInteractionGeometry(for: fixture.ws1, on: fixture.monitor)
            let engine = try XCTUnwrap(controller.niriEngine)
            _ = engine.calculateCombinedLayoutUsingPools(
                in: fixture.ws1, monitor: fixture.monitor,
                gaps: LayoutGaps(horizontal: geometry.innerGap, vertical: geometry.innerGap),
                state: manager.niriViewportState(for: fixture.ws1),
                workingArea: WorkingAreaContext(
                    workingFrame: geometry.workingFrame, viewFrame: fixture.monitor.frame, scale: geometry.scale
                ),
                isSettled: true
            )
            let pad = manager.addWindow(
                AXWindowRef(element: AXUIElementCreateApplication(7_004), windowId: 7_104),
                pid: 7_004, windowId: 7_104, to: fixture.ws1, mode: .floating
            )
            XCTAssertTrue(manager.setScratchpadMembership(pad, to: 1))
            XCTAssertTrue(manager.setRevealedScratchpad(1))
            XCTAssertTrue(manager.setManagedFocus(pad, in: fixture.ws1))

            let time = beginCommittedColumnGesture(fixture)
            sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time + Self.columnGestureSampleInterval)

            let target = try XCTUnwrap(windows.last)
            XCTAssertEqual(manager.pendingFocusedToken, target)
            XCTAssertEqual(focused, [UInt32(target.windowId)])
            XCTAssertEqual(samples, [[UInt32(pad.windowId)]])
        }
    }

    func testSnapReleaseRaisesTheSelectedWindowWithOrWithoutMotion() throws {
        let cases: [(animates: Bool, sameApp: Bool, parked: Bool)] = [
            (true, false, true),
            (true, true, true),
            (true, true, false),
            (false, false, true)
        ]
        for (animates, sameApp, parked) in cases {
            var focusedWindowIds: [UInt32] = []
            var submittedWindowIds: [UInt32] = []
            var synchronousRaises = 0
            var queuedRaises: [(token: WindowToken, job: RunLoopJob, allowsParkedWindow: Bool)] = []
            let fixture = try makeFixture(
                scrollGestureEnabled: true,
                windowFocusOperations: WindowFocusOperations(
                    activateApp: { _ in },
                    focusSpecificWindow: { _, windowId, _ in focusedWindowIds.append(windowId) },
                    submitFocusSpecificWindow: { _, windowId, _ in submittedWindowIds.append(windowId) },
                    raiseWindow: { _ in synchronousRaises += 1 },
                    enqueueRetryRaise: { pid, window, job, allowsParkedWindow, _ in
                        queuedRaises.append((WindowToken(pid: pid, windowId: window.windowId), job, allowsParkedWindow))
                        return true
                    }
                )
            )
            let controller = fixture.controller
            let manager = controller.workspaceManager
            controller.settings.gestures.trackpadScrollStyle = .snap
            controller.motionPolicy.animationsEnabled = animates
            controller.warpMouseCursorPosition = { _ in XCTFail("Gesture focus warped the mouse") }
            let windows = try addColumnGestureWindows(to: fixture, sameApp: sameApp)
            let source = try XCTUnwrap(windows.first)
            let target = try XCTUnwrap(windows.last)
            XCTAssertTrue(manager.setManagedFocus(source, in: fixture.ws1))

            let time = beginCommittedColumnGesture(fixture)
            if parked {
                manager.setHiddenState(
                    HiddenState(proportionalPosition: .zero, referenceMonitorId: nil, reason: .layoutTransient(.right)),
                    for: target
                )
            }
            sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time + Self.columnGestureSampleInterval)

            XCTAssertEqual(manager.animationDriver.hasMotion(in: fixture.ws1), animates)
            let request = try XCTUnwrap(controller.intentLedger.activeManagedRequest)
            XCTAssertEqual(request.token, target)
            XCTAssertEqual(submittedWindowIds, animates ? [UInt32(target.windowId)] : [])
            XCTAssertEqual(focusedWindowIds, animates ? [] : [UInt32(target.windowId)])
            XCTAssertEqual(synchronousRaises, animates ? 0 : 1)
            XCTAssertEqual(queuedRaises.map(\.token), animates ? [target] : [])
            guard animates else { continue }

            let queued = try XCTUnwrap(queuedRaises.first)
            XCTAssertEqual(queued.allowsParkedWindow, parked)
            let entry = try XCTUnwrap(manager.entry(for: target))
            controller.axEventHandler.handleManagedAppActivation(
                entry: entry, isWorkspaceActive: true, appFullscreen: false, activeRequestId: request.requestId
            )
            XCTAssertEqual(manager.nativeManagedFocusToken, target)
            XCTAssertNil(controller.intentLedger.activeManagedRequest)
            XCTAssertEqual(queued.job.isCancelled, sameApp && !parked)

            let window = try XCTUnwrap(entry.axRef)
            let binding = AppAXRetryRaiseBinding()
            binding.record(window, for: queued.job)
            let suppression = LockedWindowIdSet()
            if parked { suppression.insert(window.windowId) }
            let raised = AppAXContext.performRetryRaise(
                window, binding: binding, job: queued.job,
                isSuppressed: suppression.retryRaiseCheck(for: window.windowId, allowHidden: queued.allowsParkedWindow),
                raiseWindow: { _ in true }
            )
            XCTAssertEqual(raised, !sameApp || parked)
        }
    }

    func testColumnViewportHoldsDuringDragAndSwitchesToLandingOnRelease() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        fixture.controller.settings.gestures.trackpadScrollStyle = .snap
        try addColumnGestureWindows(to: fixture)
        let engine = try XCTUnwrap(fixture.controller.niriEngine)
        for (column, width) in zip(engine.columns(in: fixture.ws1), [400, 1_000, 1_000] as [CGFloat]) {
            column.cachedWidth = width
        }
        let manager = fixture.controller.workspaceManager
        let driver = manager.animationDriver
        let handler = fixture.controller.niriLayoutHandler
        let semanticOffset = manager.niriViewportState(for: fixture.ws1).viewOffset
        XCTAssertEqual(handler.columnSummary(for: fixture.ws1)?.viewport, [.intersecting, .intersecting, .intersecting])

        var time = beginCommittedColumnGesture(fixture)

        XCTAssertNotEqual(driver.liveViewOffset(in: fixture.ws1, semanticOffset: semanticOffset), semanticOffset)
        XCTAssertEqual(handler.columnSummary(for: fixture.ws1)?.viewport, [.intersecting, .intersecting, .intersecting])

        time += 0.01
        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time)

        XCTAssertTrue(driver.hasMotion(in: fixture.ws1))
        XCTAssertEqual(handler.columnSummary(for: fixture.ws1)?.viewport, [.before, .intersecting, .intersecting])
    }

    func testCancelledColumnGestureDoesNotFocusLandingWindow() throws {
        var focusedWindowIds: [UInt32] = []
        let fixture = try makeFixture(
            scrollGestureEnabled: true,
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in },
                focusSpecificWindow: { _, windowId, _ in focusedWindowIds.append(windowId) },
                raiseWindow: { _ in }
            )
        )
        try addColumnGestureWindows(to: fixture)
        var time = beginCommittedColumnGesture(fixture)

        time += 0.01
        sendFrame(fixture, phase: .cancelled, fingers: 0, x: 0, y: 0, at: time)

        XCTAssertTrue(focusedWindowIds.isEmpty)
        XCTAssertNil(fixture.controller.intentLedger.activeManagedRequest)
    }

    func testDisabledColumnGestureAbortDoesNotFocusLandingWindow() throws {
        var focusedWindowIds: [UInt32] = []
        let fixture = try makeFixture(
            scrollGestureEnabled: true,
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in },
                focusSpecificWindow: { _, windowId, _ in focusedWindowIds.append(windowId) },
                raiseWindow: { _ in }
            )
        )
        try addColumnGestureWindows(to: fixture)
        var time = beginCommittedColumnGesture(fixture)

        fixture.controller.isEnabled = false
        time += 0.01
        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time)

        XCTAssertTrue(focusedWindowIds.isEmpty)
        XCTAssertNil(fixture.controller.intentLedger.activeManagedRequest)
    }

    func testCoalescedRecognitionUsesOnlyMotionFromTheCrossingStep() async throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        try addColumnGestureWindows(to: fixture, sameApp: true)
        let harness = try await installRecoveringMultitouchSource(fixture)
        let controller = fixture.controller
        let driver = controller.workspaceManager.animationDriver
        let center = CGPoint(x: fixture.monitor.frame.midX, y: fixture.monitor.frame.midY)
        let units = MouseEventHandler.GestureEventSnapshot.normalizedPositionToGestureUnits
        let threshold = TrackpadGestureIntent.recognitionThreshold / units
        let start = Float(0.5)
        let step = Float(threshold) * 3 / 4
        let fingerCount = controller.settings.gestures.fingerCount.rawValue
        controller.settings.gestures.invertDirection = true
        let gain = units * CGFloat(controller.settings.gestures.scrollSensitivity)
        let scale = controller.niriWorkingFrame(for: fixture.ws1, on: fixture.monitor).width / AnimationDriver
            .gestureWorkingAreaMovement
        let initial = controller.workspaceManager.niriViewportState(for: fixture.ws1).viewOffset
        let beforeCrossing = start - step

        func offer(_ x: Float, at tick: Int) {
            harness.backend.emitFrame(
                registryId: 303, touches: Array(repeating: (x: x, y: start), count: fingerCount),
                timestamp: Double(tick) * Self.columnGestureSampleInterval
            )
        }

        func checkOffset(at x: Float) throws {
            harness.source.drainRawFrameMailbox(location: center)
            let live = try XCTUnwrap(driver.liveViewOffset(in: fixture.ws1, semanticOffset: initial))
            let expected = initial + (CGFloat(beforeCrossing) - CGFloat(x)) * gain * scale
            XCTAssertEqual(live, expected, accuracy: expected.ulp)
        }

        harness.source.beginPerformanceCapture()
        offer(start, at: 0)
        harness.source.drainRawFrameMailbox(location: center)
        offer(beforeCrossing, at: 1)
        let crossing = beforeCrossing - step
        offer(crossing, at: 2)
        try checkOffset(at: crossing)
        let peak = crossing - step
        offer(peak, at: 3)
        offer(crossing, at: 4)
        try checkOffset(at: crossing)
        XCTAssertEqual(harness.source.endPerformanceCapture()?.overwrittenChanges, 2)
    }

    func testOnlyChangedTrackpadOffsetsBuildLayoutsUntilExpiry() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        try addColumnGestureWindows(to: fixture, sameApp: true)
        let controller = fixture.controller
        let refresh = controller.layoutRefreshController
        let driver = controller.workspaceManager.animationDriver
        let clock = GestureLivenessClock(time: 0)
        driver.gestureLivenessNow = { clock.time }
        let start = CGFloat(0.5)
        let threshold = TrackpadGestureIntent.recognitionThreshold
            / MouseEventHandler.GestureEventSnapshot.normalizedPositionToGestureUnits
        let step = threshold * 2
        let positions = [start - step, start - step, start, start + step]
        sendFrame(fixture, phase: .began, fingers: 3, x: start, y: start, at: clock.time)
        var expected = refresh.layoutBuildMetricsCounts().totalBuilds
        var previous = start
        for x in positions {
            clock.time += Self.columnGestureSampleInterval
            sendFrame(fixture, phase: .changed, fingers: 3, x: x, y: start, at: clock.time)
            if x != previous { expected += 1 }
            XCTAssertTrue(driver.trackpadGestureActive(in: fixture.ws1))
            XCTAssertEqual(refresh.layoutBuildMetricsCounts().totalBuilds, expected)
            let effect = controller.niriLayoutHandler.tickScrollAnimation(
                targetTime: clock.time,
                displayId: fixture.monitor.displayId
            )
            XCTAssertEqual(effect, .trackpadAlreadyApplied)
            XCTAssertEqual(refresh.layoutBuildMetricsCounts().totalBuilds, expected)
            previous = x
        }

        clock.time += AnimationDriver.gestureLivenessInterval
        let effect = controller.niriLayoutHandler.tickScrollAnimation(
            targetTime: clock.time, displayId: fixture.monitor.displayId
        )
        XCTAssertEqual(effect, .reconcileSurfaces)
        XCTAssertFalse(driver.hasMotion(in: fixture.ws1))
        XCTAssertEqual(refresh.layoutBuildMetricsCounts().totalBuilds, expected + 1)
    }

    func testColumnSpringOwnsTrackpadLayoutThroughItsFinalTick() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        try addColumnGestureWindows(to: fixture, sameApp: true)
        let controller = fixture.controller
        let refresh = controller.layoutRefreshController
        let engine = try XCTUnwrap(controller.niriEngine)
        let driver = controller.workspaceManager.animationDriver
        let clock = GestureLivenessClock(time: 0)
        driver.gestureLivenessNow = { clock.time }
        let lastSample = beginCommittedColumnGesture(fixture)
        let column = try XCTUnwrap(engine.columns(in: fixture.ws1).first { !$0.isParked })
        let target = column.cachedWidth / 2
        let spring = SpringAnimation(from: column.cachedWidth, to: target, startTime: clock.time, config: .default)
        let end = spring.duration
        column.widthAnimation = spring
        column.targetWidth = target
        let before = refresh.layoutBuildMetricsCounts().totalBuilds
        let handler = controller.niriLayoutHandler
        sendFrame(
            fixture, phase: .changed, fingers: 3, x: 0.5, y: 0.5,
            at: lastSample + Self.columnGestureSampleInterval
        )
        XCTAssertEqual(refresh.layoutBuildMetricsCounts().totalBuilds, before)
        XCTAssertFalse(column.isParked)
        XCTAssertFalse(spring.isComplete(at: end / 2))
        XCTAssertTrue(column.hasWidthAnimationRunning)
        clock.time = end / 2
        handler.tickScrollAnimation(targetTime: clock.time, displayId: fixture.monitor.displayId)
        XCTAssertTrue(column.hasWidthAnimationRunning)
        XCTAssertEqual(refresh.layoutBuildMetricsCounts().totalBuilds, before + 1)
        clock.time = end
        let effect = handler.tickScrollAnimation(targetTime: clock.time, displayId: fixture.monitor.displayId)
        XCTAssertEqual(effect, .reconcileSurfaces)
        XCTAssertFalse(column.hasWidthAnimationRunning)
        XCTAssertTrue(driver.trackpadGestureActive(in: fixture.ws1))
        XCTAssertEqual(refresh.layoutBuildMetricsCounts().totalBuilds, before + 2)
        handler.tickScrollAnimation(
            targetTime: end + Self.columnGestureSampleInterval,
            displayId: fixture.monitor.displayId
        )
        XCTAssertEqual(refresh.layoutBuildMetricsCounts().totalBuilds, before + 2)
    }

    func testLostColumnGestureCommitsOffsetAndReleasesInputSession() throws {
        var focusOperationCount = 0
        let fixture = try makeFixture(
            scrollGestureEnabled: true,
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in focusOperationCount += 1 },
                focusSpecificWindow: { _, _, _ in focusOperationCount += 1 },
                raiseWindow: { _ in focusOperationCount += 1 }
            )
        )
        try addColumnGestureWindows(to: fixture)
        let manager = fixture.controller.workspaceManager
        let driver = manager.animationDriver
        let livenessClock = GestureLivenessClock(time: 1)
        driver.gestureLivenessNow = { livenessClock.time }

        _ = beginCommittedColumnGesture(fixture)

        let handler = fixture.controller.mouseEventHandler
        let semanticOffset = manager.niriViewportState(for: fixture.ws1).viewOffset
        let expectedOffset = try XCTUnwrap(
            driver.liveViewOffset(in: fixture.ws1, semanticOffset: semanticOffset)
        )
        XCTAssertEqual(handler.tapInputs.gesturePhase, .committed)
        XCTAssertTrue(handler.isTrackpadSwipeSessionActive)
        XCTAssertEqual(
            fixture.controller.niriLayoutHandler.scrollAnimationByDisplay[fixture.monitor.displayId],
            fixture.ws1
        )
        focusOperationCount = 0
        livenessClock.time = 2

        fixture.controller.niriLayoutHandler.tickScrollAnimation(
            targetTime: 2,
            displayId: fixture.monitor.displayId
        )

        XCTAssertEqual(
            manager.niriViewportState(for: fixture.ws1).viewOffset,
            expectedOffset
        )
        XCTAssertEqual(handler.tapInputs.gesturePhase, .idle)
        XCTAssertFalse(handler.isTrackpadSwipeSessionActive)
        XCTAssertFalse(
            scrollVerdict(
                fixture,
                momentumPhase: 0,
                phase: CGScrollPhase.changed.rawValue
            )
        )
        XCTAssertEqual(focusOperationCount, 0)
        XCTAssertNil(fixture.controller.intentLedger.activeManagedRequest)
        XCTAssertFalse(driver.hasMotion(in: fixture.ws1))
        XCTAssertNil(
            fixture.controller.niriLayoutHandler.scrollAnimationByDisplay[fixture.monitor.displayId]
        )
        XCTAssertNil(
            fixture.controller.layoutRefreshController.layoutState.displayLinksByDisplay[fixture.monitor.displayId]
        )
    }

    func testDisplayLinkCreationFailureSettlesGestureWithoutFocus() throws {
        var focusOperationCount = 0
        let fixture = try makeFixture(
            scrollGestureEnabled: true,
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in focusOperationCount += 1 },
                focusSpecificWindow: { _, _, _ in focusOperationCount += 1 },
                raiseWindow: { _ in focusOperationCount += 1 }
            )
        )
        try addColumnGestureWindows(to: fixture)
        let manager = fixture.controller.workspaceManager
        let handler = fixture.controller.mouseEventHandler
        let semanticOffset = manager.niriViewportState(for: fixture.ws1).viewOffset
        fixture.controller.layoutRefreshController.displayLinkActivationForTests = nil
        fixture.controller.layoutRefreshController.displayLinkCreationAllowedForTests = { _ in false }
        focusOperationCount = 0

        sendFrame(fixture, phase: .began, fingers: 3, x: 0.8, y: 0.5, at: 100)
        sendFrame(fixture, phase: .changed, fingers: 3, x: 0.74, y: 0.5, at: 100.01)

        XCTAssertEqual(handler.tapInputs.gesturePhase, .idle)
        XCTAssertFalse(handler.isTrackpadSwipeSessionActive)
        XCTAssertFalse(manager.animationDriver.hasMotion(in: fixture.ws1))
        XCTAssertFalse(fixture.controller.niriLayoutHandler.hasScrollAnimation(for: fixture.ws1))
        XCTAssertNotEqual(manager.niriViewportState(for: fixture.ws1).viewOffset, semanticOffset)
        XCTAssertEqual(focusOperationCount, 0)
        XCTAssertNil(fixture.controller.intentLedger.activeManagedRequest)
        XCTAssertTrue(handler.state.suppressGestureStartUntilAllTouchesLift)

        sendFrame(fixture, phase: .changed, fingers: 3, x: 0.7, y: 0.5, at: 100.02)
        XCTAssertEqual(handler.tapInputs.gesturePhase, .idle)
        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: 100.03)
    }

    func testInactiveWorkspaceAbortSettlesGestureWithoutFocus() throws {
        var focusOperationCount = 0
        let fixture = try makeFixture(
            scrollGestureEnabled: true,
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in focusOperationCount += 1 },
                focusSpecificWindow: { _, _, _ in focusOperationCount += 1 },
                raiseWindow: { _ in focusOperationCount += 1 }
            )
        )
        try addColumnGestureWindows(to: fixture)
        _ = beginCommittedColumnGesture(fixture)
        let manager = fixture.controller.workspaceManager
        let handler = fixture.controller.mouseEventHandler
        let semanticOffset = manager.niriViewportState(for: fixture.ws1).viewOffset
        let expectedOffset = try XCTUnwrap(
            manager.animationDriver.liveViewOffset(in: fixture.ws1, semanticOffset: semanticOffset)
        )
        focusOperationCount = 0

        fixture.controller.workspaceNavigationHandler.switchWorkspaceRelative(isNext: true)

        XCTAssertEqual(activeWorkspace(fixture), fixture.ws2)
        XCTAssertEqual(
            manager.niriViewportState(for: fixture.ws1).viewOffset,
            expectedOffset
        )
        XCTAssertEqual(handler.tapInputs.gesturePhase, .idle)
        XCTAssertFalse(manager.animationDriver.hasMotion(in: fixture.ws1))
        XCTAssertFalse(fixture.controller.niriLayoutHandler.hasScrollAnimation(for: fixture.ws1))
        XCTAssertEqual(focusOperationCount, 0)
        XCTAssertNil(fixture.controller.intentLedger.activeManagedRequest)
    }

    func testMonitorLossSettlesGestureWithoutFocus() throws {
        var focusOperationCount = 0
        let fixture = try makeFixture(
            scrollGestureEnabled: true,
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in focusOperationCount += 1 },
                focusSpecificWindow: { _, _, _ in focusOperationCount += 1 },
                raiseWindow: { _ in focusOperationCount += 1 }
            )
        )
        try addColumnGestureWindows(to: fixture)
        let manager = fixture.controller.workspaceManager
        let semanticOffset = manager.niriViewportState(for: fixture.ws1).viewOffset
        _ = beginCommittedColumnGesture(fixture)
        let expectedOffset = try XCTUnwrap(
            manager.animationDriver.liveViewOffset(in: fixture.ws1, semanticOffset: semanticOffset)
        )
        focusOperationCount = 0

        fixture.controller.layoutRefreshController.cleanupForMonitorDisconnect(
            displayId: fixture.monitor.displayId,
            migrateAnimations: false
        )

        XCTAssertEqual(manager.niriViewportState(for: fixture.ws1).viewOffset, expectedOffset)
        XCTAssertEqual(fixture.controller.mouseEventHandler.tapInputs.gesturePhase, .idle)
        XCTAssertFalse(manager.animationDriver.hasMotion(in: fixture.ws1))
        XCTAssertFalse(fixture.controller.niriLayoutHandler.hasScrollAnimation(for: fixture.ws1))
        XCTAssertEqual(focusOperationCount, 0)
        XCTAssertNil(fixture.controller.intentLedger.activeManagedRequest)
    }

    func testResetSettlesGestureWithoutStartingPostResetRefresh() throws {
        var focusOperationCount = 0
        let fixture = try makeFixture(
            scrollGestureEnabled: true,
            windowFocusOperations: WindowFocusOperations(
                activateApp: { _ in focusOperationCount += 1 },
                focusSpecificWindow: { _, _, _ in focusOperationCount += 1 },
                raiseWindow: { _ in focusOperationCount += 1 }
            )
        )
        try addColumnGestureWindows(to: fixture)
        let manager = fixture.controller.workspaceManager
        let semanticOffset = manager.niriViewportState(for: fixture.ws1).viewOffset
        _ = beginCommittedColumnGesture(fixture)
        let expectedOffset = try XCTUnwrap(
            manager.animationDriver.liveViewOffset(in: fixture.ws1, semanticOffset: semanticOffset)
        )
        focusOperationCount = 0
        fixture.controller.hasStartedServices = false

        fixture.controller.layoutRefreshController.resetState()

        XCTAssertEqual(manager.niriViewportState(for: fixture.ws1).viewOffset, expectedOffset)
        XCTAssertEqual(fixture.controller.mouseEventHandler.tapInputs.gesturePhase, .idle)
        XCTAssertFalse(manager.animationDriver.hasMotion(in: fixture.ws1))
        XCTAssertFalse(fixture.controller.niriLayoutHandler.hasScrollAnimation(for: fixture.ws1))
        XCTAssertNil(fixture.controller.layoutRefreshController.layoutState.pendingRefresh)
        XCTAssertNil(fixture.controller.layoutRefreshController.layoutState.activeRefreshTask)
        XCTAssertEqual(focusOperationCount, 0)
        XCTAssertNil(fixture.controller.intentLedger.activeManagedRequest)
    }

    func testWorkspaceMonitorMoveSettlesGestureBeforeStateMutation() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        let target = try configureSecondMonitor(fixture)
        try addColumnGestureWindows(to: fixture)
        let manager = fixture.controller.workspaceManager
        let semanticOffset = manager.niriViewportState(for: fixture.ws1).viewOffset
        _ = beginCommittedColumnGesture(fixture)
        let expectedOffset = try XCTUnwrap(
            manager.animationDriver.liveViewOffset(in: fixture.ws1, semanticOffset: semanticOffset)
        )

        let outcome = fixture.controller.workspaceNavigationHandler.moveWorkspaceToMonitor(
            fixture.ws1,
            direction: .right,
            force: true
        )

        XCTAssertNotNil(outcome)
        XCTAssertEqual(manager.monitorForWorkspace(fixture.ws1)?.id, target.monitor.id)
        XCTAssertEqual(manager.niriViewportState(for: fixture.ws1).viewOffset, expectedOffset)
        XCTAssertEqual(fixture.controller.mouseEventHandler.tapInputs.gesturePhase, .idle)
        XCTAssertFalse(manager.animationDriver.hasMotion(in: fixture.ws1))
        XCTAssertFalse(fixture.controller.niriLayoutHandler.hasScrollAnimation(for: fixture.ws1))
    }

    func testRuntimeMonitorOverrideClearSettlesGestureBeforeMotionRemoval() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        let target = try configureSecondMonitor(fixture)
        try addColumnGestureWindows(to: fixture)
        XCTAssertNotNil(fixture.controller.workspaceNavigationHandler.moveWorkspaceToMonitor(
            fixture.ws1,
            direction: .right,
            force: true
        ))
        let manager = fixture.controller.workspaceManager
        let semanticOffset = manager.niriViewportState(for: fixture.ws1).viewOffset
        _ = beginCommittedColumnGesture(
            fixture,
            location: CGPoint(x: target.monitor.frame.midX, y: target.monitor.frame.midY)
        )
        let expectedOffset = try XCTUnwrap(
            manager.animationDriver.liveViewOffset(in: fixture.ws1, semanticOffset: semanticOffset)
        )

        fixture.controller.updateWorkspaceConfig()

        XCTAssertEqual(manager.monitorForWorkspace(fixture.ws1)?.id, fixture.monitor.id)
        XCTAssertEqual(manager.niriViewportState(for: fixture.ws1).viewOffset, expectedOffset)
        XCTAssertEqual(fixture.controller.mouseEventHandler.tapInputs.gesturePhase, .idle)
        XCTAssertFalse(manager.animationDriver.hasMotion(in: fixture.ws1))
        XCTAssertFalse(fixture.controller.niriLayoutHandler.hasScrollAnimation(for: fixture.ws1))
    }

    func testViewportForgetSettlesGestureBeforeRemovingViewportState() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        try addColumnGestureWindows(to: fixture)
        let manager = fixture.controller.workspaceManager
        manager.updateNiriViewportState(ViewportState(), for: fixture.ws1)
        _ = beginCommittedColumnGesture(fixture)

        XCTAssertNotNil(manager.reconcileSnapshot().viewports[fixture.ws1])

        manager.recordReconcileEvent(
            .viewportForgotten(workspaceIds: [fixture.ws1], source: .workspaceManager)
        )

        XCTAssertNil(manager.reconcileSnapshot().viewports[fixture.ws1])
        XCTAssertEqual(fixture.controller.mouseEventHandler.tapInputs.gesturePhase, .idle)
        XCTAssertFalse(manager.animationDriver.hasMotion(in: fixture.ws1))
        XCTAssertFalse(fixture.controller.niriLayoutHandler.hasScrollAnimation(for: fixture.ws1))
    }

    func testExpiredGestureDoesNotReleaseNewerOrDifferentSession() throws {
        let fixture = try makeFixture(
            scrollGestureEnabled: true
        )
        try addColumnGestureWindows(to: fixture)
        _ = beginCommittedColumnGesture(fixture)
        let handler = fixture.controller.mouseEventHandler
        let driver = fixture.controller.workspaceManager.animationDriver
        let expiredSessionID = try XCTUnwrap(driver.gestureSessionID(in: fixture.ws1))
        let newerSessionID = try XCTUnwrap(
            driver.beginGesture(in: fixture.ws1, isTrackpad: true, timestamp: 101)
        )
        handler.applyTrackpadViewportScrollDelta(
            1,
            engine: try XCTUnwrap(fixture.controller.niriEngine),
            wsId: fixture.ws1,
            monitor: fixture.monitor,
            orientation: .horizontal,
            timestamp: 101
        )
        XCTAssertNotEqual(expiredSessionID, newerSessionID)

        handler.handleExpiredViewportGesture(
            in: fixture.ws2,
            sessionID: newerSessionID
        )
        XCTAssertFalse(handler.terminateViewportGesture(
            in: fixture.ws1,
            sessionID: expiredSessionID,
            disposition: .settleLiveOffset
        ))

        XCTAssertEqual(handler.tapInputs.gesturePhase, .committed)
        XCTAssertTrue(handler.isTrackpadSwipeSessionActive)
        XCTAssertEqual(handler.state.viewportGestureSessionID, newerSessionID)
        XCTAssertTrue(driver.hasGesture(in: fixture.ws1))
        fixture.controller.niriLayoutHandler.cancelActiveAnimations(for: fixture.ws1)
        handler.handleAppVisibilityChanged()
    }

    func testOffAxisRejectionLatchesUntilFullLift() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        var time: TimeInterval = 100
        sendFrame(fixture, phase: .began, fingers: 3, x: 0.5, y: 0.2, at: time)
        time += 0.01
        sendFrame(fixture, phase: .changed, fingers: 3, x: 0.5, y: 0.26, at: time)
        XCTAssertEqual(fixture.controller.mouseEventHandler.tapInputs.gesturePhase, .idle)
        XCTAssertTrue(fixture.controller.mouseEventHandler.state.suppressGestureStartUntilAllTouchesLift)
        XCTAssertFalse(scrollVerdict(fixture, momentumPhase: 0, phase: CGScrollPhase.changed.rawValue))
        for step in 1 ... 8 {
            time += 0.01
            sendFrame(fixture, phase: .changed, fingers: 3, x: 0.5 + 0.08 * CGFloat(step), y: 0.26, at: time)
        }
        XCTAssertFalse(fixture.controller.mouseEventHandler.isViewportGestureActive)
        time += 0.01
        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time)
        XCTAssertFalse(fixture.controller.mouseEventHandler.state.suppressGestureStartUntilAllTouchesLift)
        time += 0.05
        sendFrame(fixture, phase: .began, fingers: 3, x: 0.2, y: 0.5, at: time)
        time += 0.01
        sendFrame(fixture, phase: .changed, fingers: 3, x: 0.26, y: 0.5, at: time)
        XCTAssertTrue(fixture.controller.mouseEventHandler.isViewportGestureActive)
        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time + 0.01)
    }

    func testOwnedTailSkipsIntakeWhileExternalAndUnidentifiedScrollRemainIndependent() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        let controller = fixture.controller
        controller.eventIntake.open(sink: controller.eventInterpreter)
        controller.eventIntake.beginPerformanceCapture()
        defer { controller.eventIntake.close() }
        sendFrame(fixture, phase: .began, fingers: 3, x: 0.5, y: 0.2, at: 100)
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: 100.01)
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        XCTAssertEqual(controller.eventIntake.performanceSnapshot()?.acceptedEvents, 0)
        XCTAssertFalse(scrollVerdict(fixture, momentumPhase: 0, phase: 0, senderId: nil))
        XCTAssertFalse(scrollVerdict(fixture, momentumPhase: 0, phase: 0, senderId: 0x999))
        XCTAssertFalse(scrollVerdict(fixture, momentumPhase: 0, phase: 0, isContinuous: false))
        XCTAssertEqual(controller.eventIntake.performanceSnapshot()?.acceptedEvents, 3)
    }

    func testFreshTwoFingerContactRetiresCompletedTail() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        try addColumnGestureWindows(to: fixture)
        let time = beginCommittedColumnGesture(fixture)
        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time + 0.01)
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        sendFrame(fixture, phase: .began, fingers: 2, x: 0.5, y: 0.5, at: time + 1)
        XCTAssertFalse(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
    }

    func testColumnFullReleaseAndPartialLiftRetainPhaseLessTail() throws {
        for partialLift in [false, true] {
            let fixture = try makeFixture(scrollGestureEnabled: true)
            try addColumnGestureWindows(to: fixture)
            let time = beginCommittedColumnGesture(fixture)
            sendFrame(
                fixture,
                phase: partialLift ? .changed : .ended,
                fingers: partialLift ? 2 : 0,
                x: 0.68,
                y: 0.5,
                at: time + 0.01
            )
            XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
            if partialLift {
                sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time + 0.02)
                XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
            }
        }
    }

    func testRejectedGestureDoesNotRetainPhaseLessTail() throws {
        for changeFingerCount in [false, true] {
            let fixture = try makeFixture(scrollGestureEnabled: true)
            sendFrame(fixture, phase: .began, fingers: 3, x: 0.5, y: 0.2, at: 100)
            sendFrame(
                fixture,
                phase: .changed,
                fingers: changeFingerCount ? 2 : 3,
                x: 0.5,
                y: 0.3,
                at: 100.01
            )
            XCTAssertEqual(fixture.controller.mouseEventHandler.tapInputs.gesturePhase, .idle)
            sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: 100.02)
            XCTAssertFalse(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        }
    }

    func testRetainedSourcesRemainIndependentAcrossCancellationAndVisibilityReset() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        let handler = fixture.controller.mouseEventHandler
        for slot in 0 ..< 2 {
            let sender = UInt64(0x637 + slot)
            sendFrame(
                fixture,
                phase: .began,
                fingers: 3,
                x: 0.5,
                y: 0.2,
                at: Double(100 + slot),
                senderId: sender,
                slot: slot
            )
            sendFrame(
                fixture,
                phase: .cancelled,
                fingers: 0,
                x: 0,
                y: 0,
                at: Double(100 + slot) + 0.01,
                senderId: sender,
                slot: slot
            )
        }
        handler.handleAppVisibilityChanged()
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0, senderId: 0x637))
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0, senderId: 0x638))
        sendFrame(fixture, phase: .began, fingers: 2, x: 0.5, y: 0.5, at: 102)
        XCTAssertFalse(scrollVerdict(fixture, momentumPhase: 0, phase: 0, senderId: 0x637))
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0, senderId: 0x638))
        handler.resetForMultitouchSourceReplacement()
        XCTAssertFalse(scrollVerdict(fixture, momentumPhase: 0, phase: 0, senderId: 0x638))
    }

    func testNewContactFactsPreventOldTerminalFromReacquiringTail() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        let handler = fixture.controller.mouseEventHandler
        sendFrame(fixture, phase: .began, fingers: 3, x: 0.5, y: 0.2, at: 100)
        let oldContact = try XCTUnwrap(handler.state.lockedGestureContext?.contactSession)
        var latest = handler.state.contactSessions
        latest.sessions[0] += 1
        handler.updateContactSessions(latest)
        handler.receiveTapGestureEvent(.init(
            location: CGPoint(x: 800, y: 450),
            phaseRawValue: NSEvent.Phase.ended.rawValue,
            timestamp: 100.01,
            touches: [],
            contactSession: oldContact
        ))
        XCTAssertFalse(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        XCTAssertTrue(handler.state.consumedTrackpadSessions.isEmpty)
    }

    func testScrollTapDrainsQueuedFirstGestureAndFreshTwoFingerStart() async throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        let harness = try await installRecoveringMultitouchSource(fixture)
        defer {
            fixture.controller.mouseEventHandler.cleanup()
            await harness.sleeper.resumeAll()
        }
        harness.backend.emitFrame(
            registryId: 303,
            touches: Array(repeating: (x: 0.5, y: 0.2), count: 3),
            timestamp: 100
        )
        XCTAssertEqual(fixture.controller.mouseEventHandler.tapInputs.gesturePhase, .idle)
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        harness.backend.emitFrame(registryId: 303, touches: [], timestamp: 100.01)
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        harness.backend.emitFrame(
            registryId: 303,
            touches: Array(repeating: (x: 0.5, y: 0.5), count: 2),
            timestamp: 100.02
        )
        XCTAssertFalse(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        await drainMultitouchTasks()
    }

    func testNonOwnerFreshContactRetiresItsOldTailThroughSynchronousDrain() async throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        let harness = try await installRecoveringMultitouchSource(fixture, includeSecondDevice: true)
        defer {
            fixture.controller.mouseEventHandler.cleanup()
            await harness.sleeper.resumeAll()
        }
        harness.backend.emitFrame(
            registryId: 303,
            touches: Array(repeating: (x: 0.5, y: 0.2), count: 3),
            timestamp: 100
        )
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        harness.backend.emitFrame(registryId: 303, touches: [], timestamp: 100.01)
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        harness.backend.emitFrame(
            registryId: 304,
            touches: Array(repeating: (x: 0.5, y: 0.2), count: 3),
            timestamp: 100.02
        )
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0, senderId: 0x638))
        harness.backend.emitFrame(
            registryId: 303,
            touches: Array(repeating: (x: 0.5, y: 0.5), count: 2),
            timestamp: 100.03
        )
        XCTAssertFalse(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0, senderId: 0x638))
        XCTAssertEqual(fixture.controller.mouseEventHandler.state.lockedGestureContext?.contactSession?.senderId, 0x638)
        await drainMultitouchTasks()
    }

    func testSyntheticRestartPreservesConsumptionAcrossTimestampGaps() async throws {
        for gap in [0.01, 0.2, 20.0] {
            let fixture = try makeFixture(scrollGestureEnabled: true)
            let harness = try await installRecoveringMultitouchSource(fixture)
            let contacts = Array(repeating: (x: Float(0.5), y: Float(0.2)), count: 3)
            harness.backend.emitFrame(registryId: 303, touches: contacts, timestamp: 100)
            XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
            harness.backend.emitFrame(registryId: 303, touches: contacts, timestamp: 100 + gap)
            XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
            harness.backend.emitFrame(registryId: 303, touches: [], timestamp: 100 + gap + 0.01)
            XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
            await cleanupRecoveringMultitouchSource(fixture, harness: harness)
        }
    }

    private func driveCommittedPartialLift(_ fixture: Fixture) -> TimeInterval {
        var time: TimeInterval = 100
        sendFrame(fixture, phase: .began, fingers: 3, x: 0.2, y: 0.5, at: time)
        time += 0.01
        sendFrame(fixture, phase: .changed, fingers: 3, x: 0.24, y: 0.5, at: time)
        for _ in 0 ..< 12 {
            time += 0.01
            sendFrame(fixture, phase: .changed, fingers: 3, x: 0.24, y: 0.5, at: time)
        }
        time += 0.01
        sendFrame(fixture, phase: .changed, fingers: 2, x: 0.24, y: 0.5, at: time)
        return time
    }

    private func scrollVerdict(
        _ fixture: Fixture,
        momentumPhase: UInt32,
        phase: UInt32,
        senderId: UInt64? = 0x637,
        isContinuous: Bool = true
    ) -> Bool {
        fixture.controller.mouseEventHandler.receiveTapScrollWheel(MouseScrollIntake(
            location: CGPoint(x: 800, y: 450),
            deltaX: 0,
            deltaY: 8,
            momentumPhase: momentumPhase,
            phase: phase,
            modifiersRawValue: 0,
            isContinuous: isContinuous,
            senderId: senderId
        ))
    }

    func testScrollTraceExplainsSuppressionAndReleasedContactOwnership() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        let recorder = TrackpadScrollTrace.shared
        recorder.beginCapture()
        defer {
            recorder.endCapture()
            recorder.releaseStorage()
        }

        sendFrame(fixture, phase: .began, fingers: 3, x: 0.5, y: 0.5, at: 100)
        try assertTracedScroll(fixture, phase: CGScrollPhase.changed.rawValue, decision: .activeGesture)
        try assertTracedScroll(fixture, decision: .ownedSession)
        sendFrame(fixture, phase: .changed, fingers: 3, x: 0.54, y: 0.5, at: 100.01)
        sendFrame(fixture, phase: .changed, fingers: 2, x: 0.54, y: 0.5, at: 100.02)
        try assertTracedScroll(fixture, phase: CGScrollPhase.changed.rawValue, decision: .liftLatch)

        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: 100.03)
        let released = try assertTracedScroll(fixture, decision: .ownedSession)
        XCTAssertTrue(released.contains("retained=1:0:1:1591 retainedCurrent=1"))
        try assertTracedScroll(fixture, phase: CGScrollPhase.ended.rawValue, decision: .terminalTail)
        try assertTracedScroll(fixture, phase: CGScrollPhase.cancelled.rawValue, decision: .terminalTail)
        try assertTracedScroll(fixture, momentumPhase: 2, decision: .momentumTail)

        let freshPhase = try assertTracedScroll(
            fixture, phase: CGScrollPhase.began.rawValue, decision: .freshPhase
        )
        let states = freshPhase.components(separatedBy: " after={")
        XCTAssertEqual(states.count, 2)
        XCTAssertTrue(states.first?.contains("suppressMomentum=true") == true)
        XCTAssertTrue(states.last?.contains("suppressMomentum=false") == true)
        try assertTracedScroll(fixture, phase: CGScrollPhase.changed.rawValue, decision: .trackpadUnclaimed)
        try assertTracedScroll(fixture, senderId: nil, decision: .modifierMismatch)
        try assertTracedScroll(fixture, senderId: 0x638, decision: .modifierMismatch)

        sendFrame(fixture, phase: .began, fingers: 2, x: 0.5, y: 0.5, at: 101)
        let freshContact = try assertTracedScroll(fixture, decision: .modifierMismatch)
        XCTAssertTrue(freshContact.contains("retained=none retainedCurrent=none"))
        let trace = recorder.dump()
        let retained = try XCTUnwrap(trace.range(of: "ownership action=retain contact=1:0:1:1591"))
        let releasedGesture = try XCTUnwrap(trace.range(of: "gesture timestamp=100.03"))
        let retired = try XCTUnwrap(trace.range(
            of: "ownership action=retire contact=1:0:1:1591 generation=1 currentSession=2"
        ))
        let freshGesture = try XCTUnwrap(trace.range(of: "gesture timestamp=101.0"))
        XCTAssertLessThan(retained.lowerBound, releasedGesture.lowerBound)
        XCTAssertLessThan(releasedGesture.lowerBound, retired.lowerBound)
        XCTAssertLessThan(retired.lowerBound, freshGesture.lowerBound)
    }

    func testFreshScrollThatArmsAGestureReleasesTheEarlierGesturesMomentumLatch() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        let controller = fixture.controller
        let handler = controller.mouseEventHandler
        let recorder = TrackpadScrollTrace.shared
        recorder.beginCapture()
        defer {
            recorder.endCapture()
            recorder.releaseStorage()
        }

        let time = driveCommittedPartialLift(fixture)
        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time + 0.01)
        XCTAssertTrue(handler.tapInputs.suppressTrackpadMomentumScroll)

        sendFrame(fixture, phase: .began, fingers: 3, x: 0.5, y: 0.5, at: 102)
        XCTAssertEqual(handler.tapInputs.gesturePhase, .armed)
        try assertTracedScroll(fixture, phase: CGScrollPhase.began.rawValue, decision: .activeGesture)
        XCTAssertFalse(handler.tapInputs.suppressTrackpadMomentumScroll)

        sendFrame(fixture, phase: .changed, fingers: 3, x: 0.5, y: 0.6, at: 102.01)
        XCTAssertEqual(handler.tapInputs.gesturePhase, .idle)
        try assertTracedScroll(fixture, phase: CGScrollPhase.changed.rawValue, decision: .trackpadUnclaimed)
        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: 102.02)
        try assertTracedScroll(fixture, momentumPhase: 2, decision: .trackpadUnclaimed)
    }

    func testScrollTraceReportsWheelBindingAndInputSuppressionReturns() throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        let recorder = TrackpadScrollTrace.shared
        recorder.beginCapture()
        defer {
            recorder.endCapture()
            recorder.releaseStorage()
        }
        let requiredModifiers = fixture.controller.settings.gestures.scrollModifierKey.cgEventFlag.rawValue
        try assertTracedScroll(
            fixture, modifiersRawValue: requiredModifiers, isContinuous: false, decision: .wheelBinding
        )
        try assertTracedScroll(
            fixture, modifiersRawValue: requiredModifiers ^ CGEventFlags.maskShift.rawValue,
            isContinuous: false, decision: .modifierMismatch
        )
        fixture.controller.isLockScreenActive = true
        try assertTracedScroll(fixture, phase: CGScrollPhase.changed.rawValue, decision: .inputSuppressed)
        sendFrame(fixture, phase: .began, fingers: 3, x: 0.5, y: 0.2, at: 100)
        let gesture = try XCTUnwrap(recorder.dump().split(separator: "\n").last)
        XCTAssertTrue(gesture.contains("gesture timestamp=100.0"))
        XCTAssertTrue(gesture.contains("processed=false"))
    }

    @discardableResult
    private func assertTracedScroll(
        _ fixture: Fixture,
        momentumPhase: UInt32 = 0,
        phase: UInt32 = 0,
        senderId: UInt64? = 0x637,
        modifiersRawValue: UInt64 = 0,
        isContinuous: Bool = true,
        decision: MouseEventHandler.ScrollDecision,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws -> String {
        let suppressed = fixture.controller.mouseEventHandler.receiveTapScrollWheel(MouseScrollIntake(
            location: CGPoint(x: 800, y: 450), deltaX: 0, deltaY: 8,
            momentumPhase: momentumPhase, phase: phase, modifiersRawValue: modifiersRawValue,
            isContinuous: isContinuous, senderId: senderId
        ))
        XCTAssertEqual(suppressed, decision.suppresses, file: file, line: line)
        let record = try XCTUnwrap(
            TrackpadScrollTrace.shared.dump().split(separator: "\n").last,
            file: file, line: line
        )
        XCTAssertTrue(record.contains(" scroll "), file: file, line: line)
        XCTAssertTrue(
            record.contains("suppressed=\(suppressed) reason=\(decision.rawValue)"),
            file: file, line: line
        )
        return String(record)
    }

    func testCommittedPartialLiftLatchesAndBlocksChainedGesture() throws {
        let fixture = try makeFixture(
            scrollGestureEnabled: true,
            columnFingers: .three
        )
        var time = driveCommittedPartialLift(fixture)

        let handler = fixture.controller.mouseEventHandler
        XCTAssertEqual(handler.tapInputs.gesturePhase, .idle)
        XCTAssertTrue(handler.state.suppressGestureStartUntilAllTouchesLift)
        XCTAssertTrue(handler.tapInputs.consumeTrackpadScrollUntilAllTouchesLift)
        XCTAssertTrue(handler.tapInputs.suppressTrackpadMomentumScroll)
        XCTAssertEqual(activeWorkspace(fixture), fixture.ws1)

        for step in 1 ... 6 {
            time += 0.01
            sendFrame(fixture, phase: .changed, fingers: 3, x: 0.5 + 0.03 * CGFloat(step), y: 0.24, at: time)
        }
        XCTAssertEqual(handler.tapInputs.gesturePhase, .idle)

        time += 0.01
        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time)
        XCTAssertFalse(handler.state.suppressGestureStartUntilAllTouchesLift)
        XCTAssertFalse(handler.tapInputs.consumeTrackpadScrollUntilAllTouchesLift)
    }

    func testCommittedPartialLiftConsumesScrollAndMomentumTail() throws {
        let fixture = try makeFixture(
            scrollGestureEnabled: true,
            columnFingers: .three
        )
        var time = driveCommittedPartialLift(fixture)
        let handler = fixture.controller.mouseEventHandler

        fixture.controller.isEnabled = false

        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: CGScrollPhase.changed.rawValue))
        XCTAssertTrue(handler.tapInputs.suppressTrackpadMomentumScroll)

        time += 0.01
        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time)
        XCTAssertFalse(handler.tapInputs.consumeTrackpadScrollUntilAllTouchesLift)

        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: CGScrollPhase.ended.rawValue))
        XCTAssertTrue(handler.tapInputs.suppressTrackpadMomentumScroll)
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 1, phase: 0))
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: CGScrollPhase.mayBegin.rawValue))
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 2, phase: 0))
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: CGScrollPhase.changed.rawValue))
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 3, phase: 0))
        XCTAssertTrue(handler.tapInputs.suppressTrackpadMomentumScroll)
        XCTAssertFalse(scrollVerdict(fixture, momentumPhase: 0, phase: CGScrollPhase.began.rawValue))
        XCTAssertFalse(handler.tapInputs.suppressTrackpadMomentumScroll)
        XCTAssertFalse(scrollVerdict(fixture, momentumPhase: 0, phase: CGScrollPhase.changed.rawValue))
    }

    func testCommandHandlerRelativeSwitchUsesInteractionMonitor() throws {
        let fixture = try makeFixture()
        let secondary = try configureSecondMonitor(fixture)
        let wsB1 = try XCTUnwrap(secondary.workspaceIds.first)
        let wsB2 = try XCTUnwrap(secondary.workspaceIds.last)
        let manager = fixture.controller.workspaceManager
        XCTAssertTrue(manager.setActiveWorkspace(fixture.ws1, on: fixture.monitor.id))
        XCTAssertTrue(manager.setActiveWorkspace(wsB1, on: secondary.monitor.id))

        XCTAssertEqual(
            fixture.controller.commandHandler.performCommand(.workspace(.next)),
            .executed
        )

        XCTAssertEqual(activeWorkspace(fixture), fixture.ws1)
        XCTAssertEqual(manager.activeWorkspaceOrFirst(on: secondary.monitor.id)?.id, wsB2)
        XCTAssertEqual(manager.interactionMonitorId, secondary.monitor.id)
    }

    func testColumnOnlyConfigDoesNotArmWithoutColumnContext() throws {
        let fixture = try makeFixture(
            scrollGestureEnabled: true,
            enableNiri: false
        )
        var time: TimeInterval = 100
        sendFrame(fixture, phase: .began, fingers: 3, x: 0.2, y: 0.5, at: time)
        for step in 1 ... 4 {
            time += 0.01
            sendFrame(fixture, phase: .changed, fingers: 3, x: 0.2 + 0.05 * CGFloat(step), y: 0.5, at: time)
        }
        XCTAssertEqual(fixture.controller.mouseEventHandler.tapInputs.gesturePhase, .idle)
        XCTAssertFalse(fixture.controller.mouseEventHandler.isTrackpadSwipeSessionActive)
        time += 0.01
        sendFrame(fixture, phase: .ended, fingers: 0, x: 0, y: 0, at: time)
    }

    func testColumnGestureRecoversThroughRawSourceReplacementWithoutRestart() async throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        let engine = try XCTUnwrap(fixture.controller.niriEngine)
        for index in 0 ..< 3 {
            let token = addManagedWindow(
                to: fixture.ws1,
                controller: fixture.controller,
                pid: pid_t(8_001 + index),
                windowId: 8_101 + index
            )
            _ = engine.addWindow(token: token, to: fixture.ws1, afterSelection: nil)
        }
        for column in engine.columns(in: fixture.ws1) {
            column.cachedWidth = 700
        }

        let harness = try await installRecoveringMultitouchSource(fixture)
        let firstGeneration = try XCTUnwrap(harness.source.diagnosticsSnapshot().activeGeneration)
        let location = CGPoint(x: 800, y: 450)
        sendRawFrame(
            harness.source,
            generation: firstGeneration,
            fingers: 3,
            x: 0.8,
            y: 0.5,
            at: 200,
            location: location
        )
        sendRawFrame(
            harness.source,
            generation: firstGeneration,
            fingers: 3,
            x: 0.74,
            y: 0.5,
            at: 200.01,
            location: location
        )
        XCTAssertTrue(fixture.controller.workspaceManager.animationDriver.hasGesture(in: fixture.ws1))
        fixture.controller.mouseEventHandler.state.suppressGestureStartUntilAllTouchesLift = true
        fixture.controller.mouseEventHandler.tapInputs.consumeTrackpadScrollUntilAllTouchesLift = true
        fixture.controller.mouseEventHandler.tapInputs.suppressTrackpadMomentumScroll = true

        harness.source.requestRevalidation(.wake)
        try await harness.sleeper.waitForScheduledSleep(of: harness.source)
        try await harness.sleeper.resumeNext()
        let recoveredGeneration = try XCTUnwrap(harness.source.diagnosticsSnapshot().activeGeneration)

        XCTAssertNotEqual(recoveredGeneration, firstGeneration)
        XCTAssertFalse(fixture.controller.workspaceManager.animationDriver.hasGesture(in: fixture.ws1))
        XCTAssertEqual(fixture.controller.mouseEventHandler.tapInputs.gesturePhase, .idle)
        XCTAssertFalse(fixture.controller.mouseEventHandler.state.suppressGestureStartUntilAllTouchesLift)
        XCTAssertFalse(fixture.controller.mouseEventHandler.tapInputs.consumeTrackpadScrollUntilAllTouchesLift)
        XCTAssertFalse(fixture.controller.mouseEventHandler.tapInputs.suppressTrackpadMomentumScroll)

        var timestamp = 201.0
        sendRawFrame(
            harness.source,
            generation: recoveredGeneration,
            fingers: 3,
            x: 0.8,
            y: 0.5,
            at: timestamp,
            location: location
        )
        for step in 1 ... 4 {
            timestamp += 0.01
            sendRawFrame(
                harness.source,
                generation: recoveredGeneration,
                fingers: 3,
                x: 0.8 - 0.03 * CGFloat(step),
                y: 0.5,
                at: timestamp,
                location: location
            )
        }
        XCTAssertTrue(fixture.controller.workspaceManager.animationDriver.hasGesture(in: fixture.ws1))
        timestamp += 0.01
        sendRawFrame(
            harness.source,
            generation: recoveredGeneration,
            fingers: 0,
            x: 0,
            y: 0,
            at: timestamp,
            location: location
        )

        XCTAssertFalse(fixture.controller.workspaceManager.animationDriver.hasGesture(in: fixture.ws1))
        XCTAssertEqual(activeWorkspace(fixture), fixture.ws1)
        await cleanupRecoveringMultitouchSource(fixture, harness: harness)
    }

    func testCancelledPhaseSettlesCommittedGestureWithoutFlick() async throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        let engine = try XCTUnwrap(fixture.controller.niriEngine)
        for index in 0 ..< 3 {
            let token = addManagedWindow(
                to: fixture.ws1,
                controller: fixture.controller,
                pid: pid_t(8_201 + index),
                windowId: 8_301 + index
            )
            _ = engine.addWindow(token: token, to: fixture.ws1, afterSelection: nil)
        }
        for column in engine.columns(in: fixture.ws1) {
            column.cachedWidth = 700
        }

        let harness = try await installRecoveringMultitouchSource(fixture)
        let generation = try XCTUnwrap(harness.source.diagnosticsSnapshot().activeGeneration)
        let location = CGPoint(x: 800, y: 450)
        sendRawFrame(harness.source, generation: generation, fingers: 3, x: 0.8, y: 0.5, at: 300, location: location)
        sendRawFrame(
            harness.source,
            generation: generation,
            fingers: 3,
            x: 0.74,
            y: 0.5,
            at: 300.01,
            location: location
        )
        XCTAssertTrue(fixture.controller.workspaceManager.animationDriver.hasGesture(in: fixture.ws1))

        fixture.controller.mouseEventHandler.receiveTapGestureEvent(
            MouseEventHandler.GestureEventSnapshot(
                location: location,
                phaseRawValue: NSEvent.Phase.cancelled.rawValue,
                timestamp: 300.02,
                touches: []
            )
        )

        XCTAssertFalse(fixture.controller.workspaceManager.animationDriver.hasGesture(in: fixture.ws1))
        XCTAssertEqual(fixture.controller.mouseEventHandler.tapInputs.gesturePhase, .idle)
        XCTAssertEqual(activeWorkspace(fixture), fixture.ws1)

        sendRawFrame(harness.source, generation: generation, fingers: 0, x: 0, y: 0, at: 300.5, location: location)
        sendRawFrame(harness.source, generation: generation, fingers: 3, x: 0.8, y: 0.5, at: 301, location: location)
        sendRawFrame(
            harness.source,
            generation: generation,
            fingers: 3,
            x: 0.74,
            y: 0.5,
            at: 301.01,
            location: location
        )
        XCTAssertTrue(fixture.controller.workspaceManager.animationDriver.hasGesture(in: fixture.ws1))
        await cleanupRecoveringMultitouchSource(fixture, harness: harness)
    }

    private func installRecoveringMultitouchSource(
        _ fixture: Fixture,
        includeSecondDevice: Bool = false,
        surfaceAspectRatio: CGFloat = 1
    ) async throws -> (
        source: MultitouchGestureSource,
        backend: FakeMultitouchBackend,
        sleeper: ManualMultitouchSleeper
    ) {
        let device = FakeMultitouchBackend.device(
            pointer: 0xC1,
            registryId: 303,
            senderId: Self.recoveringDeviceSenderId,
            surfaceAspectRatio: surfaceAspectRatio
        )
        let backend = FakeMultitouchBackend()
        let registeredDevices = includeSecondDevice
            ? [device, FakeMultitouchBackend.device(pointer: 0xC2, registryId: 304, senderId: 0x638)]
            : [device]
        backend.enumerations = [
            FakeMultitouchBackend.enumeration(registeredDevices),
            FakeMultitouchBackend.enumeration(registeredDevices)
        ]
        let sleeper = ManualMultitouchSleeper()
        let source = MultitouchGestureSource(
            operations: backend.operations(sleeper: sleeper),
            topologyMonitoringEnabled: false
        )
        addTeardownBlock { @MainActor in
            fixture.controller.mouseEventHandler.cleanup()
            await sleeper.resumeAll()
        }
        fixture.controller.mouseEventHandler.installMultitouchSource(source)
        try await sleeper.waitForScheduledSleep(of: source)
        XCTAssertEqual(sleeper.pendingCount, 1)
        try await sleeper.resumeNext()
        XCTAssertEqual(source.diagnosticsSnapshot().state, .running)
        return (source, backend, sleeper)
    }

    private func cleanupRecoveringMultitouchSource(
        _ fixture: Fixture,
        harness: (
            source: MultitouchGestureSource,
            backend: FakeMultitouchBackend,
            sleeper: ManualMultitouchSleeper
        )
    ) async {
        fixture.controller.mouseEventHandler.cleanup()
        await harness.sleeper.resumeAll()
    }

    func testCommittedVisibilityAbortRetainsPhaseLessTailUntilFreshContact() async throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        let harness = try await installRecoveringMultitouchSource(fixture)
        let controller = fixture.controller
        let handler = controller.mouseEventHandler
        defer {
            controller.eventIntake.close()
            handler.cleanup()
            await harness.sleeper.resumeAll()
        }
        harness.backend.emitFrame(
            registryId: 303,
            touches: Array(repeating: (x: Float(0.5), y: Float(0.5)), count: 3),
            timestamp: 100
        )
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        harness.backend.emitFrame(
            registryId: 303,
            touches: Array(repeating: (x: Float(0.54), y: Float(0.5)), count: 3),
            timestamp: 100.01
        )
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        XCTAssertEqual(handler.tapInputs.gesturePhase, .committed)
        XCTAssertTrue(handler.state.consumedTrackpadSessions.isEmpty)
        controller.eventIntake.open(sink: controller.eventInterpreter)
        controller.eventIntake.beginPerformanceCapture()

        handler.handleAppVisibilityChanged()

        XCTAssertEqual(handler.tapInputs.gesturePhase, .idle)
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        XCTAssertEqual(controller.eventIntake.performanceSnapshot()?.acceptedEvents, 0)
        harness.backend.emitFrame(registryId: 303, touches: [], timestamp: 100.02)
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        XCTAssertEqual(controller.eventIntake.performanceSnapshot()?.acceptedEvents, 0)
        harness.backend.emitFrame(
            registryId: 303,
            touches: Array(repeating: (x: Float(0.5), y: Float(0.5)), count: 2),
            timestamp: 100.03
        )
        XCTAssertFalse(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        XCTAssertEqual(controller.eventIntake.performanceSnapshot()?.acceptedEvents, 1)
    }

    func testViewportTerminationRetainsPhaseLessTailWithoutTerminalFrame() async throws {
        let fixture = try makeFixture(scrollGestureEnabled: true)
        try addColumnGestureWindows(to: fixture)
        let harness = try await installRecoveringMultitouchSource(fixture)
        let controller = fixture.controller
        let handler = controller.mouseEventHandler
        defer {
            controller.eventIntake.close()
            handler.cleanup()
            await harness.sleeper.resumeAll()
        }
        for step in 0 ... 4 {
            harness.backend.emitFrame(
                registryId: 303,
                touches: Array(repeating: (x: Float(0.8) - Float(step) * 0.03, y: Float(0.5)), count: 3),
                timestamp: 100 + Double(step) * 0.01
            )
            XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        }
        XCTAssertEqual(handler.tapInputs.gesturePhase, .committed)
        XCTAssertTrue(handler.state.consumedTrackpadSessions.isEmpty)
        let sessionID = try XCTUnwrap(controller.workspaceManager.animationDriver.gestureSessionID(in: fixture.ws1))
        XCTAssertEqual(handler.state.viewportGestureSessionID, sessionID)
        controller.eventIntake.open(sink: controller.eventInterpreter)
        controller.eventIntake.beginPerformanceCapture()

        XCTAssertTrue(handler.terminateViewportGesture(
            in: fixture.ws1,
            sessionID: sessionID,
            disposition: .settleLiveOffsetWithoutRelayout
        ))

        XCTAssertEqual(handler.tapInputs.gesturePhase, .idle)
        XCTAssertNil(handler.state.lockedGestureContext)
        XCTAssertTrue(scrollVerdict(fixture, momentumPhase: 0, phase: 0))
        XCTAssertEqual(controller.eventIntake.performanceSnapshot()?.acceptedEvents, 0)
    }

    private func sendRawFrame(
        _ source: MultitouchGestureSource,
        generation: UInt,
        fingers: Int,
        x: CGFloat,
        y: CGFloat,
        at timestamp: TimeInterval,
        location: CGPoint
    ) {
        source.handleRawFrame(
            MultitouchGestureSource.RawFrame(
                touches: (0 ..< fingers).map { _ in
                    MultitouchGestureSource.RawTouch(x: Float(x), y: Float(y))
                },
                timestamp: timestamp
            ),
            generation: generation,
            location: location
        )
    }
}
