// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

@MainActor @Observable
final class SizingSettings {
    private nonisolated static let defaults = SettingsExport.Sizing.defaults()
    nonisolated static let stepPercentRange = 1 ... 100
    nonisolated static let defaultPresets = BuiltInSettingsDefaults.sizePresets
    @ObservationIgnored var onChange: (() -> Void)?

    var presets = SizingSettings.defaultPresets {
        didSet { onChange?() }
    }

    var stepPercent = BuiltInSettingsDefaults.resizeStepPercent {
        didSet {
            let validated = stepPercent.clamped(to: Self.stepPercentRange)
            if validated != stepPercent {
                stepPercent = validated
                return
            }
            onChange?()
        }
    }

    func change(grow: Bool) -> NiriSizeChange {
        .adjustProportion(CGFloat(stepPercent) * (grow ? 1 : -1))
    }

    var dwindleStepRatio: CGFloat {
        CGFloat(stepPercent) * DwindleSettings.physicalRatios.upperBound / 100
    }

    func export() -> SettingsExport.Sizing {
        SettingsExport.Sizing(presets: presets, stepPercent: stepPercent)
    }

    func apply(_ sizing: SettingsExport.Sizing) {
        presets = Self.validatedPresets(sizing.presets ?? Self.defaults.presets ?? Self.defaultPresets)
        stepPercent = sizing.stepPercent ?? BuiltInSettingsDefaults.resizeStepPercent
    }

    static func validatedPresets(_ presets: [Double]) -> [Double] {
        let result = presets.map { min(1.0, max(0.05, $0)) }
        return result.count < 2 ? defaultPresets : result
    }
}
