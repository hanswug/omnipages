// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

@MainActor
final class NiriCapturedPicture {
    let key: NiriPictureCaptureKey
    var image: CGImage?
    var task: Task<Void, Never>?

    init(key: NiriPictureCaptureKey, image: CGImage? = nil) {
        self.key = key
        self.image = image
    }
}
