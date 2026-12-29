// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

struct RefreshPostLayoutAction {
    let workspaceSeqs: [WorkspaceDescriptor.ID: UInt64]
    let domains: InvalidationDomain
    private let action: @MainActor () -> Void
    private let invalidatedAction: (@MainActor () -> Void)?

    init(
        workspaceSeqs: [WorkspaceDescriptor.ID: UInt64] = [:],
        domains: InvalidationDomain = [.workspace, .layout, .focus, .fullscreen],
        action: @escaping @MainActor () -> Void,
        invalidatedAction: (@MainActor () -> Void)? = nil
    ) {
        self.workspaceSeqs = workspaceSeqs
        self.domains = domains
        self.action = action
        self.invalidatedAction = invalidatedAction
    }

    @MainActor
    func isCurrent(using workspaceManager: WorkspaceManager) -> Bool {
        for (workspaceId, plannedSeq) in workspaceSeqs {
            guard workspaceManager.isSeqCurrent(
                plannedSeq,
                for: workspaceId,
                domains: domains
            ) else {
                return false
            }
        }
        return true
    }

    @MainActor
    func currentWorkspaces(using workspaceManager: WorkspaceManager) -> Set<WorkspaceDescriptor.ID> {
        var current: Set<WorkspaceDescriptor.ID> = []
        for (workspaceId, plannedSeq) in workspaceSeqs
            where workspaceManager.isSeqCurrent(plannedSeq, for: workspaceId, domains: domains)
        {
            current.insert(workspaceId)
        }
        return current
    }

    func hasWorkspace(in workspaceIds: Set<WorkspaceDescriptor.ID>) -> Bool {
        guard !workspaceSeqs.isEmpty else { return false }
        for workspaceId in workspaceSeqs.keys where workspaceIds.contains(workspaceId) {
            return true
        }
        return false
    }

    func forwarded(
        by acceptedSeqs: [WorkspaceDescriptor.ID: AcceptedSeq],
        currentAtEntry: Set<WorkspaceDescriptor.ID>
    ) -> RefreshPostLayoutAction {
        var seqs = workspaceSeqs
        var changed = false
        for workspaceId in workspaceSeqs.keys {
            guard let accepted = acceptedSeqs[workspaceId],
                  currentAtEntry.contains(workspaceId),
                  accepted.domains.intersection(domains) == domains
            else {
                continue
            }
            seqs[workspaceId] = accepted.after
            changed = true
        }
        guard changed else { return self }
        return RefreshPostLayoutAction(
            workspaceSeqs: seqs,
            domains: domains,
            action: action,
            invalidatedAction: invalidatedAction
        )
    }

    @MainActor
    func runIfCurrent(using workspaceManager: WorkspaceManager) {
        guard isCurrent(using: workspaceManager) else {
            let generation = FrameEffectTraceContext.captureSessionGeneration
            if generation == 0 {
                invalidatedAction?()
            } else {
                WorkspacePostLayoutTrace.runRejection(
                    generation: generation, workspaceSeqs: workspaceSeqs, domains: domains,
                    manager: workspaceManager, invalidatedAction: invalidatedAction
                )
            }
            return
        }
        action()
    }
}

struct EffectPlan {
    var workspacePlans: [WorkspaceLayoutPlan] = []
    var effects: EffectPlanEffects = .init()
    var postLayoutActions: [RefreshPostLayoutAction] = []
}
