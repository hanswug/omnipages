// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Foundation
import OmniWMIPC

extension WMController {
    func observeConfirmedSettingsEdits() {
        settings.onConfirmedSettingsEdit = { [weak self] in
            guard let self else { return }
            applyPersistedSettings(settings, startServices: false)
        }
    }

    func applyPersistedSettings(_ settings: SettingsStore, startServices: Bool = true) {
        setAnimationsEnabled(settings.animationsEnabled, persist: false)
        setAnimationSpeed(settings.animationSpeed, persist: false)
        applyCurrentAppearance()

        updateAppRules()
        updateHotkeyBindings(settings.hotkeyBindings)
        setHotkeysEnabled(settings.hotkeysEnabled)

        setGapSize(settings.gaps.size, publishChange: false)

        applyPersistedLayoutSettings(settings)
        applyTabRailInset()

        updateWorkspaceConfig()
        updateMonitorOrientations()
        updateMonitorNiriSettings()
        updateMonitorDwindleSettings()
        updateMonitorGapSettings()

        borderSettingsChanged()
        setOverviewEnabled(settings.overview.enabled)
        updateOverviewSettings()

        setFocusFollowsMouse(settings.focus.followsMouse)
        setMoveMouseToFocusedWindow(settings.focus.moveMouseToFocusedWindow)

        setWorkspaceBarEnabled(settings.workspaceBar.enabled)

        updateWorkspaceBarSettings()
        stopPointerEdgeBarrier()
        mouseEventHandler.reconcileMouseMoveSubscription()

        if startServices {
            setEnabled(true)
        }
        statusBarController?.applyStatusItemVisibility()
        refreshStatusBar()
    }

    func setAnimationsEnabled(_ enabled: Bool, persist: Bool = true) {
        if persist, settings.animationsEnabled != enabled {
            settings.animationsEnabled = enabled
            guard settings.animationsEnabled == enabled else { return }
        }

        guard motionPolicy.userAnimationsEnabled != enabled else { return }

        motionPolicy.userAnimationsEnabled = enabled
    }

    func setAnimationSpeed(_ speed: Double, persist: Bool = true) {
        let speed = AnimationSpeed.normalized(speed)
        if persist, settings.animationSpeed != speed {
            settings.animationSpeed = speed
            guard settings.animationSpeed == speed else { return }
        }
        if motionPolicy.animationSpeed != speed {
            motionPolicy.animationSpeed = speed
        }
    }

    var tabRailStyle: TabRailStyle {
        TabRailStyle(
            appIcons: settings.tabRailAppIcons,
            position: settings.tabRailPositionUntracked
        )
    }

    var effectiveTabRailMode: TabRailMode {
        settings.tabRailModeUntracked.effective(at: settings.tabRailPositionUntracked)
    }

    var tabRailReservedWidth: CGFloat {
        tabRailReservedWidth(for: tabRailStyle)
    }

    func tabRailReservedWidth(for style: TabRailStyle) -> CGFloat {
        effectiveTabRailMode.reservedWidth(for: style)
    }

    func setTabRailAppIcons(_ enabled: Bool) {
        if settings.tabRailAppIcons != enabled {
            settings.tabRailAppIcons = enabled
            guard settings.tabRailAppIcons == enabled else { return }
        }
        applyTabRailInset()
    }

    func setTabRailPosition(_ position: TabRailPosition) {
        if settings.tabRailPosition != position {
            settings.tabRailPosition = position
            guard settings.tabRailPosition == position else { return }
        }
        applyTabRailInset()
    }

    func setTabRailMode(_ mode: TabRailMode) {
        if settings.tabRailMode != mode {
            settings.tabRailMode = mode
            guard settings.tabRailMode == mode else { return }
        }
        applyTabRailInset()
    }

    private func applyTabRailInset() {
        let style = tabRailStyle
        let width = tabRailReservedWidth(for: style)
        workspaceManager.withEngineMutationScope {
            niriEngine?.updateTabIndicator(width: width, edge: style.edge, motion: motionPolicy.snapshot())
            dwindleEngine?.tabRailWidth = width
            dwindleEngine?.tabRailEdge = style.edge
        }
        workspaceManager.invalidateAllLayouts()
        layoutRefreshController.requestRelayout(reason: .layoutConfigChanged)
    }

    func applyCurrentAppearance() {
        borderUsesDarkAppearance = Self.effectiveAppearanceUsesDarkAqua
        bar.updateAppearance()
        surfaceReconciler.noteWorldChanged()
    }

    static var effectiveAppearanceUsesDarkAqua: Bool {
        NSApplication.shared.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    func installEffectiveAppearanceObserver() {
        guard effectiveAppearanceObserver == nil else { return }
        borderUsesDarkAppearance = Self.effectiveAppearanceUsesDarkAqua
        effectiveAppearanceObserver = NSApplication.shared.observe(
            \.effectiveAppearance,
            options: [.new]
        ) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.refreshEffectiveAppearance(dark: Self.effectiveAppearanceUsesDarkAqua)
            }
        }
    }

    func refreshBorderAppearance() {
        refreshBorderAppearance(dark: Self.effectiveAppearanceUsesDarkAqua)
    }

    func refreshEffectiveAppearance(dark: Bool) {
        refreshBorderAppearance(dark: dark)
        bar.updateAppearance()
    }

    private func refreshBorderAppearance(dark: Bool) {
        guard borderUsesDarkAppearance != dark else { return }
        borderUsesDarkAppearance = dark
        surfaceReconciler.noteBorderChanged()
    }

    func setGapSize(_ size: Double, publishChange: Bool = true) {
        workspaceManager.setGaps(to: size)
        if publishChange {
            publishDisplayChanged()
        }
    }

    var niriStripPolicies: NiriStripPolicies {
        NiriStripPolicies(
            fitsVisibleContainerCount: true,
            keepsSizeOnUnstack: false,
            keepsSizesOnDisplayMove: false,
            keepsStripEndsOnScreen: false
        )
    }

    func applyNiriStripPolicies() {
        niriLayoutHandler.updateNiriStripPolicies(niriStripPolicies)
    }

    func applyNiriVisibleContainerSettings() {
        updateNiriConfig(visibleContainerCount: settings.niri.visibleContainerCount)
        applyNiriStripPolicies()
        noteVisibleContainersChanged()
    }

    func noteVisibleContainersChanged() {
        surfaceReconciler.noteBordersAndBarsChanged()
    }

    private func applyPersistedLayoutSettings(_ settings: SettingsStore) {
        if niriEngine == nil {
            enableNiriLayout()
        }
        updateNiriConfig(
            visibleContainerCount: settings.niri.visibleContainerCount,
            infiniteLoop: settings.niri.infiniteLoop,
            sizePresets: settings.sizing.presets,
            defaultContainerPrimarySpan: settings.niri.defaultContainerPrimarySpan
        )
        niriLayoutHandler.applyPagesLockDefaults()
        applyNiriStripPolicies()

        if dwindleEngine == nil {
            enableDwindleLayout()
        }
        updateDwindleConfig(
            smartSplit: settings.dwindle.smartSplit,
            defaultSplitRatio: settings.dwindle.defaultSplitRatio,
            splitWidthMultiplier: settings.dwindle.splitWidthMultiplier
        )
    }
}
