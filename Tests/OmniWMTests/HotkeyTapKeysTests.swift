// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
import CoreGraphics
@testable import OmniWM
import XCTest

@MainActor
final class HotkeyTapKeysTests: XCTestCase {
    private let keyP = UInt32(kVK_ANSI_P)
    private let keyX = UInt32(kVK_ANSI_X)
    private let leftShift = CGEventFlags.maskShift.rawValue | UInt64(NX_DEVICELSHIFTKEYMASK)
    private let rightShift = CGEventFlags.maskShift.rawValue | UInt64(NX_DEVICERSHIFTKEYMASK)

    private final class Tap {
        private(set) var isEnabled = false
        private(set) var created = 0

        var operations: HotkeyTapOperations {
            HotkeyTapOperations(
                create: { _, _, _ in
                    self.created += 1
                    return CFMachPortCreate(kCFAllocatorDefault, nil, nil, nil)
                },
                isEnabled: { _ in self.isEnabled },
                setEnabled: { _, enabled in self.isEnabled = enabled }
            )
        }
    }

    private let tap = Tap()
    private var received: [HotkeyInvocation] = []

    private func leftShiftP(repeatWhileHeld: Bool = false, onRelease: Bool = false) -> HotkeyBinding {
        HotkeyBinding(
            id: "focus.left",
            command: .focus(.left),
            trigger: .chord(KeyBinding(
                keyCode: keyP,
                modifiers: UInt32(shiftKey),
                sidedModifiers: SidedModifiers(left: UInt32(shiftKey))
            )),
            repeatWhileHeld: repeatWhileHeld,
            onRelease: onRelease
        )
    }

    private func running(_ bindings: [HotkeyBinding]) -> HotkeyCenter {
        let center = HotkeyCenter(tapOverride: tap.operations)
        center.onCommand = { self.received.append($0) }
        center.updateBindings(bindings)
        center.start()
        addTeardownBlock { @MainActor in center.stop() }
        return center
    }

    private func passes(
        _ center: HotkeyCenter, down: Bool, key: UInt32, flags: UInt64 = 0, isRepeat: Bool = false
    ) throws -> Bool {
        let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: down))
        event.flags = CGEventFlags(rawValue: flags)
        event.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
        return center.handleKeyTapEvent(type: down ? .keyDown : .keyUp, event: event) != nil
    }

    private var commands: [HotkeyCommand] {
        received.map(\.command)
    }

    func testASidedShortcutInstallsAnEnabledTap() {
        let center = running([leftShiftP()])

        XCTAssertNotNil(center.keyTap)
        XCTAssertEqual(tap.created, 1)
        XCTAssertTrue(tap.isEnabled)
    }

    func testShortcutsWithoutASideNeedNoTap() {
        let center = running([HotkeyBinding(
            id: "focus.left",
            command: .focus(.left),
            binding: KeyBinding(keyCode: keyP, modifiers: KeySymbolMapper.hyperModifiers)
        )])

        XCTAssertNil(center.keyTap)
        XCTAssertEqual(tap.created, 0)
    }

    func testOnePressRunsTheCommandOnceHoweverLongItIsHeld() throws {
        let center = running([leftShiftP()])

        XCTAssertFalse(try passes(center, down: true, key: keyP, flags: leftShift))
        for _ in 0 ..< 3 {
            XCTAssertFalse(try passes(center, down: true, key: keyP, flags: leftShift, isRepeat: true))
        }
        XCTAssertFalse(try passes(center, down: false, key: keyP))
        XCTAssertEqual(commands, [.focus(.left)])

        XCTAssertFalse(try passes(center, down: true, key: keyP, flags: leftShift))
        XCTAssertEqual(commands, [.focus(.left), .focus(.left)])
    }

    func testTheOtherSideAndOtherKeysReachTheApp() throws {
        let center = running([leftShiftP()])

        XCTAssertTrue(try passes(center, down: true, key: keyP, flags: rightShift))
        XCTAssertTrue(try passes(center, down: false, key: keyP, flags: rightShift))
        XCTAssertTrue(try passes(center, down: true, key: keyX, flags: leftShift))
        XCTAssertTrue(try passes(center, down: false, key: keyX, flags: leftShift))
        XCTAssertEqual(commands, [])
    }

    func testARepeatWhileHeldShortcutRunsAgainWithEachRepeat() throws {
        let center = running([leftShiftP(repeatWhileHeld: true)])

        XCTAssertFalse(try passes(center, down: true, key: keyP, flags: leftShift))
        XCTAssertFalse(try passes(center, down: true, key: keyP, flags: leftShift, isRepeat: true))
        XCTAssertFalse(try passes(center, down: false, key: keyP))

        XCTAssertEqual(received.map { $0.trigger?.isRepeat }, [false, true])
    }

    func testAnOnReleaseShortcutRunsWhenTheKeyComesUp() throws {
        let center = running([leftShiftP(onRelease: true)])

        XCTAssertFalse(try passes(center, down: true, key: keyP, flags: leftShift))
        XCTAssertEqual(commands, [])
        XCTAssertFalse(try passes(center, down: false, key: keyP))
        XCTAssertEqual(commands, [.focus(.left)])
    }

    func testAHeldRepeatingKeyStaysSwallowedWhenShortcutsAreSuspended() throws {
        let center = running([leftShiftP(repeatWhileHeld: true)])

        XCTAssertFalse(try passes(center, down: true, key: keyP, flags: leftShift))
        center.setCommandHotkeysSuspended(true)

        XCTAssertFalse(try passes(center, down: true, key: keyP, flags: leftShift, isRepeat: true))
        XCTAssertFalse(try passes(center, down: false, key: keyP))
        XCTAssertTrue(try passes(center, down: true, key: keyP, flags: leftShift))
        XCTAssertEqual(commands, [.focus(.left)])
    }

    func testResettingLetsGoOfEveryHeldKey() throws {
        let center = running([leftShiftP()])

        XCTAssertFalse(try passes(center, down: true, key: keyP, flags: leftShift))
        XCTAssertEqual(center.suppressedHotkeyKeyCodes, [keyP])
        center.resetTransientInputState()

        XCTAssertEqual(center.suppressedHotkeyKeyCodes, [])
        XCTAssertTrue(try passes(center, down: false, key: keyP))
    }

    func testATapDisabledByTimeoutIsEnabledAgain() throws {
        let center = running([leftShiftP()])
        let machPort = try XCTUnwrap(center.keyTap)
        center.setTap(machPort, enabled: false)
        let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true))

        _ = center.handleKeyTapEvent(type: .tapDisabledByTimeout, event: event)

        XCTAssertTrue(tap.isEnabled)
    }
}
