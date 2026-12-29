// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Carbon
import Foundation
@testable import OmniWM
import Synchronization
import XCTest

@MainActor
final class InputSourceIntegrationTests: XCTestCase {
    private let selectionChanged = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)
    private let enabledSourcesChanged = Notification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String)

    func testKeyboardLayoutObserverReceivesEachChangeWhileNotificationsAreSuspended() async {
        let center = ScopedInputSourceNotificationCenter()
        let distributed = DistributedNotificationCenter.default()
        let wasSuspended = distributed.suspended
        distributed.suspended = false
        defer { distributed.suspended = wasSuspended }

        let observer = KeyboardLayoutObserver(notificationCenter: center)
        var changed: XCTestExpectation?
        observer.observe { changed?.fulfill() }
        defer { observer.observe(nil) }

        distributed.suspended = true
        for index in 1 ... 2 {
            let delivered = expectation(description: "Layout change \(index) delivered while suspended")
            changed = delivered
            center.post(selectionChanged)
            guard await XCTWaiter.fulfillment(of: [delivered], timeout: failureBound) == .completed else {
                XCTFail("Layout change \(index) was not delivered while notifications were suspended")
                return
            }
        }
    }

    func testKeyboardLayoutObserverRemovesItsRegistrationWhenObservationStops() async {
        let center = TrackingNotificationCenter()
        let observer = KeyboardLayoutObserver(notificationCenter: center)
        let delivered = expectation(description: "Layout change delivered while observing")
        observer.observe { delivered.fulfill() }
        XCTAssertEqual(center.registeredObserverCount, 1)
        center.post(name: selectionChanged, object: nil)
        await fulfillment(of: [delivered], timeout: failureBound)

        observer.observe(nil)
        XCTAssertEqual(center.registeredObserverCount, 0)
    }
}

private final class TrackingNotificationCenter: NotificationCenter, @unchecked Sendable {
    private let observerIDs = Mutex<Set<ObjectIdentifier>>([])

    var registeredObserverCount: Int {
        observerIDs.withLock { $0.count }
    }

    override func addObserver(_ observer: Any, selector: Selector, name: Notification.Name?, object: Any?) {
        super.addObserver(observer, selector: selector, name: name, object: object)
        let id = ObjectIdentifier(observer as AnyObject)
        observerIDs.withLock { _ = $0.insert(id) }
    }

    override func removeObserver(_ observer: Any) {
        super.removeObserver(observer)
        let id = ObjectIdentifier(observer as AnyObject)
        observerIDs.withLock { _ = $0.remove(id) }
    }
}

private final class ScopedInputSourceNotificationCenter: DistributedNotificationCenter, @unchecked Sendable {
    private let center = DistributedNotificationCenter.default()
    private let prefix = "com.omniwm.tests.input-source.\(UUID().uuidString)"

    override func addObserver(
        _ observer: Any,
        selector: Selector,
        name: Notification.Name?,
        object: String?,
        suspensionBehavior: SuspensionBehavior
    ) {
        center.addObserver(
            observer, selector: selector, name: name.map(scoped), object: object,
            suspensionBehavior: suspensionBehavior
        )
    }

    override func addObserver(
        forName name: Notification.Name?,
        object: Any?,
        queue: OperationQueue?,
        using block: @escaping @Sendable (Notification) -> Void
    ) -> any NSObjectProtocol {
        center.addObserver(forName: name.map(scoped), object: object, queue: queue, using: block)
    }

    override func removeObserver(_ observer: Any) {
        center.removeObserver(observer)
    }

    func post(_ name: Notification.Name) {
        center.postNotificationName(scoped(name), object: nil, userInfo: nil, deliverImmediately: false)
    }

    private func scoped(_ name: Notification.Name) -> Notification.Name {
        Notification.Name(prefix + "." + name.rawValue)
    }
}
