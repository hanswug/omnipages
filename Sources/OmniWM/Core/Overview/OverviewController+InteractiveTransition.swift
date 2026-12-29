// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

extension OverviewController {
    func installAnimation(
        _ transition: OverviewNativeTransition,
        on displayId: CGDirectDisplayID,
        completion: OverviewAnimationCompletion
    ) -> Bool {
        windowSession.installAnimation(transition, on: displayId, completion: completion)
    }

    func cancelAnimations() {
        windowSession.cancelAnimations()
    }

    func reverseClosingTransition() {
        guard case .closing = state else { return }
        resumeOpening()
        activateForInteraction()
        if motionPolicy.animationsEnabled {
            animator?.startOpenAnimation(displayIds: windowSession.displayIds)
        } else {
            animator?.settle(at: 1)
        }
    }

    func invalidateDeferredActionsForServiceStop() {
        focusSession.advancePostCloseHandoffGeneration()
        focusSession.pendingDismissReason = .externalDeactivation
        focusSession.pendingFocusTargetWindow = nil
        focusSession.pendingPostCloseHandoffValidity = nil
        guard state.isOpen else { return }
        completeCloseTransition(targetWindow: nil)
    }
}
