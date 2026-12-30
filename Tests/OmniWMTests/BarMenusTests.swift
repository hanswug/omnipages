// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import OmniWMAutomation
import XCTest

final class BarMenusTests: XCTestCase {
    func testMarkMenuPreservesOrderAndCheckmarks() {
        let items = BarMenus.mark(toggles: [
            (.bordersEnabled, true),
            (.focusFollowsMouse, false)
        ])

        XCTAssertEqual(items, [
            .action(StatusMenuControl.bordersEnabled.accessibilityName, .bar(.flip(.bordersEnabled)), isChecked: true),
            .action(
                StatusMenuControl.focusFollowsMouse.accessibilityName,
                .bar(.flip(.focusFollowsMouse)),
                isChecked: false
            ),
            .separator,
            .action("Settings…", .bar(.openSettings)),
            .action("App Rules…", .bar(.openAppRules)),
            .separator,
            .action("Quit OmniPages", .bar(.quit))
        ])
    }

    func testPaddingMenuChecksOffOrNamedPreset() {
        let off = BarMenus.padding(current: nil, names: ["Compact", "Wide"])
        XCTAssertEqual(off, [
            .header("Padding"),
            .action("Off", .bar(.setPadding(nil)), isChecked: true),
            .action("Compact", .bar(.setPadding("Compact")), isChecked: false),
            .action("Wide", .bar(.setPadding("Wide")), isChecked: false)
        ])

        let named = BarMenus.padding(current: "Wide", names: ["Compact", "Wide"])
        XCTAssertEqual(named[1], .action("Off", .bar(.setPadding(nil)), isChecked: false))
        XCTAssertEqual(named[3], .action("Wide", .bar(.setPadding("Wide")), isChecked: true))
    }

    func testPageMapMenuForNiriWithJoinWhenFullDisablesNewColumn() {
        let status = BarStatus(
            layout: .niri,
            padding: nil,
            paddings: [],
            newWindows: NewWindowRule(place: .focused, join: .stacked, joinsWhenFull: true),
            visibleContainers: 3
        )
        let items = BarMenus.pageMap(status: status)

        XCTAssertTrue(items.contains(.header("New windows go")))
        XCTAssertTrue(items.contains(.action("On Focused", .bar(.setPlace(.focused)), isChecked: true)))
        XCTAssertTrue(items.contains(.action("Last", .bar(.setPlace(.last)), isChecked: false)))
        XCTAssertTrue(items.contains(.action(
            "New Column",
            .bar(.setJoin(.newColumn)),
            isEnabled: false,
            isChecked: false
        )))
        XCTAssertTrue(items.contains(.action("Stacked", .bar(.setJoin(.stacked)), isEnabled: true, isChecked: true)))
        XCTAssertTrue(items.contains(.action("1 column", .bar(.setVisibleContainers(1)), isChecked: false)))
        XCTAssertTrue(items.contains(.action("3 columns", .bar(.setVisibleContainers(3)), isChecked: true)))
        XCTAssertTrue(items.contains(.action("5 columns", .bar(.setVisibleContainers(5)), isChecked: false)))
        XCTAssertTrue(items.contains(.action("Join When VC Full", .bar(.toggleJoinWhenFull), isChecked: true)))
    }

    func testPageMapMenuForNiriWithoutRuleOmitsRuleSections() {
        let status = BarStatus(
            layout: .niri,
            padding: nil,
            paddings: [],
            newWindows: nil,
            visibleContainers: 2
        )
        let items = BarMenus.pageMap(status: status)

        XCTAssertFalse(items.contains(.header("New windows go")))
        XCTAssertFalse(items.contains(.header("As")))
        XCTAssertTrue(items.contains(.header("Visible Containers")))
        XCTAssertTrue(items.contains(.action("2 columns", .bar(.setVisibleContainers(2)), isChecked: true)))
    }

    func testPageMapMenuForDwindleShowsSingleDisabledItem() {
        let status = BarStatus(
            layout: .dwindle,
            padding: nil,
            paddings: [],
            newWindows: NewWindowRule.standard,
            visibleContainers: 2
        )
        let items = BarMenus.pageMap(status: status)

        XCTAssertEqual(items.count, 1)
        if case let .action(title, _, isEnabled, isChecked) = items[0] {
            XCTAssertEqual(title, "Dwindle splits the focused window")
            XCTAssertFalse(isEnabled)
            XCTAssertFalse(isChecked)
        } else {
            XCTFail("Expected disabled action item for dwindle")
        }
    }

    func testWindowListMenuUsesAppNameFallbackAndHiddenSuffix() {
        let t1 = WindowToken(pid: 10, windowId: 1)
        let t2 = WindowToken(pid: 10, windowId: 2)
        let items = BarMenus.windowList(
            items: [
                WorkspaceBarWindowInfo(
                    id: t1,
                    handle: WindowHandle(id: t1),
                    windowId: 1,
                    title: "README.md",
                    isFocused: true,
                    isAppHidden: false
                ),
                WorkspaceBarWindowInfo(
                    id: t2,
                    handle: WindowHandle(id: t2),
                    windowId: 2,
                    title: "",
                    isFocused: false,
                    isAppHidden: true
                )
            ],
            appName: "Ghostty"
        )

        XCTAssertEqual(items, [
            .header("Ghostty"),
            .action("README.md", .bar(.focusWindow(t1)), isChecked: true),
            .action("Ghostty (hidden)", .bar(.focusWindow(t2)), isChecked: false)
        ])
    }
}
