// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import CoreGraphics

extension Monitor.ID {
    static let fallback = Self(displayId: CGMainDisplayID())
}

extension Monitor {
    static func current() -> [Monitor] {
        let screens = NSScreen.screens
        var menuBar = MenuBarInsetSample(autoHides: MenuBarInsetSample.autohidePreference == true)
        let mainDisplayId = Self.mainDisplayId { screens.first { $0.frame.origin == .zero }?.displayId }
        let monitors = screens.compactMap { screen -> Monitor? in
            guard let displayId = screen.displayId else {
                FallbackFiringRecorder.shared.note(.monitor, "nsScreenDisplayIdNil")
                return nil
            }
            let safeAreaTop = screen.safeAreaInsets.top
            return Monitor(
                id: ID(displayId: displayId),
                displayId: displayId,
                frame: screen.frame,
                visibleFrame: menuBar.visibleFrame(
                    screen.visibleFrame,
                    screen: screen.frame,
                    safeAreaTop: safeAreaTop,
                    displayBounds: CGDisplayBounds(displayId)
                ),
                hasNotch: safeAreaTop > 0,
                notchRange: notchRange(of: screen),
                notchHeight: safeAreaTop,
                backingScale: screen.backingScaleFactor,
                name: screen.localizedName,
                displayUUID: SkyLight.displayUUID(for: displayId),
                isMain: isMain(displayId: displayId, frame: screen.frame, mainDisplayId: mainDisplayId)
            )
        }
        return discardingAmbiguousDisplayUUIDs(in: monitors)
    }

    static func mainDisplayId(
        native: CGDirectDisplayID = CGMainDisplayID(),
        originScreenDisplayId: () -> CGDirectDisplayID? = {
            NSScreen.screens.first { $0.frame.origin == .zero }?.displayId
        }
    ) -> CGDirectDisplayID? {
        native != 0 ? native : originScreenDisplayId()
    }

    static func backingScaleFactor(for displayId: CGDirectDisplayID) -> CGFloat? {
        NSScreen.screens.first(where: { $0.displayId == displayId })?.backingScaleFactor
    }

    static func refreshRate(for displayId: CGDirectDisplayID) -> Double {
        guard let mode = CGDisplayCopyDisplayMode(displayId), mode.refreshRate > 0 else {
            FallbackFiringRecorder.shared.note(.monitor, "refreshRateFallback60")
            return 60.0
        }
        return mode.refreshRate
    }

    static func fallback() -> Monitor {
        if NSScreen.main == nil {
            FallbackFiringRecorder.shared.note(.monitor, "nsScreenMainNil")
        }
        let frame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let displayId = NSScreen.main?.displayId ?? CGMainDisplayID()
        let hasNotch = NSScreen.main?.safeAreaInsets.top ?? 0 > 0
        return Monitor(
            id: .fallback,
            displayId: displayId,
            frame: frame,
            visibleFrame: frame,
            hasNotch: hasNotch,
            notchRange: NSScreen.main.flatMap { notchRange(of: $0) },
            notchHeight: NSScreen.main?.safeAreaInsets.top ?? 0,
            backingScale: NSScreen.main?.backingScaleFactor ?? 1,
            name: "Fallback"
        )
    }

    private static func notchRange(of screen: NSScreen) -> ClosedRange<CGFloat>? {
        guard let left = screen.auxiliaryTopLeftArea,
              let right = screen.auxiliaryTopRightArea,
              left.maxX < right.minX
        else {
            return nil
        }
        return left.maxX ... right.minX
    }
}

extension NSScreen {
    var displayId: CGDirectDisplayID? {
        cgDirectDisplayID
    }
}
