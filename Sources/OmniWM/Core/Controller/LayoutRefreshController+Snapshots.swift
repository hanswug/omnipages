// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import QuartzCore

struct WindowSnapshotBounds {
    let workArea: CGSize
    let cappedAxes: MonitorNeighborAxes
}

extension LayoutRefreshController {
    func applyResolvedConstraints(_ fact: WindowConstraintsFact) {
        guard let controller,
              let workspaceId = controller.workspaceManager.workspace(for: fact.token)
        else { return }
        let previous = controller.workspaceManager.cachedConstraints(
            for: fact.token,
            maxAge: .greatestFiniteMagnitude
        )
        controller.workspaceManager.setCachedConstraints(fact.constraints, for: fact.token)
        if previous != fact.constraints {
            controller.workspaceManager.invalidateLayout(for: [workspaceId])
            requestRelayout(reason: .observedConstraintsChanged, affectedWorkspaceIds: [workspaceId])
        }
    }

    private func buildWindowSnapshot(
        for entry: borrowing WindowState,
        isExcluded: Bool,
        resolveConstraints: Bool,
        bounds: WindowSnapshotBounds,
        controller: WMController
    ) -> LayoutWindowSnapshot {
        let layoutReason = entry.layoutReason
        let constraints: WindowSizeConstraints
        if let metadata = entry.target.hostedMetadata {
            constraints = WindowSizeConstraints(minSize: metadata.minimumSize, maxSize: .zero, isFixed: false)
        } else if isExcluded || !resolveConstraints || layoutReason == .nativeFullscreen {
            constraints = controller.workspaceManager.cachedConstraints(for: entry.token) ?? .unconstrained
        } else if let cached = controller.workspaceManager.cachedConstraints(for: entry.token) {
            constraints = cached
        } else if let axRef = entry.axRef {
            controller.factResolver.resolveWindowConstraints(token: entry.token, axRef: axRef)
            constraints = controller.workspaceManager.cachedConstraints(
                for: entry.token,
                maxAge: .greatestFiniteMagnitude
            ) ?? .unconstrained
        } else {
            constraints = .unconstrained
        }

        var mergedConstraints = constraints
        var packingHints = ObservedPackingHints.none
        if resolveConstraints {
            packingHints = mergeObservedConstraints(
                &mergedConstraints, token: entry.token, controller: controller
            )
        }

        let hiddenState = entry.hiddenState
        let nativeFullscreenOriginalToken: WindowToken? = if layoutReason == .nativeFullscreen,
                                                             let record = controller.workspaceManager
                                                                 .nativeFullscreenRecord(for: entry.token),
                                                             record.currentToken == entry.token
        {
            record.originalToken
        } else {
            nil
        }

        return LayoutWindowSnapshot(
            token: entry.token,
            constraints: Self.overflowCappedConstraints(
                mergedConstraints,
                layoutReason: layoutReason,
                workArea: bounds.workArea,
                cappedAxes: bounds.cappedAxes
            ),
            packingHints: packingHints,
            hiddenState: hiddenState,
            layoutReason: layoutReason,
            nativeFullscreenOriginalToken: nativeFullscreenOriginalToken
        )
    }

    nonisolated static func overflowCappedConstraints(
        _ constraints: WindowSizeConstraints,
        layoutReason: LayoutReason,
        workArea: CGSize,
        cappedAxes: MonitorNeighborAxes
    ) -> WindowSizeConstraints {
        var effective = constraints.normalized()
        if effective.isFixed || layoutReason == .nativeFullscreen {
            return effective
        }
        if cappedAxes.horizontal {
            effective.minSize.width = min(effective.minSize.width, workArea.width)
        }
        if cappedAxes.vertical {
            effective.minSize.height = min(effective.minSize.height, workArea.height)
        }
        return effective
    }

    func buildMonitorSnapshot(
        for workspaceId: WorkspaceDescriptor.ID,
        on monitor: Monitor,
        orientation: Monitor.Orientation? = nil
    ) -> LayoutMonitorSnapshot {
        let scale = backingScale(for: monitor)
        let layoutFrames = controller.map {
            $0.layoutFrames(for: monitor, scale: scale, source: $0.areaSource(for: workspaceId, on: monitor))
        }
        return LayoutMonitorSnapshot(
            monitorId: monitor.id,
            displayId: monitor.displayId,
            frame: monitor.frame,
            visibleFrame: monitor.visibleFrame,
            workingFrame: layoutFrames?.workingFrame ?? monitor.visibleFrame,
            borderSafeFillFrame: layoutFrames?.borderSafeFillFrame ?? monitor.visibleFrame,
            fullscreenLayoutFrame: layoutFrames?.fullscreenLayoutFrame ?? monitor.visibleFrame,
            scale: scale,
            orientation: orientation ?? monitor.autoOrientation
        )
    }

    func buildRefreshInput(
        workspaceId: WorkspaceDescriptor.ID,
        monitor: Monitor,
        resolveConstraints: Bool,
        orientation: Monitor.Orientation? = nil,
        isActiveWorkspace: Bool,
        geometry: LayoutMonitorSnapshot? = nil
    ) -> WorkspaceRefreshInput? {
        guard let controller else { return nil }

        let monitorSnapshot = geometry
            ?? buildMonitorSnapshot(for: workspaceId, on: monitor, orientation: orientation)
        let neighborAxes = monitor.neighborAxes(among: controller.workspaceManager.monitors)
        var excludedTokens: Set<WindowToken> = []
        var windows: [LayoutWindowSnapshot] = []
        windows.reserveCapacity(controller.workspaceManager.windowCount(in: workspaceId))
        controller.workspaceManager.windowQueries
            .forEachWindowForLayoutSnapshot(in: workspaceId, mode: .tiling) { entry in
                let isExcluded = controller.workspaceManager.isWindowSuppressedByMacOS(entry)
                if isExcluded { excludedTokens.insert(entry.token) }
                windows.append(buildWindowSnapshot(
                    for: entry,
                    isExcluded: isExcluded,
                    resolveConstraints: resolveConstraints,
                    bounds: WindowSnapshotBounds(
                        workArea: monitorSnapshot.workingFrame.size, cappedAxes: neighborAxes
                    ),
                    controller: controller
                ))
            }

        return WorkspaceRefreshInput(
            workspaceId: workspaceId,
            monitor: monitorSnapshot,
            windows: windows,
            excludedTokens: excludedTokens,
            plannedSeq: controller.workspaceManager.worldSeq,
            isActiveWorkspace: isActiveWorkspace
        )
    }

    func backingScale(for monitor: Monitor) -> CGFloat {
        if let scales = layoutState.backingScaleByDisplay { return scales[monitor.displayId] ?? 2.0 }
        return NSScreen.screens.first(where: { $0.displayId == monitor.displayId })?.backingScaleFactor ?? 2.0
    }
}

extension LayoutRefreshController {
    func destinationConstraints(
        for token: WindowToken, entering workspaceId: WorkspaceDescriptor.ID, on monitor: Monitor
    ) -> WindowSizeConstraints {
        guard let controller, let entry = controller.workspaceManager.entry(for: token) else { return .unconstrained }
        var constraints = controller.workspaceManager.cachedConstraints(
            for: token,
            maxAge: .greatestFiniteMagnitude
        ) ?? .unconstrained
        let snapshot = buildMonitorSnapshot(for: workspaceId, on: monitor)
        _ = mergeObservedConstraints(
            &constraints, token: entry.token, controller: controller
        )
        return Self.overflowCappedConstraints(
            constraints,
            layoutReason: entry.layoutReason,
            workArea: snapshot.workingFrame.size,
            cappedAxes: monitor.neighborAxes(among: controller.workspaceManager.monitors)
        )
    }

    func cachedLayoutConstraints(
        for token: WindowToken,
        bounds: (workArea: CGSize, cappedAxes: MonitorNeighborAxes),
        includesObservedMinimumWidth: Bool = true
    ) -> WindowSizeConstraints {
        guard let controller, let entry = controller.workspaceManager.entry(for: token) else { return .unconstrained }
        var constraints = if let metadata = entry.target.hostedMetadata {
            WindowSizeConstraints(minSize: metadata.minimumSize, maxSize: .zero, isFixed: false)
        } else {
            controller.workspaceManager.cachedConstraints(for: token, maxAge: .greatestFiniteMagnitude)
                ?? .unconstrained
        }
        _ = mergeObservedConstraints(
            &constraints, token: entry.token, controller: controller,
            includesObservedMinimumWidth: includesObservedMinimumWidth
        )
        return Self.overflowCappedConstraints(
            constraints,
            layoutReason: entry.layoutReason,
            workArea: bounds.workArea,
            cappedAxes: bounds.cappedAxes
        )
    }

    private func mergeObservedConstraints(
        _ mergedConstraints: inout WindowSizeConstraints,
        token: WindowToken,
        controller: WMController,
        includesObservedMinimumWidth: Bool = true
    ) -> ObservedPackingHints {
        let evidence = controller.workspaceManager.observedSizeEvidence(for: token)
        if let observedMin = evidence?.minSize {
            if includesObservedMinimumWidth {
                mergedConstraints.minSize.width = max(mergedConstraints.minSize.width, observedMin.width)
            }
            mergedConstraints.minSize.height = max(mergedConstraints.minSize.height, observedMin.height)
        }
        mergedConstraints = mergedConstraints.normalized()
        return evidence?.hints ?? .none
    }
}
