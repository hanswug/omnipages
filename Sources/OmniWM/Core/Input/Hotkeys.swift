// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@preconcurrency import AppKit
import Carbon
import Foundation

@MainActor
final class HotkeyCenter {
    var onCommand: ((HotkeyInvocation) -> Void)?
    let tapOverride: HotkeyTapOperations?

    init(tapOverride: HotkeyTapOperations? = nil) {
        self.tapOverride = tapOverride
    }

    let carbonRegistrations = CarbonHotkeyRegistration()
    private(set) var isRunning = false
    private(set) var commandHotkeysSuspended = false

    private(set) var configuration = HotkeyRuntimeConfiguration()
    private var registrationPlan = HotkeyRegistrationPlan(registrations: [], failures: [:])
    var commandRegistrationPlan: HotkeyRegistrationPlan {
        _read { yield registrationPlan }
    }

    var sideSpecificDispatch: [CommandHotkeyTapMatcher.Entry] = [] {
        didSet { retireRemovedSidedHolds() }
    }

    var heldTapKeys = HeldTapKeys()
    var mouseButtonDispatch: [MouseButtonBinding: HotkeyCommand] = [:]
    var presentationShortcutChords: [KeyBinding] = []
    var ruleShortcutChords: [KeyBinding] = []
    var keyTap: CFMachPort?
    var keyTapRunLoopSource: CFRunLoopSource?

    var registrationFailures: [HotkeyCommand: HotkeyRegistrationFailureReason] = [:]

    isolated deinit {
        carbonRegistrations.unregister()
        stopKeyTap()
        carbonRegistrations.removeEventHandler()
    }

    func routeHotkeyInvocation(_ invocation: HotkeyInvocation) {
        onCommand?(invocation)
    }

    func handleCarbonHotkey(id: UInt32, kind: UInt32) {
        if let invocation = carbonRegistrations.invocation(id: id, kind: kind) {
            routeHotkeyInvocation(invocation)
        }
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true

        carbonRegistrations.installEventHandler(center: self)

        refreshCommandHotkeyRegistrations()
        DiagnosticsEventRecorder.shared.recordLifecycle(name: "hotkeys.start")
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        carbonRegistrations.unregister()
        stopKeyTap()
        carbonRegistrations.removeEventHandler()
        DiagnosticsEventRecorder.shared.recordLifecycle(name: "hotkeys.stop")
    }

    func setCommandHotkeysSuspended(_ suspended: Bool) {
        guard commandHotkeysSuspended != suspended else { return }
        commandHotkeysSuspended = suspended
        resetTransientInputState(keepHeldKeySuppression: true)
        if isRunning {
            refreshCommandHotkeyRegistrations()
        }
    }

    func updateBindings(_ newBindings: [HotkeyBinding], force: Bool = false) {
        let nextConfiguration = HotkeyRuntimeConfiguration(bindings: newBindings)
        guard force || nextConfiguration != configuration else { return }
        configuration = nextConfiguration
        registrationPlan = Self.registrationPlan(for: newBindings)
        if isRunning {
            refreshCommandHotkeyRegistrations()
        }
    }

    private func reconcileEventTap(needsSidedTap: Bool = false) {
        tearDownKeyTap()

        guard needsSidedTap || !sideSpecificDispatch.isEmpty || heldTapKeys.hasSuppressedKeys else {
            clearSuppressedKeys()
            return
        }

        if setUpKeyTapIfNeeded() {
            DiagnosticsEventRecorder.shared.recordLifecycle(name: "hotkeys.keyTap.installed")
        } else {
            DiagnosticsEventRecorder.shared.recordLifecycle(name: "hotkeys.keyTap.failed")
            FallbackFiringRecorder.shared.note(.input, "keyTapSetupFailed")
            heldTapKeys.clear()
            clearSuppressedKeys()
        }
        updateEventTapEnablement()
    }

    func refreshCommandHotkeyRegistrations() {
        let plan = commandRegistrationPlan
        registrationFailures = plan.failures
        carbonRegistrations.unregister()

        guard !commandHotkeysSuspended else {
            sideSpecificDispatch = []
            mouseButtonDispatch = [:]
            reconcileEventTap()
            DiagnosticsEventRecorder.shared.recordLifecycle(name: "hotkeys.suspended")
            return
        }

        carbonRegistrations.reserveCapacity(plan.registrations.count)
        for registration in plan.registrations where !yieldsCommandShortcut(registration.binding) {
            carbonRegistrations.register(registration, failures: &registrationFailures)
        }

        sideSpecificDispatch = plan.sideSpecificRegistrations.compactMap { registration in
            yieldsCommandShortcut(registration.binding) ? nil : registration.tapEntry
        }
        mouseButtonDispatch = plan.mouseButtonRegistrations
        reconcileEventTap(needsSidedTap: !plan.sideSpecificRegistrations.isEmpty)
        if keyTap == nil {
            for registration in plan.sideSpecificRegistrations {
                registrationFailures[registration.command] = .requiresInputMonitoring
            }
            sideSpecificDispatch = []
        } else if !plan.sideSpecificRegistrations.isEmpty {
            sideSpecificDispatch.reserveCapacity(plan.sideSpecificRegistrations.count)
        }
        updateEventTapEnablement()
        DiagnosticsEventRecorder.shared.recordLifecycle(
            name: "hotkeys.registered registered=\(carbonRegistrations.count) "
                + "failures=\(registrationFailures.count) sided=\(sideSpecificDispatch.count) "
                + "mouse=\(mouseButtonDispatch.count)"
        )
    }

    private func setUpKeyTapIfNeeded() -> Bool {
        if keyTap != nil { return true }
        let eventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, userInfo in
            guard let userInfo else { return Unmanaged.passUnretained(event) }
            let center = Unmanaged<HotkeyCenter>.fromOpaque(userInfo).takeUnretainedValue()
            return MainActor.assumeIsolated {
                center.handleKeyTapEvent(type: type, event: event)
            }
        }
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        keyTap = if let tapOverride {
            tapOverride.create(CGEventMask(eventMask), callback, selfPtr)
        } else {
            CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                place: .headInsertEventTap,
                options: .defaultTap,
                eventsOfInterest: CGEventMask(eventMask),
                callback: callback,
                userInfo: selfPtr
            )
        }
        guard let tap = keyTap else {
            FallbackFiringRecorder.shared.note(.input, "keyTapCreateFailed")
            return false
        }
        keyTapRunLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        guard let source = keyTapRunLoopSource else {
            tearDownKeyTap()
            FallbackFiringRecorder.shared.note(.input, "keyTapRunLoopSourceFailed")
            return false
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        setTap(tap, enabled: true)
        return true
    }

    func resetTransientInputState(reconcileTap: Bool = true, keepHeldKeySuppression: Bool = false) {
        if keepHeldKeySuppression {
            retireHeldBindings()
        } else {
            heldTapKeys.clear()
        }
        clearSuppressedKeys(reconcileTap: reconcileTap)
    }

    func stopKeyTap() {
        resetTransientInputState()
        tearDownKeyTap()
    }

    private func tearDownKeyTap() {
        EventTapTeardown.tearDown(
            tap: &keyTap,
            runLoopSource: &keyTapRunLoopSource,
            operations: tapOverride?.teardown ?? .live
        )
    }
}

extension HotkeyCenter {
    func handleKeyTapEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .keyDown || type == .keyUp, isRunning, !heldTapKeys.isEmpty,
           heldTapKeys.contains(UInt32(event.getIntegerValueField(.keyboardEventKeycode)))
        {
            return handleKeyTapKey(type: type, event: event)
        }
        switch type {
        case .tapDisabledByTimeout:
            InputTapHealth.recordTapDisabled(mouse: false, byTimeout: true)
            if let tap = keyTap {
                setTap(tap, enabled: true)
            }
            resetTransientInputState()
            return Unmanaged.passUnretained(event)
        case .tapDisabledByUserInput:
            InputTapHealth.recordTapDisabled(mouse: false, byTimeout: false)
            resetTransientInputState(reconcileTap: keyTap.map { isTapEnabled($0) } == true)
            return Unmanaged.passUnretained(event)
        case _ where !isRunning:
            return Unmanaged.passUnretained(event)
        case .keyDown,
             .keyUp:
            return handleKeyTapKey(type: type, event: event)
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    private func handleKeyTapKey(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let keyCode = UInt32(event.getIntegerValueField(.keyboardEventKeycode))
        switch type {
        case .keyDown:
            if dispatchCommandKeyDown(
                keyCode: keyCode, rawFlags: event.flags.rawValue,
                isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            ) {
                return nil
            }
        case .keyUp:
            if releaseSuppressedKey(keyCode) {
                return nil
            }
        default:
            break
        }
        return Unmanaged.passUnretained(event)
    }

    func dispatchMouseButton(_ button: Int64, flags: CGEventFlags) -> Bool {
        guard isRunning, !mouseButtonDispatch.isEmpty else { return false }
        let modifiers = ModifierFlagMask.carbonModifiers(independent: flags.rawValue)
        guard let binding = MouseButtonBinding(button: button, modifiers: modifiers),
              let command = mouseButtonDispatch[binding]
        else { return false }
        InputTrace.record("hotkey.mouse cmd=\(command.displayName)")
        routeHotkeyInvocation(HotkeyInvocation(command: command))
        return true
    }
}
