// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import OmniWMIPC

extension WMController {
    func innerGap(for monitor: Monitor) -> CGFloat {
        innerGap(for: monitor, scale: backingScaleFactor(for: monitor))
    }

    func innerGap(for monitor: Monitor, scale: CGFloat) -> CGFloat {
        let key = InnerGapCacheEntry.Key(
            monitor: monitor, scale: scale, revision: settings.layoutConfigurationRevision,
            runtimeGap: workspaceManager.gaps
        )
        if let cachedInnerGap, cachedInnerGap.key == key { return cachedInnerGap.value }
        let rawGap = settings.gaps.settings(for: monitor)?.innerGap == nil
            ? CGFloat(workspaceManager.gaps)
            : settings.gaps.resolved(for: monitor).innerGap
        let value = max(rawGap, borderClearance(scale: scale))
        cachedInnerGap = InnerGapCacheEntry(
            key: key, monitorRevision: workspaceManager.monitorRevision, value: value
        )
        return value
    }

    func innerGap(for workspaceId: WorkspaceDescriptor.ID) -> CGFloat {
        guard let monitor = workspaceManager.monitor(for: workspaceId) else {
            return CGFloat(workspaceManager.gaps)
        }
        return innerGap(for: monitor)
    }

    func resolvedDwindleSettings(for monitor: Monitor) -> ResolvedDwindleSettings {
        resolvedDwindleSettings(for: monitor, scale: backingScaleFactor(for: monitor))
    }

    func resolvedDwindleSettings(for monitor: Monitor, scale: CGFloat) -> ResolvedDwindleSettings {
        let resolved = settings.dwindle.resolved(for: monitor)
        return ResolvedDwindleSettings(
            smartSplit: resolved.smartSplit,
            defaultSplitRatio: resolved.defaultSplitRatio,
            splitWidthMultiplier: resolved.splitWidthMultiplier,
            singleWindowFit: resolved.singleWindowFit,
            useGlobalGaps: resolved.useGlobalGaps,
            innerGap: max(resolved.innerGap, borderClearance(scale: scale))
        )
    }

    func layoutFrames(
        for monitor: Monitor,
        scale: CGFloat,
        source: WorkspaceAreaSource
    ) -> MonitorLayoutFrames {
        let key = MonitorLayoutCacheEntry.Key(
            monitor: monitor, scale: scale, revision: settings.layoutConfigurationRevision, source: source
        )
        if let cachedMonitorLayout, cachedMonitorLayout.key == key { return cachedMonitorLayout.value }
        if let index = cachedAreaLayouts.firstIndex(where: { $0.key == key }) {
            cachedMonitorLayout = cachedAreaLayouts[index]
            return cachedAreaLayouts[index].value
        }
        let value = buildLayoutFrames(for: monitor, scale: scale, gaps: outerGaps(for: source, on: monitor))
        let entry = MonitorLayoutCacheEntry(key: key, monitorRevision: workspaceManager.monitorRevision, value: value)
        cachedAreaLayouts.removeAll { $0.key.revision != key.revision }
        if cachedAreaLayouts.count >= Self.areaLayoutCacheLimit { cachedAreaLayouts.removeFirst() }
        cachedAreaLayouts.append(entry)
        cachedMonitorLayout = entry
        return value
    }

    func invalidateAreaCache() {
        cachedMonitorLayout = nil
        cachedAreaLayouts.removeAll()
    }

    private static let areaLayoutCacheLimit = 8

    private func buildLayoutFrames(
        for monitor: Monitor, scale: CGFloat, gaps: ResolvedGapSettings
    ) -> MonitorLayoutFrames {
        let bar = workspaceBarReservedInsets(for: monitor)
        let menuBarInset = max(0, monitor.frame.maxY - monitor.visibleFrame.maxY)
        let normalizedTop = normalizedTopStrut(
            top: gaps.outerGapTop,
            menuBarInset: menuBarInset,
            reservedTopInset: bar.top
        )
        let rawStruts = Struts(
            left: gaps.outerGapLeft + bar.left,
            right: gaps.outerGapRight + bar.right,
            top: normalizedTop,
            bottom: gaps.outerGapBottom + bar.bottom
        )
        let clearance = borderClearance(scale: scale)
        let effectiveStruts = Struts(
            left: max(rawStruts.left, bar.left + clearance),
            right: max(rawStruts.right, bar.right + clearance),
            top: max(rawStruts.top, bar.top + clearance),
            bottom: max(rawStruts.bottom, bar.bottom + clearance)
        )
        let rawWorkingFrame = computeWorkingArea(parentArea: monitor.visibleFrame, scale: scale, struts: rawStruts)
        let workingFrame = computeWorkingArea(parentArea: monitor.visibleFrame, scale: scale, struts: effectiveStruts)
        let fullscreenLayoutFrame: CGRect
        let borderSafeFillFrame: CGRect
        if gaps.fullscreenUsesOuterGaps {
            fullscreenLayoutFrame = rawWorkingFrame
            borderSafeFillFrame = workingFrame
        } else {
            (fullscreenLayoutFrame, borderSafeFillFrame) = ungappedFullscreenFrames(
                for: monitor, scale: scale, reserved: bar, clearance: clearance
            )
        }
        return MonitorLayoutFrames(
            workingFrame: workingFrame,
            borderSafeFillFrame: borderSafeFillFrame,
            fullscreenLayoutFrame: fullscreenLayoutFrame
        )
    }

    func niriInteractionGeometry(
        for workspaceId: WorkspaceDescriptor.ID,
        on monitor: Monitor
    ) -> NiriInteractionGeometry {
        niriInteractionGeometry(for: workspaceId, on: monitor, scale: backingScaleFactor(for: monitor))
    }

    func niriInteractionGeometry(
        for workspaceId: WorkspaceDescriptor.ID,
        on monitor: Monitor,
        scale: CGFloat
    ) -> NiriInteractionGeometry {
        let gap = innerGap(for: monitor, scale: scale)
        let frames = layoutFrames(for: monitor, scale: scale, source: areaSource(for: workspaceId, on: monitor))
        return NiriInteractionGeometry(
            workingFrame: niriWorkingFrame(frames.workingFrame, gap: gap),
            innerGap: gap,
            scale: scale
        )
    }

    func settledKeyboardFocusFrame(for entry: borrowing WindowState) -> CGRect? {
        let workspaceId = entry.workspaceId
        guard entry.layoutReason == .standard,
              workspaceManager.activeLayoutKind(for: workspaceId) == .niri,
              let monitorId = workspaceManager.monitorIdShowingWorkspace(workspaceId),
              !workspaceManager.animationDriver.hasInteractiveViewportMotion(in: workspaceId),
              let geometry = niriFocusArea(for: workspaceId, on: monitorId)
        else { return nil }
        let state = workspaceManager.niriViewportState(for: workspaceId)
        guard let engine = niriEngine,
              let orientation = engine.monitors[monitorId]?.orientation
        else { return nil }
        return engine.settledKeyboardFocusFrame(
            for: entry.token,
            selection: NiriViewportSelection(state: state, workspaceId: workspaceId),
            area: geometry.area, gap: geometry.gap, orientation: orientation
        )
    }

    private func niriFocusArea(
        for workspaceId: WorkspaceDescriptor.ID, on monitorId: Monitor.ID
    ) -> (area: WorkingAreaContext, gap: CGFloat)? {
        let monitorRevision = workspaceManager.monitorRevision
        let revision = settings.layoutConfigurationRevision
        let runtimeGap = workspaceManager.gaps
        let usesEdgeGaps = settings.niri.layoutUsesEdgeGaps
        let source = areaSource(for: workspaceId, onMonitorId: monitorId)
        if let cached = Self.cachedNiriFocusArea(
            layout: cachedMonitorLayout, gap: cachedInnerGap,
            monitor: (monitorId, monitorRevision),
            configuration: FocusAreaConfiguration(revision: revision, runtimeGap: runtimeGap, source: source),
            usesEdgeGaps: usesEdgeGaps
        ) {
            return cached
        }
        guard let monitor = workspaceManager.monitor(byId: monitorId) else { return nil }
        let geometry = niriInteractionGeometry(for: workspaceId, on: monitor)
        let area = WorkingAreaContext(
            workingFrame: geometry.workingFrame, viewFrame: monitor.frame, scale: geometry.scale
        )
        return (area, geometry.innerGap)
    }

    private static func cachedNiriFocusArea(
        layout: borrowing MonitorLayoutCacheEntry?,
        gap: borrowing InnerGapCacheEntry?,
        monitor: (id: Monitor.ID, revision: UInt64),
        configuration: FocusAreaConfiguration,
        usesEdgeGaps: Bool
    ) -> (area: WorkingAreaContext, gap: CGFloat)? {
        switch layout {
        case .none:
            return nil
        case let .some(layout):
            switch gap {
            case .none:
                return nil
            case let .some(gap):
                guard layout.key.revision == configuration.revision, gap.key.revision == configuration.revision,
                      layout.monitorRevision == monitor.revision, gap.monitorRevision == monitor.revision,
                      layout.key.monitor.id.displayId == monitor.id.displayId,
                      gap.key.monitor.id.displayId == monitor.id.displayId,
                      layout.key.scale == gap.key.scale, gap.key.runtimeGap == configuration.runtimeGap,
                      layout.key.source == configuration.source
                else { return nil }
                let viewFrame = layout.key.monitor.frame
                let scale = layout.key.scale
                let gapValue = gap.value
                let workingFrame = usesEdgeGaps
                    ? layout.value.workingFrame
                    : niriWorkingFrame(layout.value.workingFrame, gap: gapValue, usesEdgeGaps: false)
                return (WorkingAreaContext(workingFrame: workingFrame, viewFrame: viewFrame, scale: scale), gapValue)
            }
        }
    }

    func insetWorkingFrame(for workspaceId: WorkspaceDescriptor.ID, on monitor: Monitor) -> CGRect {
        let scale = backingScaleFactor(for: monitor)
        return layoutFrames(for: monitor, scale: scale, source: areaSource(for: workspaceId, on: monitor)).workingFrame
    }

    func niriWorkingFrame(for workspaceId: WorkspaceDescriptor.ID, on monitor: Monitor) -> CGRect {
        let scale = backingScaleFactor(for: monitor)
        let frames = layoutFrames(for: monitor, scale: scale, source: areaSource(for: workspaceId, on: monitor))
        return niriWorkingFrame(frames.workingFrame, gap: innerGap(for: monitor, scale: scale))
    }

    func niriWorkingFrame(_ workingFrame: CGRect, gap: CGFloat) -> CGRect {
        Self.niriWorkingFrame(workingFrame, gap: gap, usesEdgeGaps: settings.niri.edgeGaps)
    }

    @inline(__always)
    private static func niriWorkingFrame(
        _ workingFrame: CGRect,
        gap: CGFloat,
        usesEdgeGaps: Bool
    ) -> CGRect {
        usesEdgeGaps ? workingFrame : workingFrame.insetBy(dx: -gap, dy: -gap)
    }

    func niriFullscreenLayoutFrame(
        _ fullscreenLayoutFrame: CGRect,
        workingFrame: CGRect,
        area: (workspaceId: WorkspaceDescriptor.ID, monitor: Monitor),
        gap: CGFloat
    ) -> CGRect {
        let usesOuterGaps = outerGaps(for: areaSource(for: area.workspaceId, on: area.monitor), on: area.monitor)
            .fullscreenUsesOuterGaps
        guard usesOuterGaps else { return fullscreenLayoutFrame }
        return niriWorkingFrame(workingFrame, gap: gap).insetBy(dx: gap, dy: gap)
    }

    func backingScaleFactor(for monitor: Monitor) -> CGFloat {
        layoutRefreshController.backingScale(for: monitor)
    }

    private func borderClearance(scale: CGFloat) -> CGFloat {
        BorderConfig.layoutClearance(
            enabled: settings.borders.showsBorders,
            width: CGFloat(settings.borders.width),
            scale: scale
        )
    }

    func workspaceBarReservedInsets(for monitor: Monitor) -> Struts {
        let resolved = settings.workspaceBar.resolved(for: monitor)
        return WorkspaceBarGeometry.resolve(
            monitor: monitor,
            resolved: resolved,
            isVisible: isWorkspaceBarConfiguredVisible(on: monitor, resolved: resolved)
        ).reservedInsets
    }

    private func ungappedFullscreenFrames(
        for monitor: Monitor,
        scale: CGFloat,
        reserved: Struts,
        clearance: CGFloat
    ) -> (layout: CGRect, borderSafe: CGRect) {
        let layout = computeWorkingArea(
            parentArea: monitor.visibleFrame,
            scale: scale,
            struts: reserved
        )
        let borderSafe = computeWorkingArea(
            parentArea: monitor.visibleFrame,
            scale: scale,
            struts: Struts(
                left: max(reserved.left, reserved.left + clearance),
                right: max(reserved.right, reserved.right + clearance),
                top: max(reserved.top, reserved.top + clearance),
                bottom: max(reserved.bottom, reserved.bottom + clearance)
            )
        )
        return (layout, borderSafe)
    }
}

extension Struts {
    var ipcInsets: IPCInsets {
        IPCInsets(top: Double(top), left: Double(left), bottom: Double(bottom), right: Double(right))
    }
}
