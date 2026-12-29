// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

final class CommandMatchTests: XCTestCase {
    private static let rawTitles = """
    Assign to Scratchpad 1
    Balance Sizes
    Center Floating Window
    Cycle How New Windows Open
    Cycle Size Backward
    Cycle Size Forward
    Cycle Where New Windows Open
    Cycle Workspace Padding
    Dim Inactive Windows
    Dim Toward
    Expand Container to Available Primary Span
    Focus Across Monitor at Edge
    Focus Down
    Focus Left
    Focus Right
    Focus Up
    Grow Container Primary Span
    Grow Focused Window
    Grow Window Primary Span
    Grow Window Secondary Span
    Move Container Down
    Move Container Left
    Move Container Right
    Move Container Up
    Move Down
    Move Focused Window to Monitor Above
    Move Focused Window to Monitor Below
    Move Focused Window to Monitor on Left
    Move Focused Window to Monitor on Right
    Move Focused Window to Workspace Down
    Move Focused Window to Workspace Slot 3
    Move Focused Window to Workspace Up
    Move Left
    Move Right
    Move Up
    Move Window Across Monitor at Edge
    Move Workspace to Monitor Above
    Move Workspace to Monitor Below
    Move Workspace to Monitor on Left
    Move Workspace to Monitor on Right
    Move to Root
    Next Height
    Next Width
    Open Command Palette
    Open Settings
    Previous Height
    Previous Width
    Raise All Floating Windows
    Redo Layout Change
    Reset Window Secondary Span
    Resize Down
    Resize Left
    Resize Right
    Resize Step
    Resize Up
    Set Container Primary Span
    Set Visible Containers to 3
    Set Visible Containers to Off
    Set Window Primary Span
    Set Window Secondary Span
    Set Workspace Layout to 3
    Set Workspace Padding 3
    Shrink Columns to Fit
    Shrink Container Primary Span
    Shrink Focused Window
    Shrink Window Primary Span
    Shrink Window Secondary Span
    Summon to the Right
    Swap Split
    Swap Workspace with Monitor Above
    Swap Workspace with Monitor Below
    Swap Workspace with Monitor on Left
    Swap Workspace with Monitor on Right
    Switch to Last Active Workspace
    Switch to Next Workspace
    Switch to Previous Workspace
    Switch to Workspace Slot 3
    Toggle 3
    Toggle Command Palette
    Toggle Container Full Primary Span
    Toggle Dim Inactive Windows
    Toggle Floating/Tiled Focus
    Toggle Hidden Icons Panel
    Toggle Overview
    Toggle Overview Mouse Button
    Toggle Scratchpad 1
    Toggle Split
    Toggle System Stats
    Toggle Workspace Bar
    Toggle Workspace Layout
    Undo Layout Change
    """

    private func loadTitles() -> [String] {
        let titles = Self.rawTitles
            .split(whereSeparator: \.isNewline)
            .map(String.init)
            .filter { !$0.isEmpty }
        XCTAssertFalse(titles.isEmpty)
        return titles
    }

    private func rankTitles(_ titles: [String], query: String) -> [(title: String, rank: CommandMatch.Rank)] {
        let prepared = titles.map { CommandMatch.Prepared(CommandMatch.Fields(title: $0)) }
        let q = CommandMatch.Query(query)
        var results: [(title: String, rank: CommandMatch.Rank)] = []
        for (title, item) in zip(titles, prepared) {
            if let r = CommandMatch.rank(item, query: q) {
                results.append((title, r))
            }
        }
        return results.sorted { $0.rank < $1.rank }
    }

    private func normalizedWordSet(_ text: String) -> [String] {
        text
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split { ch in
                ch.isWhitespace || ch == "." || ch == "-" || ch == "_" || ch == "/" || ch == "+"
            }
            .map(String.init)
            .sorted()
    }

    private func swapOnePairInLongestWord(_ title: String) -> String {
        // Split preserving separators so we only mutate the longest word.
        let separators: Set<Character> = [" ", ".", "-", "_", "/", "+"]
        var segments: [(text: String, isWord: Bool)] = []
        var current = ""
        var currentIsWord = false

        for ch in title {
            let isWord = !separators.contains(ch) && !ch.isWhitespace
            if current.isEmpty {
                current.append(ch)
                currentIsWord = isWord
            } else if isWord == currentIsWord {
                current.append(ch)
            } else {
                segments.append((current, currentIsWord))
                current = String(ch)
                currentIsWord = isWord
            }
        }
        if !current.isEmpty {
            segments.append((current, currentIsWord))
        }

        var longestIdx = -1
        var longestLen = 0
        for (idx, seg) in segments.enumerated() where seg.isWord {
            if seg.text.count > longestLen {
                longestLen = seg.text.count
                longestIdx = idx
            }
        }

        guard longestIdx >= 0 else { return title }
        var chars = Array(segments[longestIdx].text)
        guard chars.count >= 4 else { return title }

        // Index 0 is protected for 4-letter words per the spec.
        var swapped = false
        for i in 1 ..< (chars.count - 1) {
            if chars[i].lowercased() != chars[i + 1].lowercased() {
                chars.swapAt(i, i + 1)
                swapped = true
                break
            }
        }
        if !swapped && chars.count >= 5 {
            chars.swapAt(0, 1)
        }

        segments[longestIdx].text = String(chars)
        return segments.map(\.text).joined()
    }

    // MARK: - Real Title Queries

    func testMoveWindowSpacePutsMoveWindowToWorkspaceFirst() throws {
        let titles = loadTitles()
        let results = rankTitles(titles, query: "move window space")
        let first = try XCTUnwrap(results.first?.title)
        XCTAssertTrue(first.contains("Move") && first.contains("Window") && first.contains("Workspace"))
    }

    func testSpaceNextFindsSwitchToNextWorkspaceFirst() {
        let titles = loadTitles()
        let results = rankTitles(titles, query: "space next")
        XCTAssertEqual(results.first?.title, "Switch to Next Workspace")
    }

    func testTogleOverveiwFindsToggleOverviewFirst() {
        let titles = loadTitles()
        let results = rankTitles(titles, query: "togle overveiw")
        XCTAssertEqual(results.first?.title, "Toggle Overview")
    }

    func testRightSwapMonFindsSwapWorkspaceWithMonitorOnRightFirst() {
        let titles = loadTitles()
        let results = rankTitles(titles, query: "right swap mon")
        XCTAssertEqual(results.first?.title, "Swap Workspace with Monitor on Right")
    }

    func testNonsenseQueriesFindNothing() {
        let titles = loadTitles()
        XCTAssertTrue(rankTitles(titles, query: "xyz").isEmpty)
        XCTAssertTrue(rankTitles(titles, query: "qqqq").isEmpty)
        XCTAssertTrue(rankTitles(titles, query: "move banana").isEmpty)
    }

    func testShortQueriesDoNotReturnWildList() {
        let titles = loadTitles()

        let oResults = rankTitles(titles, query: "o")
        XCTAssertFalse(oResults.isEmpty)
        XCTAssertLessThanOrEqual(oResults.count, 20)
        for item in oResults {
            let words = normalizedWordSet(item.title)
            XCTAssertTrue(
                words.contains { $0.hasPrefix("o") },
                "Unexpected match for 'o': \(item.title)"
            )
        }

        let toResults = rankTitles(titles, query: "to")
        XCTAssertFalse(toResults.isEmpty)
        XCTAssertLessThanOrEqual(toResults.count, 40)
        for item in toResults {
            let words = normalizedWordSet(item.title)
            XCTAssertTrue(
                words.contains { $0.hasPrefix("to") },
                "Unexpected match for 'to': \(item.title)"
            )
        }
    }

    func testEachCompleteTitleFindsItselfFirst() {
        let titles = loadTitles()
        for title in titles {
            let results = rankTitles(titles, query: title)
            XCTAssertEqual(
                results.first?.title,
                title,
                "Expected '\(title)' first, got '\(results.first?.title ?? "nil")'"
            )
        }
    }

    func testEachReversedTitleFindsItselfFirstOrTiesSameWords() throws {
        let titles = loadTitles()
        for title in titles {
            let reversed = title
                .split { $0.isWhitespace || $0 == "/" }
                .reversed()
                .map(String.init)
                .joined(separator: " ")

            let results = rankTitles(titles, query: reversed)
            let bestRank = try XCTUnwrap(results.first?.rank, "No match for reversed '\(title)'")
            let topTied = results.prefix { $0.rank == bestRank }.map(\.title)
            XCTAssertTrue(
                topTied.contains(title),
                "'\(title)' not in top tied for reversed '\(reversed)': \(topTied)"
            )

            let expectedWords = normalizedWordSet(title)
            for winner in topTied {
                XCTAssertEqual(
                    normalizedWordSet(winner),
                    expectedWords,
                    "Unexpected tie '\(winner)' for reversed '\(title)'"
                )
            }
        }
    }

    func testEachTitleWithSwappedPairInLongestWordInTopThree() {
        let titles = loadTitles()
        for title in titles {
            let mutated = swapOnePairInLongestWord(title)
            let results = rankTitles(titles, query: mutated)
            let topThree = results.prefix(3).map(\.title)
            XCTAssertTrue(
                topThree.contains(title),
                "Expected '\(title)' in top 3 for '\(mutated)', got \(topThree)"
            )
        }
    }

    // MARK: - Typos, Digits, Joined Words, Shortcuts, Ordering

    func testSpecificTyposAndPrefixTyposWork() {
        let workspace = CommandMatch.Fields(title: "Switch to Next Workspace")
        let window = CommandMatch.Fields(title: "Grow Focused Window")
        let toggle = CommandMatch.Fields(title: "Toggle Overview")
        let floating = CommandMatch.Fields(title: "Center Floating Window")

        XCTAssertNotNil(CommandMatch.rank(workspace, query: "wrokspace"))
        XCTAssertNotNil(CommandMatch.rank(workspace, query: "worksapce"))
        XCTAssertNotNil(CommandMatch.rank(workspace, query: "wrok"))
        XCTAssertNotNil(CommandMatch.rank(window, query: "windwo"))
        XCTAssertNotNil(CommandMatch.rank(toggle, query: "tggle"))
        XCTAssertNotNil(CommandMatch.rank(floating, query: "flaoting"))

        // Two edits allowed from 8 letters on.
        XCTAssertNotNil(CommandMatch.rank(toggle, query: "ovreveiw"))

        // First-letter mistake allowed from 5 letters on, but not at 4 letters.
        XCTAssertNotNil(CommandMatch.rank(toggle, query: "oggle"))
        XCTAssertNil(CommandMatch.rank(workspace, query: "owrk"))
    }

    func testDigitsAreExact() {
        let ws3 = CommandMatch.Fields(title: "Switch to Workspace Slot 3")
        let ws4 = CommandMatch.Fields(title: "Switch to Workspace Slot 4")
        let v2 = CommandMatch.Fields(title: "Layout v200")
        let v3 = CommandMatch.Fields(title: "Layout v300")

        XCTAssertNotNil(CommandMatch.rank(ws3, query: "workspace 3"))
        XCTAssertNil(CommandMatch.rank(ws4, query: "workspace 3"))
        XCTAssertNotNil(CommandMatch.rank(v2, query: "v200"))
        XCTAssertNil(CommandMatch.rank(v3, query: "v200"))
    }

    func testJoinedWordsMatchTitleOrBeginning() {
        let fullScreen = CommandMatch.Fields(title: "Full Screen")
        let moveWindow = CommandMatch.Fields(title: "Move Window Across Monitor at Edge")
        let moveFocused = CommandMatch.Fields(title: "Move Focused Window to Monitor Above")

        XCTAssertNotNil(CommandMatch.rank(fullScreen, query: "fullscreen"))
        XCTAssertNotNil(CommandMatch.rank(moveWindow, query: "movewindow"))
        XCTAssertNotNil(CommandMatch.rank(moveWindow, query: "movewin"))
        XCTAssertNil(CommandMatch.rank(moveFocused, query: "movewindow"))
    }

    func testShortcutsMatchWithoutTyposOrInside() {
        let cmd = CommandMatch.Fields(
            title: "Focus Right",
            shortcut: ["Hyper+L", "Control Option Right"]
        )

        XCTAssertNotNil(CommandMatch.rank(cmd, query: "hyper+l"))
        XCTAssertNotNil(CommandMatch.rank(cmd, query: "control option"))
        XCTAssertNil(CommandMatch.rank(cmd, query: "hypre+l"))
        XCTAssertNil(CommandMatch.rank(cmd, query: "yper"))
    }

    func testTierAndQualityOrdering() throws {
        let whole = CommandMatch.Fields(title: "Toggle Overview")
        let beginning = CommandMatch.Fields(title: "Toggle Overview Mouse Button")
        let inOrderStart = CommandMatch.Fields(title: "Toggle Hidden Overview")
        let anyOrder = CommandMatch.Fields(title: "Show Overview Toggle")
        let inTerms = CommandMatch.Fields(title: "Expose", terms: ["toggle overview"])
        let inCategory = CommandMatch.Fields(title: "Expose", category: ["toggle overview"])
        let inShortcut = CommandMatch.Fields(title: "Expose", shortcut: ["toggle overview"])

        let q = "toggle overview"
        let rWhole = try XCTUnwrap(CommandMatch.rank(whole, query: q))
        let rBeginning = try XCTUnwrap(CommandMatch.rank(beginning, query: q))
        let rInOrder = try XCTUnwrap(CommandMatch.rank(inOrderStart, query: q))
        let rAnyOrder = try XCTUnwrap(CommandMatch.rank(anyOrder, query: q))
        let rTerms = try XCTUnwrap(CommandMatch.rank(inTerms, query: q))
        let rCategory = try XCTUnwrap(CommandMatch.rank(inCategory, query: q))
        let rShortcut = try XCTUnwrap(CommandMatch.rank(inShortcut, query: q))

        XCTAssertLessThan(rWhole, rBeginning)
        XCTAssertLessThan(rBeginning, rInOrder)
        XCTAssertLessThan(rInOrder, rAnyOrder)
        XCTAssertLessThan(rAnyOrder, rTerms)
        XCTAssertLessThan(rTerms, rCategory)
        XCTAssertLessThan(rCategory, rShortcut)

        // Non-typo always beats typo even across fields.
        let typoTitle = CommandMatch.Fields(title: "Toggle Overview")
        let exactTerms = CommandMatch.Fields(title: "Other", terms: ["togle"])
        let rTypo = try XCTUnwrap(CommandMatch.rank(typoTitle, query: "togle"))
        let rExact = try XCTUnwrap(CommandMatch.rank(exactTerms, query: "togle"))
        XCTAssertLessThan(rExact, rTypo)
    }

    func testEmptyQueryAndEqualRanksKeepStableOrder() throws {
        let titles = loadTitles()
        let emptyResults = rankTitles(titles, query: "")
        XCTAssertEqual(emptyResults.map(\.title), titles)

        let whitespaceResults = rankTitles(titles, query: "   ---  ")
        XCTAssertEqual(whitespaceResults.map(\.title), titles)

        // Two commands with identical match structure should have equal rank and preserve input order.
        let equalItems = [
            CommandMatch.Fields(title: "Move Focused Window to Workspace Down"),
            CommandMatch.Fields(title: "Move Focused Window to Workspace Up")
        ]
        let r0 = try XCTUnwrap(CommandMatch.rank(equalItems[0], query: "move window space"))
        let r1 = try XCTUnwrap(CommandMatch.rank(equalItems[1], query: "move window space"))
        XCTAssertEqual(r0, r1)

        let indexed = equalItems.enumerated().map {
            (idx: $0.offset, title: $0.element.title, rank: CommandMatch.rank($0.element, query: "move window space")!)
        }
        let sorted = indexed.sorted { $0.rank < $1.rank }
        XCTAssertEqual(sorted.map(\.idx), [0, 1])
    }

    // MARK: - Title Ranges

    func testTitleRangesForVariousCases() {
        func matchedSubstrings(_ title: String, query: String) -> [String] {
            let ranges = CommandMatch.titleRanges(title, query: query)
            for i in 0 ..< ranges.count {
                XCTAssertLessThan(ranges[i].lowerBound, ranges[i].upperBound)
                if i > 0 {
                    XCTAssertLessThan(ranges[i - 1].upperBound, ranges[i].lowerBound)
                }
            }
            return ranges.map { String(title[$0]) }
        }

        XCTAssertTrue(matchedSubstrings("Toggle Overview", query: "").isEmpty)

        XCTAssertEqual(
            matchedSubstrings("Move Focused Window to Workspace Down", query: "move win space"),
            ["Move", "Win", "space"]
        )

        XCTAssertEqual(
            matchedSubstrings("Toggle Overview", query: "togle overveiw"),
            ["Toggle", "Overview"]
        )
        XCTAssertEqual(
            matchedSubstrings("Switch to Next Workspace", query: "wrok"),
            ["Work"]
        )

        XCTAssertEqual(
            matchedSubstrings("Full Screen", query: "fullscreen"),
            ["Full", "Screen"]
        )
        XCTAssertEqual(
            matchedSubstrings("Move Window Across Monitor", query: "movewin"),
            ["Move", "Win"]
        )

        XCTAssertEqual(
            matchedSubstrings("Workspace", query: "work space"),
            ["Workspace"]
        )

        XCTAssertEqual(
            matchedSubstrings("Café 🚀 Launch", query: "cafe launch"),
            ["Café", "Launch"]
        )
        let decomposed = "Cafe\u{0301} 👨‍👩‍👧‍👦 Launch"
        XCTAssertEqual(
            matchedSubstrings(decomposed, query: "cafe launch"),
            ["Cafe\u{0301}", "Launch"]
        )
    }

    // MARK: - Performance

    func testRankingWholeListAnd250CommandsIsFast() {
        let titles = loadTitles()
        var expanded: [CommandMatch.Prepared] = []
        expanded.reserveCapacity(250)
        while expanded.count < 250 {
            for title in titles where expanded.count < 250 {
                expanded.append(CommandMatch.Prepared(CommandMatch.Fields(title: title)))
            }
        }

        let queries = [
            CommandMatch.Query("move window space"),
            CommandMatch.Query("togle overveiw"),
            CommandMatch.Query("right swap mon")
        ]

        // Warm up once, then measure ranking 250 prepared commands per query.
        for q in queries {
            _ = expanded.compactMap { CommandMatch.rank($0, query: q) }
        }

        let clock = ContinuousClock()
        for q in queries {
            var count = 0
            let elapsed = clock.measure {
                for item in expanded {
                    if CommandMatch.rank(item, query: q) != nil {
                        count += 1
                    }
                }
            }
            XCTAssertGreaterThan(count, 0)
            XCTAssertLessThan(elapsed, .milliseconds(200), "Ranking 250 commands took \(elapsed)")
        }
    }
}
