// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation
import Synchronization

struct LayoutWindowSnapshot {
    let token: WindowToken
    let constraints: WindowSizeConstraints
    let packingHints: ObservedPackingHints
    let hiddenState: HiddenState?
    let layoutReason: LayoutReason
    let nativeFullscreenOriginalToken: WindowToken?

    init(
        token: WindowToken,
        constraints: WindowSizeConstraints,
        packingHints: ObservedPackingHints = .none,
        hiddenState: HiddenState?,
        layoutReason: LayoutReason,
        nativeFullscreenOriginalToken: WindowToken? = nil
    ) {
        self.token = token
        self.constraints = constraints
        self.packingHints = packingHints
        self.hiddenState = hiddenState
        self.layoutReason = layoutReason
        self.nativeFullscreenOriginalToken = nativeFullscreenOriginalToken
    }

    var isNativeFullscreenSuspended: Bool {
        layoutReason == .nativeFullscreen
    }
}

struct LayoutMonitorSnapshot {
    let monitorId: Monitor.ID
    let displayId: CGDirectDisplayID
    let frame: CGRect
    let visibleFrame: CGRect
    let workingFrame: CGRect
    let borderSafeFillFrame: CGRect
    let fullscreenLayoutFrame: CGRect
    let scale: CGFloat
    let orientation: Monitor.Orientation

    init(
        monitorId: Monitor.ID,
        displayId: CGDirectDisplayID,
        frame: CGRect,
        visibleFrame: CGRect,
        workingFrame: CGRect,
        borderSafeFillFrame: CGRect? = nil,
        fullscreenLayoutFrame: CGRect,
        scale: CGFloat,
        orientation: Monitor.Orientation
    ) {
        self.monitorId = monitorId
        self.displayId = displayId
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.workingFrame = workingFrame
        self.borderSafeFillFrame = borderSafeFillFrame ?? fullscreenLayoutFrame
        self.fullscreenLayoutFrame = fullscreenLayoutFrame
        self.scale = scale
        self.orientation = orientation
    }
}

struct WorkspaceRefreshInput {
    let workspaceId: WorkspaceDescriptor.ID
    let monitor: LayoutMonitorSnapshot
    let windows: [LayoutWindowSnapshot]
    let excludedTokens: Set<WindowToken>
    let plannedSeq: UInt64
    let isActiveWorkspace: Bool
}

struct NiriWindowRemovalSeed {
    let removedNodeIds: [NodeId]
    let oldFrames: [WindowToken: CGRect]
    let removedColumn: Bool
}

struct NiriWorkspaceSnapshot {
    let workspaceId: WorkspaceDescriptor.ID
    let monitor: LayoutMonitorSnapshot
    let windows: [LayoutWindowSnapshot]
    let excludedTokens: Set<WindowToken>
    let plannedSeq: UInt64
    let viewportState: ViewportState
    let preferredFocusToken: WindowToken?
    let hasCompletedInitialRefresh: Bool
    let useScrollAnimationPath: Bool
    let removalSeed: NiriWindowRemovalSeed?
    let gap: CGFloat
    let niriWorkingFrame: CGRect
    let fullscreenLayoutFrame: CGRect
    let displayRefreshRate: Double
    let isActiveWorkspace: Bool
    let quietArrivalTokens: Set<WindowToken>
    var edgePictures: NiriEdgePictureState = .none
}

struct DwindleWorkspaceSnapshot {
    let workspaceId: WorkspaceDescriptor.ID
    let monitor: LayoutMonitorSnapshot
    let windows: [LayoutWindowSnapshot]
    let excludedTokens: Set<WindowToken>
    let plannedSeq: UInt64
    let preferredFocusToken: WindowToken?
    let preferredHideSide: HideSide
    let settings: ResolvedDwindleSettings
    let isActiveWorkspace: Bool
}

struct DwindleAnimationGeometryContext: Equatable {
    let monitorId: Monitor.ID
    let displayId: CGDirectDisplayID
    let workingFrame: CGRect
    let borderSafeFillFrame: CGRect
    let fullscreenLayoutFrame: CGRect
    let scale: CGFloat
    let settings: ResolvedDwindleSettings
    let tabRailWidth: CGFloat
    let tabRailEdge: TabRailPosition

    init(
        monitorId: Monitor.ID,
        displayId: CGDirectDisplayID,
        workingFrame: CGRect,
        borderSafeFillFrame: CGRect? = nil,
        fullscreenLayoutFrame: CGRect,
        scale: CGFloat,
        settings: ResolvedDwindleSettings,
        tabRailWidth: CGFloat,
        tabRailEdge: TabRailPosition
    ) {
        self.monitorId = monitorId
        self.displayId = displayId
        self.workingFrame = workingFrame
        self.borderSafeFillFrame = borderSafeFillFrame ?? fullscreenLayoutFrame
        self.fullscreenLayoutFrame = fullscreenLayoutFrame
        self.scale = scale
        self.settings = settings
        self.tabRailWidth = tabRailWidth
        self.tabRailEdge = tabRailEdge
    }
}

struct DwindleAnimationTargetCandidate {
    let workspaceId: WorkspaceDescriptor.ID
    let engineIdentifier: ObjectIdentifier
    let geometry: DwindleAnimationGeometryContext
    let targetFrames: [WindowToken: CGRect]
}

enum DwindleAnimationTargetDisposition {
    case replace(DwindleAnimationTargetCandidate)
    case clear(engineIdentifier: ObjectIdentifier, geometry: DwindleAnimationGeometryContext)
}

struct FrameMutationComponents: OptionSet, Equatable, Hashable, Sendable {
    let rawValue: UInt8

    static let position = Self(rawValue: 1 << 0)
    static let size = Self(rawValue: 1 << 1)
    static let all: Self = [.position, .size]
}

struct WidthPresetGeneration: Equatable, Sendable {
    private static let sequence = Atomic<UInt64>(0)
    static let none = Self(value: 0)

    private let value: UInt64

    static func next() -> Self {
        let value = sequence.wrappingAdd(1, ordering: .relaxed).newValue
        precondition(value != 0)
        return Self(value: value)
    }
}

struct LayoutFrameChange {
    let token: WindowToken
    let frame: CGRect
    var settledColumnAxis: Monitor.Orientation?
    var isForwardNavigationSample = false
    let components: FrameMutationComponents
    let forceApply: Bool
    let allowsTerminalRecovery: Bool
    let allowsPostConfirmationReversion: Bool
    let widthPresetGeneration: WidthPresetGeneration

    init(
        token: WindowToken,
        frame: CGRect,
        components: FrameMutationComponents = .all,
        forceApply: Bool,
        allowsTerminalRecovery: Bool = false,
        allowsPostConfirmationReversion: Bool = false,
        widthPresetGeneration: WidthPresetGeneration = .none
    ) {
        self.token = token
        self.frame = frame
        self.components = components
        self.forceApply = forceApply
        self.allowsTerminalRecovery = allowsTerminalRecovery
        self.allowsPostConfirmationReversion = allowsPostConfirmationReversion
        self.widthPresetGeneration = widthPresetGeneration
    }

    // AppKit can round origin and size independently. Round both edges in the same
    // direction at half points, even across zero, without changing the layout model.
    var applicationFrame: CGRect {
        guard let settledColumnAxis else { return frame }
        var target = frame
        switch settledColumnAxis {
        case .horizontal:
            target.origin.x = floor(frame.minX + 0.5)
            target.size.width = floor(frame.maxX + 0.5) - target.minX
        case .vertical:
            target.origin.y = floor(frame.minY + 0.5)
            target.size.height = floor(frame.maxY + 0.5) - target.minY
        }
        return target
    }

    func writing(_ frame: CGRect, components: FrameMutationComponents) -> Self {
        Self(
            token: token,
            frame: frame,
            components: components,
            forceApply: forceApply,
            allowsTerminalRecovery: allowsTerminalRecovery,
            allowsPostConfirmationReversion: allowsPostConfirmationReversion && components == .all,
            widthPresetGeneration: widthPresetGeneration
        )
    }
}

struct LayoutRestoreChange {
    let token: WindowToken
    let hiddenState: HiddenState
}

enum LayoutVisibilityChange {
    case show(WindowToken)
    case hide(WindowToken, side: HideSide)
}

struct LayoutDeferredHide {
    let token: WindowToken
    let side: HideSide
    let revealToken: WindowToken
}

struct NativeFullscreenSlotProjection: Equatable {
    let currentToken: WindowToken
    let frame: CGRect
    let visible: Bool
}

struct TabRailGeometryCommand: Equatable {
    let key: TabRailKey
    let tileFrame: CGRect
    let visibleTileFrame: CGRect
    var orderingWindowId: Int?
    var displayFrame: CGRect?
}

// `frameChanges` imply active, restore-eligible windows for this pass.
// `visibilityChanges` are reserved for explicit hide/show transitions.
struct WorkspaceLayoutDiff {
    var frameChanges: [LayoutFrameChange] = []
    var visibilityChanges: [LayoutVisibilityChange] = []
    var restoreChanges: [LayoutRestoreChange] = []
    var deferredHides: [LayoutDeferredHide] = []
    var edgeHiddenFrames: [WindowToken: CGRect] = [:]
    var picturePreparation: NiriPicturePreparation?
    var nativeFullscreenSlots: [WindowToken: NativeFullscreenSlotProjection] = [:]
    var tabRailGeometryCommands: [TabRailGeometryCommand] = []
}

struct WorkspaceSessionPatch {
    let workspaceId: WorkspaceDescriptor.ID
    var viewportState: ViewportState?
    var rememberedFocusToken: WindowToken?
    var plannedSeq: UInt64 = 0
}

enum AnimationDirective {
    case none
    case startNiriScroll(workspaceId: WorkspaceDescriptor.ID)
    case startDwindleAnimation(workspaceId: WorkspaceDescriptor.ID, monitorId: Monitor.ID)
    case activateWindow(token: WindowToken)
}

struct RefreshVisibilityEffect: Equatable {}

struct EffectPlanEffects {
    var visibility: RefreshVisibilityEffect?
    var focusValidationWorkspaceIds: [WorkspaceDescriptor.ID] = []
    var focusValidationPreferredTokens: [WorkspaceDescriptor.ID: WindowToken] = [:]
    var suppressWindowActivation: Bool = false
    var markInitialRefreshComplete: Bool = false
    var drainDeferredCreatedWindows: Bool = false
    var subscribeManagedWindows: Bool = false
}

struct WorkspaceLayoutPlan {
    let workspaceId: WorkspaceDescriptor.ID
    let monitor: LayoutMonitorSnapshot
    var sessionPatch: WorkspaceSessionPatch
    var diff: WorkspaceLayoutDiff
    var niriRestorePlacements: [WindowToken: PersistedNiriPlacement] = [:]
    var quietArrivalTokens: Set<WindowToken> = []
    var dwindleRestorePlacements: [WindowToken: PersistedDwindlePlacement] = [:]
    var animationDirectives: [AnimationDirective] = []
    var dwindleAnimationTargetDisposition: DwindleAnimationTargetDisposition?
    var isAnimationTick = false
    var isInteractiveResize = false
    var isActiveWorkspace = true
    var isSlideInFlight = false
}

struct AcceptedSeq {
    let after: UInt64
    let domains: InvalidationDomain
}
