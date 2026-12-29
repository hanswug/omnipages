// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

final class LayoutSectionsSettingsExportTests: XCTestCase {
    func testDefaultSectionsKeepCanonicalTableShapeAndValues() throws {
        let defaults = SettingsExport.defaults()
        let data = try SettingsLuauDocument.initialSource(defaults)
        let tree = try SettingsLuauFixture.fields(in: data)

        XCTAssertEqual(tree["gaps"], .record([
            "size": .integer(16),
            "fullscreenUsesOuterGaps": .boolean(false),
            "outer": .record(["left": .integer(0), "right": .integer(0), "top": .integer(0), "bottom": .integer(0)])
        ]))
        let visibleContainerCount = SettingsLuauValue.integer(2)
        XCTAssertEqual(tree["niri"], .record([
            "visibleContainerCount": visibleContainerCount,
            "infiniteLoop": .boolean(false),
            "defaultContainerPrimarySpan": .number(0.5),
            "edgeGaps": .boolean(true),
            "moveWindowStacksIntoColumn": .boolean(true)
        ]))
        XCTAssertEqual(tree["dwindle"], .record([
            "smartSplit": .boolean(false),
            "defaultSplitRatio": .integer(1),
            "splitWidthMultiplier": .integer(1),
            "useGlobalGaps": .boolean(true),
            "moveToRootStable": .boolean(true)
        ]))
        XCTAssertEqual(tree["sizing"], .record([
            "presets": .list([.number(0.25), .number(1.0 / 3), .number(0.5), .number(2.0 / 3), .number(0.75)]),
            "stepPercent": .integer(5)
        ]))
        XCTAssertEqual(try SettingsLuauFixture.decode(data), defaults)
    }

    func testNonoptionalSectionFieldsRemainRequired() throws {
        let sections = [
            "gaps": ["size", "fullscreenUsesOuterGaps"],
            "gaps.outer": ["left", "right", "top", "bottom"],
            "niri": ["visibleContainerCount", "infiniteLoop"],
            "dwindle": [
                "smartSplit", "defaultSplitRatio", "splitWidthMultiplier",
                "useGlobalGaps", "moveToRootStable"
            ]
        ]
        for (section, keys) in sections {
            try SettingsLuauFixture.assertRequiredFields(keys, in: section)
        }
    }

    func testOptionalNiriSizingFieldsStayAbsentWithoutCodecDefaults() throws {
        var export = SettingsExport.defaults()
        export.niri.defaultContainerPrimarySpan = nil
        let data = try SettingsLuauDocument.initialSource(export)
        let tree = try SettingsLuauFixture.fields(in: data)
        let niriNode = try XCTUnwrap(tree["niri"])
        guard case let .record(niri) = niriNode else { return XCTFail("Expected niri table") }

        XCTAssertNil(niri["defaultContainerPrimarySpan"])
        XCTAssertEqual(try SettingsLuauFixture.decode(data), SettingsExport.defaults())
    }

    func testTheSizingTableDefaultsWhenOmitted() throws {
        var export = SettingsExport.defaults()
        export.sizing = .init(presets: nil, stepPercent: nil)
        let document = try SettingsLuauDocument(SettingsLuauDocument.initialSource(export))
        XCTAssertNil(document.sourceValue["sizing"]?["presets"])

        let source = String(decoding: try SettingsLuauDocument.initialSource(.defaults()), as: UTF8.self)
        let omitted = try removing(key: "stepPercent", from: "sizing", in: source)
        XCTAssertEqual(
            try SettingsLuauFixture.decode(Data(omitted.utf8)).sizing.stepPercent,
            BuiltInSettingsDefaults.resizeStepPercent
        )
    }

    @MainActor
    func testSharedSizesDefaultWhenOmittedAndClampInSettings() throws {
        let settings = SizingSettings()
        XCTAssertEqual(settings.presets, [0.25, 1.0 / 3, 0.5, 2.0 / 3, 0.75])
        XCTAssertEqual(settings.stepPercent, 5)
        settings.stepPercent = 17
        settings.presets = [0.4, 0.6]
        settings.apply(.init(presets: nil, stepPercent: nil))
        XCTAssertEqual(settings.stepPercent, 5)
        XCTAssertEqual(settings.presets, SizingSettings.defaultPresets)

        var savedValues: [Int] = []
        settings.onChange = { savedValues.append(settings.stepPercent) }
        let cases = [(0, 1), (-7, 1), (101, 100), (1, 1), (100, 100), (7, 7)]
        for (input, expected) in cases {
            settings.stepPercent = input
            XCTAssertEqual(settings.stepPercent, expected)
        }
        XCTAssertEqual(savedValues, cases.map(\.1))
        XCTAssertEqual(settings.dwindleStepRatio, 7 * DwindleSettings.physicalRatios.upperBound / 100)
        settings.onChange = nil

        settings.apply(.init(presets: [0.5], stepPercent: -1))
        XCTAssertEqual(settings.presets, SizingSettings.defaultPresets)
        XCTAssertEqual(settings.stepPercent, 1)
        settings.apply(.init(presets: [0, 2], stepPercent: 3))
        XCTAssertEqual(settings.presets, [0.05, 1])
    }

    @MainActor
    func testResizeIncrementRoundTripPreservesShortcutAssignments() throws {
        let settings = SizingSettings()
        settings.stepPercent = 7
        var export = SettingsExport.defaults()
        export.sizing = settings.export()
        let ids = ["ContainerPrimary", "WindowPrimary", "WindowSecondary"].flatMap { span in
            ["shrink", "grow"].map { "resize\(span)Span.\($0)" }
        }
        let shortcut = try XCTUnwrap(KeySymbolMapper.fromHumanReadable("Hyper+Minus"))
        for index in export.hotkeyBindings.indices where ids.contains(export.hotkeyBindings[index].id) {
            export.hotkeyBindings[index] = try XCTUnwrap(HotkeyBindingRegistry.makeBinding(
                id: export.hotkeyBindings[index].id,
                binding: shortcut
            ))
        }

        let decoded = try SettingsLuauFixture.decode(SettingsLuauDocument.initialSource(export))
        let restored = SizingSettings()
        restored.apply(decoded.sizing)
        XCTAssertEqual(restored.stepPercent, 7)
        XCTAssertEqual(decoded.hotkeyBindings, export.hotkeyBindings)
        XCTAssertEqual(decoded.hotkeyBindings.filter { ids.contains($0.id) }.count, 6)
    }

    @MainActor
    func testDefaultSpanRoundTripsAsAutoAppWidthOrAClampedCustomSpan() throws {
        let source = String(decoding: try SettingsLuauDocument.initialSource(.defaults()), as: UTF8.self)
        let defaultLine = "defaultContainerPrimarySpan = 0.5,\n"
        XCTAssertTrue(source.contains(defaultLine))
        func loaded(_ line: String) throws -> NiriSettings {
            let settings = NiriSettings()
            let edited = source.replacingOccurrences(of: defaultLine, with: line)
            settings.apply(try SettingsLuauDocument(Data(edited.utf8)).export.niri, baseline: .defaults())
            return settings
        }

        let app = try loaded("defaultContainerPrimarySpan = \"app\",\n")
        XCTAssertTrue(app.opensNewWindowsAtAppWidth)
        XCTAssertNil(app.defaultContainerPrimarySpan)
        XCTAssertEqual(app.export().defaultContainerPrimarySpan, .app)
        var export = SettingsExport.defaults()
        export.niri.defaultContainerPrimarySpan = .app
        let encoded = try SettingsLuauDocument.initialSource(export)
        XCTAssertTrue(String(decoding: encoded, as: UTF8.self).contains("defaultContainerPrimarySpan = \"app\""))
        XCTAssertEqual(try SettingsLuauFixture.decode(encoded), export)

        let auto = try loaded("defaultContainerPrimarySpan = \"auto\",\n")
        XCTAssertFalse(auto.opensNewWindowsAtAppWidth)
        XCTAssertNil(auto.defaultContainerPrimarySpan)
        XCTAssertEqual(auto.export().defaultContainerPrimarySpan, .auto)

        let custom = try loaded("defaultContainerPrimarySpan = 0.6,\n")
        XCTAssertFalse(custom.opensNewWindowsAtAppWidth)
        XCTAssertEqual(custom.defaultContainerPrimarySpan, 0.6)
        XCTAssertEqual(custom.export().defaultContainerPrimarySpan, .custom(0.6))

        let tooWide = try loaded("defaultContainerPrimarySpan = 1.5,\n")
        XCTAssertEqual(tooWide.defaultContainerPrimarySpan, NiriSettings.validatedDefaultContainerPrimarySpan(1.5))
    }

    @MainActor
    func testRemovedSwitchAndDropModifierAreRejected() throws {
        for key in ["macOSFusion", "macOSFusionModifier"] {
            let source = Data("return { niri = { \(key) = true } }".utf8)
            XCTAssertThrowsError(try SettingsLuauDocument(source)) { error in
                XCTAssertTrue(error.localizedDescription.contains("niri.\(key)"), error.localizedDescription)
            }
        }
    }

    private func removing(key: String, from section: String, in source: String) throws -> String {
        var tree = SettingsLuauValue.record(try SettingsLuauFixture.fields(in: Data(source.utf8)))
        let parts = section.split(separator: ".").map(String.init) + [key]
        XCTAssertNotNil(parts.reduce(Optional(tree)) { $0?[$1] })
        tree.set(nil, at: parts[...])
        return "return " + tree.literal()
    }
}
