// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import SwiftUI

extension View {
    @ViewBuilder
    func omniGlassEffect<S: Shape>(in shape: S, prominent: Bool = false) -> some View {
        if prominent {
            self.glassEffect(.regular.tint(.accentColor), in: shape)
        } else {
            self.glassEffect(.regular, in: shape)
        }
    }
}
