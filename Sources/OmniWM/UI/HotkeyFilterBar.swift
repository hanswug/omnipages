// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import SwiftUI

struct HotkeyFilterBar: View {
    @Binding var searchText: String
    @Binding var filter: HotkeySettingsDisplayModel.Filter
    @Binding var filterTrigger: HotkeyTrigger?
    let isRecordingFilterKey: Bool
    let onToggleFilterKeyRecording: () -> Void
    let onCaptureFilterTrigger: (HotkeyTrigger) -> Void
    let onCancelFilterKeyRecording: () -> Void

    private var hasSearchOrKeyFilter: Bool {
        !searchText.isEmpty || filterTrigger != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if isRecordingFilterKey {
                    KeyRecorderView(
                        accessibilityLabel: "Recording shortcut filter",
                        allowsBareKeys: true,
                        allowsMouseButtons: true,
                        onCapture: onCaptureFilterTrigger,
                        onCancel: onCancelFilterKeyRecording
                    )
                    .frame(maxWidth: .infinity, minHeight: 28)
                    .accessibilityHint("Press Escape to cancel recording")
                } else {
                    searchField
                }

                keyboardFilterButton
            }

            HStack(spacing: 6) {
                ForEach(HotkeySettingsDisplayModel.Filter.allCases) { option in
                    filterPill(option)
                }
            }
        }
        // Shortcuts are paused while this listens, so it must not go on listening unseen.
        .onDisappear(perform: stopListening)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            stopListening()
        }
    }

    private func stopListening() {
        guard isRecordingFilterKey else { return }
        onCancelFilterKeyRecording()
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            if let filterTrigger {
                keyFilterToken(filterTrigger)
            }

            TextField("Filter…", text: $searchText)
                .textFieldStyle(.plain)
                .accessibilityLabel("Filter hotkeys")

            if hasSearchOrKeyFilter {
                Button {
                    searchText = ""
                    filterTrigger = nil
                } label: {
                    Label("Clear filter", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Clear filter")
                .accessibilityLabel("Clear hotkey filter")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(minHeight: 28)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }

    private func keyFilterToken(_ trigger: HotkeyTrigger) -> some View {
        let display = HotkeySettingsDisplayModel.displayString(for: trigger)
        let readable = HotkeySettingsDisplayModel.humanReadableString(for: trigger)
        return Button {
            filterTrigger = nil
        } label: {
            HStack(spacing: 4) {
                Text(display)
                    .font(.subheadline)
                    .lineLimit(1)

                Image(systemName: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Color.secondary.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
        .help("Remove shortcut filter")
        .accessibilityLabel("Remove shortcut filter \(readable)")
    }

    @ViewBuilder
    private var keyboardFilterButton: some View {
        let label = isRecordingFilterKey ? "Stop filtering by shortcut" : "Filter by shortcut"
        let helpText = isRecordingFilterKey ? "Stop recording shortcut filter" : "Filter by pressing a shortcut"
        if isRecordingFilterKey {
            Button(action: onToggleFilterKeyRecording) {
                Label(label, systemImage: "keyboard")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.borderedProminent)
            .help(helpText)
            .accessibilityLabel(label)
        } else {
            Button(action: onToggleFilterKeyRecording) {
                Label(label, systemImage: "keyboard")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(.bordered)
            .help(helpText)
            .accessibilityLabel(label)
        }
    }

    private func filterPill(_ option: HotkeySettingsDisplayModel.Filter) -> some View {
        let isSelected = filter == option
        return Button {
            filter = option
        } label: {
            Text(option.title)
                .font(.subheadline)
                .foregroundStyle(Color(nsColor: isSelected ? .alternateSelectedControlTextColor : .labelColor))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    isSelected ? Color.accentColor : Color.secondary.opacity(0.12),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(option.title) hotkeys")
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityAddTraits(isSelected ? .isSelected : .isButton)
    }
}
