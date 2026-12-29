// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

/// The type definitions beside settings.luau and the field IDs are generated from the settings themselves.
final class SettingsDefinitionsTests: XCTestCase {
    private let resourceName = "omniwm-config.d.luau"
    private let regenerationCommand =
        "OMNIWM_REGENERATE_CONFIG_DEFS=1 ~/.swiftly/bin/swift test --build-system swiftbuild --arch arm64 " +
        "--filter SettingsDefinitionsTests/testGeneratedDefinitions"

    private func renderedDefinitions() throws -> String {
        try """
        -- SPDX-License-Identifier: GPL-2.0-only
        -- Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

        \(SettingsSchemaRecorder.inventory().definition)

        """
    }

    func testGeneratedDefinitions() throws {
        let expected = try Data(renderedDefinitions().utf8)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = root.appendingPathComponent("Sources/OmniWM/Resources").appendingPathComponent(resourceName)
        let idsURL = root.appendingPathComponent("Sources/OmniWM/Core/Config/SettingsFieldID.swift")
        let ids = try Data(SettingsSchemaRecorder.inventory().fieldIDSource.utf8)
        if ProcessInfo.processInfo.environment["OMNIWM_REGENERATE_CONFIG_DEFS"] == "1" {
            try ids.write(to: idsURL, options: .atomic)
            try expected.write(to: source, options: .atomic)
            return
        }
        XCTAssertEqual(try Data(contentsOf: idsURL), ids, regenerationCommand)
        XCTAssertEqual(try Data(contentsOf: source), expected, regenerationCommand)
        let products = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let bundle = try XCTUnwrap(Bundle(url: products.appendingPathComponent("OmniWM_OmniWM.bundle")))
        let resource = try XCTUnwrap(bundle.url(forResource: resourceName, withExtension: nil))
        XCTAssertEqual(try Data(contentsOf: resource), expected, regenerationCommand)
    }

    func testSettingsInventoryRecordsDefaultedFieldsAndCustomWireForms() throws {
        let shape = try SettingsSchemaRecorder.inventory()
        guard case let .record(root) = shape,
              case let .record(gaps) = root["gaps"]?.shape,
              case let .list(.record(hotkey)) = root["hotkeys"]?.shape,
              case let .alternatives(binding) = hotkey["binding"]?.shape,
              case let .record(niri) = root["niri"]?.shape,
              case let .alternatives(span) = niri["defaultContainerPrimarySpan"]?.shape
        else {
            return XCTFail("Expected the native settings and shortcut wire shapes")
        }
        XCTAssertNil(root["schemaVersion"])
        XCTAssertEqual(gaps["size"]?.shape, .scalar("number"))
        XCTAssertEqual(gaps["size"]?.hasDefault, true)
        XCTAssertEqual(hotkey["id"]?.optional, false)
        XCTAssertTrue(binding.contains(.scalar("string")))
        XCTAssertTrue(binding.contains { form in
            guard case let .record(fields) = form else { return false }
            return fields["keyCode"]?.shape == .scalar("number")
        })
        XCTAssertTrue(span.contains(.scalar("number")))
        XCTAssertTrue(span.contains(.names(["auto"])))
        XCTAssertTrue(span.contains(.names(["app"])))
    }
}
