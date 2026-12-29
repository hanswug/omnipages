// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import OmniWMAutomation
@testable import OmniWMCtl
import OmniWMIPC
import XCTest

final class CLICompletionSelectorTests: XCTestCase {
    func testValueTakingFlagsAndQuotedArgumentsKeepTheCommandPosition() {
        assertSuggestions([
            (["omnipagesctl", "--json", "command", "resize", "horizontal", ""], ["grow", "shrink"]),
            (["omnipagesctl", "command", "--format", "json", "resize", "horizontal", "sh"], ["shrink"]),
            (["omnipagesctl", "query", "windows", "--app", "Visual Studio Code", "--fields", "ti"], ["title"]),
            (["omnipagesctl", "rule", "add", "--title-substring", ""], []),
            (["omnipagesctl", "rule", "add", "--layout", "fl"], ["float"])
        ])
    }

    func testWorkspaceMovementCountsOnlyPositionalsAndExcludesUsedFlags() {
        let movement = ["omnipagesctl", "workspace", CLICompletionCatalog.workspaceMoveActionName, "Design Space"]
        let directions = CLICompletionCatalog.workspaceMoveDirections
        let flags = CLICompletionCatalog.workspaceMoveOptionalFlags
        assertSuggestions([
            (movement + [""], directions + flags),
            (movement + flags + ["--format", "json", ""], directions),
            (movement + ["left", ""], flags),
            (movement + ["left", "extra", ""], [])
        ])
    }

    func testFieldsAndChannelListsPreservePrefixesWithoutRepeatingSelections() {
        let query = ["omnipagesctl", "query", "windows", "--fields"]
        let remainingFields = IPCAutomationManifest.windowFieldCatalog.filter { $0 != "id" }.map { "id," + $0 }
        let channels = IPCSubscriptionChannel.allCases.filter { $0 != .focus }.map { "focus," + $0.rawValue }
        assertSuggestions([
            (query + ["id,ti"], ["id,title"]),
            (query + ["id,"], remainingFields),
            (["omnipagesctl", "subscribe", "focus,work"], ["focus,workspace-bar"]),
            (["omnipagesctl", "watch", "focus,"], channels)
        ])
    }

    func testGatherAndNestedLiteralSlotsRemainSeparate() {
        let gather = ["omnipagesctl", "window", "gather"]
        assertSuggestions([
            (gather + ["ow_a", ""], [CLICompletionCatalog.windowGatherReachFlag]),
            (gather + [CLICompletionCatalog.windowGatherReachFlag, ""], CLICompletionCatalog.windowGatherReaches),
            (gather + [CLICompletionCatalog.windowGatherReachFlag, "all", "ow_a", ""], []),
            (["omnipagesctl", "command", "scratchpad", "assign", ""], IPCScratchpadSlots.range.map(String.init)),
            (["omnipagesctl", "command", "resize", "vertical", ""], ["grow", "shrink"])
        ])
    }

    func testGlobalFlagsAndTheirValuesComeFromTheCatalog() {
        let formats = CLICompletionCatalog.flagValuesByName["--format"] ?? []
        let sortValues = CLICompletionCatalog.flagValuesByName["--sort"] ?? []
        assertSuggestions([
            (["omnipagesctl", "--for"], ["--format"]),
            (["omnipagesctl", "query", "windows", "--format", ""], formats),
            (["omnipagesctl", "query", "windows", "--sort", ""], sortValues),
            (["omnipagesctl", "--json", "query", "windows", "--j"], []),
            (["omnipagesctl", "completion", "z"], ["zsh"])
        ])
    }

    func testWatchChildrenAndFreeArgumentsReceiveNoCandidates() {
        for words in [
            ["omnipagesctl", "watch", "focus", "--exec", ""],
            ["omnipagesctl", "watch", "focus", "--exec", "nu", "--format", ""],
            ["omnipagesctl", "window", "focus", ""],
            ["omnipagesctl", "workspace", "focus-name", ""],
            ["omnipagesctl", "command", "focus-column", "3", ""]
        ] {
            XCTAssertEqual(CLICompletionSelector.suggestions(words: words), [], words.joined(separator: " "))
        }
    }

    private func assertSuggestions(
        _ cases: [([String], [String])],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for (words, expected) in cases {
            XCTAssertEqual(
                CLICompletionSelector.suggestions(words: words), expected.sorted(),
                words.joined(separator: " "), file: file, line: line
            )
        }
    }
}
