// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import SwiftUI

extension StatusMenuItem {
    var title: String {
        switch self {
        case .settings: "Settings"
        case .appRules: "App Rules"
        case .advanced: "Advanced"
        case .diagnostics: "Diagnostics"
        case .helpLinks: "Help & Links"
        }
    }

    var icon: String {
        switch self {
        case .settings: "gearshape"
        case .appRules: "slider.horizontal.3"
        case .advanced: "slider.horizontal.3"
        case .diagnostics: "stethoscope"
        case .helpLinks: "questionmark.circle"
        }
    }
}
