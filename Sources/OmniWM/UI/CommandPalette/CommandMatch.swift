// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

// Ranks a command against what was typed: words in any order, small typing mistakes, nothing rather
// than a wild guess. Written by agy.
struct CommandMatch: Sendable {
    struct Fields: Sendable, Hashable {
        var title: String
        var terms: [String]
        var category: [String]
        var shortcut: [String]

        init(title: String, terms: [String] = [], category: [String] = [], shortcut: [String] = []) {
            self.title = title
            self.terms = terms
            self.category = category
            self.shortcut = shortcut
        }
    }

    struct Rank: Comparable, Hashable, Sendable {
        // [usedTypo, tier, reused, worstKind, edits, typos, insides, prefixes, nonTitle, unmatchedTitle]
        fileprivate let key: [Int]
        fileprivate static let empty = Rank(key: Array(repeating: 0, count: 10))
        fileprivate var usedTypo: Bool {
            key[0] != 0
        }

        static func < (lhs: Rank, rhs: Rank) -> Bool {
            lhs.key.lexicographicallyPrecedes(rhs.key)
        }
    }

    struct Prepared: Sendable {
        fileprivate let entries: [Entry]
        fileprivate let titleCount: Int

        init(_ fields: Fields) {
            var list: [Entry] = []
            for (field, texts) in [
                (Field.title, [fields.title]),
                (.terms, fields.terms),
                (.category, fields.category),
                (.shortcut, fields.shortcut)
            ] {
                for (i, word) in texts.flatMap(CommandMatch.tokenize).enumerated() {
                    list.append(Entry(id: list.count, field: field, index: i, word: word))
                }
            }
            self.entries = list
            self.titleCount = list.prefix { $0.field == .title }.count
        }
    }

    struct Query: Sendable {
        fileprivate let words: [Word]
        init(_ text: String) {
            self.words = CommandMatch.tokenize(text)
        }
    }

    // nil: doesn't match. Lower is better.
    static func rank(_ fields: Fields, query: String) -> Rank? {
        rank(Prepared(fields), query: Query(query))
    }

    // nil: doesn't match. Lower is better.
    static func rank(_ prepared: Prepared, query: Query) -> Rank? {
        if query.words.isEmpty { return .empty }
        let joined = rankJoinedTitle(prepared, queryWords: query.words)
        let lists = matchLists(query.words, in: prepared.entries)
        let normal = lists.contains(where: \.isEmpty) ? nil : bestAssignment(lists, titleCount: prepared.titleCount)?
            .rank
        return [joined, normal].compactMap { $0 }.min()
    }

    // Which characters of the title to show bold.
    static func titleRanges(_ title: String, query: String) -> [Range<String.Index>] {
        let qWords = tokenize(query), tWords = tokenize(title)
        guard !qWords.isEmpty, !tWords.isEmpty else { return [] }

        if qWords.count == 1, tWords.count >= 2, qWords[0].chars.count > tWords[0].chars.count,
           tWords.flatMap(\.chars).starts(with: qWords[0].chars)
        {
            return mergeRanges(Array(tWords.flatMap(\.ranges).prefix(qWords[0].chars.count)))
        }

        let entries = tWords.enumerated()
            .map { Entry(id: $0.offset, field: .title, index: $0.offset, word: $0.element) }
        let lists = matchLists(qWords, in: entries).filter { !$0.isEmpty }
        guard let chosen = bestAssignment(lists, titleCount: tWords.count)?.chosen else { return [] }
        return mergeRanges(chosen.map { cand in
            let ranges = tWords[cand.entry.index].ranges
            let span = cand.match.span
            return ranges[span.lowerBound].lowerBound ..< ranges[span.upperBound - 1].upperBound
        })
    }
}

extension CommandMatch {
    fileprivate enum Field: Int, Sendable { case title = 0, terms = 1, category = 2, shortcut = 3 }
    private enum Kind: Int { case exact = 0, prefix = 1, inside = 2, typo = 3 }

    fileprivate struct Word: Sendable { let chars: [Character]
        let hasDigit: Bool
        let ranges: [Range<String.Index>]
    }

    fileprivate struct Entry: Sendable { let id: Int
        let field: Field
        let index: Int
        let word: Word
    }

    private struct WordMatch { let kind: Kind
        let edits: Int
        let full: Bool
        let span: Range<Int>
    }

    private struct Candidate { let entry: Entry
        let match: WordMatch
    }

    private static func tokenize(_ text: String) -> [Word] {
        var words: [Word] = [], chars: [Character] = [], ranges: [Range<String.Index>] = [], hasDigit = false
        func flush() {
            guard !chars.isEmpty else { return }
            words.append(Word(chars: chars, hasDigit: hasDigit, ranges: ranges))
            chars = []
            ranges = []
            hasDigit = false
        }
        for i in text.indices {
            let next = text.index(after: i), ch = text[i]
            if ch.isWhitespace || ".-_/+".contains(ch) {
                flush()
            } else {
                for folded in String(ch).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) {
                    if folded.isNumber { hasDigit = true }
                    chars.append(folded)
                    ranges.append(i ..< next)
                }
            }
        }
        flush()
        return words
    }

    private static func matchWord(_ query: Word, _ target: Word, allowFuzzy: Bool) -> WordMatch? {
        let qChars = query.chars, tChars = target.chars
        if tChars.starts(with: qChars) {
            let exact = qChars.count == tChars.count
            return WordMatch(kind: exact ? .exact : .prefix, edits: 0, full: exact, span: 0 ..< qChars.count)
        }
        guard allowFuzzy else { return nil }
        if qChars.count >= 3 && qChars.count < tChars.count,
           let pos = (1 ... (tChars.count - qChars.count)).first(where: {
               tChars[$0 ..< ($0 + qChars.count)].elementsEqual(qChars)
           })
        {
            return WordMatch(kind: .inside, edits: 0, full: false, span: pos ..< (pos + qChars.count))
        }
        guard qChars.count >= 4, !query.hasDigit, !target.hasDigit,
              qChars.count >= 5 || qChars[0] == tChars[0]
        else { return nil }
        let maxDist = qChars.count >= 8 ? 2 : 1
        guard let (dist, len) = prefixEditDistance(qChars, tChars, maxDist: maxDist) else { return nil }
        return WordMatch(kind: .typo, edits: dist, full: len == tChars.count, span: 0 ..< len)
    }

    // Optimal String Alignment (allows adjacent swaps) matching `query` against any prefix of `target`.
    private static func prefixEditDistance(_ query: [Character], _ target: [Character], maxDist: Int) -> (Int, Int)? {
        let qLen = query.count, tLen = target.count, limit = min(tLen, qLen + maxDist)
        guard limit >= max(1, qLen - maxDist) else { return nil }
        var dp = Array(repeating: Array(repeating: 0, count: limit + 1), count: qLen + 1)
        for i in 0 ... qLen { dp[i][0] = i }
        for j in 0 ... limit { dp[0][j] = j }
        for i in 1 ... qLen {
            for j in 1 ... limit {
                let cost = query[i - 1] == target[j - 1] ? 0 : 1
                var best = min(dp[i - 1][j] + 1, dp[i][j - 1] + 1, dp[i - 1][j - 1] + cost)
                if i > 1 && j > 1 && query[i - 1] == target[j - 2] && query[i - 2] == target[j - 1] {
                    best = min(best, dp[i - 2][j - 2] + 1)
                }
                dp[i][j] = best
            }
        }
        var bestDist = maxDist + 1, bestLen = 0
        for j in max(1, qLen - maxDist) ... limit {
            let dist = dp[qLen][j]
            if dist < bestDist || (dist == bestDist && j == tLen) {
                bestDist = dist
                bestLen = j
            }
        }
        return bestDist <= maxDist ? (bestDist, bestLen) : nil
    }

    private static func matchLists(_ queryWords: [Word], in entries: [Entry]) -> [[Candidate]] {
        queryWords.map { qWord in
            entries.compactMap { entry -> Candidate? in
                matchWord(qWord, entry.word, allowFuzzy: entry.field != .shortcut)
                    .map { Candidate(entry: entry, match: $0) }
            }.sorted { lhs, rhs in
                (
                    lhs.match.kind == .typo ? 1 : 0,
                    lhs.entry.field.rawValue,
                    lhs.match.kind.rawValue,
                    lhs.match.edits,
                    lhs.entry.index
                )
                    < (
                        rhs.match.kind == .typo ? 1 : 0,
                        rhs.entry.field.rawValue,
                        rhs.match.kind.rawValue,
                        rhs.match.edits,
                        rhs.entry.index
                    )
            }
        }
    }

    private static func rankJoinedTitle(_ prepared: Prepared, queryWords: [Word]) -> Rank? {
        guard queryWords.count == 1, prepared.titleCount >= 2 else { return nil }
        let qChars = queryWords[0].chars
        guard qChars.count > prepared.entries[0].word.chars.count else { return nil }
        let titleEntries = prepared.entries.prefix(prepared.titleCount)
        let joined = titleEntries.flatMap(\.word.chars)
        guard joined.starts(with: qChars) else { return nil }
        if qChars.count == joined.count { return .empty }
        var covered = 0, consumed = 0
        for entry in titleEntries where consumed < qChars.count {
            consumed += entry.word.chars.count
            covered += 1
        }
        let boundary = consumed == qChars.count
        return Rank(key: [0, 1, 0, boundary ? 0 : 1, 0, 0, 0, boundary ? 0 : 1, 0, prepared.titleCount - covered])
    }

    private static func bestAssignment(
        _ candidates: [[Candidate]], titleCount: Int
    ) -> (chosen: [Candidate], rank: Rank)? {
        guard !candidates.isEmpty else { return nil }
        var best: ([Candidate], Rank)?, current: [Candidate] = [], states = 0
        func dfs(_ depth: Int, _ usedTypo: Bool) {
            guard states < 1024 else { return }
            if depth == candidates.count {
                states += 1
                let rank = computeRank(current, titleCount: titleCount)
                if best == nil || rank < best!.1 { best = (current, rank) }
                return
            }
            for cand in candidates[depth] {
                let nextTypo = usedTypo || cand.match.kind == .typo
                if let bestMatch = best, !bestMatch.1.usedTypo && nextTypo { continue }
                current.append(cand)
                dfs(depth + 1, nextTypo)
                current.removeLast()
            }
        }
        dfs(0, false)
        return best
    }

    private static func computeRank(_ chosen: [Candidate], titleCount: Int) -> Rank {
        let maxField = chosen.map(\.entry.field.rawValue).max() ?? 0
        let kinds = chosen.map(\.match.kind)
        let distinctTitle = Set(chosen.filter { $0.entry.field == .title }.map(\.entry.index)).count
        let tier = maxField == 0 ? titleTier(chosen, titleCount: titleCount) : maxField + 3
        return Rank(key: [
            kinds.contains(.typo) ? 1 : 0, tier, chosen.count - Set(chosen.map(\.entry.id)).count,
            kinds.map(\.rawValue).max() ?? 0, chosen.reduce(0) { $0 + $1.match.edits },
            kinds.filter { $0 == .typo }.count, kinds.filter { $0 == .inside }.count,
            kinds.filter { $0 == .prefix }.count, chosen.filter { $0.entry.field != .title }.count,
            max(0, titleCount - distinctTitle)
        ])
    }

    private static func titleTier(_ chosen: [Candidate], titleCount: Int) -> Int {
        let idx = chosen.map(\.entry.index)
        guard idx.first == 0, zip(idx, idx.dropFirst()).allSatisfy(<) else { return 3 }
        if idx.enumerated().allSatisfy({ $0.offset == $0.element }),
           chosen.dropLast().allSatisfy(\.match.full), let last = chosen.last
        {
            if chosen.count == titleCount && last.match.full { return 0 }
            if last.match.kind != .inside { return 1 }
            return chosen.count == 1 ? 3 : 2
        }
        return chosen[0].match.kind == .inside ? 3 : 2
    }

    private static func mergeRanges(_ ranges: [Range<String.Index>]) -> [Range<String.Index>] {
        var merged: [Range<String.Index>] = []
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound ..< max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }
}
