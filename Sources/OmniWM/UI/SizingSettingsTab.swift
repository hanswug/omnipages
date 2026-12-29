// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import SwiftUI

struct SizingSettingsTab: View {
    @Bindable var settings: SettingsStore
    @Bindable var controller: WMController

    var body: some View {
        let presets = settings.sizing.presets

        Form {
            Section("Size Presets") {
                ForEach(presets.indices, id: \.self) { index in
                    LabeledContent("Preset \(index + 1)") {
                        HStack {
                            TextField("Preset \(index + 1)", value: Binding(
                                get: { Int(presets[index] * 100) },
                                set: { newPercent in
                                    editPresets(keeping: presets.indices.map(Optional.some)) {
                                        $0[index] = Double(min(100, max(5, newPercent))) / 100.0
                                    }
                                }
                            ), format: .number)
                                .labelsHidden()
                                .textFieldStyle(.bordered)
                                .frame(width: 48)
                                .multilineTextAlignment(.trailing)
                                .accessibilityLabel("Preset \(index + 1) size")
                            Text("%")
                                .foregroundStyle(.secondary)
                            Button(role: .destructive) {
                                editPresets(keeping: presets.indices.filter { $0 != index }.map(Optional.some)) {
                                    $0.remove(at: index)
                                }
                            } label: {
                                Label("Remove preset \(index + 1)", systemImage: "minus.circle")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.borderless)
                            .help("Remove preset \(index + 1)")
                            .disabled(settings.sizing.presets.count <= 2)
                        }
                    }
                    .settingsField(.sizingPresets, index: index)
                }

                HStack {
                    Button("Add Preset") {
                        editPresets(keeping: presets.indices.map(Optional.some) + [nil]) { $0.append(0.5) }
                    }
                    .id("Add Preset")
                    Button("Reset Presets") {
                        settings.sizing.presets = SizingSettings.defaultPresets
                        controller.updateNiriConfig(sizePresets: settings.sizing.presets)
                    }
                    .id("Reset Presets")
                }
                .settingsField(.sizingPresets)
                SettingsCaption(
                    "Widths and heights step through these in order, in columns and in Dwindle, and start over after the last one. In Dwindle a preset is the window’s share of its split."
                )
            }
            .id("Size Presets")

            Section("Resize Step") {
                LabeledContent("Resize Step") {
                    HStack {
                        TextField("Resize Step", value: Bindable(settings.sizing).stepPercent, format: .number)
                            .id("Resize Step")
                            .labelsHidden()
                            .textFieldStyle(.bordered)
                            .frame(width: 48)
                            .multilineTextAlignment(.trailing)
                        Text("%")
                            .foregroundStyle(.secondary)
                    }
                }
                .settingsField(.sizingStepPercent)
                SettingsCaption("How far one press makes a window wider, narrower, taller or shorter.")
            }
        }
        .formStyle(.grouped)
        .id(settings.sizing.presets.count)
    }

    private func editPresets(keeping rows: [Int?], _ edit: (inout [Double]) -> Void) {
        var presets = settings.sizing.presets
        edit(&presets)
        settings.editList(at: ["sizing", "presets"], keeping: rows) {
            settings.sizing.presets = presets
        }
        controller.updateNiriConfig(sizePresets: settings.sizing.presets)
    }
}
