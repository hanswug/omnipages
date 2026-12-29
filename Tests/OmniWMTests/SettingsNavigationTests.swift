// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import XCTest

@MainActor
final class SettingsNavigationTests: XCTestCase {
    func testEveryDestinationAppearsInExactlyOneSidebarGroup() {
        let destinations = SettingsSectionGroup.allCases.flatMap(\.sections)
        XCTAssertEqual(Set(destinations), Set(SettingsSection.allCases))
        XCTAssertEqual(destinations.count, Set(destinations).count)
        XCTAssertEqual(SettingsSectionGroup.desktop.sections, [.workspaceBar, .menuBar])
    }

    func testSearchFindsIndividualControls() throws {
        let border = try XCTUnwrap(
            SettingsSearchIndex.results(for: "Border Width")
                .first { $0.title == "Border Width" }
        )
        XCTAssertEqual(border.route, SettingsRoute(section: .appearance, tab: "borders", anchor: "Border Width"))
        let spacing = try XCTUnwrap(SettingsSearchIndex.results(for: "Inner Gaps").first { $0.route.tab == "spacing" })
        XCTAssertEqual(spacing.route.section, .layouts)
        XCTAssertEqual(spacing.route.anchor, "Inner Gaps")
        for title in ["Niri Edge Navigation", "Edge navigation interval"] {
            let route = SettingsRoute(section: .mouseTrackpad, tab: "mouse", anchor: title)
            XCTAssertTrue(SettingsSearchIndex.results(for: title).contains { $0.route == route })
        }
        XCTAssertTrue(
            SettingsSearchIndex.results(for: "Favorites").contains { $0.route.section == .commandPalette }
        )
        XCTAssertTrue(SettingsSearchIndex.results(for: "zqvnomatch").isEmpty)
        XCTAssertTrue(SettingsSearchIndex.results(for: "  ").isEmpty)
    }

    func testDirtyRuleBlocksNavigationAndCancelKeepsTheDraft() {
        let navigation = SettingsNavigationModel()
        navigation.section = .appRules
        navigation.ruleEditorState.isDirty = true
        navigation.searchText = "gaps"
        let requested = SettingsRoute(section: .workspaceBar, itemID: "clock")
        navigation.request(requested)
        XCTAssertEqual(navigation.section, .appRules)
        XCTAssertEqual(navigation.pendingRoute, requested)
        XCTAssertTrue(navigation.ruleEditorState.isDirty)
        navigation.cancelNavigation()
        XCTAssertNil(navigation.pendingRoute)
        XCTAssertTrue(navigation.ruleEditorState.isDirty)
        XCTAssertEqual(navigation.searchText, "gaps")
    }

    func testDiscardNavigatesToTheExactRequestedControl() {
        let navigation = SettingsNavigationModel()
        navigation.section = .appRules
        navigation.ruleEditorState.isDirty = true
        let requested = SettingsRoute(section: .layouts, tab: "niri", anchor: "Resize Increment")
        navigation.request(requested)
        navigation.discardAndNavigate()
        XCTAssertEqual(navigation.route, requested)
        XCTAssertFalse(navigation.ruleEditorState.isDirty)
        XCTAssertNil(navigation.pendingRoute)
    }

    func testRuleCreationWaitsForDiscardApproval() {
        let navigation = SettingsNavigationModel()
        navigation.section = .appRules
        navigation.ruleEditorState.isDirty = true
        let draft = AppRuleDraft()
        navigation.presentRuleDraft(draft)
        XCTAssertNil(navigation.ruleEditorState.requestedDraft)
        navigation.cancelNavigation()
        XCTAssertNil(navigation.ruleEditorState.requestedDraft)
        XCTAssertTrue(navigation.ruleEditorState.isDirty)
        navigation.presentRuleDraft(draft)
        navigation.discardAndNavigate()
        XCTAssertEqual(navigation.ruleEditorState.requestedDraft?.id, draft.id)
        XCTAssertFalse(navigation.ruleEditorState.isDirty)
    }

    func testReopeningUsesLastDestinationAndTab() {
        let navigation = SettingsNavigationModel()
        navigation.section = .layouts
        navigation.selectTab("dwindle")
        XCTAssertEqual(navigation.route, SettingsRoute(section: .layouts, tab: "dwindle"))
    }
}
