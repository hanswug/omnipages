// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import QuartzCore

extension NiriLayoutHandler {
    func enableNiriLayout(
        centerFocusedColumn: CenterFocusedColumn = .never,
        alwaysCenterSingleColumn: Bool = false
    ) {
        guard let controller else { return }
        let engine = NiriLayoutEngine()
        engine.centerFocusedColumn = centerFocusedColumn
        engine.alwaysCenterSingleColumn = alwaysCenterSingleColumn
        let tabRailStyle = controller.tabRailStyle
        engine.renderStyle.tabIndicatorWidth = controller.tabRailReservedWidth(for: tabRailStyle)
        engine.renderStyle.tabIndicatorEdge = tabRailStyle.edge
        engine.animationClock = controller.animationClock
        engine.edgePicturesAvailable = ScreenCapturePermissionMonitor.shared.isGranted
        controller.niriEngine = engine

        syncMonitorsToNiriEngine()

        controller.layoutRefreshController.requestRelayout(reason: .layoutConfigChanged)
    }

    func syncMonitorsToNiriEngine() {
        guard let controller, let engine = controller.niriEngine else { return }

        let currentMonitors = controller.workspaceManager.monitors
        var orientations: [Monitor.ID: Monitor.Orientation] = [:]
        orientations.reserveCapacity(currentMonitors.count)
        for monitor in currentMonitors {
            orientations[monitor.id] = controller.settings.monitors.effectiveOrientation(for: monitor)
        }
        let workspaceAssignments: [(workspaceId: WorkspaceDescriptor.ID, monitor: Monitor)] =
            controller.workspaceManager.workspaces.compactMap { workspace in
                guard let monitor = controller.workspaceManager.monitor(for: workspace.id) else { return nil }
                return (workspaceId: workspace.id, monitor: monitor)
            }
        controller.workspaceManager.withEngineMutationScope {
            engine.updateMonitors(currentMonitors, orientations: orientations)
        }
        refreshResolvedMonitorSettings()
        controller.workspaceManager.withEngineMutationScope {
            engine.syncWorkspaceAssignments(workspaceAssignments, orientations: orientations)
        }
    }

    func refreshResolvedMonitorSettings(rebalanceChangedSpans: Bool = false) {
        guard let controller, let engine = controller.niriEngine else { return }

        var changedSpanMonitors: [Monitor.ID] = []
        controller.workspaceManager.withEngineMutationScope {
            for monitor in controller.workspaceManager.monitors {
                let resolved = controller.settings.niri.resolved(for: monitor)
                let previous = engine.effectiveSettings(for: monitor.id)
                if rebalanceChangedSpans, previous.defaultContainerPrimarySpan != resolved.defaultContainerPrimarySpan {
                    changedSpanMonitors.append(monitor.id)
                }
                _ = engine.ensureMonitor(
                    for: monitor.id,
                    monitor: monitor,
                    orientation: controller.settings.monitors.effectiveOrientation(for: monitor)
                )
                engine.updateMonitorSettings(resolved, for: monitor.id)
                pushWorkspaceVisibleContainerCounts(to: engine, on: monitor)
            }
        }
        for monitorId in changedSpanMonitors {
            balanceSizesAllWorkspaces(on: monitorId)
        }
    }

    func updateNiriConfig(
        visibleContainerCount: Int? = nil,
        infiniteLoop: Bool? = nil,
        sizePresets: [Double]? = nil,
        defaultContainerPrimarySpan: Double?? = nil
    ) {
        guard let controller else { return }
        controller.workspaceManager.withEngineMutationScope {
            controller.niriEngine?.updateConfiguration(
                visibleContainerCount: visibleContainerCount.map(PagesLock.visibleContainerCount),
                infiniteLoop: infiniteLoop,
                presetSpans: sizePresets?.map { .proportion($0) },
                defaultContainerPrimarySpan: defaultContainerPrimarySpan.map { $0.map { CGFloat($0) } }
            )
        }
        refreshResolvedMonitorSettings(rebalanceChangedSpans: defaultContainerPrimarySpan != nil)
        controller.layoutRefreshController.requestRelayout(reason: .layoutConfigChanged)
    }

    func applyPagesLockDefaults() {
        guard let controller else { return }
        controller.workspaceManager.withEngineMutationScope {
            controller.niriEngine?.updateConfiguration(
                centerFocusedColumn: PagesLock.centerFocusedColumn,
                alwaysCenterSingleColumn: PagesLock.alwaysCenterSingleColumn,
                singleWindowFit: PagesLock.singleWindowFit,
                edgeOverscroll: PagesLock.edgeOverscroll,
                shrinkToFit: PagesLock.shrinkToFit
            )
        }
    }

    func updateNiriStripPolicies(_ policies: NiriStripPolicies) {
        guard let controller else { return }
        controller.workspaceManager.withEngineMutationScope {
            controller.niriEngine?.policies = policies
        }
        refreshResolvedMonitorSettings(rebalanceChangedSpans: true)
        controller.layoutRefreshController.requestRelayout(reason: .layoutConfigChanged)
    }
}
