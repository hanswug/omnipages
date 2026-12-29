// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import SwiftUI

struct CommandPaletteSettingsTab: View {
    @Bindable var settings: SettingsStore

    var body: some View {
        Form {
            Section("Favorites") {
                SettingsCaption(
                    "Pin a command with ⌘D or from its right-click menu. Pinned commands come first, "
                        + "in the order you pinned them."
                )
            }
            .id("Favorites")
        }
        .formStyle(.grouped)
    }
}
