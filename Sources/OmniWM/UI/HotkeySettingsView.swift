// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
import SwiftUI

struct HotkeySettingsView: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController
    @Environment(SettingsNavigationModel.self) private var navigation
    @State private var recordingActionId: String?
    @State private var conflictAlert: ConflictAlert?
    @State private var captureRejection: String?
    @State private var searchText: String = ""
    @State private var assignmentFilter: HotkeySettingsDisplayModel.Filter = .all
    @State private var filterTrigger: HotkeyTrigger?
    @State private var isRecordingFilterKey = false
    @State private var confirmsResetToDefaults = false
    @State private var inputMonitoringStatus = HotkeyInputMonitoringStatus(
        granted: HotkeyCenter.inputMonitoringAccessGranted()
    )

    var body: some View {
        let globalBindings = controller.hotkeys.configuration.bindings
        let presentationShortcuts = controller.presentationShortcuts()
        let groups = HotkeySettingsDisplayModel.search(
            searchText,
            bindings: settings.hotkeyBindings,
            presentationShortcuts: presentationShortcuts,
            filter: assignmentFilter,
            trigger: filterTrigger
        )
        let shiftedCharacters = SecureInputShortcutRisk.currentLayoutShiftedCharacters()
        HotkeySettingsPage(
            subtitle: "Search commands, edit shortcuts, and review registration problems without leaving the settings window."
        ) {
            Section("Controls") {
                LabeledContent("Hyper Key Modifiers") {
                    HStack(spacing: 12) {
                        hyperModifierToggle("⌃ Control", flag: UInt32(controlKey))
                        hyperModifierToggle("⌥ Option", flag: UInt32(optionKey))
                        hyperModifierToggle("⇧ Shift", flag: UInt32(shiftKey))
                        hyperModifierToggle("⌘ Command", flag: UInt32(cmdKey))
                    }
                    .fixedSize()
                    .onChange(of: settings.hyperKeyModifiers) { _, _ in
                        controller.updateHotkeyBindings(settings.hotkeyBindings, force: true)
                    }
                }
                .settingsField(.generalHyperKeyModifiers)
                SettingsCaption(
                    "Modifiers that make up the Hyper chord. Unchecked modifiers stay free to combine with Hyper in shortcuts, such as Hyper+Shift when Shift is excluded."
                )

                LabeledContent("Input Monitoring") {
                    HStack(spacing: 10) {
                        Text(inputMonitoringStatus.displayText)
                            .foregroundStyle(inputMonitoringStatus == .granted ? Color.secondary : Color.orange)
                        if inputMonitoringStatus != .granted {
                            Button("Open Settings") {
                                LaunchPermissionEnvironment.live.ask(for: .inputMonitoring)
                            }
                            .accessibilityLabel("Open Input Monitoring settings")
                        }
                    }
                }
                .id("Input Monitoring")

                Toggle("Automatically Show Secure Input Explanation", isOn: $settings.showSecureInputExplanation)
                    .id("Automatically Show Secure Input Explanation")
                    .settingsField(.generalShowSecureInputExplanation)

                LabeledContent("Defaults") {
                    Button("Reset to Defaults", role: .destructive) {
                        confirmsResetToDefaults = true
                    }
                    .id("Reset to Defaults")
                    .settingsField(.hotkeys)
                }
            }
            .id("Controls")

            Section("Shortcuts") {
                HotkeyFilterBar(
                    searchText: $searchText,
                    filter: $assignmentFilter,
                    filterTrigger: $filterTrigger,
                    isRecordingFilterKey: isRecordingFilterKey,
                    onToggleFilterKeyRecording: toggleFilterKeyRecording,
                    onCaptureFilterTrigger: handleFilterTriggerCaptured,
                    onCancelFilterKeyRecording: cancelFilterKeyRecording
                )
                .id("Filter Shortcuts")

                SettingsCaption(
                    "Click a shortcut, then press keys or an extra mouse button. Buttons used by Overview must be unassigned there first."
                )
                SettingsCaption(HotkeyBindingRow.secureInputTip)

                if groups.isEmpty {
                    Text("No matching hotkeys.")
                        .foregroundStyle(.secondary)
                }
            }
            .id("Shortcuts")

            ForEach(groups) { group in
                Section(group.category.localizedDisplayName) {
                    ForEach(group.bindings) { binding in
                        let isLocal = binding.command.isPresentationLocal
                        HotkeyBindingRow(
                            binding: binding,
                            recordingActionId: $recordingActionId,
                            failureReason: controller.hotkeyRegistrationFailures[binding.command],
                            pausedDuringSecureInput: !isLocal && SecureInputShortcutRisk.isPaused(
                                binding.binding,
                                shiftedCharacters: shiftedCharacters
                            ),
                            resolvedDefaultLabel: binding.binding == .presentationDefault
                                ? presentationShortcuts.label(for: binding.command) : nil,
                            shortcutNotes: presentationShortcuts.notes(for: binding, globalBindings: globalBindings),
                            onStartChordRecording: startChordRecording,
                            onChordCaptured: handleChordCaptured,
                            onCancelRecording: cancelRecording,
                            onClearBinding: clearBinding,
                            onResetBindings: resetBindings,
                            onSetSide: setSide
                        )
                    }
                }
            }
        }
        .onChange(of: navigation.route, initial: true) { _, route in
            guard route.section == .hotkeys, let id = route.itemID else { return }
            if let binding = settings.hotkeyBindings.first(where: { $0.id == id }) {
                searchText = binding.command.displayName
            } else if let spec = ActionCatalog.spec(for: id) {
                searchText = spec.title
            } else {
                return
            }
            assignmentFilter = .all
            filterTrigger = nil
            isRecordingFilterKey = false
        }
        .onAppear {
            inputMonitoringStatus = HotkeyInputMonitoringStatus(
                granted: HotkeyCenter.inputMonitoringAccessGranted()
            )
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshInputMonitoringStatus()
        }
        .onChange(of: recordingActionId) { _, _ in
            syncHotkeyRecordingState()
        }
        .onChange(of: isRecordingFilterKey) { _, _ in
            syncHotkeyRecordingState()
        }
        .onDisappear {
            guard isRecordingOrDrafting else { return }
            cancelRecording()
            controller.setHotkeysEnabled(settings.hotkeysEnabled)
        }
        .modifier(HotkeyConflictAlerts(
            conflictAlert: $conflictAlert,
            captureRejection: $captureRejection,
            settings: settings,
            onReplaced: {
                controller.updateHotkeyBindings(settings.hotkeyBindings)
                cancelRecording()
            },
            onCancelled: cancelRecording
        ))
        .confirmationDialog("Reset all hotkeys?", isPresented: $confirmsResetToDefaults) {
            Button("Reset Hotkeys", role: .destructive) {
                settings.resetHotkeysToDefaults()
                controller.updateHotkeyBindings(settings.hotkeyBindings)
                cancelRecording()
            }
            .id("Reset Hotkeys")
            Button("Cancel", role: .cancel) {}
                .id("Cancel")
        } message: {
            Text("All hotkey bindings will be restored to OmniPages defaults.")
        }
    }

    private var isRecordingOrDrafting: Bool {
        recordingActionId != nil || isRecordingFilterKey
    }
}

extension HotkeySettingsView {
    private func startChordRecording(for actionId: String) {
        isRecordingFilterKey = false
        recordingActionId = actionId
    }

    private func toggleFilterKeyRecording() {
        if isRecordingFilterKey {
            isRecordingFilterKey = false
        } else {
            recordingActionId = nil
            isRecordingFilterKey = true
        }
    }

    private func handleFilterTriggerCaptured(_ trigger: HotkeyTrigger) {
        filterTrigger = trigger
        isRecordingFilterKey = false
    }

    private func cancelFilterKeyRecording() {
        isRecordingFilterKey = false
    }

    private func handleChordCaptured(actionId: String, newTrigger: HotkeyTrigger) {
        handleTriggerCaptured(
            actionId: actionId,
            newTrigger: HotkeyBindingEditor.triggerKeepingSide(newTrigger, for: actionId, settings: settings)
        )
    }

    private func handleTriggerCaptured(actionId: String, newTrigger: HotkeyTrigger) {
        switch HotkeyBindingEditor.capture(newTrigger, for: actionId, settings: settings) {
        case .applied:
            controller.updateHotkeyBindings(settings.hotkeyBindings)
            cancelRecording()
        case let .conflict(alert):
            conflictAlert = alert
            cancelRecording()
        case let .rejected(message):
            captureRejection = message
            cancelRecording()
        }
    }

    private func clearBinding(actionId: String) {
        settings.clearBinding(for: actionId)
        controller.updateHotkeyBindings(settings.hotkeyBindings)
        cancelRecording()
    }

    private func resetBindings(actionId: String) {
        settings.resetBindings(for: actionId)
        controller.updateHotkeyBindings(settings.hotkeyBindings)
        cancelRecording()
    }

    private func setSide(actionId: String, side: ModifierSide) {
        guard let trigger = HotkeyBindingEditor.trigger(for: actionId, side: side, settings: settings) else { return }
        handleTriggerCaptured(actionId: actionId, newTrigger: trigger)
    }

    private func cancelRecording() {
        recordingActionId = nil
        isRecordingFilterKey = false
        syncHotkeyRecordingState()
    }

    private func refreshInputMonitoringStatus() {
        let status = HotkeyInputMonitoringStatus(granted: HotkeyCenter.inputMonitoringAccessGranted())
        guard status != inputMonitoringStatus else { return }
        inputMonitoringStatus = status
        controller.updateHotkeyBindings(settings.hotkeyBindings, force: true)
    }

    private func syncHotkeyRecordingState() {
        controller.setHotkeyRecordingActive(isRecordingOrDrafting)
    }
}

extension HotkeySettingsView {
    private func hyperModifierToggle(_ title: String, flag: UInt32) -> some View {
        Toggle(title, isOn: Binding(
            get: { settings.hyperKeyModifiers.contains(flag) },
            set: { included in
                guard let updated = settings.hyperKeyModifiers.setting(flag, included: included) else { return }
                settings.hyperKeyModifiers = updated
            }
        ))
        .disabled(
            settings.hyperKeyModifiers.contains(flag)
                && settings.hyperKeyModifiers.modifierCount <= HyperKeyModifiers.minimumModifierCount
        )
        .accessibilityLabel("Hyper includes \(title)")
    }
}
