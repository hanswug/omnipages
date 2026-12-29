// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

struct NiriContainerSizingState: Codable, Equatable, Sendable {
    let width: ProportionalSize
    let presetWidthIndex: Int?
    let isFullWidth: Bool
    let savedWidth: ProportionalSize?
    let hasManualSingleWindowWidthOverride: Bool
    let height: ProportionalSize
    let isFullHeight: Bool
    let savedHeight: ProportionalSize?
    let hasManualSingleWindowHeightOverride: Bool

    init(
        width: ProportionalSize,
        presetWidthIndex: Int?,
        isFullWidth: Bool,
        savedWidth: ProportionalSize?,
        hasManualSingleWindowWidthOverride: Bool,
        height: ProportionalSize = .default,
        isFullHeight: Bool = false,
        savedHeight: ProportionalSize? = nil,
        hasManualSingleWindowHeightOverride: Bool = false
    ) {
        self.width = width
        self.presetWidthIndex = presetWidthIndex
        self.isFullWidth = isFullWidth
        self.savedWidth = savedWidth
        self.hasManualSingleWindowWidthOverride = hasManualSingleWindowWidthOverride
        self.height = height
        self.isFullHeight = isFullHeight
        self.savedHeight = savedHeight
        self.hasManualSingleWindowHeightOverride = hasManualSingleWindowHeightOverride
    }
}

struct PersistedNiriColumnState: Codable, Equatable, Sendable {
    let displayMode: ColumnDisplay
    let activeTileIndex: Int
    let width: ProportionalSize
    let presetWidthIndex: Int?
    let isFullWidth: Bool
    let savedWidth: ProportionalSize?
    let hasManualSingleWindowWidthOverride: Bool
    let height: ProportionalSize
    let isFullHeight: Bool
    let savedHeight: ProportionalSize?
    let hasManualSingleWindowHeightOverride: Bool

    init(
        displayMode: ColumnDisplay,
        activeTileIndex: Int,
        width: ProportionalSize,
        presetWidthIndex: Int?,
        isFullWidth: Bool,
        savedWidth: ProportionalSize?,
        hasManualSingleWindowWidthOverride: Bool,
        height: ProportionalSize = .default,
        isFullHeight: Bool = false,
        savedHeight: ProportionalSize? = nil,
        hasManualSingleWindowHeightOverride: Bool = false
    ) {
        self.displayMode = displayMode
        self.activeTileIndex = activeTileIndex
        self.width = width
        self.presetWidthIndex = presetWidthIndex
        self.isFullWidth = isFullWidth
        self.savedWidth = savedWidth
        self.hasManualSingleWindowWidthOverride = hasManualSingleWindowWidthOverride
        self.height = height
        self.isFullHeight = isFullHeight
        self.savedHeight = savedHeight
        self.hasManualSingleWindowHeightOverride = hasManualSingleWindowHeightOverride
    }

    var containerSizingState: NiriContainerSizingState {
        NiriContainerSizingState(
            width: width,
            presetWidthIndex: presetWidthIndex,
            isFullWidth: isFullWidth,
            savedWidth: savedWidth,
            hasManualSingleWindowWidthOverride: hasManualSingleWindowWidthOverride,
            height: height,
            isFullHeight: isFullHeight,
            savedHeight: savedHeight,
            hasManualSingleWindowHeightOverride: hasManualSingleWindowHeightOverride
        )
    }
}

struct PersistedNiriWindowState: Codable, Equatable, Sendable {
    let sizingMode: SizingMode
    let height: WeightedSize
    let savedHeight: WeightedSize?
    let windowWidth: WeightedSize
}

struct PersistedNiriPlacement: Codable, Equatable, Sendable {
    let columnIndex: Int
    let tileIndex: Int
    let column: PersistedNiriColumnState
    let window: PersistedNiriWindowState

    var hasColumnPosition: Bool {
        columnIndex >= 0 && tileIndex >= 0
    }

    var withoutColumnPosition: PersistedNiriPlacement {
        PersistedNiriPlacement(columnIndex: -1, tileIndex: -1, column: column, window: window)
    }
}

struct PersistedDwindleSplitStep: Codable, Equatable, Sendable {
    let orientation: DwindleOrientation
    let ratio: CGFloat
    let childIndex: Int
}

struct PersistedDwindlePlacement: Codable, Equatable, Sendable {
    let steps: [PersistedDwindleSplitStep]
    let memberIndex: Int
    let isActiveMember: Bool

    func preservingPrunedSteps(of stored: PersistedDwindlePlacement?) -> PersistedDwindlePlacement {
        guard let stored, steps.count < stored.steps.count else { return self }
        var remaining = stored.steps[...]
        for step in steps {
            guard let index = remaining.firstIndex(of: step) else { return self }
            remaining = remaining[(index + 1)...]
        }
        return PersistedDwindlePlacement(steps: stored.steps, memberIndex: memberIndex, isActiveMember: isActiveMember)
    }
}
