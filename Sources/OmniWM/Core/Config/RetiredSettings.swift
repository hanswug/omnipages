// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

// Settings an earlier release wrote and this one no longer has. A file that names one still loads:
// the value is ignored and its text stays as it is. Any other unknown key is refused.
enum RetiredSettings {
    // Dotted paths, without list indices: a key in the rows of a list is "list.key".
    static let paths: Set<String> = Set(
        ["workspaceBar", "monitorBarOverrides"].flatMap { table in
            ["fullWidth", "fullWidthIgnoresDock", "fullWidthNotchMode", "windowLevel"].map { "\(table).\($0)" }
        } + ["appRules.initialContainerPrimarySpan", "appRules.minWidth", "appRules.minHeight"]
    )

    static func contains(_ path: [any CodingKey]) -> Bool {
        paths.contains(path.filter { $0.intValue == nil }.map(\.stringValue).joined(separator: "."))
    }
}
