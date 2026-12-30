// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import CoreGraphics
import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class ScratchpadAutoMoveTests: XCTestCase {
    private let area = CGRect(x: 8, y: 66, width: 3824, height: 1254)

    private let step = ScratchpadPlacement.cascadeStep

    func testASingleWindowLandsWhereCenterFloatingWindowPutsIt() {
        let size = CGSize(width: 900, height: 620)
        let placed = ScratchpadPlacement.frames(
            sizes: [size],
            keeps: [CGPoint(x: 0.5, y: 0.5)],
            in: area,
            move: Move(slot: 1, horizontal: .middle, vertical: .middle)
        )
        let centered = WMController.floatingFrame(.center, size: size, in: area)
        XCTAssertEqual(placed[0].size, size)
        XCTAssertEqual(placed[0].midX, centered.midX, accuracy: 1)
        XCTAssertEqual(placed[0].midY, centered.midY, accuracy: 1)
    }

    func testACascadeStepsOneTitleBarDownAndRightWithTheLastOneOnTop() {
        let sizes = [CGSize(width: 900, height: 600), CGSize(width: 400, height: 300), CGSize(width: 1200, height: 800)]
        let placed = ScratchpadPlacement.frames(
            sizes: sizes,
            keeps: Array(repeating: CGPoint(x: 0.5, y: 0.5), count: sizes.count),
            in: area,
            move: Move(slot: 1, horizontal: .left, vertical: .top)
        )
        XCTAssertEqual(placed.map(\.size), sizes)
        for index in placed.indices {
            XCTAssertEqual(placed[index].minX, area.minX + CGFloat(index) * step)
            XCTAssertEqual(placed[index].maxY, area.maxY - CGFloat(index) * step)
        }
    }

    func testRightMirrorsTheCascadeAndBottomKeepsItInside() {
        let sizes = [CGSize(width: 900, height: 600), CGSize(width: 400, height: 300), CGSize(width: 700, height: 500)]
        let placed = ScratchpadPlacement.frames(
            sizes: sizes,
            keeps: Array(repeating: CGPoint(x: 0.5, y: 0.5), count: sizes.count),
            in: area,
            move: Move(slot: 1, horizontal: .right, vertical: .bottom)
        )
        for index in placed.indices {
            XCTAssertEqual(placed[index].maxX, area.maxX - CGFloat(index) * step)
        }
        XCTAssertTrue(placed.allSatisfy { area.contains($0) }, "\(placed)")
        XCTAssertEqual(placed.map(\.minY).min(), area.minY)
        XCTAssertEqual(placed[0].maxY - placed[1].maxY, step)
    }

    func testWindowsTooBigShrinkToLeaveRoomForTheCascade() {
        let big = CGSize(width: area.width + 300, height: area.height + 300)
        let records = Array(
            repeating: ScratchpadFitRecord(frame: CGRect(origin: area.origin, size: big), in: area),
            count: 3
        )
        let placed = ScratchpadPlacement.frames(
            for: records,
            in: area,
            move: Move(slot: 1, horizontal: .middle, vertical: .middle)
        )
        let inset = CGFloat(records.count - 1) * step
        XCTAssertTrue(placed.allSatisfy { $0.size == CGSize(width: area.width - inset, height: area.height - inset) })
        XCTAssertTrue(placed.allSatisfy { area.contains($0) }, "\(placed)")
    }

    func testKeepLeavesThatAxisAsItIsAndCascadesTheOther() {
        let current = [
            CGRect(x: area.minX + 300, y: area.minY + 100, width: 500, height: 400),
            CGRect(x: area.minX + 700, y: area.minY + 200, width: 600, height: 300)
        ]
        let records = current.map { ScratchpadFitRecord(frame: $0, in: area) }
        let placed = ScratchpadPlacement.frames(
            for: records,
            in: area,
            move: Move(slot: 1, horizontal: .keep, vertical: .top)
        )
        XCTAssertEqual(placed.map(\.minX), current.map(\.minX))
        XCTAssertEqual(placed[0].maxY, area.maxY)
        XCTAssertEqual(placed[1].maxY, area.maxY - step)
    }

    func testFittedLengthKeepsHandSizeWhenItFitsAndUsesShareOnlyWhenTooLarge() {
        let originArea = CGRect(x: 0, y: 0, width: 3824, height: 1374)
        let size = CGSize(width: 1024, height: 824)
        let share = ScratchpadPlacement.share(of: size, in: originArea)

        let tall = CGRect(x: 0, y: 0, width: 3824, height: 2047)
        let laptop = CGRect(x: 0, y: 0, width: 1512, height: 945)
        XCTAssertEqual(ScratchpadPlacement.fittedSize(size: size, share: share, in: tall), size)
        XCTAssertEqual(ScratchpadPlacement.fittedSize(size: size, share: share, in: laptop), size)

        let shortWide = CGRect(x: 0, y: 0, width: 1512, height: 700)
        XCTAssertEqual(
            ScratchpadPlacement.fittedSize(size: size, share: share, in: shortWide),
            CGSize(width: 1024, height: (share.height * shortWide.height).rounded(.up))
        )

        XCTAssertEqual(
            ScratchpadPlacement.fittedLength(size: 1074.4, share: 0.5, in: 1512),
            1075
        )

        let fullShare = CGSize(width: 1, height: 1)
        let inset = CGSize(width: step, height: step)
        XCTAssertEqual(
            ScratchpadPlacement.fittedSize(size: originArea.size, share: fullShare, in: originArea, inset: inset),
            CGSize(width: originArea.width - step, height: originArea.height - step)
        )
    }

    func testAutoFitOffCapsToAvailableAndRestoresRememberedSize() {
        var table = ScratchpadFitTable<Int>()
        let wide = CGRect(x: 0, y: 0, width: 2000, height: 1200)
        let narrow = CGRect(x: 0, y: 0, width: 800, height: 500)
        let move = Move(slot: 1, horizontal: .middle, vertical: .middle, autoFit: false)
        let start = CGRect(x: 100, y: 100, width: 1000, height: 700)

        let first = table.plan([(0, start)], in: wide, move: move)
        XCTAssertEqual(first[0].size, start.size)
        _ = table.settle([(0, first[0])], requested: [0: first[0]], in: wide, move: move)

        table.observe(0, frame: first[0], in: wide)
        let shrunk = table.plan([(0, first[0])], in: narrow, move: move)
        XCTAssertEqual(shrunk[0].size, narrow.size)
        _ = table.settle([(0, shrunk[0])], requested: [0: shrunk[0]], in: narrow, move: move)

        table.observe(0, frame: shrunk[0], in: narrow)
        let restored = table.plan([(0, shrunk[0])], in: wide, move: move)
        XCTAssertEqual(restored[0].size, start.size)
    }

    func testPlanWithoutSettleIgnoresSnappedSizeAtHide() {
        var table = ScratchpadFitTable<Int>()
        let move = Move(slot: 1, horizontal: .middle, vertical: .middle)
        let start = CGRect(x: area.minX + 120, y: area.minY + 80, width: 800, height: 600)

        _ = table.plan([(0, start)], in: area, move: move)
        let beforeHide = table.records[0]
        XCTAssertEqual(beforeHide?.awaitingSettle, true)
        XCTAssertNil(beforeHide?.placed)

        let snapped = CGRect(x: area.minX, y: area.minY, width: 760, height: 570)
        table.observe(0, frame: snapped, in: area)
        XCTAssertEqual(table.records[0], beforeHide)
    }

    func testSettleRepositionsOnOnePointDiffAndWhenStickingOut() {
        var table = ScratchpadFitTable<Int>()
        let move = Move(slot: 1, horizontal: .right, vertical: .bottom)
        let small = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let requested = CGRect(x: 301, y: 0, width: 699, height: 400)
        table.records[0] = ScratchpadFitRecord(frame: requested, in: small)
        table.records[0]?.markPlanned()

        let minSized = CGRect(x: 301, y: 0, width: 700, height: 400)
        let adjustments = table.settle([(0, minSized)], requested: [0: requested], in: small, move: move)
        XCTAssertEqual(adjustments.count, 1)
        let movedMin = CGRect(origin: adjustments[0].origin, size: minSized.size)
        XCTAssertEqual(movedMin.maxX, small.maxX)
        XCTAssertTrue(small.contains(movedMin))

        let stickingOut = CGRect(x: 320, y: 0, width: 700, height: 400)
        let clampAdjustments = table.settle([(0, stickingOut)], requested: [0: stickingOut], in: small, move: move)
        XCTAssertEqual(clampAdjustments.count, 1)
        XCTAssertTrue(small.contains(CGRect(origin: clampAdjustments[0].origin, size: stickingOut.size)))
    }

    func testKeepFractionTracksEdgesAndStaysPutInUnchangedArea() {
        let bottomLeft = CGRect(x: area.minX, y: area.minY, width: 500, height: 400)
        XCTAssertEqual(ScratchpadPlacement.keep(of: bottomLeft, in: area), CGPoint(x: 0, y: 0))

        let topRight = CGRect(x: area.maxX - 500, y: area.maxY - 400, width: 500, height: 400)
        XCTAssertEqual(ScratchpadPlacement.keep(of: topRight, in: area), CGPoint(x: 1, y: 1))

        let full = CGRect(origin: area.origin, size: area.size)
        XCTAssertEqual(ScratchpadPlacement.keep(of: full, in: area), CGPoint(x: 0.5, y: 0.5))

        let otherArea = CGRect(x: 40, y: 120, width: 1600, height: 900)
        let keepMove = Move(slot: 1, horizontal: .keep, vertical: .keep, autoFit: true)
        let atBottom = ScratchpadPlacement.frames(
            for: [ScratchpadFitRecord(frame: bottomLeft, in: area)],
            in: otherArea,
            move: keepMove
        )
        XCTAssertEqual(atBottom[0].minX, otherArea.minX)
        XCTAssertEqual(atBottom[0].minY, otherArea.minY)

        let mid = CGRect(x: area.minX + 417, y: area.minY + 231, width: 600, height: 450)
        let same = ScratchpadPlacement.frames(
            for: [ScratchpadFitRecord(frame: mid, in: area)],
            in: area,
            move: keepMove
        )
        XCTAssertEqual(same[0], mid)
    }

    func testObserveOnlyTreatsSizeChangeOverTwoPointsAsByHand() {
        let start = CGRect(x: area.minX + 200, y: area.minY + 100, width: 800, height: 600)
        var record = ScratchpadFitRecord(frame: start, in: area)
        let placedFrame = CGRect(x: area.minX + 500, y: area.minY + 200, width: 600, height: 450)
        record.recordPlaced(placedFrame)

        let jittered = CGRect(x: placedFrame.minX + 2, y: placedFrame.minY - 2, width: 602, height: 448)
        let beforeJitter = record
        record.observe(frame: jittered, in: area)
        XCTAssertEqual(record, beforeJitter)

        let moved = CGRect(x: area.minX, y: area.minY, width: 600, height: 450)
        record.observe(frame: moved, in: area)
        XCTAssertEqual(record.size, start.size)
        XCTAssertEqual(record.share, beforeJitter.share)
        XCTAssertEqual(record.keep, CGPoint(x: 0, y: 0))

        let resized = CGRect(x: area.minX + 300, y: area.minY + 150, width: 650, height: 450)
        record.observe(frame: resized, in: area)
        XCTAssertEqual(record.size, resized.size)
        XCTAssertEqual(record.share, ScratchpadPlacement.share(of: resized.size, in: area))
        XCTAssertNil(record.placed)
    }

    func testSettleStoresRealSizeAndRepositionsOnlyShiftedWindows() {
        var table = ScratchpadFitTable<Int>()
        let move = Move(slot: 1, horizontal: .right, vertical: .bottom)
        let small = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let frames = [
            (0, CGRect(x: 0, y: 0, width: 800, height: 600)),
            (1, CGRect(x: 0, y: 0, width: 400, height: 300))
        ]
        let planned = table.plan(frames, in: small, move: move)
        let requested = Dictionary(uniqueKeysWithValues: zip([0, 1], planned))

        let snappedZero = CGRect(origin: planned[0].origin, size: CGSize(width: 750, height: 600))
        let acceptedOne = planned[1]
        let adjustments = table.settle(
            [(0, snappedZero), (1, acceptedOne)],
            requested: requested,
            in: small,
            move: move
        )

        XCTAssertEqual(table.records[0]?.placed, snappedZero.size)
        XCTAssertEqual(table.records[1]?.placed, acceptedOne.size)
        XCTAssertEqual(adjustments.map(\.key), [0])
        XCTAssertEqual(adjustments[0].origin.x + snappedZero.width, small.maxX)
        XCTAssertEqual(adjustments[0].origin.y, small.minY)
    }

    func testAutoMoveDefaultsOffAndRoundTripsThroughTheSettingsFile() throws {
        let settings = makeSettingsStore()
        XCTAssertFalse(settings.scratchpadAutoMove)
        XCTAssertEqual(settings.scratchpadAutoMove(for: 2), Move(slot: 2))
        settings.scratchpadAutoMove = true
        let custom = Move(slot: 2, horizontal: .left, vertical: .top, outerGaps: false, autoFit: false)
        settings.setScratchpadAutoMove(custom)
        settings.setScratchpadAutoMove(Move(slot: 3))

        let data = try SettingsLuauDocument.initialSource(settings.toExport())
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("autoMove = true"))

        settings.scratchpadAutoMove = false
        settings.setScratchpadAutoMove(Move(slot: 2))
        settings.applyExport(try SettingsLuauDocument(data).export)
        XCTAssertTrue(settings.scratchpadAutoMove)
        XCTAssertEqual(settings.scratchpadAutoMove(for: 2), custom)
        XCTAssertEqual(settings.scratchpadAutoMoveSlots, [custom])

        let canonical = String(decoding: try SettingsLuauDocument.initialSource(.defaults()), as: UTF8.self)
        var lines = canonical.components(separatedBy: "\n")
        let block = try XCTUnwrap(lines.firstIndex { $0.trimmingCharacters(in: .whitespaces) == "scratchpads = {" })
        let line = try XCTUnwrap(
            lines[block...].firstIndex { $0.trimmingCharacters(in: .whitespaces).hasPrefix("autoMove = ") }
        )
        lines.remove(at: line)
        XCTAssertFalse(try SettingsLuauDocument(Data(lines.joined(separator: "\n").utf8)).export.scratchpads.autoMove)
    }

    func testRevealingASlotPlacesItsWindowsOnlyWhenOnForThatSlot() throws {
        let cases: [(master: Bool, move: Move)] = [
            (false, Move(slot: 1)),
            (true, Move(slot: 1, horizontal: .keep, vertical: .keep, autoFit: false)),
            (true, Move(slot: 1, horizontal: .keep, vertical: .bottom)),
            (true, Move(slot: 1)),
            (true, Move(slot: 1, horizontal: .left, vertical: .top, outerGaps: false))
        ]
        for (master, move) in cases {
            let fixture = try makeFixture()
            fixture.controller.settings.scratchpadAutoMove = master
            fixture.controller.settings.setScratchpadAutoMove(move)
            let workingFrame = try XCTUnwrap(fixture.controller.area(for: fixture.workspace)?.workingFrame)
            let first = CGRect(x: workingFrame.minX + 40, y: workingFrame.minY + 30, width: 400, height: 300)
            let second = CGRect(x: first.minX + 150, y: first.minY + 80, width: 420, height: 320)
            let frames = [73_201: first, 73_202: second]
            let members = [73_201, 73_202].map { addMember(id: $0, frame: frames[$0]!, to: fixture) }
            let entries = members.compactMap { fixture.manager.entry(for: $0) }

            _ = fixture.controller.revealScratchpadMembers(
                entries, in: 1, on: fixture.workspace, monitor: fixture.monitor
            )

            let ordered = fixture.manager.scratchpadStackingOrder(members, preferring: nil)
            let current = ordered.map { frames[$0.windowId]! }
            let targetArea = fixture.controller.scratchpadMoveArea(
                for: fixture.workspace, on: fixture.monitor, outerGaps: move.outerGaps
            )
            let want = master && move.acts
                ? ScratchpadPlacement.frames(
                    for: current.map { ScratchpadFitRecord(frame: $0, in: targetArea) },
                    in: targetArea,
                    move: move
                )
                : current
            XCTAssertEqual(ordered.map { fixture.manager.floatingState(for: $0)?.lastFrame }, want, "\(move)")
            if !(master && move.acts) {
                XCTAssertTrue(fixture.controller.scratchpadFit.records.isEmpty)
            }
        }
    }

    func testHidingRemembersSizeAndShareAndScalesOnlyOnOverflowingAxis() throws {
        let fixture = try makeFixture()
        fixture.controller.settings.scratchpadAutoMove = true
        let before = fixture.controller.scratchpadMoveArea(for: fixture.workspace, on: fixture.monitor, outerGaps: true)
        let frame = CGRect(x: before.minX + 50, y: before.minY + 40, width: 600, height: 400)
        let token = addMember(id: 73_301, frame: frame, to: fixture)
        let entry = try XCTUnwrap(fixture.manager.entry(for: token))

        fixture.controller.noteScratchpadFit(for: entry, monitor: fixture.monitor)
        let share = ScratchpadPlacement.share(of: frame.size, in: before)
        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.size, frame.size)
        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.share, share)

        fixture.controller.settings.gaps.outerGapLeft += 300
        let stillFits = fixture.controller.scratchpadMoveArea(
            for: fixture.workspace,
            on: fixture.monitor,
            outerGaps: true
        )
        XCTAssertGreaterThanOrEqual(stillFits.width, frame.width)
        _ = fixture.controller.revealScratchpadMembers([entry], in: 1, on: fixture.workspace, monitor: fixture.monitor)
        XCTAssertEqual(fixture.manager.floatingState(for: token)?.lastFrame.size, frame.size)

        while fixture.controller.scratchpadMoveArea(
            for: fixture.workspace, on: fixture.monitor, outerGaps: true
        ).width >= frame.width {
            fixture.controller.settings.gaps.outerGapLeft += 100
        }
        let narrower = fixture.controller.scratchpadMoveArea(
            for: fixture.workspace,
            on: fixture.monitor,
            outerGaps: true
        )
        XCTAssertLessThan(narrower.width, frame.width)
        _ = fixture.controller.revealScratchpadMembers([entry], in: 1, on: fixture.workspace, monitor: fixture.monitor)
        XCTAssertEqual(
            fixture.manager.floatingState(for: token)?.lastFrame.size,
            ScratchpadPlacement.fittedSize(size: frame.size, share: share, in: narrower)
        )
    }

    func testAfterARestartTheRecordIsTakenFromTheWorkspaceItWasLastShownOn() throws {
        let fixture = try makeFixture()
        let settings = fixture.controller.settings
        settings.scratchpadAutoMove = true
        settings.gaps.paddingPresets = [WorkspacePaddingPreset(name: "Low", displays: [
            WorkspacePaddingDisplayValues(
                monitorName: fixture.monitor.name, monitorDisplayUUID: fixture.monitor.displayUUID,
                monitorDisplayId: fixture.monitor.displayId,
                left: 0, right: 0, top: 300, bottom: 0
            )
        ])]
        let output = OutputId(from: fixture.monitor)
        settings.workspaces.configurations = [
            WorkspaceConfiguration(
                name: "1", monitorAssignment: .specificDisplay(output), layoutType: .niri, padding: "Low"
            ),
            WorkspaceConfiguration(name: "2", monitorAssignment: .specificDisplay(output), layoutType: .niri)
        ]
        fixture.manager.applySettings()
        let lowWorkspace = try XCTUnwrap(fixture.manager.workspaceId(for: "1", createIfMissing: true))
        let fullWorkspace = try XCTUnwrap(fixture.manager.workspaceId(for: "2", createIfMissing: true))
        let low = fixture.controller.scratchpadMoveArea(for: lowWorkspace, on: fixture.monitor, outerGaps: true)
        let full = fixture.controller.scratchpadMoveArea(for: fullWorkspace, on: fixture.monitor, outerGaps: true)
        XCTAssertLessThan(low.height, full.height)

        let size = CGSize(width: 500, height: low.height + 100)
        XCTAssertLessThanOrEqual(size.height, full.height)
        let token = addMember(id: 73_351, frame: CGRect(origin: full.origin, size: size), to: fixture)
        if fixture.manager.workspace(for: token) != fullWorkspace {
            fixture.controller.reassignManagedWindow(token, to: fullWorkspace)
        }
        fixture.manager.setHiddenState(
            HiddenState(proportionalPosition: .zero, referenceMonitorId: fixture.monitor.id, reason: .scratchpad),
            for: token
        )
        XCTAssertNil(fixture.controller.scratchpadFit.records[token])

        let share = ScratchpadPlacement.share(of: size, in: full)
        let entryOnLow = try XCTUnwrap(fixture.manager.entry(for: token))
        _ = fixture.controller.revealScratchpadMembers([entryOnLow], in: 1, on: lowWorkspace, monitor: fixture.monitor)
        XCTAssertEqual(
            fixture.manager.floatingState(for: token)?.lastFrame.size,
            ScratchpadPlacement.fittedSize(size: size, share: share, in: low)
        )

        let entryOnFull = try XCTUnwrap(fixture.manager.entry(for: token))
        _ = fixture.controller.revealScratchpadMembers(
            [entryOnFull],
            in: 1,
            on: fullWorkspace,
            monitor: fixture.monitor
        )
        XCTAssertEqual(fixture.manager.floatingState(for: token)?.lastFrame.size, size)
    }

    func testASizeSetWhileHangingOverAnEdgeCounts() throws {
        let fixture = try makeFixture()
        fixture.controller.settings.scratchpadAutoMove = true
        let area = fixture.controller.scratchpadMoveArea(for: fixture.workspace, on: fixture.monitor, outerGaps: true)
        let fitting = CGRect(x: area.minX + 20, y: area.minY + 20, width: 500, height: 300)
        let token = addMember(id: 73_401, frame: fitting, to: fixture)
        let entry = try XCTUnwrap(fixture.manager.entry(for: token))
        fixture.controller.noteScratchpadFit(for: entry, monitor: fixture.monitor)

        let overhanging = CGRect(x: area.minX - 100, y: area.minY, width: 700, height: 350)
        fixture.manager.updateFloatingGeometry(frame: overhanging, for: token, referenceMonitor: fixture.monitor)
        fixture.controller.noteScratchpadFit(for: entry, monitor: fixture.monitor)

        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.size, overhanging.size)
        XCTAssertEqual(
            fixture.controller.scratchpadFit.records[token]?.share,
            ScratchpadPlacement.share(of: overhanging.size, in: area)
        )
    }

    func testPaddingChangeWhileShownLeavesRecordAlone() throws {
        let fixture = try makeFixture()
        fixture.controller.settings.scratchpadAutoMove = true
        let area = fixture.controller.scratchpadMoveArea(for: fixture.workspace, on: fixture.monitor, outerGaps: true)
        let start = CGRect(x: area.minX + 40, y: area.minY + 40, width: 600, height: 400)
        let token = addMember(id: 73_405, frame: start, to: fixture)
        let entry = try XCTUnwrap(fixture.manager.entry(for: token))

        let plan = fixture.controller.moveRevealingScratchpad(
            [entry], in: 1, on: fixture.workspace, monitor: fixture.monitor
        )
        let placed = try XCTUnwrap(plan?.requested[token])
        fixture.controller.settleRevealedScratchpad(
            [token], plan: plan, monitor: fixture.monitor, confirmedFrames: [token: placed]
        )
        let recordBeforePaddingChange = try XCTUnwrap(fixture.controller.scratchpadFit.records[token])
        XCTAssertFalse(recordBeforePaddingChange.awaitingSettle)

        fixture.controller.settings.gaps.outerGapLeft += 250
        fixture.controller.noteScratchpadFit(for: entry, monitor: fixture.monitor)

        XCTAssertEqual(fixture.controller.scratchpadFit.records[token], recordBeforePaddingChange)
    }

    func testMovingAShownSlotToAnotherWorkspaceObservesHandResize() throws {
        let fixture = try makeFixture()
        fixture.controller.settings.scratchpadAutoMove = true
        let secondWorkspace = try XCTUnwrap(fixture.manager.workspaceId(for: "2", createIfMissing: true))
        let area = fixture.controller.scratchpadMoveArea(for: fixture.workspace, on: fixture.monitor, outerGaps: true)
        let start = CGRect(x: area.minX + 40, y: area.minY + 40, width: 600, height: 400)
        let token = addMember(id: 73_406, frame: start, to: fixture)
        let entry = try XCTUnwrap(fixture.manager.entry(for: token))

        let plan = fixture.controller.moveRevealingScratchpad(
            [entry], in: 1, on: fixture.workspace, monitor: fixture.monitor
        )
        let placed = try XCTUnwrap(plan?.requested[token])
        fixture.controller.settleRevealedScratchpad(
            [token], plan: plan, monitor: fixture.monitor, confirmedFrames: [token: placed]
        )

        let resized = CGRect(x: area.minX + 100, y: area.minY + 100, width: 760, height: 510)
        fixture.manager.updateFloatingGeometry(frame: resized, for: token, referenceMonitor: fixture.monitor)

        let updatedEntry = try XCTUnwrap(fixture.manager.entry(for: token))
        _ = fixture.controller.revealScratchpadMembers(
            [updatedEntry],
            in: 1,
            on: secondWorkspace,
            monitor: fixture.monitor
        )

        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.size, resized.size)
        XCTAssertEqual(fixture.manager.floatingState(for: token)?.lastFrame.size, resized.size)
    }

    func testDisplayChangeObservesAgainstOldAreaBeforeApplyingNewMonitor() throws {
        let fixture = try makeFixture()
        fixture.controller.settings.scratchpadAutoMove = true
        let oldArea = fixture.controller.scratchpadMoveArea(
            for: fixture.workspace,
            on: fixture.monitor,
            outerGaps: true
        )
        let start = CGRect(x: oldArea.minX + 40, y: oldArea.minY + 40, width: 600, height: 400)
        let token = addMember(id: 73_409, frame: start, to: fixture)
        let entry = try XCTUnwrap(fixture.manager.entry(for: token))

        let plan = fixture.controller.moveRevealingScratchpad(
            [entry], in: 1, on: fixture.workspace, monitor: fixture.monitor
        )
        let placed = try XCTUnwrap(plan?.requested[token])
        fixture.controller.settleRevealedScratchpad(
            [token], plan: plan, monitor: fixture.monitor, confirmedFrames: [token: placed]
        )

        let resized = CGRect(x: oldArea.minX + 50, y: oldArea.minY + 50, width: 900, height: 600)
        fixture.manager.updateFloatingGeometry(frame: resized, for: token, referenceMonitor: fixture.monitor)

        fixture.controller.noteShownScratchpadsBeforeDisplayChange()
        let expectedShare = ScratchpadPlacement.share(of: resized.size, in: oldArea)
        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.size, resized.size)
        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.share, expectedShare)

        let smallerMonitor = Monitor(
            id: fixture.monitor.id,
            displayId: fixture.monitor.displayId,
            frame: CGRect(x: 0, y: 0, width: 800, height: 600),
            visibleFrame: CGRect(x: 0, y: 0, width: 800, height: 570),
            hasNotch: false,
            name: fixture.monitor.name
        )
        fixture.manager.applyMonitorConfigurationChange([smallerMonitor])
        fixture.controller.placeShownScratchpadsAfterDisplayChange()

        let newArea = fixture.controller.scratchpadMoveArea(
            for: fixture.workspace, on: smallerMonitor, outerGaps: true
        )
        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.share, expectedShare)
        XCTAssertEqual(
            fixture.manager.floatingState(for: token)?.lastFrame.size,
            ScratchpadPlacement.fittedSize(size: resized.size, share: expectedShare, in: newArea)
        )
    }

    func testLateCorrectionAfterSettleIsNotByHand() async throws {
        let fixture = try makeFixture()
        fixture.controller.settings.scratchpadAutoMove = true
        fixture.controller.settings.setScratchpadAutoMove(Move(slot: 1, horizontal: .right, vertical: .bottom))
        fixture.controller.scratchpadFit.lateSettleDelay = .milliseconds(10)
        fixture.controller.scratchpadFit.isMouseButtonDown = { false }

        let area = fixture.controller.scratchpadMoveArea(for: fixture.workspace, on: fixture.monitor, outerGaps: true)
        let start = CGRect(x: area.minX + 40, y: area.minY + 40, width: 800, height: 600)
        let token = addMember(id: 73_410, frame: start, to: fixture)
        let entry = try XCTUnwrap(fixture.manager.entry(for: token))

        let plan = fixture.controller.moveRevealingScratchpad(
            [entry], in: 1, on: fixture.workspace, monitor: fixture.monitor
        )
        let placed = try XCTUnwrap(plan?.requested[token])
        fixture.controller.settleRevealedScratchpad(
            [token], plan: plan, monitor: fixture.monitor, confirmedFrames: [token: placed]
        )

        let lateFrame = CGRect(origin: placed.origin, size: CGSize(width: 740, height: 560))
        fixture.controller.axManager.confirmFrameWrite(for: token.windowId, frame: lateFrame)

        try await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.size, start.size)
        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.placed, lateFrame.size)
        let realigned = try XCTUnwrap(fixture.manager.floatingState(for: token)?.lastFrame)
        XCTAssertEqual(realigned.maxX, area.maxX)
        XCTAssertEqual(realigned.minY, area.minY)

        fixture.controller.noteScratchpadFit(for: entry, monitor: fixture.monitor)
        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.size, start.size)
    }

    func testResizeWithMouseButtonDownIsLeftAloneByLateSettleAndCountsAtHide() async throws {
        let fixture = try makeFixture()
        fixture.controller.settings.scratchpadAutoMove = true
        fixture.controller.scratchpadFit.lateSettleDelay = .milliseconds(10)
        fixture.controller.scratchpadFit.isMouseButtonDown = { true }

        let area = fixture.controller.scratchpadMoveArea(for: fixture.workspace, on: fixture.monitor, outerGaps: true)
        let start = CGRect(x: area.minX + 40, y: area.minY + 40, width: 800, height: 600)
        let token = addMember(id: 73_411, frame: start, to: fixture)
        let entry = try XCTUnwrap(fixture.manager.entry(for: token))

        let plan = fixture.controller.moveRevealingScratchpad(
            [entry], in: 1, on: fixture.workspace, monitor: fixture.monitor
        )
        let placed = try XCTUnwrap(plan?.requested[token])
        fixture.controller.settleRevealedScratchpad(
            [token], plan: plan, monitor: fixture.monitor, confirmedFrames: [token: placed]
        )

        let dragged = CGRect(origin: placed.origin, size: CGSize(width: 650, height: 480))
        fixture.controller.axManager.confirmFrameWrite(for: token.windowId, frame: dragged)
        fixture.manager.updateFloatingGeometry(frame: dragged, for: token, referenceMonitor: fixture.monitor)

        try await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.placed, placed.size)

        fixture.controller.noteScratchpadFit(for: entry, monitor: fixture.monitor)
        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.size, dragged.size)
    }

    func testSettleUsesWriteAnswerAndIgnoresStaleLiveFrame() throws {
        let fixture = try makeFixture()
        let wideMonitor = Monitor(
            id: fixture.monitor.id,
            displayId: fixture.monitor.displayId,
            frame: CGRect(x: 0, y: 0, width: 3840, height: 1440),
            visibleFrame: CGRect(x: 0, y: 0, width: 3840, height: 1320),
            hasNotch: false,
            name: fixture.monitor.name
        )
        fixture.manager.applyMonitorConfigurationChange([wideMonitor])
        fixture.controller.settings.scratchpadAutoMove = true
        let wideArea = fixture.controller.scratchpadMoveArea(
            for: fixture.workspace, on: wideMonitor, outerGaps: true
        )
        let originArea = CGRect(x: 0, y: 0, width: 3824, height: 1374)
        let handSize = CGSize(width: 3000, height: 1300)
        let staleSize = CGSize(width: 2009, height: 1284)
        let token = addMember(
            id: 73_412,
            frame: CGRect(origin: wideArea.origin, size: staleSize),
            to: fixture
        )
        fixture.controller.scratchpadFit.records[token] = ScratchpadFitRecord(
            frame: CGRect(origin: originArea.origin, size: handSize),
            in: originArea
        )
        let entry = try XCTUnwrap(fixture.manager.entry(for: token))

        let plan = fixture.controller.moveRevealingScratchpad(
            [entry], in: 1, on: fixture.workspace, monitor: wideMonitor
        )
        let requested = try XCTUnwrap(plan?.requested[token])
        XCTAssertNotEqual(requested.size, staleSize)
        let staleLive = CGRect(origin: requested.origin, size: staleSize)
        fixture.controller.axManager.confirmFrameWrite(for: token.windowId, frame: staleLive)

        fixture.controller.settleRevealedScratchpad(
            [token], plan: plan, monitor: wideMonitor, confirmedFrames: [token: requested]
        )

        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.placed, requested.size)
        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.awaitingSettle, false)
        XCTAssertEqual(fixture.manager.floatingState(for: token)?.lastFrame, requested)
        XCTAssertFalse(fixture.controller.axManager.isAwaitingFrameWrite(token.windowId))
    }

    func testSettleAdjustmentCarriesOnlyOriginAndNeverWritesSize() throws {
        let fixture = try makeFixture()
        fixture.controller.settings.scratchpadAutoMove = true
        fixture.controller.settings.setScratchpadAutoMove(Move(slot: 1, horizontal: .right, vertical: .bottom))
        let area = fixture.controller.scratchpadMoveArea(for: fixture.workspace, on: fixture.monitor, outerGaps: true)
        let start = CGRect(x: area.minX + 40, y: area.minY + 40, width: 800, height: 600)
        let token = addMember(id: 73_413, frame: start, to: fixture)
        let entry = try XCTUnwrap(fixture.manager.entry(for: token))

        let plan = fixture.controller.moveRevealingScratchpad(
            [entry], in: 1, on: fixture.workspace, monitor: fixture.monitor
        )
        let requested = try XCTUnwrap(plan?.requested[token])
        let snapped = CGRect(origin: requested.origin, size: CGSize(width: 750, height: 600))
        fixture.controller.settleRevealedScratchpad(
            [token], plan: plan, monitor: fixture.monitor, confirmedFrames: [token: snapped]
        )

        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.placed, snapped.size)
        let moved = try XCTUnwrap(fixture.manager.floatingState(for: token)?.lastFrame)
        XCTAssertEqual(moved.maxX, area.maxX)
        XCTAssertEqual(moved.minY, area.minY)
        let targets = fixture.controller.scratchpadMoveTargets([(token, moved.origin)], monitor: fixture.monitor)
        XCTAssertEqual(targets.map(\.components), [.position])
        XCTAssertEqual(targets.first?.frame, moved)
    }

    func testSettleWithoutAnswerLeavesRecordPlannedUntilLateLook() async throws {
        let fixture = try makeFixture()
        fixture.controller.settings.scratchpadAutoMove = true
        fixture.controller.settings.setScratchpadAutoMove(Move(slot: 1, horizontal: .right, vertical: .bottom))
        fixture.controller.scratchpadFit.lateSettleDelay = .milliseconds(10)
        fixture.controller.scratchpadFit.isMouseButtonDown = { false }

        let area = fixture.controller.scratchpadMoveArea(for: fixture.workspace, on: fixture.monitor, outerGaps: true)
        let start = CGRect(x: area.minX + 40, y: area.minY + 40, width: 800, height: 600)
        let token = addMember(id: 73_414, frame: start, to: fixture)
        let entry = try XCTUnwrap(fixture.manager.entry(for: token))

        let plan = fixture.controller.moveRevealingScratchpad(
            [entry], in: 1, on: fixture.workspace, monitor: fixture.monitor
        )
        let requested = try XCTUnwrap(plan?.requested[token])
        let snapped = CGRect(origin: requested.origin, size: CGSize(width: 740, height: 560))
        fixture.controller.axManager.confirmFrameWrite(for: token.windowId, frame: snapped)

        fixture.controller.settleRevealedScratchpad(
            [token], plan: plan, monitor: fixture.monitor, confirmedFrames: [:]
        )

        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.awaitingSettle, true)
        XCTAssertNil(fixture.controller.scratchpadFit.records[token]?.placed)
        XCTAssertEqual(fixture.manager.floatingState(for: token)?.lastFrame, requested)

        try await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.awaitingSettle, false)
        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.placed, snapped.size)
        let realigned = try XCTUnwrap(fixture.manager.floatingState(for: token)?.lastFrame)
        XCTAssertEqual(realigned.maxX, area.maxX)
        XCTAssertEqual(realigned.minY, area.minY)
    }

    func testLateLookRetriesPlannedFrameWhenLiveMatchesPreviousShowSize() async throws {
        var table = ScratchpadFitTable<Int>()
        let move = Move(slot: 1, horizontal: .middle, vertical: .middle)
        let areaFirst = CGRect(x: 8, y: 66, width: 3824, height: 1374)
        let areaNarrow = CGRect(x: 8, y: 66, width: 2560, height: 1374)
        let areaShort = CGRect(x: 8, y: 66, width: 3824, height: 1254)
        let handFrame = CGRect(origin: areaFirst.origin, size: CGSize(width: 3000, height: 1300))

        let show1 = table.plan([(0, handFrame)], in: areaFirst, move: move)
        _ = table.settle([(0, show1[0])], requested: [0: show1[0]], in: areaFirst, move: move)

        let show2 = table.plan([(0, show1[0])], in: areaNarrow, move: move)
        _ = table.settle([(0, show2[0])], requested: [0: show2[0]], in: areaNarrow, move: move)
        let prevSize = show2[0].size

        let show3 = table.plan([(0, show2[0])], in: areaShort, move: move)
        let staleLive = CGRect(origin: show3[0].origin, size: prevSize)
        let unsettledResult = table.lateSettle([(0, staleLive)], requested: [0: show3[0]], in: areaShort, move: move)
        XCTAssertEqual(unsettledResult.retries, [0])
        XCTAssertTrue(unsettledResult.moves.isEmpty)
        XCTAssertEqual(table.records[0]?.awaitingSettle, true)

        _ = table.settle([(0, show3[0])], requested: [0: show3[0]], in: areaShort, move: move)
        let settledResult = table.lateSettle([(0, staleLive)], requested: [0: show3[0]], in: areaShort, move: move)
        XCTAssertEqual(settledResult.retries, [0])
        XCTAssertTrue(settledResult.moves.isEmpty)
        XCTAssertEqual(table.records[0]?.placed, show3[0].size)

        let fixture = try makeFixture()
        fixture.controller.settings.scratchpadAutoMove = true
        fixture.controller.scratchpadFit.lateSettleDelay = .milliseconds(10)
        fixture.controller.scratchpadFit.isMouseButtonDown = { false }
        let fullArea = fixture.controller.scratchpadMoveArea(
            for: fixture.workspace, on: fixture.monitor, outerGaps: true
        )
        let handSize = CGSize(width: (fullArea.width * 0.8).rounded(), height: 600)
        let token = addMember(
            id: 73_415,
            frame: CGRect(origin: fullArea.origin, size: handSize),
            to: fixture
        )
        let entry = try XCTUnwrap(fixture.manager.entry(for: token))
        fixture.controller.noteScratchpadFit(for: entry, monitor: fixture.monitor)

        let originalGap = fixture.controller.settings.gaps.outerGapLeft
        while fixture.controller.scratchpadMoveArea(
            for: fixture.workspace, on: fixture.monitor, outerGaps: true
        ).width >= handSize.width {
            fixture.controller.settings.gaps.outerGapLeft += 100
        }
        let firstPlan = fixture.controller.moveRevealingScratchpad(
            [entry], in: 1, on: fixture.workspace, monitor: fixture.monitor
        )
        let firstPlaced = try XCTUnwrap(firstPlan?.requested[token])
        fixture.controller.settleRevealedScratchpad(
            [token], plan: firstPlan, monitor: fixture.monitor, confirmedFrames: [token: firstPlaced]
        )

        fixture.controller.settings.gaps.outerGapLeft = originalGap
        let secondPlan = fixture.controller.moveRevealingScratchpad(
            [entry], in: 1, on: fixture.workspace, monitor: fixture.monitor
        )
        let secondRequested = try XCTUnwrap(secondPlan?.requested[token])
        XCTAssertNotEqual(secondRequested.size, firstPlaced.size)
        fixture.controller.axManager.confirmFrameWrite(for: token.windowId, frame: firstPlaced)
        fixture.controller.settleRevealedScratchpad(
            [token], plan: secondPlan, monitor: fixture.monitor, confirmedFrames: [:]
        )

        try await Task.sleep(for: .milliseconds(50))

        XCTAssertEqual(fixture.controller.scratchpadFit.retriedShowGenerations[1], secondPlan?.generation)
        XCTAssertEqual(fixture.controller.scratchpadFit.records[token]?.awaitingSettle, true)
        XCTAssertEqual(fixture.manager.floatingState(for: token)?.lastFrame, secondRequested)
    }

    func testAShownSlotIsPlacedAgainAfterADisplayChange() throws {
        let fixture = try makeFixture()
        fixture.controller.settings.scratchpadAutoMove = true
        let area = fixture.controller.scratchpadMoveArea(for: fixture.workspace, on: fixture.monitor, outerGaps: true)
        let oversized = CGRect(x: area.minX, y: area.minY, width: area.width + 600, height: 300)
        let token = addMember(id: 73_402, frame: oversized, to: fixture)

        fixture.controller.placeShownScratchpadsAfterDisplayChange()

        let frame = try XCTUnwrap(fixture.manager.floatingState(for: token)?.lastFrame)
        XCTAssertTrue(area.insetBy(dx: -1, dy: -1).contains(frame), "\(frame) in \(area)")
    }

    func testDroppingAndRekeyingScratchpadFitRecords() throws {
        let fixture = try makeFixture()
        fixture.controller.settings.scratchpadAutoMove = true
        let area = fixture.controller.scratchpadMoveArea(for: fixture.workspace, on: fixture.monitor, outerGaps: true)
        let frame = CGRect(x: area.minX + 20, y: area.minY + 20, width: 500, height: 350)
        let token = addMember(id: 73_407, frame: frame, to: fixture)
        let entry = try XCTUnwrap(fixture.manager.entry(for: token))
        fixture.controller.noteScratchpadFit(for: entry, monitor: fixture.monitor)
        let saved = try XCTUnwrap(fixture.controller.scratchpadFit.records[token])

        let rekeyed = addMember(id: 73_408, frame: frame, to: fixture)
        let axRef = try XCTUnwrap(fixture.manager.entry(for: rekeyed)?.axRef)
        fixture.controller.rekeyScratchpadWindowResources(from: token, to: rekeyed, axRef: axRef)
        XCTAssertNil(fixture.controller.scratchpadFit.records[token])
        XCTAssertEqual(fixture.controller.scratchpadFit.records[rekeyed], saved)

        fixture.controller.cleanupScratchpadWindowResources(for: rekeyed)
        XCTAssertNil(fixture.controller.scratchpadFit.records[rekeyed])
    }

    func testTheAreaWithoutOuterGapsContainsTheAreaWithThem() throws {
        let fixture = try makeFixture()
        fixture.controller.settings.gaps.outerGapLeft = 40
        let withGaps = fixture.controller.scratchpadMoveArea(
            for: fixture.workspace,
            on: fixture.monitor,
            outerGaps: true
        )
        let without = fixture.controller.scratchpadMoveArea(
            for: fixture.workspace,
            on: fixture.monitor,
            outerGaps: false
        )
        XCTAssertTrue(without.contains(withGaps))
        XCTAssertLessThan(without.minX, withGaps.minX)
    }

    func testRandomSequencesKeepSizeAndBoundsInvariants() {
        let areas = [
            CGRect(x: 8, y: 66, width: 3824, height: 1374),
            CGRect(x: 8, y: 66, width: 3824, height: 2047),
            CGRect(x: 0, y: 0, width: 1512, height: 945),
            CGRect(x: 20, y: 40, width: 900, height: 700)
        ]
        var moves: [Move] = []
        for horizontal in ScratchpadMoveHorizontal.allCases {
            for vertical in ScratchpadMoveVertical.allCases {
                for autoFit in [true, false] {
                    let move = Move(slot: 1, horizontal: horizontal, vertical: vertical, autoFit: autoFit)
                    if move.acts { moves.append(move) }
                }
            }
        }
        var rng = SeededRNG(state: 0x5EED_CAFE_1234_5678)

        for sequence in 0 ..< 400 {
            let move = moves[rng.int(in: 0 ..< moves.count)]
            var table = ScratchpadFitTable<Int>()
            var members = [0]
            var apps: [Int: ModelApp] = [0: ModelApp.allCases[rng.int(in: 0 ..< ModelApp.allCases.count)]]
            let initialArea = areas[rng.int(in: 0 ..< areas.count)]
            let initialSize = apps[0]!.realSize(for: CGSize(
                width: rng.cgFloat(in: 300 ... 1600).rounded(),
                height: rng.cgFloat(in: 240 ... 1200).rounded()
            ))
            var frames: [Int: CGRect] = [0: CGRect(origin: initialArea.origin, size: initialSize)]
            var shownAreaIndex: Int?
            var seenByArea: [Int: [Int: CGSize]] = [:]
            var beforeSecondJoined: [Int: CGSize] = [:]

            for step in 0 ..< 40 {
                switch rng.int(in: 0 ..< 8) {
                case 0,
                     1,
                     2,
                     3:
                    let areaIndex = rng.int(in: 0 ..< areas.count)
                    let targetArea = areas[areaIndex]
                    if let previousAreaIndex = shownAreaIndex {
                        for key in members {
                            table.observe(key, frame: frames[key]!, in: areas[previousAreaIndex])
                        }
                    }
                    let planned = table.plan(members.map { ($0, frames[$0]!) }, in: targetArea, move: move)
                    var requested: [Int: CGRect] = [:]
                    for (key, frame) in zip(members, planned) {
                        requested[key] = frame
                        frames[key] = CGRect(origin: frame.origin, size: apps[key]!.realSize(for: frame.size))
                    }
                    let adjustments = table.settle(
                        members.map { ($0, frames[$0]!) },
                        requested: requested,
                        in: targetArea,
                        move: move
                    )
                    for (key, origin) in adjustments {
                        frames[key] = CGRect(origin: origin, size: frames[key]!.size)
                    }
                    shownAreaIndex = areaIndex

                    for key in members {
                        let frame = frames[key]!
                        if let expected = seenByArea[areaIndex]?[key] {
                            XCTAssertEqual(
                                frame.width,
                                expected.width,
                                accuracy: 1,
                                "seq \(sequence) step \(step) key \(key) area \(areaIndex)"
                            )
                            XCTAssertEqual(
                                frame.height,
                                expected.height,
                                accuracy: 1,
                                "seq \(sequence) step \(step) key \(key) area \(areaIndex)"
                            )
                        } else {
                            seenByArea[areaIndex, default: [:]][key] = frame.size
                        }
                        if frame.width <= targetArea.width && frame.height <= targetArea.height {
                            XCTAssertTrue(
                                targetArea.contains(frame),
                                "seq \(sequence) step \(step) key \(key) frame \(frame) in \(targetArea)"
                            )
                        }
                    }
                    if members == [0] {
                        let size = frames[0]!.size
                        if let expected = beforeSecondJoined[areaIndex] {
                            XCTAssertEqual(
                                size.width,
                                expected.width,
                                accuracy: 1,
                                "seq \(sequence) step \(step) after second left on area \(areaIndex)"
                            )
                            XCTAssertEqual(
                                size.height,
                                expected.height,
                                accuracy: 1,
                                "seq \(sequence) step \(step) after second left on area \(areaIndex)"
                            )
                        } else {
                            beforeSecondJoined[areaIndex] = size
                        }
                    }

                case 4:
                    if let areaIndex = shownAreaIndex {
                        for key in members {
                            table.observe(key, frame: frames[key]!, in: areas[areaIndex])
                        }
                        shownAreaIndex = nil
                    }

                case 5:
                    guard shownAreaIndex != nil else { continue }
                    let key = members[rng.int(in: 0 ..< members.count)]
                    let current = frames[key]!
                    let candidate = apps[key]!.realSize(for: CGSize(
                        width: rng.cgFloat(in: 240 ... 1600).rounded(),
                        height: rng.cgFloat(in: 200 ... 1200).rounded()
                    ))
                    guard abs(candidate.width - current.width) > 2 || abs(candidate.height - current.height) > 2 else {
                        continue
                    }
                    frames[key] = CGRect(origin: current.origin, size: candidate)
                    for index in seenByArea.keys {
                        seenByArea[index]?.removeValue(forKey: key)
                    }
                    if key == 0 {
                        beforeSecondJoined.removeAll()
                    }

                case 6:
                    guard members.count == 1 else { continue }
                    let app = ModelApp.allCases[rng.int(in: 0 ..< ModelApp.allCases.count)]
                    let size = app.realSize(for: CGSize(
                        width: rng.cgFloat(in: 300 ... 1200).rounded(),
                        height: rng.cgFloat(in: 240 ... 900).rounded()
                    ))
                    let hostArea = areas[shownAreaIndex ?? 0]
                    members.append(1)
                    apps[1] = app
                    frames[1] = CGRect(origin: hostArea.origin, size: size)
                    seenByArea.removeAll()

                default:
                    guard members.count == 2 else { continue }
                    members.removeLast()
                    apps.removeValue(forKey: 1)
                    frames.removeValue(forKey: 1)
                    table.remove(1)
                    seenByArea.removeAll()
                }
            }
        }
    }

    private enum ModelApp: CaseIterable {
        case anySize
        case wholeLines
        case minimum
        case fixed

        func realSize(for requested: CGSize) -> CGSize {
            switch self {
            case .anySize:
                requested
            case .wholeLines:
                CGSize(
                    width: 16 + floor(max(0, requested.width - 16) / 8.4) * 8.4,
                    height: 40 + floor(max(0, requested.height - 40) / 19) * 19
                )
            case .minimum:
                CGSize(width: max(700, requested.width), height: max(400, requested.height))
            case .fixed:
                CGSize(width: 960, height: 480)
            }
        }
    }

    private struct SeededRNG {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }

        mutating func int(in range: Range<Int>) -> Int {
            range.lowerBound + Int(next() % UInt64(range.count))
        }

        mutating func cgFloat(in range: ClosedRange<CGFloat>) -> CGFloat {
            let unit = CGFloat(next() >> 11) / CGFloat(1 << 53)
            return range.lowerBound + unit * (range.upperBound - range.lowerBound)
        }
    }

    private typealias Move = SettingsExport.ScratchpadAutoMove

    @MainActor
    private struct Fixture {
        let controller: WMController
        let workspace: WorkspaceDescriptor.ID
        let monitor: Monitor

        var manager: WorkspaceManager {
            controller.workspaceManager
        }
    }

    private func makeFixture() throws -> Fixture {
        let controller = InputControllerTestSupport.controller(for: self)
        controller.layoutRefreshController.suspendForLockScreen()
        let manager = controller.workspaceManager
        let monitor = try XCTUnwrap(manager.monitors.first)
        let workspace = try XCTUnwrap(controller.activeWorkspace()).id
        _ = manager.setActiveWorkspace(workspace, on: monitor.id)
        return Fixture(controller: controller, workspace: workspace, monitor: monitor)
    }

    private func addMember(id: Int, frame: CGRect, to fixture: Fixture) -> WindowToken {
        let pid = pid_t(906_000 + id)
        let token = fixture.manager.addWindow(
            AXWindowRef(element: AXUIElementCreateApplication(pid), windowId: id),
            pid: pid,
            windowId: id,
            to: fixture.workspace,
            mode: .floating
        )
        fixture.manager.updateFloatingGeometry(frame: frame, for: token, referenceMonitor: fixture.monitor)
        XCTAssertTrue(fixture.manager.setScratchpadMembership(token, to: 1))
        return token
    }

    private func makeSettingsStore() -> SettingsStore {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMScratchpadAutoMoveTests-\(UUID().uuidString)", isDirectory: true)
        return SettingsStore(
            persistence: SettingsFilePersistence(
                directory: root.appendingPathComponent("config", isDirectory: true),
                startWatching: false,
                deferSaves: false
            ),
            runtimeState: RuntimeStateStore(
                directory: root.appendingPathComponent("state", isDirectory: true),
                deferSaves: false
            ),
            autosaveEnabled: false
        )
    }
}
