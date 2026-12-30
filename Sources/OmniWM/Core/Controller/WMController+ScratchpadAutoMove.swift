// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import CoreGraphics

@MainActor
final class ScratchpadFitMemory {
    var table = ScratchpadFitTable<WindowToken>()
    var lateSettleDelay: Duration = .milliseconds(500)
    var isMouseButtonDown: () -> Bool = { NSEvent.pressedMouseButtons != 0 }
    var lateSettleTasks: [ScratchpadIndex: Task<Void, Never>] = [:]
    var showGenerations: [ScratchpadIndex: UInt64] = [:]
    var retriedShowGenerations: [ScratchpadIndex: UInt64] = [:]
    var activeBatches: [ScratchpadIndex: ScratchpadSettleBatch] = [:]

    var records: [WindowToken: ScratchpadFitRecord] {
        get { table.records }
        set { table.records = newValue }
    }

    func nextGeneration(for index: ScratchpadIndex) -> UInt64 {
        cancelSettle(for: index)
        let generation = (showGenerations[index] ?? 0) &+ 1
        showGenerations[index] = generation
        return generation
    }

    func cancelSettle(for index: ScratchpadIndex) {
        lateSettleTasks.removeValue(forKey: index)?.cancel()
        activeBatches.removeValue(forKey: index)
        showGenerations[index] = (showGenerations[index] ?? 0) &+ 1
    }
}

struct ScratchpadShowPlan {
    let index: ScratchpadIndex
    let generation: UInt64
    let area: CGRect
    let move: SettingsExport.ScratchpadAutoMove
    let requested: [WindowToken: CGRect]
}

@MainActor
final class ScratchpadSettleBatch {
    let plan: ScratchpadShowPlan
    let monitor: Monitor
    let orderedTokens: [WindowToken]
    private var pendingTokens: Set<WindowToken>
    private var confirmedFrames: [WindowToken: CGRect] = [:]
    private var settled = false

    init(plan: ScratchpadShowPlan, monitor: Monitor, orderedTokens: [WindowToken]) {
        self.plan = plan
        self.monitor = monitor
        self.orderedTokens = orderedTokens
        pendingTokens = Set(orderedTokens)
    }

    func recordAnswer(_ frame: CGRect, for token: WindowToken) {
        guard !settled else { return }
        confirmedFrames[token] = frame
    }

    func markCompleted(_ token: WindowToken, frame: CGRect? = nil) -> Bool {
        guard !settled else { return false }
        if let frame {
            confirmedFrames[token] = frame
        }
        pendingTokens.remove(token)
        guard pendingTokens.isEmpty else { return false }
        settled = true
        return true
    }

    func confirmedFrameMap() -> [WindowToken: CGRect] {
        confirmedFrames
    }
}

extension WMController {
    func cancelScratchpadSettle(for index: ScratchpadIndex) {
        scratchpadFit.cancelSettle(for: index)
    }

    func recordScratchpadRevealAnswer(
        _ frame: CGRect,
        for token: WindowToken,
        in index: ScratchpadIndex
    ) {
        scratchpadFit.activeBatches[index]?.recordAnswer(frame, for: token)
    }

    func beginScratchpadSettleBatch(
        plan: ScratchpadShowPlan,
        monitor: Monitor,
        orderedTokens: [WindowToken]
    ) -> ScratchpadSettleBatch {
        let batch = ScratchpadSettleBatch(plan: plan, monitor: monitor, orderedTokens: orderedTokens)
        scratchpadFit.activeBatches[plan.index] = batch
        return batch
    }

    func completeScratchpadSettleMember(
        _ token: WindowToken,
        frame: CGRect?,
        batch: ScratchpadSettleBatch
    ) {
        guard scratchpadFit.showGenerations[batch.plan.index] == batch.plan.generation else { return }
        guard batch.markCompleted(token, frame: frame) else { return }
        if scratchpadFit.activeBatches[batch.plan.index] === batch {
            scratchpadFit.activeBatches.removeValue(forKey: batch.plan.index)
        }
        settleRevealedScratchpad(
            batch.orderedTokens,
            plan: batch.plan,
            monitor: batch.monitor,
            confirmedFrames: batch.confirmedFrameMap()
        )
    }

    @discardableResult
    func moveRevealingScratchpad(
        _ entries: [WindowState],
        in index: ScratchpadIndex,
        on workspaceId: WorkspaceDescriptor.ID,
        monitor: Monitor
    ) -> ScratchpadShowPlan? {
        let move = settings.scratchpadAutoMove(for: index.rawValue)
        guard settings.scratchpadAutoMove, move.acts else { return nil }
        let generation = scratchpadFit.nextGeneration(for: index)
        scratchpadFit.table.prune {
            workspaceManager.isScratchpadToken($0) && workspaceManager.entry(for: $0) != nil
        }
        let area = scratchpadMoveArea(for: workspaceId, on: monitor, outerGaps: move.outerGaps)
        let members = entries.compactMap { entry -> (key: WindowToken, frame: CGRect)? in
            guard entry.mode == .floating,
                  let frame = workspaceManager.resolvedFloatingFrame(for: entry.token, preferredMonitor: monitor)
            else { return nil }
            return (entry.token, frame)
        }
        guard !members.isEmpty else { return nil }
        let placed = scratchpadFit.table.plan(members, in: area, move: move)
        var requested: [WindowToken: CGRect] = [:]
        requested.reserveCapacity(members.count)
        for (member, frame) in zip(members, placed) {
            requested[member.key] = frame
            if frame != member.frame {
                workspaceManager.updateFloatingGeometry(frame: frame, for: member.key, referenceMonitor: monitor)
            }
        }
        return ScratchpadShowPlan(
            index: index,
            generation: generation,
            area: area,
            move: move,
            requested: requested
        )
    }

    func settleRevealedScratchpad(
        _ tokens: [WindowToken],
        plan: ScratchpadShowPlan?,
        monitor: Monitor,
        confirmedFrames: [WindowToken: CGRect] = [:]
    ) {
        guard let plan, settings.scratchpadAutoMove, plan.move.acts else { return }
        guard scratchpadFit.showGenerations[plan.index] == plan.generation else { return }
        let liveTokens = tokens.filter { token in
            workspaceManager.scratchpadIndex(for: token) == plan.index
                && workspaceManager.hiddenState(for: token) == nil
                && workspaceManager.entry(for: token)?.mode == .floating
        }
        guard !liveTokens.isEmpty else { return }
        let moves = scratchpadFit.table.settle(
            liveTokens,
            answers: confirmedFrames,
            requested: plan.requested,
            in: plan.area,
            move: plan.move
        )
        applyScratchpadSettleMoves(moves, monitor: monitor)
        scheduleScratchpadLateSettle(
            tokens: liveTokens,
            plan: plan,
            monitor: monitor,
            handEditVersion: scratchpadFit.table.handEditVersion
        )
    }

    private func scheduleScratchpadLateSettle(
        tokens: [WindowToken],
        plan: ScratchpadShowPlan,
        monitor: Monitor,
        handEditVersion: UInt64
    ) {
        scratchpadFit.lateSettleTasks.removeValue(forKey: plan.index)?.cancel()
        let delay = scratchpadFit.lateSettleDelay
        scratchpadFit.lateSettleTasks[plan.index] = Task { @MainActor [weak self] in
            if delay > .zero {
                try? await Task.sleep(for: delay)
            }
            guard let self, !Task.isCancelled else { return }
            self.scratchpadFit.lateSettleTasks.removeValue(forKey: plan.index)
            self.runScratchpadLateSettle(
                tokens: tokens,
                plan: plan,
                monitor: monitor,
                handEditVersion: handEditVersion
            )
        }
    }

    private func runScratchpadLateSettle(
        tokens: [WindowToken],
        plan: ScratchpadShowPlan,
        monitor: Monitor,
        handEditVersion: UInt64
    ) {
        guard settings.scratchpadAutoMove,
              plan.move.acts,
              scratchpadFit.showGenerations[plan.index] == plan.generation,
              scratchpadFit.table.handEditVersion == handEditVersion,
              !scratchpadFit.isMouseButtonDown()
        else { return }
        guard !tokens.contains(where: { axManager.isNativeTitleBarDragActive(for: $0) }) else { return }
        let observed = tokens.compactMap { token -> (key: WindowToken, frame: CGRect)? in
            guard workspaceManager.scratchpadIndex(for: token) == plan.index,
                  workspaceManager.hiddenState(for: token) == nil,
                  let entry = workspaceManager.entry(for: token),
                  entry.mode == .floating,
                  let frame = liveFrame(for: entry)
            else { return nil }
            return (token, frame)
        }
        guard !observed.isEmpty else { return }
        let result = scratchpadFit.table.lateSettle(
            observed,
            requested: plan.requested,
            in: plan.area,
            move: plan.move
        )
        applyScratchpadSettleMoves(result.moves, monitor: monitor)
        retryLostScratchpadWrites(result.retries, plan: plan, monitor: monitor)
    }

    private func retryLostScratchpadWrites(
        _ tokens: [WindowToken],
        plan: ScratchpadShowPlan,
        monitor: Monitor
    ) {
        guard !tokens.isEmpty,
              scratchpadFit.retriedShowGenerations[plan.index] != plan.generation
        else { return }
        scratchpadFit.retriedShowGenerations[plan.index] = plan.generation
        for token in tokens {
            guard let entry = workspaceManager.entry(for: token),
                  let plannedFrame = plan.requested[token]
            else { continue }
            workspaceManager.updateFloatingGeometry(frame: plannedFrame, for: token, referenceMonitor: monitor)
            if let axRef = entry.axRef {
                axManager.forceApplyNextFrame(for: entry.windowId)
                axManager.applyFramesParallel(
                    [.init(pid: entry.pid, window: axRef, frame: plannedFrame)],
                    terminalObserver: { [weak self] applyResult in
                        guard let self,
                              let answer = applyResult.confirmedFrame ?? applyResult.writeResult.observedFrame
                        else { return }
                        self.finishRetriedScratchpadWrite(token, answer: answer, plan: plan, monitor: monitor)
                    }
                )
            } else {
                settingsWindowManager.setFrame(plannedFrame, for: token)
                finishRetriedScratchpadWrite(token, answer: plannedFrame, plan: plan, monitor: monitor)
            }
        }
    }

    private func finishRetriedScratchpadWrite(
        _ token: WindowToken,
        answer: CGRect,
        plan: ScratchpadShowPlan,
        monitor: Monitor
    ) {
        guard settings.scratchpadAutoMove,
              plan.move.acts,
              scratchpadFit.showGenerations[plan.index] == plan.generation
        else { return }
        let liveTokens = scratchpadEntries(in: plan.index).compactMap { entry -> WindowToken? in
            guard workspaceManager.hiddenState(for: entry.token) == nil, entry.mode == .floating else { return nil }
            return entry.token
        }
        guard liveTokens.contains(token) else { return }
        let moves = scratchpadFit.table.settle(
            liveTokens,
            answers: [token: answer],
            requested: plan.requested,
            in: plan.area,
            move: plan.move
        )
        applyScratchpadSettleMoves(moves, monitor: monitor)
    }

    // Through accessibility, not the window server: that moves a window that is being shown or scrolled,
    // but one that already stands on the screen stays where its app thinks it is.
    func scratchpadMoveTargets(
        _ moves: [(key: WindowToken, origin: CGPoint)],
        monitor: Monitor
    ) -> [AXFrameApplicationTarget] {
        var targets: [AXFrameApplicationTarget] = []
        for (token, origin) in moves {
            guard let entry = workspaceManager.entry(for: token),
                  let size = scratchpadFit.records[token]?.placed
                  ?? workspaceManager.resolvedFloatingFrame(for: token, preferredMonitor: monitor)?.size
            else { continue }
            let moved = CGRect(origin: origin, size: size)
            workspaceManager.updateFloatingGeometry(frame: moved, for: token, referenceMonitor: monitor)
            guard let axRef = entry.axRef else {
                settingsWindowManager.setFrame(moved, for: token)
                continue
            }
            targets.append(.init(pid: entry.pid, window: axRef, frame: moved, components: .position))
        }
        return targets
    }

    private func applyScratchpadSettleMoves(
        _ moves: [(key: WindowToken, origin: CGPoint)],
        monitor: Monitor
    ) {
        let targets = scratchpadMoveTargets(moves, monitor: monitor)
        guard !targets.isEmpty else { return }
        for target in targets {
            axManager.forceApplyNextFrame(for: target.windowId)
        }
        axManager.applyFramesParallel(targets)
    }

    func noteScratchpadFit(for entry: WindowState, monitor: Monitor) {
        guard settings.scratchpadAutoMove,
              let index = workspaceManager.scratchpadIndex(for: entry.token),
              case let move = settings.scratchpadAutoMove(for: index.rawValue), move.acts,
              let frame = workspaceManager.resolvedFloatingFrame(for: entry.token, preferredMonitor: monitor)
        else { return }
        let area = scratchpadMoveArea(for: entry.workspaceId, on: monitor, outerGaps: move.outerGaps)
        scratchpadFit.table.observe(entry.token, frame: frame, in: area)
    }

    func noteShownScratchpadsBeforeDisplayChange() {
        guard settings.scratchpadAutoMove else { return }
        for slot in ScratchpadIndex.range {
            guard let index = ScratchpadIndex(slot) else { continue }
            let shown = scratchpadEntries(in: index).filter { workspaceManager.hiddenState(for: $0.token) == nil }
            guard let first = shown.first,
                  let fallbackMonitor = workspaceManager.monitor(for: first.workspaceId) else { continue }
            cancelScratchpadSettle(for: index)
            for entry in shown {
                let monitor = workspaceManager.monitor(for: entry.workspaceId) ?? fallbackMonitor
                _ = captureVisibleFloatingGeometry(for: entry.token, preferredMonitor: monitor)
                noteScratchpadFit(for: entry, monitor: monitor)
            }
        }
    }

    func placeShownScratchpadsAfterDisplayChange() {
        guard settings.scratchpadAutoMove else { return }
        for slot in ScratchpadIndex.range {
            guard let index = ScratchpadIndex(slot) else { continue }
            let shown = scratchpadEntries(in: index).filter { workspaceManager.hiddenState(for: $0.token) == nil }
            guard let first = shown.first,
                  let monitor = workspaceManager.monitor(for: first.workspaceId) else { continue }
            let ordered = workspaceManager
                .scratchpadStackingOrder(shown.map(\.token), preferring: nil)
                .compactMap { workspaceManager.entry(for: $0) }
            guard let showPlan = moveRevealingScratchpad(ordered, in: index, on: first.workspaceId, monitor: monitor)
            else { continue }
            let batch = beginScratchpadSettleBatch(
                plan: showPlan,
                monitor: monitor,
                orderedTokens: ordered.map(\.token)
            )
            for entry in ordered {
                guard let frame = showPlan.requested[entry.token] else {
                    completeScratchpadSettleMember(entry.token, frame: nil, batch: batch)
                    continue
                }
                if let axRef = entry.axRef {
                    axManager.forceApplyNextFrame(for: entry.windowId)
                    axManager.applyFramesParallel(
                        [.init(pid: entry.pid, window: axRef, frame: frame)],
                        terminalObserver: { [weak self] result in
                            self?.completeScratchpadSettleMember(
                                entry.token,
                                frame: result.confirmedFrame ?? result.writeResult.observedFrame,
                                batch: batch
                            )
                        }
                    )
                } else {
                    settingsWindowManager.setFrame(frame, for: entry.token)
                    completeScratchpadSettleMember(entry.token, frame: frame, batch: batch)
                }
            }
        }
    }

    func scratchpadMoveArea(for workspaceId: WorkspaceDescriptor.ID, on monitor: Monitor, outerGaps: Bool) -> CGRect {
        guard !outerGaps else { return area(for: workspaceId, on: monitor).workingFrame }
        let gaps = settings.gaps.resolved(for: monitor)
        let noGaps = ResolvedGapSettings(
            innerGap: gaps.innerGap,
            outerGapLeft: 0,
            outerGapRight: 0,
            outerGapTop: 0,
            outerGapBottom: 0,
            fullscreenUsesOuterGaps: true
        )
        return layoutFrames(for: monitor, scale: backingScaleFactor(for: monitor), source: .outerGaps(noGaps))
            .workingFrame
    }
}
