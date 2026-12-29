// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import CoreGraphics
import Foundation

enum NiriContainerPrimarySpanOverride: Codable, Equatable, ExpressibleByFloatLiteral {
    case auto
    case app
    case custom(Double)

    init(floatLiteral value: Double) {
        self = .custom(value)
    }

    var customSpan: Double? {
        if case let .custom(span) = self { return span }
        return nil
    }

    static let expectedValues = "Expected auto, app or a primary span between 0.05 and 1.0."

    var isValidOverride: Bool {
        guard case let .custom(span) = self else { return true }
        return span.isFinite && (0.05 ... 1.0).contains(span)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let span = try? container.decode(Double.self) {
            self = .custom(span)
            return
        }
        switch try container.decode(String.self) {
        case "auto": self = .auto
        case "app": self = .app
        default:
            throw DecodingError.dataCorruptedError(in: container, debugDescription: Self.expectedValues)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .auto: try container.encode("auto")
        case .app: try container.encode("app")
        case let .custom(span): try container.encode(span)
        }
    }
}

struct MonitorNiriSettings: MonitorSettingsType {
    let id: UUID
    var monitorName: String
    var monitorDisplayUUID: String?
    var monitorDisplayId: CGDirectDisplayID?

    var visibleContainerCount: Int?
    var defaultContainerPrimarySpan: NiriContainerPrimarySpanOverride?
    var infiniteLoop: Bool?

    var hasOverrides: Bool {
        var identity = Self(id: id, monitorName: monitorName)
        identity.monitorDisplayUUID = monitorDisplayUUID
        identity.monitorDisplayId = monitorDisplayId
        return self != identity
    }

    init(
        id: UUID = UUID(),
        monitorName: String,
        monitorDisplayUUID: String? = nil,
        monitorDisplayId: CGDirectDisplayID? = nil,
        visibleContainerCount: Int? = nil,
        defaultContainerPrimarySpan: NiriContainerPrimarySpanOverride? = nil,
        infiniteLoop: Bool? = nil
    ) {
        self.id = id
        self.monitorName = monitorName
        self.monitorDisplayUUID = DisplayUUID.canonical(monitorDisplayUUID)
        self.monitorDisplayId = monitorDisplayId
        self.visibleContainerCount = visibleContainerCount
        self.defaultContainerPrimarySpan = defaultContainerPrimarySpan
        self.infiniteLoop = infiniteLoop
    }

    private enum CodingKeys: String, CodingKey {
        case id, monitorName, monitorDisplayUUID, monitorDisplayId, visibleContainerCount
        case defaultContainerPrimarySpan
        case infiniteLoop
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        monitorName = try container.decode(String.self, forKey: .monitorName)
        monitorDisplayUUID = try DisplayUUID.decode(from: container, forKey: .monitorDisplayUUID)
        monitorDisplayId = try container.decodeIfPresent(CGDirectDisplayID.self, forKey: .monitorDisplayId)
        visibleContainerCount = try container.decodeIfPresent(Int.self, forKey: .visibleContainerCount)
        defaultContainerPrimarySpan = try container.decodeIfPresent(
            NiriContainerPrimarySpanOverride.self,
            forKey: .defaultContainerPrimarySpan
        )
        guard defaultContainerPrimarySpan?.isValidOverride != false else {
            throw DecodingError.dataCorruptedError(
                forKey: .defaultContainerPrimarySpan,
                in: container,
                debugDescription: NiriContainerPrimarySpanOverride.expectedValues
            )
        }
        infiniteLoop = try container.decodeIfPresent(Bool.self, forKey: .infiniteLoop)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(monitorName, forKey: .monitorName)
        try DisplayUUID.encode(
            monitorDisplayUUID,
            displayId: monitorDisplayId,
            to: &container,
            uuidKey: .monitorDisplayUUID,
            displayIdKey: .monitorDisplayId
        )
        try container.encodeIfPresent(visibleContainerCount, forKey: .visibleContainerCount)
        try container.encodeIfPresent(defaultContainerPrimarySpan, forKey: .defaultContainerPrimarySpan)
        try container.encodeIfPresent(infiniteLoop, forKey: .infiniteLoop)
    }
}

extension NiriContainerPrimarySpanOverride: SettingsWireVariants {
    static var settingsWireVariants: [SettingsWireVariant] {
        [.named("auto"), .named("app"), .sample(.number(1))]
    }
}
