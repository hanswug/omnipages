// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Carbon
import Foundation
import OmniWMIPC

@MainActor @Observable
final class SettingsStore {
    nonisolated static let defaultExport = SettingsExport.defaults()
    let focus = FocusSettings()
    let monitors = MonitorConfigurationSettings()
    let gaps = GapSettings()
    let niri = NiriSettings()
    let dwindle: DwindlePreferences
    let sizing = SizingSettings()
    let gestures = GestureSettings()
    let workspaceBar = WorkspaceBarSettings()
    let workspaces = WorkspaceSettings()

    private let persistence: SettingsFilePersistence
    let runtimeState: RuntimeStateStore
    private let autosaveEnabled: Bool
    private(set) var isApplyingExport = false
    @ObservationIgnored private var restoringFormulaDraft = false
    @ObservationIgnored private var lastEffectiveTrackpadAvailability: Bool?
    @ObservationIgnored private(set) var layoutConfigurationRevision: UInt64 = 0

    var onIPCEnabledChanged: (@MainActor (Bool) -> Void)?
    var onShowSecureInputExplanationChanged: (@MainActor (Bool) -> Void)?
    var onExternalSettingsReloaded: (@MainActor () -> Void)?
    var onConfirmedSettingsEdit: (@MainActor () -> Void)?
    var onConfigNoticeChanged: (@MainActor () -> Void)?
    var onTrackpadGestureAvailabilityChanged: (@MainActor (Bool) -> Void)?
    var onPointerSettingsChanged: (@MainActor () -> Void)?
    var onDynamicHotkeysChanged: (@MainActor () -> Void)?
    var liveWorkspaceNamesForHotkeys: (@MainActor () -> [String])?
    @ObservationIgnored var lastDynamicHotkeys: (inputs: DynamicHotkeyInputs, result: [HotkeyBinding])?
    private(set) var configNotice: SettingsConfigNotice?

    var hotkeysEnabled = SettingsStore.defaultExport.hotkeysEnabled {
        didSet { scheduleSave() }
    }

    let borders = BorderSettings()

    let overview = OverviewSettings()
    let commandPalette = CommandPaletteSettings()

    var hotkeyBindings = SettingsStore.defaultExport.hotkeyBindings {
        didSet { scheduleSave() }
    }

    private var hyperKeyModifiersStorage = SettingsStore.defaultExport.hyperKeyModifiers

    var hyperKeyModifiers: HyperKeyModifiers {
        get { hyperKeyModifiersStorage }
        set { applyHyperKeyModifiers(newValue) }
    }

    private func applyHyperKeyModifiers(_ newValue: HyperKeyModifiers) {
        guard newValue != hyperKeyModifiersStorage else { return }
        let retargeted = HotkeyBindingRegistry.retargetingHyperChords(hotkeyBindings, to: newValue)
        hyperKeyModifiersStorage = newValue
        hotkeyBindings = retargeted
        scheduleSave()
    }

    private(set) var scratchpadLabels = SettingsStore.normalizedScratchpadLabels(
        SettingsStore.defaultExport.scratchpads.labels
    ) {
        didSet { scheduleSave() }
    }

    var scratchpadAutoHide = SettingsStore.defaultExport.scratchpads.autoHide {
        didSet { scheduleSave() }
    }

    var scratchpadAutoMove = SettingsStore.defaultExport.scratchpads.autoMove {
        didSet { scheduleSave() }
    }

    var scratchpadAutoMoveSlots = SettingsStore.defaultExport.scratchpads.autoMoveSlots {
        didSet { scheduleSave() }
    }

    var centerFloatingWindow = SettingsStore.defaultExport.centerFloatingWindow {
        didSet { scheduleSave() }
    }

    private static let defaultRuleSet = EffectiveAppRules(configured: SettingsStore.defaultExport.appRules)
    @ObservationIgnored private(set) var ruleSet = SettingsStore.defaultRuleSet

    var appRules = SettingsStore.defaultExport.appRules {
        didSet {
            if appRules != oldValue { ruleSet.setConfiguredRules(appRules) }
            scheduleSave()
        }
    }

    var ipcEnabled = SettingsStore.defaultExport.ipcEnabled {
        didSet { saveChange(\.ipcEnabled, from: oldValue) { onIPCEnabledChanged?($0) } }
    }

    let statusBar = StatusBarSettings()
    let statusMenu = StatusMenuSettings()

    var animationsEnabled = SettingsStore.defaultExport.animationsEnabled {
        didSet { scheduleSave() }
    }

    var animationSpeed = SettingsStore.defaultExport.animationSpeed {
        didSet {
            let normalized = AnimationSpeed.normalized(animationSpeed)
            guard animationSpeed == normalized else {
                animationSpeed = normalized
                return
            }
            scheduleSave()
        }
    }

    var hud = SettingsStore.defaultExport.hud {
        didSet { scheduleSave() }
    }

    var showSecureInputExplanation = SettingsStore.defaultExport.showSecureInputExplanation {
        didSet {
            saveChange(\.showSecureInputExplanation, from: oldValue) { onShowSecureInputExplanationChanged?($0) }
        }
    }

    var tabRailAppIcons = SettingsStore.defaultExport.tabRailAppIcons {
        didSet { scheduleSave() }
    }

    var tabRailMode = SettingsStore.defaultExport.tabRailMode {
        didSet { scheduleSave() }
    }

    var tabRailPosition = SettingsStore.defaultExport.tabRailPosition {
        didSet { scheduleSave() }
    }

    init(
        persistence: SettingsFilePersistence = SettingsFilePersistence(),
        runtimeState: RuntimeStateStore = RuntimeStateStore(),
        autosaveEnabled: Bool = true
    ) {
        dwindle = DwindlePreferences(gaps: gaps)
        self.persistence = persistence
        self.runtimeState = runtimeState
        self.autosaveEnabled = autosaveEnabled

        focus.onChange = { [weak self] in self?.scheduleSave() }
        monitors.onChange = { [weak self] in self?.scheduleSave() }
        gaps.onChange = { [weak self] in self?.layoutConfigurationDidChange() }
        niri.onChange = { [weak self] in self?.scheduleSave() }
        dwindle.onChange = { [weak self] in self?.scheduleSave() }
        sizing.onChange = { [weak self] in self?.scheduleSave() }
        gestures.onChange = { [weak self] in
            self?.pointerSettingsDidChange()
            self?.notifyTrackpadAvailabilityIfChanged()
        }
        workspaceBar.onChange = { [weak self] in self?.layoutConfigurationDidChange() }
        workspaces.onChange = { [weak self] in self?.workspacesDidChange(configuredNamesChanged: $0) }
        workspaces.onPaddingChange = { [weak self] in self?.layoutConfigurationRevision &+= 1 }
        borders.onChange = { [weak self] in self?.layoutConfigurationDidChange() }
        overview.onChange = { [weak self] in
            self?.scheduleSave()
        }
        scheduleSaveOnPlainTableChanges()
        lastEffectiveTrackpadAvailability = effectiveTrackpadGesturesEnabled

        let outcome = persistence.loadOutcome()
        transitionConfigNotice(to: outcome.notice)
        applyExport(outcome.export ?? SettingsExport.defaults())
        persistence.recordAppliedExport(toExport())
        connectFormulaEdits(to: persistence)
        persistence.setExternalChangeHandler { [weak self] outcome in
            self?.handleExternalReload(outcome)
        }
        persistence.setSaveNoticeHandler { [weak self] notice in
            self?.transitionConfigNotice(to: notice)
        }
    }

    var fieldSources: SettingsFieldSources {
        persistence.fieldSources
    }

    var settingsFileURL: URL {
        persistence.fileURL
    }

    var formulaConfirmation: SettingsFormulaConfirmation {
        persistence.confirmation
    }

    var settingsWritesBlocked: Bool {
        persistence.settingsWritesBlocked
    }

    func permitsWorkspaceLayoutEdit(for id: UUID) -> Bool {
        persistence.permitsWorkspaceEdit(for: id, leaf: "layoutType")
    }

    func permitsWorkspacePaddingEdit(for id: UUID) -> Bool {
        persistence.permitsWorkspaceEdit(for: id, leaf: "padding")
    }

    func permitsWorkspaceEdit(for id: UUID, leaf: String) -> Bool {
        persistence.permitsWorkspaceEdit(for: id, leaf: leaf)
    }

    func recordFailedIPCStart() {
        persistence.retainFailedIPCState()
        ipcEnabled = false
    }

    func ensureSettingsFileAvailable() throws {
        if let outcome = try persistence.createSettingsFileIfMissing() {
            handleExternalReload(outcome)
        }
    }

    func flushNow() {
        if autosaveEnabled {
            persistence.flushNow()
        } else {
            persistence.save(toExport())
        }
        runtimeState.flushNow()
    }

    private func handleExternalReload(_ outcome: SettingsFileLoadOutcome) {
        transitionConfigNotice(to: outcome.notice)
        guard let export = outcome.export else { return }
        applyExport(export)
        persistence.recordAppliedExport(toExport())
        onExternalSettingsReloaded?()
    }

    private func transitionConfigNotice(to notice: SettingsConfigNotice?) {
        guard notice != configNotice else { return }
        configNotice = notice
        onConfigNoticeChanged?()
    }

    func editList(at path: [String], keeping indices: [Int?], _ change: () -> Void) {
        persistence.editList(at: path, keeping: indices, change)
    }

    private func saveChange(_ setting: KeyPath<SettingsStore, Bool>, from oldValue: Bool, _ onChange: (Bool) -> Void) {
        let enabled = self[keyPath: setting]
        guard oldValue != enabled else { return }
        scheduleSave()
        if self[keyPath: setting] == enabled, !restoringFormulaDraft { onChange(enabled) }
    }

    func scheduleSave() {
        guard autosaveEnabled, !isApplyingExport else { return }
        persistence.scheduleSave(toExport())
    }
}

extension SettingsStore {
    var effectiveTrackpadGesturesEnabled: Bool {
        gestures.scrollEnabled
    }

    var tabRailModeUntracked: TabRailMode {
        _tabRailMode
    }

    var tabRailPositionUntracked: TabRailPosition {
        _tabRailPosition
    }

    private func layoutConfigurationDidChange() {
        layoutConfigurationRevision &+= 1
        scheduleSave()
    }

    func applyExport(_ export: SettingsExport, restoringDraft: Bool = false) {
        let trackpadGesturesWereAvailable = effectiveTrackpadGesturesEnabled
        isApplyingExport = true
        restoringFormulaDraft = restoringDraft
        defer {
            restoringFormulaDraft = false
            isApplyingExport = false
            let trackpadGesturesAreAvailable = effectiveTrackpadGesturesEnabled
            lastEffectiveTrackpadAvailability = trackpadGesturesAreAvailable
            if !restoringDraft, trackpadGesturesWereAvailable != trackpadGesturesAreAvailable {
                onTrackpadGestureAvailabilityChanged?(trackpadGesturesAreAvailable)
            }
        }

        hotkeysEnabled = export.hotkeysEnabled
        focus.apply(export.focus)
        monitors.ranking = MonitorRanking.normalized(export.monitorRanking)
        gaps.apply(export.gaps)

        niri.apply(export.niri, baseline: SettingsStore.defaultExport.niri)

        workspaces.configurations = WorkspaceSettings.normalizedConfigurations(export.workspaceConfigurations)
        workspaces.defaultLayoutType = export.defaultLayoutType
        workspaces.applyBehavior(from: export)

        borders.apply(export.borders)

        overview.apply(export.overview, baseline: SettingsStore.defaultExport.overview)

        hyperKeyModifiersStorage = export.hyperKeyModifiers
        KeySymbolMapper.setHyperKeyModifiers(export.hyperKeyModifiers)
        hotkeyBindings = withDynamicHotkeys(export.hotkeyBindings)

        workspaceBar.applyIdentity(export.workspaceBar)
        scratchpadLabels = SettingsStore.normalizedScratchpadLabels(export.scratchpads.labels)
        scratchpadAutoHide = export.scratchpads.autoHide
        scratchpadAutoMove = export.scratchpads.autoMove
        scratchpadAutoMoveSlots = SettingsStore.normalizedScratchpadAutoMoveSlots(export.scratchpads.autoMoveSlots)
        centerFloatingWindow = export.centerFloatingWindow
        workspaceBar.applyAppearance(export.workspaceBar, monitorOverrides: export.monitorBarSettings)

        appRules = export.appRules
        monitors.orientationOverrides = export.monitorOrientationSettings
        niri.monitorOverrides = export.monitorNiriSettings

        sizing.apply(export.sizing)
        dwindle.apply(export.dwindle)
        dwindle.monitorOverrides = export.monitorDwindleSettings
        gaps.monitorOverrides = export.monitorGapSettings.filter(\.hasOverrides)
        gaps.paddingPresets = export.workspacePaddingPresets
        borders.monitorOverrides = export.monitorBorderSettings.filter(\.hasOverrides)

        applyServiceSettings(export)
    }

    private func pointerSettingsDidChange() {
        scheduleSave()
        if !restoringFormulaDraft { onPointerSettingsChanged?() }
    }

    private func notifyTrackpadAvailabilityIfChanged() {
        guard !isApplyingExport else { return }
        let available = effectiveTrackpadGesturesEnabled
        guard available != lastEffectiveTrackpadAvailability else { return }
        lastEffectiveTrackpadAvailability = available
        onTrackpadGestureAvailabilityChanged?(available)
    }
}
