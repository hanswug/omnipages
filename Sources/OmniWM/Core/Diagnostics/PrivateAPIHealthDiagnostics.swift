// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

struct PrivateAPIHealthSnapshot: Sendable {
    let connectionId: Int32
    let symbols: [String]
    let multitouchSymbols: [(name: String, resolved: Bool)]
    let cgsRegistration: String
    let cgsWindowSubscription: String
    let fallbackDump: String

    func formatted() -> String {
        let trackpad = multitouchSymbols.map { "\($0.name)=\($0.resolved)" }.joined(separator: " ")
        let lines = [
            "skylightConnection=\(connectionId)\(connectionId == 0 ? " (UNAVAILABLE)" : "")",
            "skylightSymbols=\(symbols.count) resolved",
            "multitouchSymbols: \(trackpad)",
            "cgsEventRegistration=\(cgsRegistration)",
            "cgsWindowSubscription=\(cgsWindowSubscription)",
            "",
            "Fallback / failure firings since launch (by subsystem):",
            fallbackDump
        ]
        return lines.joined(separator: "\n")
    }
}

@MainActor
enum PrivateAPIHealthDiagnostics {
    static func snapshot() -> PrivateAPIHealthSnapshot {
        PrivateAPIHealthSnapshot(
            connectionId: SkyLight.shared.getMainConnectionID(),
            symbols: SkyLight.shared.capabilityReport(),
            multitouchSymbols: MultitouchBinding.resolvedSymbols(),
            cgsRegistration: CGSEventObserver.shared.lastRegistrationSummary,
            cgsWindowSubscription: CGSEventObserver.shared.lastWindowSubscriptionSummary,
            fallbackDump: FallbackFiringRecorder.shared.dump()
        )
    }
}
