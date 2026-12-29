// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
@testable import OmniWM
import XCTest

@MainActor
final class HotkeyShortcutYieldTests: XCTestCase {
    private let commandOne = KeyBinding(keyCode: UInt32(kVK_ANSI_1), modifiers: UInt32(cmdKey))
    private let hyperJ = KeyBinding(
        keyCode: UInt32(kVK_ANSI_J),
        modifiers: UInt32(controlKey | optionKey | cmdKey)
    )

    private func makeCenter() -> HotkeyCenter {
        let center = HotkeyCenter()
        center.updateBindings(
            [
                HotkeyBinding(id: "focus.left", command: .focus(.left), binding: commandOne),
                HotkeyBinding(id: "focus.right", command: .focus(.right), binding: hyperJ)
            ]
        )
        return center
    }

    private func registered(_ center: HotkeyCenter) -> Set<HotkeyCommand> {
        center.carbonRegistrations.registeredCommands
    }

    private let both: Set<HotkeyCommand> = [.focus(.left), .focus(.right)]

    func testBothYieldSourcesOnlyChangeTheEffectiveRegistrations() {
        let chords = [commandOne]
        for ruleFirst in [true, false] {
            let center = makeCenter()
            let registry = center.carbonRegistrations
            registry.syntheticRegistrationCounts = .init()
            center.reserveRuleShortcutChords(chords.count)
            center.start()
            defer { center.stop() }
            registry.syntheticRegistrationCounts = .init()

            let first = ruleFirst ? center.setRuleShortcutChords : center.setOverviewShortcutChords
            let second = ruleFirst ? center.setOverviewShortcutChords : center.setRuleShortcutChords
            first(chords)
            second(chords)
            first([])
            second(chords)
            XCTAssertEqual(registered(center), [.focus(.right)])
            XCTAssertEqual(registry.syntheticRegistrationCounts?.unregistered, both.count - registered(center).count)
            XCTAssertEqual(registry.syntheticRegistrationCounts?.registered, 0)

            second([])
            XCTAssertEqual(registered(center), both)
            XCTAssertEqual(
                registry.syntheticRegistrationCounts?.registered,
                registry.syntheticRegistrationCounts?.unregistered
            )
        }
    }

    func testSurfaceReservationsReleaseOnlyTheirOwnChords() {
        let center = makeCenter()
        let registry = center.carbonRegistrations
        registry.syntheticRegistrationCounts = .init()
        center.start()
        defer { center.stop() }

        center.setOverviewShortcutChords([commandOne, hyperJ])
        center.setRuleShortcutChords([hyperJ])
        XCTAssertTrue(registered(center).isEmpty)

        center.setOverviewShortcutChords([])
        XCTAssertEqual(registered(center), [.focus(.left)])
        center.setRuleShortcutChords([])
        XCTAssertEqual(registered(center), both)
    }

    func testRuleYieldSurvivesBindingRebuild() {
        let center = makeCenter()
        let registry = center.carbonRegistrations
        registry.syntheticRegistrationCounts = .init()
        center.setRuleShortcutChords([commandOne])
        center.start()
        defer { center.stop() }
        let expected: Set<HotkeyCommand> = [.focus(.right)]
        XCTAssertEqual(registered(center), expected)
        registry.syntheticRegistrationCounts = .init()

        center.updateBindings(center.configuration.bindings, force: true)
        XCTAssertEqual(registered(center), expected)
        XCTAssertEqual(registry.syntheticRegistrationCounts?.registered, expected.count)
        XCTAssertEqual(registry.syntheticRegistrationCounts?.unregistered, expected.count)
    }
}
