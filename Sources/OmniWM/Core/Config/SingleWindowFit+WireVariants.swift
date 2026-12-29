// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

extension SingleWindowFit: SettingsWireVariants {
    static var settingsWireVariants: [SettingsWireVariant] {
        [.sample(.string(fullScreen.serialized))]
    }
}
