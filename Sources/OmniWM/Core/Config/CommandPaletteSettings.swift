// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
import Observation

extension SettingsExport {
    struct CommandPalette: Codable, Equatable {
        // Command ids, in the order they were pinned. An id nothing answers to is kept.
        var pinned: [String] = []
    }
}

extension SettingsExport.CommandPalette {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pinned = try container.decodeIfPresent([String].self, forKey: .pinned) ?? []
    }
}

@MainActor @Observable
final class CommandPaletteSettings {
    private nonisolated static let defaults = SettingsExport.CommandPalette()
    @ObservationIgnored var onChange: (() -> Void)?

    var pinned = CommandPaletteSettings.defaults.pinned {
        didSet { if pinned != oldValue { onChange?() } }
    }

    func togglePin(_ id: String) {
        if pinned.contains(id) {
            pinned.removeAll { $0 == id }
        } else {
            pinned.append(id)
        }
    }

    // Swaps with the neighbour among `shown`, so ids that show no row don't eat a step.
    func movePin(_ id: String, by step: Int, among shown: [String]) {
        let visible = pinned.filter(shown.contains)
        guard let from = visible.firstIndex(of: id), visible.indices.contains(from + step),
              let first = pinned.firstIndex(of: id), let second = pinned.firstIndex(of: visible[from + step])
        else { return }
        pinned.swapAt(first, second)
    }

    func export() -> SettingsExport.CommandPalette {
        SettingsExport.CommandPalette(pinned: pinned)
    }

    func apply(_ values: SettingsExport.CommandPalette) {
        pinned = values.pinned
    }
}
