// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import OmniWMAutomation
import OmniWMIPC

extension CommandHandler {
    func perform(_ action: FocusNavigationAction, controller: WMController) -> ExternalCommandResult {
        switch action {
        case .previous:
            controller.niriLayoutHandler.focusPreviousInNiri(observation: .init(
                frontmostAppPidProvider: frontmostAppPidProvider,
                frontmostFocusedWindowTokenProvider: frontmostFocusedWindowTokenProvider
            ))
        case .windowOrWorkspaceDown:
            controller.niriLayoutHandler.focusWindowOrWorkspaceInNiri(direction: .down)
        case .windowOrWorkspaceUp:
            controller.niriLayoutHandler.focusWindowOrWorkspaceInNiri(direction: .up)
        case .columnFirst:
            controller.niriLayoutHandler.focusColumnFirstInNiri()
        case .columnLast:
            controller.niriLayoutHandler.focusColumnLastInNiri()
        }
        return .executed
    }

    func perform(_ action: WorkspaceAction, source: Source, controller: WMController) -> ExternalCommandResult {
        let navigation = controller.workspaceNavigationHandler
        switch action {
        case let .moveToMonitor(direction):
            return navigation.moveWindowToMonitor(direction: direction)
        case let .moveTo(index):
            return navigation.moveFocusedWindow(toWorkspaceIndex: index)
        case let .moveToOnMonitor(index, direction):
            return navigation.moveFocusedWindow(toWorkspaceIndex: index, onMonitor: direction)
        case .moveUp,
             .moveDown:
            return navigation.moveWindowToAdjacentWorkspace(direction: action == .moveUp ? .up : .down)
        case let .switchTo(number),
             let .switchSlot(number):
            let autoBackAndForth = source == .shortcut && controller.settings.workspaces.autoBackAndForth
            if case .switchTo = action {
                return navigation.switchWorkspace(index: number, autoBackAndForth: autoBackAndForth)
            }
            return navigation.switchWorkspaceSlotResult(
                number, autoBackAndForth: autoBackAndForth, on: source.originatingMonitor
            )
        case let .switchAnywhere(index):
            return navigation.switchWorkspace(index: index, anywhere: true)
        case let .moveToSlot(slot):
            return navigation.moveFocusedWindowToWorkspaceSlot(slot, on: source.originatingMonitor)
        case .next,
             .previous,
             .backAndForth:
            if let monitorId = source.originatingMonitor {
                return switchRelative(action, on: monitorId, navigation: navigation, controller: controller)
            }
            return switchRelative(action, navigation: navigation, controller: controller)
        case let .moveWorkspaceToMonitor(direction):
            moveActiveWorkspace(toMonitor: direction, on: source.originatingMonitor, controller: controller)
        case let .swapWithMonitor(direction):
            return navigation.swapCurrentWorkspaceWithMonitor(direction: direction, on: source.originatingMonitor)
        case .toggleLayout:
            return toggleWorkspaceLayout(on: source.originatingMonitor)
        case let .setLayout(layout):
            return setWorkspaceLayout(layout, on: source.originatingMonitor)
        case let .padding(action):
            return performPaddingAction(action, on: source.originatingMonitor)
        case let .newWindows(action):
            return performNewWindowAction(action, on: source.originatingMonitor)
        }
        return .executed
    }

    @inline(__always)
    private func switchRelative(
        _ action: WorkspaceAction,
        navigation: WorkspaceNavigationHandler,
        controller: WMController
    ) -> ExternalCommandResult {
        let origin = if action == .backAndForth {
            navigation.workspaceBackAndForth()
        } else {
            navigation.switchWorkspaceRelative(
                isNext: action == .next,
                wrapAround: controller.settings.workspaces.switchWrapAroundUntracked,
                interactionOrigin: .init(id: controller.activeWorkspace()?.id)
            )
        }
        guard let origin else { return .noChange }
        return controller.activeWorkspace()?.id == origin.id ? .noChange : .executed
    }

    private func switchRelative(
        _ action: WorkspaceAction, on monitorId: Monitor.ID,
        navigation: WorkspaceNavigationHandler, controller: WMController
    ) -> ExternalCommandResult {
        let workspaceManager = controller.workspaceManager
        let origin = if action == .backAndForth {
            navigation.workspaceBackAndForth(on: monitorId)
        } else {
            navigation.switchWorkspaceRelative(
                isNext: action == .next,
                wrapAround: controller.settings.workspaces.switchWrapAroundUntracked,
                monitorId: monitorId,
                interactionOrigin: .init(id: workspaceManager.activeWorkspaceOrFirst(on: monitorId)?.id)
            )
        }
        guard let origin else { return .noChange }
        return workspaceManager.activeWorkspaceOrFirst(on: monitorId)?.id == origin.id ? .noChange : .executed
    }

    private func moveActiveWorkspace(
        toMonitor direction: Direction, on monitorId: Monitor.ID?, controller: WMController
    ) {
        guard let workspaceId = activeWorkspaceForCommand(controller: controller, on: monitorId)?.id else { return }
        _ = controller.workspaceNavigationHandler.moveWorkspaceToMonitor(workspaceId, direction: direction, force: true)
    }

    func perform(
        _ action: WindowMovementAction,
        controller: WMController,
        widening changeStart: inout NiriLayoutChangeStart?
    ) -> ExternalCommandResult {
        switch action {
        case .downOrToWorkspaceDown:
            controller.niriLayoutHandler.moveWindowOrToAdjacentWorkspace(direction: .down, widening: &changeStart)
        case .upOrToWorkspaceUp:
            controller.niriLayoutHandler.moveWindowOrToAdjacentWorkspace(direction: .up, widening: &changeStart)
        case .consumeOrExpelLeft:
            return controller.niriLayoutHandler.consumeOrExpelWindow(direction: .left) ? .executed : .noChange
        case .consumeOrExpelRight:
            return controller.niriLayoutHandler.consumeOrExpelWindow(direction: .right) ? .executed : .noChange
        }
        return .executed
    }

    func perform(_ action: ColumnAction, controller: WMController) -> ExternalCommandResult {
        switch action {
        case let .moveToWorkspace(index):
            controller.workspaceNavigationHandler.moveColumnToWorkspaceByIndex(index: index)
        case .moveToWorkspaceUp:
            controller.workspaceNavigationHandler.moveColumnToAdjacentWorkspace(direction: .up)
        case .moveToWorkspaceDown:
            controller.workspaceNavigationHandler.moveColumnToAdjacentWorkspace(direction: .down)
        case .moveToFirst:
            controller.niriLayoutHandler.moveColumnToFirst()
        case .moveToLast:
            controller.niriLayoutHandler.moveColumnToLast()
        case .toggleTabbed:
            toggleColumnTabbedInNiri()
        }
        return .executed
    }

    func perform(_ action: IPCMonitorFocusCommand, source: Source, controller: WMController) -> ExternalCommandResult {
        let navigation = controller.workspaceNavigationHandler
        let changed = switch action {
        case .previous: navigation.focusMonitorCyclic(previous: true, from: source.originatingMonitor)
        case .next: navigation.focusMonitorCyclic(previous: false, from: source.originatingMonitor)
        case .last: navigation.focusLastMonitor()
        }
        return changed ? .executed : .noChange
    }

    func perform(_ action: IPCFullscreenCommand, controller: WMController) -> ExternalCommandResult {
        switch action {
        case .managed:
            toggleFullscreen()
        case .native:
            toggleNativeFullscreenForFocused()
        }
        return .executed
    }

    func perform(_ action: SizingAction, source: Source, controller: WMController) -> ExternalCommandResult {
        switch action {
        case .cycleSizeForward:
            layoutHandler(as: LayoutSizable.self)?.cycleSize(forward: true)
        case .cycleSizeBackward:
            layoutHandler(as: LayoutSizable.self)?.cycleSize(forward: false)
        case .cycleWindowPrimarySpanForward:
            return cycleSpan(.horizontal, forward: true)
        case .cycleWindowPrimarySpanBackward:
            return cycleSpan(.horizontal, forward: false)
        case .cycleWindowSecondarySpanForward:
            return cycleSpan(.vertical, forward: true)
        case .cycleWindowSecondarySpanBackward:
            return cycleSpan(.vertical, forward: false)
        case .toggleContainerFullPrimarySpan:
            controller.niriLayoutHandler.toggleContainerFullPrimarySpan()
        case .expandContainerToAvailablePrimarySpan:
            controller.niriLayoutHandler.expandContainerToAvailablePrimarySpan()
        case .resetWindowSecondarySpan:
            controller.niriLayoutHandler.resetWindowSecondarySpan()
        case let .resizeContainerPrimarySpan(grow):
            controller.niriLayoutHandler.setContainerPrimarySpan(
                controller.settings.sizing.change(grow: grow)
            )
        case let .resizeWindowPrimarySpan(grow):
            controller.niriLayoutHandler.setWindowPrimarySpan(
                controller.settings.sizing.change(grow: grow)
            )
        case let .resizeWindowSecondarySpan(grow):
            controller.niriLayoutHandler.setWindowSecondarySpan(
                controller.settings.sizing.change(grow: grow)
            )
        case let .setContainerPrimarySpan(change):
            controller.niriLayoutHandler.setContainerPrimarySpan(change)
        case let .setWindowPrimarySpan(change):
            controller.niriLayoutHandler.setWindowPrimarySpan(change)
        case let .setWindowSecondarySpan(change):
            controller.niriLayoutHandler.setWindowSecondarySpan(change)
        case .balanceSizes:
            layoutHandler(as: LayoutSizable.self)?.balanceSizes()
        case let .setVisibleContainers(count):
            return setWorkspaceVisibleContainers(count, on: source.originatingMonitor)
        case .undo:
            stepLayoutHistory(undo: true, controller: controller)
        case .redo:
            stepLayoutHistory(undo: false, controller: controller)
        }
        return .executed
    }

    private func stepLayoutHistory(undo: Bool, controller: WMController) {
        let niri = controller.niriLayoutHandler
        guard let workspaceId = niri.layoutHistoryWorkspaceId() else { return }
        if controller.workspaceManager.activeLayoutKind(for: workspaceId) == .dwindle {
            controller.dwindleLayoutHandler.stepLayoutHistory(undo ? .undo : .redo, in: workspaceId)
        } else {
            niri.stepLayoutHistory(undo ? .undo : .redo, in: workspaceId)
        }
    }

    private func cycleSpan(_ axis: DwindleOrientation, forward: Bool) -> ExternalCommandResult {
        layoutHandler(as: LayoutSizable.self)?.cycleSpan(axis, forward: forward) == true ? .executed : .noChange
    }

    func perform(_ action: DwindleAction, controller: WMController) -> ExternalCommandResult {
        let changed = switch action {
        case .moveToRoot:
            controller.dwindleLayoutHandler.moveToRootInDwindle()
        case .toggleSplit:
            controller.dwindleLayoutHandler.toggleSplitInDwindle()
        case .swapSplit:
            controller.dwindleLayoutHandler.swapSplitInDwindle()
        case let .resizeAlongAxis(orientation, grow):
            layoutHandler(as: LayoutSizable.self)?.stepSpan(orientation, grow: grow) == true
        case let .resizeFocusedWindow(grow):
            controller.dwindleLayoutHandler.resizeFocusedWindowInDwindle(grow: grow)
        case let .resizeInDirection(direction):
            controller.dwindleLayoutHandler.resizeInDirectionInDwindle(direction: direction)
        }
        return changed ? .executed : .noChange
    }

    func perform(_ action: ScratchpadAction, controller: WMController) -> ExternalCommandResult {
        switch action {
        case let .assign(index):
            guard let index = ScratchpadIndex(index) else { return .invalidArguments }
            return controller.assignFocusedWindowToScratchpad(index)
        case let .toggle(index):
            guard let index = ScratchpadIndex(index) else { return .invalidArguments }
            return controller.toggleScratchpad(index)
        }
    }

    func perform(_ action: IPCPresentationCommand, controller: WMController) -> ExternalCommandResult {
        switch action {
        case .workspaceBar:
            controller.toggleWorkspaceBarVisibility()
        case .overview:
            guard controller.settings.overview.enabled else { return .ignoredDisabled }
            controller.toggleOverview()
        }
        return .executed
    }

    func toggleColumnTabbedInNiri() {
        controller?.niriLayoutHandler.toggleColumnTabbed(target: .focused)
    }
}
