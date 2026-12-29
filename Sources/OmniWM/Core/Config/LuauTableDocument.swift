// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

// A settings file's text, what it is worth and where everything in it is written.
struct LuauTableDocument: Sendable {
    typealias Field = SettingsField

    let source: Data
    private let reading: SettingsReading

    var sourceValue: SettingsLuauValue {
        reading.value
    }

    var tables: [[String]: SettingsSourceTable] {
        reading.tables
    }

    var fields: [[String]: Field] {
        reading.fields
    }

    var formulas: [[String]: [SettingsCodeSite]] {
        reading.formulas
    }

    var comments: [Range<Int>] {
        reading.comments
    }

    var hasFormulas: Bool {
        !formulas.isEmpty
    }

    init(_ source: Data, filename: String = "settings.luau") throws {
        self.source = source
        do {
            reading = try SettingsReader.read(source)
        } catch {
            throw SettingsLuauError(message: "\(filename):\(error.line): \(error.message)")
        }
    }
}
