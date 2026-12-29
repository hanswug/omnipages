// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

struct SettingsSourceTable: Sendable, Equatable {
    struct Item: Sendable, Equatable {
        let key: String?
        let listIndex: Int?
        let indexToken: Range<Int>?
        let bytes: Range<Int>
        let value: Range<Int>
        let separator: Range<Int>?
    }

    let bytes: Range<Int>
    let items: [Item]
}
