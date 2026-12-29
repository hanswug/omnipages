// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import SwiftUI

struct TrackpadGesturesSettingsPanel: View {
    @Bindable var settings: SettingsStore

    var body: some View {
        Section("Trackpad Gestures") {
            SettingsCaption(
                "Choose fingers for each action. You can configure a gesture before turning it on."
            )
            columnScrollRow
        }
        sharedControls
    }

    private var columnScrollRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            DisclosureGroup {
                columnDetails
                    .padding(.top, 8)
            } label: {
                HStack(spacing: 12) {
                    Text("Scroll columns")
                        .fontWeight(.medium)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Picker("Scroll columns fingers", selection: Bindable(settings.gestures).fingerCount) {
                        ForEach([ThreeOrFourFingerCount.three, .four], id: \.self) { fingers in
                            Text("\(fingers.rawValue) fingers").tag(fingers)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 112)
                    .accessibilityIdentifier("gesture-columns-fingers")
                    .settingsField(.gesturesFingerCount)
                    Toggle("Scroll columns", isOn: Bindable(settings.gestures).scrollEnabled)
                        .toggleStyle(.switch)
                        .labelsHidden()
                        .frame(width: 80, alignment: .trailing)
                        .accessibilityIdentifier("gesture-columns-enabled")
                        .settingsField(.gesturesScrollEnabled)
                }
            }
            .accessibilityLabel("Scroll columns details")
            SettingsCaption("Scroll along the Niri layout direction. Also enables modified mouse-wheel scrolling.")
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
    }

    private var columnDetails: some View {
        Group {
            SettingsSliderRow(
                field: .init(.gesturesScrollSensitivity),
                label: "Scroll sensitivity",
                value: Bindable(settings.gestures).scrollSensitivity,
                range: 0.1 ... 100.0,
                step: 0.1,
                valueText: "\(settings.gestures.scrollSensitivity.formatted(.number.precision(.fractionLength(1))))x"
            )
            Picker("Trackpad scroll style", selection: Bindable(settings.gestures).trackpadScrollStyle) {
                ForEach(TrackpadScrollStyle.allCases) { style in
                    Text(style.localizedDisplayName).tag(style)
                }
            }
            .settingsField(.gesturesTrackpadScrollStyle)
            SettingsCaption(
                settings.gestures.trackpadScrollStyle == .momentum
                    ? "Free inertial scrolling with rubber-band edges."
                    : "Scroll snaps to the nearest column."
            )
            Picker("Mouse scroll modifier", selection: Bindable(settings.gestures).scrollModifierKey) {
                ForEach(ScrollModifierKey.allCases, id: \.self) { key in
                    Text(key.localizedDisplayName).tag(key)
                }
            }
            .settingsField(.gesturesScrollModifierKey)
            SettingsCaption(
                "Hold this modifier and scroll the mouse wheel to scroll columns. Turning off Scroll columns disables both trackpad and modified mouse-wheel column scrolling."
            )
            SettingsSliderRow(
                field: .init(.gesturesMouseWheelSensitivity),
                label: "Mouse wheel sensitivity",
                value: Bindable(settings.gestures).mouseWheelSensitivity,
                range: GestureSettings.mouseWheelSensitivityRange,
                step: 0.1,
                valueText: "\(settings.gestures.mouseWheelSensitivity.formatted(.number.precision(.fractionLength(1))))x"
            )
            .id("Mouse wheel sensitivity")
            SettingsCaption(
                "Increase to switch columns with less wheel movement. Affects smooth mouse-wheel navigation only. Trackpad gestures and normal app scrolling are unchanged."
            )
        }
    }

    private var sharedControls: some View {
        Section("Shared Gesture Controls") {
            Toggle("Invert Direction (Natural)", isOn: Bindable(settings.gestures).invertDirection)
                .settingsField(.gesturesInvertDirection)
            SettingsCaption(
                settings.gestures.invertDirection
                    ? "Affects column scrolling. Swipe right = scroll right."
                    : "Affects column scrolling. Swipe right = scroll left."
            )
        }
    }
}
