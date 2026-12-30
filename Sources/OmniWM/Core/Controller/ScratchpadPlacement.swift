// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics

struct ScratchpadFitRecord: Equatable {
    var size: CGSize
    var share: CGSize
    var keep: CGPoint
    var placed: CGSize?
    var placedOrigin: CGPoint?
    var previousPlaced: CGSize?
    var awaitingSettle: Bool = false

    init(frame: CGRect, in area: CGRect) {
        size = frame.size
        share = ScratchpadPlacement.share(of: frame.size, in: area)
        keep = ScratchpadPlacement.keep(of: frame, in: area)
        placed = nil
        placedOrigin = nil
        previousPlaced = nil
        awaitingSettle = false
    }

    @discardableResult
    mutating func observe(frame: CGRect, in area: CGRect) -> Bool {
        guard !awaitingSettle else { return false }
        if let placed,
           ScratchpadPlacement.sizesMatch(frame.size, placed, tolerance: 2)
        {
            if let placedOrigin,
               abs(frame.minX - placedOrigin.x) > 2 || abs(frame.minY - placedOrigin.y) > 2
            {
                keep = ScratchpadPlacement.keep(of: frame, in: area)
                return true
            }
            return false
        }
        self = Self(frame: frame, in: area)
        return true
    }

    mutating func markPlanned() {
        if !awaitingSettle {
            previousPlaced = placed
        }
        awaitingSettle = true
    }

    mutating func recordPlaced(_ frame: CGRect) {
        placed = frame.size
        placedOrigin = frame.origin
        awaitingSettle = false
    }
}

struct ScratchpadLateSettleResult<Key: Hashable> {
    var moves: [(key: Key, origin: CGPoint)]
    var retries: [Key]
}

struct ScratchpadFitTable<Key: Hashable> {
    typealias Move = SettingsExport.ScratchpadAutoMove

    var records: [Key: ScratchpadFitRecord] = [:]
    var handEditVersion: UInt64 = 0

    mutating func observe(_ key: Key, frame: CGRect, in area: CGRect) {
        if var record = records[key] {
            let changed = record.observe(frame: frame, in: area)
            records[key] = record
            if changed { handEditVersion &+= 1 }
        } else {
            records[key] = ScratchpadFitRecord(frame: frame, in: area)
            handEditVersion &+= 1
        }
    }

    mutating func plan(_ members: [(key: Key, frame: CGRect)], in area: CGRect, move: Move) -> [CGRect] {
        let memberRecords = members.map { member -> ScratchpadFitRecord in
            if let existing = records[member.key] {
                return existing
            }
            let created = ScratchpadFitRecord(frame: member.frame, in: area)
            records[member.key] = created
            return created
        }
        let placed = ScratchpadPlacement.frames(for: memberRecords, in: area, move: move)
        for member in members {
            records[member.key]?.markPlanned()
        }
        return placed
    }

    mutating func settle(
        _ observed: [(key: Key, frame: CGRect)],
        requested: [Key: CGRect],
        in area: CGRect,
        move: Move
    ) -> [(key: Key, origin: CGPoint)] {
        let answers = Dictionary(uniqueKeysWithValues: observed.map { ($0.key, $0.frame) })
        return settle(observed.map(\.key), answers: answers, requested: requested, in: area, move: move)
    }

    mutating func settle(
        _ keys: [Key],
        answers: [Key: CGRect],
        requested: [Key: CGRect],
        in area: CGRect,
        move: Move
    ) -> [(key: Key, origin: CGPoint)] {
        var needsMove = false
        for key in keys {
            guard let realFrame = answers[key] else { continue }
            if needsReposition(realFrame, requested: requested[key], in: area) {
                needsMove = true
            }
        }
        guard needsMove else {
            for key in keys {
                if let realFrame = answers[key] {
                    records[key]?.recordPlaced(realFrame)
                }
            }
            return []
        }
        return realign(keys, answers: answers, requested: requested, in: area, move: move)
    }

    mutating func lateSettle(
        _ observed: [(key: Key, frame: CGRect)],
        requested: [Key: CGRect],
        in area: CGRect,
        move: Move
    ) -> ScratchpadLateSettleResult<Key> {
        var retries: [Key] = []
        var answers: [Key: CGRect] = [:]
        var settleOnly: [(key: Key, frame: CGRect)] = []
        var needsRealign = false
        for (key, frame) in observed {
            switch lateAction(for: key, frame: frame, requested: requested, in: area) {
            case .ignore:
                if records[key] != nil { answers[key] = frame }
            case .settleOnly:
                settleOnly.append((key, frame))
                answers[key] = frame
            case .realign:
                answers[key] = frame
                needsRealign = true
            case .retry:
                retries.append(key)
            }
        }
        guard needsRealign else {
            for (key, frame) in settleOnly {
                records[key]?.recordPlaced(frame)
            }
            return ScratchpadLateSettleResult(moves: [], retries: retries)
        }
        let moves = realign(observed.map(\.key), answers: answers, requested: requested, in: area, move: move)
        return ScratchpadLateSettleResult(moves: moves, retries: retries)
    }

    private enum LateAction {
        case ignore
        case settleOnly
        case realign
        case retry
    }

    private func lateAction(
        for key: Key,
        frame: CGRect,
        requested: [Key: CGRect],
        in area: CGRect
    ) -> LateAction {
        guard let record = records[key] else { return .ignore }
        if record.awaitingSettle {
            if isStalePreviousSize(frame.size, for: key, requested: requested) {
                return .retry
            }
            return needsReposition(frame, requested: requested[key], in: area) ? .realign : .settleOnly
        }
        guard let placed = record.placed,
              !ScratchpadPlacement.sizesMatch(frame.size, placed, tolerance: 2)
        else { return .ignore }
        return isStalePreviousSize(frame.size, for: key, requested: requested) ? .retry : .realign
    }

    private func isStalePreviousSize(
        _ size: CGSize,
        for key: Key,
        requested: [Key: CGRect]
    ) -> Bool {
        guard let previous = records[key]?.previousPlaced,
              let asked = requested[key]
        else { return false }
        return ScratchpadPlacement.sizesMatch(size, previous, tolerance: 2)
            && !ScratchpadPlacement.sizesMatch(size, asked.size, tolerance: 2)
    }

    private func needsReposition(_ realFrame: CGRect, requested: CGRect?, in area: CGRect) -> Bool {
        let sizeChanged: Bool = if let asked = requested {
            abs(realFrame.width - asked.width) >= 1 || abs(realFrame.height - asked.height) >= 1
        } else {
            false
        }
        return sizeChanged || ScratchpadPlacement.sticksOutWhenFits(realFrame, in: area)
    }

    private mutating func realign(
        _ keys: [Key],
        answers: [Key: CGRect],
        requested: [Key: CGRect],
        in area: CGRect,
        move: Move
    ) -> [(key: Key, origin: CGPoint)] {
        let sizes = keys.map { key in
            answers[key]?.size ?? requested[key]?.size ?? records[key]?.size ?? .zero
        }
        let keeps = keys.map { key in
            records[key]?.keep
                ?? answers[key].map { ScratchpadPlacement.keep(of: $0, in: area) }
                ?? CGPoint(x: 0.5, y: 0.5)
        }
        let recomputed = ScratchpadPlacement.frames(sizes: sizes, keeps: keeps, in: area, move: move)
        var moves: [(key: Key, origin: CGPoint)] = []
        for (key, target) in zip(keys, recomputed) {
            guard let realFrame = answers[key] else { continue }
            let originChanged = abs(target.minX - realFrame.minX) >= 1
                || abs(target.minY - realFrame.minY) >= 1
                || (ScratchpadPlacement.sticksOutWhenFits(realFrame, in: area) && target.origin != realFrame.origin)
            if originChanged {
                records[key]?.recordPlaced(CGRect(origin: target.origin, size: realFrame.size))
                moves.append((key, target.origin))
            } else {
                records[key]?.recordPlaced(realFrame)
            }
        }
        return moves
    }

    mutating func remove(_ key: Key) {
        records.removeValue(forKey: key)
    }

    mutating func rekey(from oldKey: Key, to newKey: Key) {
        guard oldKey != newKey, let record = records.removeValue(forKey: oldKey) else { return }
        records[newKey] = record
    }

    mutating func prune(keeping isKept: (Key) -> Bool) {
        records = records.filter { isKept($0.key) }
    }
}

enum ScratchpadPlacement {
    typealias Move = SettingsExport.ScratchpadAutoMove

    enum AxisAlignment {
        case start, middle, end
    }

    static let cascadeStep: CGFloat = 28

    static func sizesMatch(_ lhs: CGSize, _ rhs: CGSize, tolerance: CGFloat) -> Bool {
        abs(lhs.width - rhs.width) <= tolerance && abs(lhs.height - rhs.height) <= tolerance
    }

    static func sticksOutWhenFits(_ frame: CGRect, in area: CGRect) -> Bool {
        let xSticksOut = frame.width <= area.width
            && (frame.minX < area.minX || frame.maxX > area.maxX)
        let ySticksOut = frame.height <= area.height
            && (frame.minY < area.minY || frame.maxY > area.maxY)
        return xSticksOut || ySticksOut
    }

    static func share(of size: CGSize, in area: CGRect) -> CGSize {
        guard area.width > 0, area.height > 0 else { return CGSize(width: 1, height: 1) }
        return CGSize(
            width: min(1, max(0, size.width / area.width)),
            height: min(1, max(0, size.height / area.height))
        )
    }

    static func keep(of frame: CGRect, in area: CGRect) -> CGPoint {
        CGPoint(
            x: keepFraction(origin: frame.minX, length: frame.width, start: area.minX, areaLength: area.width),
            y: keepFraction(origin: frame.minY, length: frame.height, start: area.minY, areaLength: area.height)
        )
    }

    static func fittedLength(
        size: CGFloat,
        share: CGFloat,
        in areaLength: CGFloat,
        inset: CGFloat = 0,
        autoFit: Bool = true
    ) -> CGFloat {
        let available = max(1, (areaLength - inset).rounded(.down))
        let raw = autoFit && size > available ? share * areaLength : size
        return max(1, min(raw.rounded(.up), available))
    }

    static func fittedSize(
        size: CGSize,
        share: CGSize,
        in area: CGRect,
        inset: CGSize = .zero,
        autoFit: Bool = true
    ) -> CGSize {
        CGSize(
            width: fittedLength(
                size: size.width, share: share.width, in: area.width, inset: inset.width, autoFit: autoFit
            ),
            height: fittedLength(
                size: size.height, share: share.height, in: area.height, inset: inset.height, autoFit: autoFit
            )
        )
    }

    static func cascadeInset(
        count: Int,
        horizontal: Move.Horizontal,
        vertical: Move.Vertical,
        step: CGFloat = cascadeStep
    ) -> CGSize {
        let steps = CGFloat(max(0, count - 1)) * step
        return CGSize(
            width: horizontal == .keep ? 0 : steps,
            height: vertical == .keep ? 0 : steps
        )
    }

    static func frames(
        for records: [ScratchpadFitRecord],
        in area: CGRect,
        move: Move,
        step: CGFloat = cascadeStep
    ) -> [CGRect] {
        let inset = cascadeInset(
            count: records.count,
            horizontal: move.horizontal,
            vertical: move.vertical,
            step: step
        )
        let sizes = records.map {
            fittedSize(size: $0.size, share: $0.share, in: area, inset: inset, autoFit: move.autoFit)
        }
        return frames(sizes: sizes, keeps: records.map(\.keep), in: area, move: move, step: step)
    }

    static func frames(
        sizes: [CGSize],
        keeps: [CGPoint],
        in area: CGRect,
        move: Move,
        step: CGFloat = cascadeStep
    ) -> [CGRect] {
        let width = Axis(start: area.minX, length: area.width)
        let xs = width.starts(
            lengths: sizes.map(\.width),
            keeps: keeps.map(\.x),
            alignment: move.horizontal.placementAlignment,
            step: step,
            mirrored: move.horizontal == .right
        )
        let ys = verticalOrigins(
            heights: sizes.map(\.height),
            keeps: keeps.map(\.y),
            area: area,
            alignment: move.vertical.placementAlignment,
            step: step
        )
        return sizes.indices.map { index in
            CGRect(x: xs[index], y: ys[index], width: sizes[index].width, height: sizes[index].height)
        }
    }

    private static func keepFraction(
        origin: CGFloat,
        length: CGFloat,
        start: CGFloat,
        areaLength: CGFloat
    ) -> CGFloat {
        let room = areaLength - length
        guard room > 0 else { return 0.5 }
        return min(1, max(0, (origin - start) / room))
    }

    private static func verticalOrigins(
        heights: [CGFloat],
        keeps: [CGFloat],
        area: CGRect,
        alignment: AxisAlignment?,
        step: CGFloat
    ) -> [CGFloat] {
        guard let alignment else {
            return zip(heights, keeps).map { height, fraction in
                let raw = (area.minY + fraction * (area.height - height)).rounded()
                guard height <= area.height else { return raw }
                return min(max(raw, area.minY), area.maxY - height)
            }
        }
        let tops = Axis(start: area.minY, length: area.height).starts(
            lengths: heights,
            keeps: keeps,
            alignment: alignment,
            step: step,
            mirrored: false
        )
        return heights.indices.map { index in
            let height = heights[index]
            let y = area.maxY - (tops[index] - area.minY) - height
            guard height <= area.height else { return y }
            return min(max(y, area.minY), area.maxY - height)
        }
    }

    private struct Axis {
        let start: CGFloat
        let length: CGFloat

        func starts(
            lengths: [CGFloat],
            keeps: [CGFloat],
            alignment: AxisAlignment?,
            step: CGFloat,
            mirrored: Bool
        ) -> [CGFloat] {
            guard let alignment else {
                return zip(lengths, keeps).map { size, fraction in
                    let raw = (start + fraction * (length - size)).rounded()
                    guard size <= length else { return raw }
                    return min(max(raw, start), start + length - size)
                }
            }
            let span = lengths.indices.map { CGFloat($0) * step + lengths[$0] }.max() ?? 0
            let groupStart = switch alignment {
            case .start: start
            case .middle: (start + (length - span) / 2).rounded()
            case .end: start + length - span
            }
            return lengths.indices.map { index in
                let size = lengths[index]
                let offset = CGFloat(index) * step
                let raw = mirrored ? groupStart + span - offset - size : groupStart + offset
                guard size <= length else { return raw }
                return min(max(raw, start), start + length - size)
            }
        }
    }
}

extension ScratchpadMoveHorizontal {
    var placementAlignment: ScratchpadPlacement.AxisAlignment? {
        switch self {
        case .left: .start
        case .middle: .middle
        case .right: .end
        case .keep: nil
        }
    }
}

extension ScratchpadMoveVertical {
    var placementAlignment: ScratchpadPlacement.AxisAlignment? {
        switch self {
        case .top: .start
        case .middle: .middle
        case .bottom: .end
        case .keep: nil
        }
    }
}
