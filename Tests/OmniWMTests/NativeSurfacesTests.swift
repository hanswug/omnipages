// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import XCTest

// What the app gets from `installNativeSurfaces`: it runs without OmniShell, and what OmniShell
// did quietly for the rest of the app has another owner.
@MainActor
final class NativeSurfacesTests: XCTestCase {
    func testTheAppReconcilesItsBarAndOpensItsPalette() {
        let controller = nativeController()
        controller.hasStartedServices = true

        controller.surfaceReconciler.reconcileNow()
        controller.openCommandPalette()
        XCTAssertEqual((controller.nativePalette as? NativePalette)?.isVisible, true)

        XCTAssertTrue(controller.settings.workspaceBar.enabled)
    }

    // OmniShell's bar followed light and dark by itself; the native one is told.
    func testTheBarHearsOfALightOrDarkChange() {
        let controller = InputControllerTestSupport.controller(for: self)
        let bar = RecordingBar()
        controller.installNativeSurfaces(bar: bar)

        controller.refreshEffectiveAppearance(dark: true)

        XCTAssertEqual(bar.appearanceUpdates, 1)
    }

    func testAChangedBarColourShowsAtOnceAndTheTextStaysReadable() throws {
        let controller = nativeController()
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        controller.workspaceManager.applySettings()
        let bar = try XCTUnwrap(controller.nativeBar as? NativeBar)
        bar.setup(controller: controller, settings: controller.settings)
        controller.hasStartedServices = true
        controller.settings.workspaceBar.enabled = true
        let light = SettingsColor(red: 0.95, green: 0.95, blue: 0.9, alpha: 1)

        controller.settings.workspaceBar.backgroundColor = light
        controller.settings.workspaceBar.textColor = nil
        controller.settings.workspaceBar.backgroundOpacity = 1
        controller.updateWorkspaceBarSettings()
        controller.surfaceReconciler.reconcileNow()

        let view = try XCTUnwrap(bar.contentView(on: monitor.id))
        let background = try XCTUnwrap(view.superview as? BarBackgroundView)
        XCTAssertEqual(
            background.fill, .color(NSColor(srgbRed: 0.95, green: 0.95, blue: 0.9, alpha: 1))
        )
        XCTAssertEqual(view.content?.textColor, SettingsColor(red: 0, green: 0, blue: 0, alpha: 1))
        XCTAssertNil(NativeBar.readableText(on: SettingsColor(red: 0.15, green: 0.15, blue: 0.15, alpha: 1)))
    }

    func testWindowTitlesAreWatchedWithoutAWidgetAskingForThem() {
        AppAXContextRegistry.setWindowTitleNotifications(false)
        addTeardownBlock { @MainActor in AppAXContextRegistry.setWindowTitleNotifications(false) }

        _ = nativeController()

        XCTAssertTrue(AppAXContextRegistry.windowTitleNotifications)
    }

    func testAMenuBarLeftHiddenByAnEarlierBuildIsHandedBack() {
        for handsBack in [
            { (controller: WMController) in controller.setWorkspaceBarEnabled(true) },
            { (controller: WMController) in controller.cleanupUIOnStop() }
        ] {
            let menuBar = FakeMenuBarAutohide()
            menuBar.preference = true
            let state = temporaryRuntimeState()
            state.menuBarHideHold = MenuBarHideHold(previous: false)
            let controller = InputControllerTestSupport.controller(for: self)
            controller.installNativeSurfaces(
                bar: offscreenBar(menuBarHold: MenuBarAutohideHold(system: menuBar.system, runtimeState: state))
            )

            handsBack(controller)

            XCTAssertEqual(menuBar.preference, false)
            XCTAssertNil(state.menuBarHideHold)
        }
    }

    func testTheBarHearsOfVisibleContainersWithoutAskingFirst() {
        let controller = nativeController()
        let bar = RecordingBar()
        controller.nativeBar = bar
        controller.hasStartedServices = true

        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        bar.applied = 0

        controller.noteVisibleContainersChanged()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertEqual(bar.applied, 1)
    }

    func testABarThatDrawsTheLayoutGetsLayoutTargets() {
        let controller = nativeController()
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        let bar = RecordingBar()
        controller.nativeBar = bar

        for wanted in [false, true] {
            bar.needsWindowLayout = wanted
            let surfaces = WorldView(controller: controller).barSurfaces()
            XCTAssertEqual(surfaces.map(\.snapshot.projection.layoutWindowTargets), [wanted])
        }
    }

    func testTheBarCanAskWhatItShowsBesideTheWorkspaces() throws {
        let controller = nativeController()
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        controller.workspaceManager.applySettings()
        controller.niriEngine = NiriLayoutEngine()
        controller.niriLayoutHandler.syncMonitorsToNiriEngine()

        let status = try XCTUnwrap(controller.barStatus(on: monitor))

        XCTAssertEqual(status.paddings, controller.paddingNames(on: monitor))
        XCTAssertEqual(status.visibleContainers, controller.visibleContainerCount(shownOn: monitor))
        XCTAssertEqual(status.newWindows, controller.newWindowRule(shownOn: monitor))
        XCTAssertNotNil(status.newWindows)
    }

    func testAClickOnTheBarsStatusButtonIsRecognisedWithoutAShellView() throws {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 100, height: 30), styleMask: .borderless,
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NativeStatusButton(frame: CGRect(x: 0, y: 0, width: 100, height: 30))
        let click = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: CGPoint(x: 10, y: 10), modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))

        XCTAssertTrue(BarStatusButton.contains(click, in: window))
    }

    // Settings behaves like macOS's own: it floats, on the workspace you're on, with the keyboard.
    func testSettingsOpensFloatingAndCenteredOnTheWorkspaceYouAreOn() throws {
        let fixture = try HostedSettingsWindowFixture()
        defer { fixture.close() }
        fixture.controller.installNativeSurfaces(bar: offscreenBar())
        fixture.controller.settings.centerFloatingWindow.newWindows = true
        XCTAssertNotNil(fixture.controller.workspaceManager.focusWorkspace(named: "2"))
        let settings = fixture.makeSettingsController()

        settings.show(settings: fixture.controller.settings, controller: fixture.controller)
        let window = try XCTUnwrap(settings.window)
        let entry = try XCTUnwrap(fixture.controller.workspaceManager.entry(for: WindowToken(ownWindow: window)))

        XCTAssertEqual(entry.workspaceId, fixture.second)
        XCTAssertEqual(entry.mode, .floating)
        let area = try XCTUnwrap(fixture.controller.area(for: fixture.second)?.workingFrame)
        let frame = try XCTUnwrap(entry.floatingState?.lastFrame)
        XCTAssertEqual(frame.midX, area.midX, accuracy: 1)
        XCTAssertEqual(frame.midY, area.midY, accuracy: 1)
    }

    func testSettingsOpenOnAnotherWorkspaceComesToYou() throws {
        for minimized in [false, true] {
            let fixture = try HostedSettingsWindowFixture()
            defer { fixture.close() }
            fixture.controller.installNativeSurfaces(bar: offscreenBar())
            let settings = fixture.makeSettingsController()
            settings.show(settings: fixture.controller.settings, controller: fixture.controller)
            let window = try XCTUnwrap(settings.window)
            let token = WindowToken(ownWindow: window)
            if minimized {
                window.miniaturize(nil)
                fixture.controller.workspaceManager.setWindowMinimized(true, token: token, source: .service)
            }
            XCTAssertTrue(fixture.controller.workspaceManager.setActiveWorkspace(
                fixture.second,
                on: fixture.monitor.id
            ))

            settings.show(settings: fixture.controller.settings, controller: fixture.controller)

            let entry = try XCTUnwrap(fixture.controller.workspaceManager.entry(for: token), "\(minimized)")
            XCTAssertEqual(entry.workspaceId, fixture.second, "minimized \(minimized)")
            XCTAssertEqual(fixture.controller.activeWorkspace()?.id, fixture.second, "minimized \(minimized)")
            XCTAssertFalse(window.isMiniaturized)
            XCTAssertFalse(entry.observedState.isMinimized, "minimized \(minimized)")
        }
    }

    private let monitor = Monitor(
        id: .init(displayId: 115_000), displayId: 115_000,
        frame: CGRect(x: 0, y: 0, width: 1600, height: 1000),
        visibleFrame: CGRect(x: 0, y: 0, width: 1600, height: 1000), hasNotch: false, name: "Native"
    )

    private func nativeController() -> WMController {
        let controller = InputControllerTestSupport.controller(for: self)
        var environment = CommandPaletteEnvironment()
        environment.presentCommandFailure = { XCTFail($0) }
        let palette = NativePalette(
            environment: environment,
            ownedWindowRegistry: OwnedWindowRegistry(surfaceCoordinator: SurfaceCoordinator())
        )
        palette.present = { _ in }
        controller.installNativeSurfaces(bar: offscreenBar(), palette: palette)
        return controller
    }

    // Tests run on a Mac in use: no panel of theirs goes on screen.
    private func offscreenBar(menuBarHold: MenuBarAutohideHold? = nil) -> NativeBar {
        let bar = NativeBar(menuBarHold: menuBarHold)
        bar.orderPanel = { _, _ in }
        addTeardownBlock { @MainActor in bar.cleanup() }
        return bar
    }

    private func temporaryRuntimeState() -> RuntimeStateStore {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return RuntimeStateStore(directory: directory, deferSaves: false)
    }
}

@MainActor
private final class RecordingBar: WorkspaceBarPresenting {
    var needsWindowLayout = false
    let needsMouseMoves = false
    var applied = 0
    var appearanceUpdates = 0

    func apply(_: [DesiredBarSurface]) {
        applied += 1
    }

    func setup(controller _: WMController, settings _: SettingsStore) {}
    func cleanup() {}
    func updateAppearance() {
        appearanceUpdates += 1
    }

    func refreshIcons() {}
    func refreshAutoHide() {}
    func handleAutoHideMouseMoved(at _: CGPoint) {}
    func isPointerRevealed(on _: Monitor.ID) -> Bool {
        false
    }

    func visibleBarFrames(on _: Monitor.ID) -> [CGRect] {
        []
    }

    func beginRename(workspaceId _: WorkspaceDescriptor.ID, monitorId _: Monitor.ID) -> Bool {
        false
    }
}

private final class NativeStatusButton: NSView, StatusMenuButtonProviding {
    func isStatusMenuButton(for _: NSEvent) -> Bool {
        true
    }
}

// The presenter between the views and the controller.
@MainActor
final class NativeBarTests: XCTestCase {
    func testWhatIsClickedReachesTheController() throws {
        let fixture = try makeBar()

        fixture.bar.barView(fixture.view, perform: .setVisibleContainers(3), from: fixture.view)
        XCTAssertEqual(fixture.controller.visibleContainerCount(shownOn: fixture.monitor), 3)

        fixture.bar.barView(fixture.view, perform: .setPlace(.first), from: fixture.view)
        fixture.bar.barView(fixture.view, perform: .setJoin(.tabbed), from: fixture.view)
        XCTAssertEqual(
            fixture.controller.newWindowRule(shownOn: fixture.monitor), NewWindowRule(place: .first, join: .tabbed)
        )

        let borders = fixture.controller.settings.borders.focusFeedback
        fixture.bar.barView(fixture.view, perform: .flip(.bordersEnabled), from: fixture.view)
        XCTAssertNotEqual(fixture.controller.settings.borders.focusFeedback, borders)
    }

    func testEveryMenuHasEntries() throws {
        let fixture = try makeBar()
        let workspace = try XCTUnwrap(fixture.view.content?.snapshot.items.first?.id)

        for target in [BarMenuTarget.mark, .workspace(workspace), .pageMap] {
            XCTAssertFalse(fixture.bar.menuItems(for: target, on: fixture.monitor.id).isEmpty, "\(target)")
        }
    }

    func testAnIconCanBeDroppedOnEveryWorkspaceOfTheBar() throws {
        let fixture = try makeBar()

        let geometry = fixture.bar.dropGeometry()

        XCTAssertEqual(geometry.workspaces.map(\.id), fixture.view.content?.snapshot.items.map(\.id))
        XCTAssertFalse(geometry.workspaces.contains { $0.hitFrame.isEmpty })
    }

    // Once the mouse is up nothing stays marked, however the drag ended.
    func testNoFrameStaysAfterADrag() throws {
        enum Ending: CaseIterable {
            case dropped, outside, cancelled, rebuiltDuring, rebuiltAfter
        }
        for ending in Ending.allCases {
            let fixture = try makeBar()
            let first = try XCTUnwrap(fixture.view.subviews.first)
            let geometry = fixture.bar.dropGeometry()
            let source = try XCTUnwrap(geometry.workspaces.first)
            let icon = try XCTUnwrap(source.icons.first, "\(ending)")
            let target = try XCTUnwrap(geometry.workspaces.last).hitFrame
            let start = CGPoint(x: icon.frame.midX, y: icon.frame.midY)
            var drop = CGPoint(x: target.midX, y: target.midY)
            fixture.bar.barView(fixture.view, drag: .began(source.id, icon.tokens[0]), at: start)
            fixture.bar.barView(fixture.view, drag: .moved, at: drop)
            XCTAssertFalse(fixture.view.dropHighlights.isEmpty, "\(ending)")

            switch ending {
            case .dropped,
                 .rebuiltAfter: break
            case .outside: drop.y -= 500
            case .cancelled: fixture.bar.cancelDrag()
            case .rebuiltDuring: redraw(fixture)
            }
            fixture.bar.barView(fixture.view, drag: .ended, at: drop)
            if ending == .rebuiltAfter { redraw(fixture) }

            let rebuilt = ending == .rebuiltDuring || ending == .rebuiltAfter
            if rebuilt { XCTAssertFalse(fixture.view.subviews.first === first, "\(ending)") }
            XCTAssertEqual(fixture.view.dropHighlights, [], "\(ending)")
            XCTAssertEqual(fixture.view.dragSources, [], "\(ending)")
            for case let pill as BarWorkspaceItemView in fixture.view.subviews {
                XCTAssertTrue(pill.dropHighlights.isEmpty && pill.dragSources.isEmpty, "\(ending)")
            }
        }
    }

    // As on today's bar: with auto-hide off, the reveal key changes nothing.
    func testTheRevealKeyOnlyMattersWithAutoHide() throws {
        let fixture = try makeBar()
        var shown = false
        fixture.bar.orderPanel = { _, visible in shown = visible }
        for autoHide in [false, true] {
            fixture.controller.settings.workspaceBar.autoHide = autoHide
            for held in [false, true] {
                fixture.controller.setWorkspaceBarRevealHeld(held)
                redraw(fixture)
                XCTAssertEqual(shown, !autoHide || held, "autoHide \(autoHide), held \(held)")
            }
        }
    }

    // The bar is rebuilt on every change, so a view that stayed would add up all day.
    func testARedrawLetsTheOldViewsGo() throws {
        let fixture = try makeBar()
        let old = NSHashTable<NSView>.weakObjects()
        // Views built outside a pool of our own would only be let go when the test ends, and
        // `allObjects` keeps what it returns, so it is only asked at the very end.
        autoreleasepool {
            redraw(fixture)
            fixture.view.subviews.forEach(old.add)
        }
        autoreleasepool { redraw(fixture) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))

        XCTAssertEqual(old.allObjects.count, 0)
    }

    // A change of labels, so the views really are built anew.
    private func redraw(_ fixture: Fixture) {
        fixture.controller.settings.workspaceBar.showLabels.toggle()
        fixture.controller.surfaceReconciler.noteWorldChanged()
        fixture.controller.surfaceReconciler.reconcileNow()
    }

    private struct Fixture {
        let controller: WMController
        let bar: NativeBar
        let view: BarContentView
        let monitor: Monitor
    }

    private func makeBar() throws -> Fixture {
        let controller = InputControllerTestSupport.controller(for: self)
        let bar = NativeBar(menuBarHold: nil)
        bar.orderPanel = { _, _ in }
        bar.showsDragGhost = false
        addTeardownBlock { @MainActor in bar.cleanup() }
        controller.installNativeSurfaces(bar: bar)
        let monitor = Monitor(
            id: .init(displayId: 116_000), displayId: 116_000,
            frame: CGRect(x: 0, y: 0, width: 1600, height: 1000),
            visibleFrame: CGRect(x: 0, y: 0, width: 1600, height: 1000), hasNotch: false, name: "Bar"
        )
        controller.settings.workspaces.configurations = ["1", "2"].map { name in
            WorkspaceConfiguration(name: name, monitorAssignment: .specificDisplay(OutputId(from: monitor)))
        }
        controller.workspaceManager.applyMonitorConfigurationChange([monitor])
        controller.workspaceManager.applySettings()
        controller.niriEngine = NiriLayoutEngine()
        controller.niriLayoutHandler.syncMonitorsToNiriEngine()
        _ = controller.workspaceManager.focusWorkspace(named: "1")
        let workspace = try XCTUnwrap(controller.workspaceManager.workspaceId(named: "1"))
        for windowId in [1, 2] {
            let pid = pid_t(716_000 + windowId)
            let token = controller.workspaceManager.addWindow(
                AXWindowRef(element: AXUIElementCreateApplication(pid), windowId: windowId),
                pid: pid, windowId: windowId, to: workspace
            )
            controller.workspaceManager.withEngineMutationScope(in: workspace) {
                _ = controller.niriEngine?.addWindow(token: token, to: workspace, afterSelection: nil)
            }
        }
        controller.settings.workspaceBar.enabled = true
        controller.hasStartedServices = true
        bar.setup(controller: controller, settings: controller.settings)
        controller.surfaceReconciler.noteWorldChanged()
        controller.surfaceReconciler.reconcileNow()
        return Fixture(
            controller: controller, bar: bar, view: try XCTUnwrap(bar.contentView(on: monitor.id)), monitor: monitor
        )
    }
}
