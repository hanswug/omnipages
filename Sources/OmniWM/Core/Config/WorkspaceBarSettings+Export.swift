// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

extension WorkspaceBarSettings {
    func export() -> SettingsExport.WorkspaceBar {
        SettingsExport.WorkspaceBar(
            enabled: enabled,
            showLabels: showLabels,
            showFloatingWindows: showFloatingWindows,
            position: position,
            notchMode: notchMode,
            fillLeftOfNotchWidth: fillLeftOfNotchWidth,
            deduplicateAppIcons: deduplicateAppIcons,
            hideEmptyWorkspaces: hideEmptyWorkspaces,
            excludedBundleIDs: SettingsExport.WorkspaceBar.sortedExcludedBundleIDs(
                excludedBundleIDs
            ),
            iconOverrides: iconOverrides,
            reserveLayoutSpace: reserveLayoutSpace,
            autoHide: autoHide,
            edgeReveal: edgeReveal,
            autoHideRevealDelayMilliseconds: autoHideRevealDelayMilliseconds,
            autoHideHideDelayMilliseconds: autoHideHideDelayMilliseconds,
            revealModifier: revealModifier,
            revealHoldMilliseconds: revealHoldMilliseconds,
            hideInNativeFullscreen: hideInNativeFullscreen,
            height: height,
            backgroundOpacity: backgroundOpacity,
            transparentBackground: transparentBackground,
            solidBlackBackground: solidBlackBackground,
            xOffset: xOffset,
            yOffset: yOffset,
            accentColor: accentColor,
            textColor: textColor,
            backgroundColor: backgroundColor
        )
    }
}
