// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import SwiftUI
import XCTest

// Pictures of the real bar views, drawn off screen, to be looked at by a person:
// OMNIPAGES_BAR_SHOTS=/some/folder swift test --filter BarShotsTests
@MainActor
final class BarShotsTests: XCTestCase {
    func testDrawsTheBarInItsStates() throws {
        guard let path = ProcessInfo.processInfo.environment["OMNIPAGES_BAR_SHOTS"] else {
            throw XCTSkip("Set OMNIPAGES_BAR_SHOTS to a folder to draw the pictures.")
        }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        for scale in [1, 2] {
            var sheet: [(String, NSBitmapImageRep)] = []
            for (name, content, maximum) in scenes() {
                let image = try render(
                    content, maximumWidth: maximum, scale: scale, light: name == "light-colour"
                )
                try write(image, to: folder.appendingPathComponent("\(name)@\(scale)x.png"))
                sheet.append((name, image))
            }
            try write(try page(sheet, scale: scale), to: folder.appendingPathComponent("all@\(scale)x.png"))
        }
    }

    // The Settings page, in a window that is never put on screen.
    func testDrawsTheSettingsPage() throws {
        guard let path = ProcessInfo.processInfo.environment["OMNIPAGES_BAR_SHOTS"] else {
            throw XCTSkip("Set OMNIPAGES_BAR_SHOTS to a folder to draw the pictures.")
        }
        let controller = InputControllerTestSupport.controller(for: self)
        controller.settings.workspaceBar.backgroundColor = SettingsColor(
            red: 0x26 / 255, green: 0x26 / 255, blue: 0x27 / 255, alpha: 1
        )
        controller.settings.workspaceBar.textColor = SettingsColor(red: 1, green: 1, blue: 1, alpha: 1)
        controller.settings.workspaceBar.height = 32
        controller.settings.workspaceBar.backgroundOpacity = 1
        XCTAssertTrue(controller.settings.workspaceBar.addExcludedBundleID("com.apple.finder"))
        let monitor = try XCTUnwrap(Monitor.current().first)
        let choice = try XCTUnwrap(
            MonitorOverrideTarget.choices(monitors: [monitor], layers: [[MonitorBarSettings]()]).first
        )
        choice.store(
            MonitorBarSettings(monitorName: monitor.name, position: .bottom, height: 40),
            in: &controller.settings.workspaceBar.monitorOverrides
        )
        for (name, appearance) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            for (page, selection, height) in [("", nil, 2100), ("-display", choice.id, 1700)] {
                let frame = CGRect(x: 0, y: 0, width: 640, height: height)
                let window = NSWindow(contentRect: frame, styleMask: .titled, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                defer { window.close() }
                window.appearance = NSAppearance(named: appearance)
                let host = NSHostingView(rootView: WorkspaceBarSettingsPage(
                    settings: controller.settings, controller: controller, selectedMonitor: selection
                ).environment(controller.settings))
                host.frame = frame
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.5))
                let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: image)
                let file = "settings-bar\(page)-\(name).png"
                try write(image, to: URL(fileURLWithPath: path).appendingPathComponent(file))
            }
        }
    }

    private func render(
        _ content: BarContent,
        maximumWidth: CGFloat,
        scale: Int,
        light: Bool
    ) throws -> NSBitmapImageRep {
        let view = BarContentView()
        view.maximumWidth = maximumWidth
        view.update(content)
        let size = CGSize(width: view.preferredWidth, height: content.snapshot.barHeight)
        let background = BarBackgroundView(frame: CGRect(origin: .zero, size: size))
        background.appearance = NSAppearance(named: .darkAqua)
        background.fill = .color(
            light ? NSColor(white: 0.92, alpha: 1)
                : NSColor(srgbRed: 0x26 / 255, green: 0x26 / 255, blue: 0x27 / 255, alpha: 1)
        )
        view.frame = background.bounds
        background.addSubview(view)
        view.layoutSubtreeIfNeeded()
        let image = try XCTUnwrap(bitmap(size, scale: scale))
        background.cacheDisplay(in: background.bounds, to: image)
        return image
    }

    private func bitmap(_ size: CGSize, scale: Int) -> NSBitmapImageRep? {
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )
        image?.size = size
        return image
    }

    private func page(_ rows: [(String, NSBitmapImageRep)], scale: Int) throws -> NSBitmapImageRep {
        let label: CGFloat = 140
        let width = label + (rows.map(\.1.size.width).max() ?? 0) + 10
        let size = CGSize(width: width, height: CGFloat(rows.count) * 40 + 8)
        let sheet = try XCTUnwrap(bitmap(size, scale: scale))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
        NSColor(white: 0.55, alpha: 1).setFill()
        CGRect(origin: .zero, size: size).fill()
        for (index, row) in rows.enumerated() {
            let y = size.height - CGFloat(index + 1) * 40
            (row.0 as NSString).draw(
                at: CGPoint(x: 6, y: y + 8),
                withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.black]
            )
            row.1.draw(
                in: CGRect(origin: CGPoint(x: label, y: y), size: row.1.size), from: .zero,
                operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil
            )
        }
        NSGraphicsContext.restoreGraphicsState()
        return sheet
    }

    private func write(_ image: NSBitmapImageRep, to url: URL) throws {
        try XCTUnwrap(image.representation(using: .png, properties: [:])).write(to: url)
    }

    // MARK: Scenes

    private func scenes() -> [(String, BarContent, CGFloat)] {
        let wide: CGFloat = 1500
        let three = [window(1, "Safari"), window(2, "Terminal", focused: true), window(3, "Notes")]
        func columns(
            _ pages: [Range<Int>], focused: Int, vc: Int, _ landing: BarPageMap.Landing
        ) -> BarPageMap {
            .columns(.init(pages: pages, focused: focused, visibleCount: vc, landing: landing))
        }
        let normal = columns([0 ..< 2, 2 ..< 3], focused: 1, vc: 2, .newColumn(at: 2))
        let base = content(workspaces: usual(three), map: normal)
        var secure = base
        secure.snapshot = snapshot(usual(three), secure: true)
        var menuHidden = base
        menuHidden.appMenu = .init(name: "Safari", icon: icon("Safari"))
        var light = content(workspaces: usual(three, floating: [window(9, "Calculator")]), map: normal)
        light.textColor = SettingsColor(red: 0, green: 0, blue: 0, alpha: 1)
        let mixed = [
            window(1, "Safari", count: 3),
            window(2, "Terminal", focused: true),
            window(3, "Notes", hidden: 1),
            window(4, "Calendar", count: 2, hidden: 1)
        ]
        let many = (1 ... 12).map { window($0, ["Safari", "Terminal", "Notes", "Calendar"][$0 % 4], focused: $0 == 2) }
        let tiles = BarPageMap.tiles(.split(
            isSideBySide: true, firstShare: 0.5,
            first: .window(isFocused: false, landing: nil),
            second: .split(
                isSideBySide: false, firstShare: 0.5,
                first: .window(isFocused: false, landing: nil),
                second: .window(isFocused: true, landing: .right)
            )
        ))
        return [
            ("normal", base, wide),
            ("vc1", content(workspaces: usual(three), map: columns(
                [0 ..< 1, 1 ..< 2, 2 ..< 3], focused: 1, vc: 1, .newColumn(at: 3)
            )), wide),
            ("vc3", content(workspaces: usual(three), map: columns(
                [0 ..< 3], focused: 1, vc: 3, .newColumn(at: 2)
            )), wide),
            ("vc5", content(workspaces: usual(three), map: columns(
                [0 ..< 5], focused: 2, vc: 5, .newColumn(at: 3)
            )), wide),
            ("tabbed", content(workspaces: usual(three), map: columns(
                [0 ..< 3], focused: 1, vc: 3, .joins(column: 1, .tabbed)
            )), wide),
            ("stacked", content(workspaces: usual(three), map: columns(
                [0 ..< 3], focused: 1, vc: 3, .joins(column: 1, .stacked)
            )), wide),
            ("pages", content(workspaces: usual(three), map: columns(
                [0 ..< 2, 2 ..< 4, 4 ..< 6, 6 ..< 7], focused: 3, vc: 2, .newColumn(at: 7)
            )), wide),
            ("dwindle", content(workspaces: usual(three), map: tiles, layout: .dwindle), wide),
            ("hidden-and-several", content(
                workspaces: usual(mixed, floating: [window(9, "Calculator")]), map: normal
            ), wide),
            ("secure-input", secure, wide),
            ("menu-bar-hidden", menuHidden, wide),
            ("light-colour", light, wide),
            ("narrow-very", content(workspaces: [item("1", many, focused: true)], map: normal), 360),
            ("narrow-many", content(workspaces: [
                item("1", many, focused: true), item("2", many), item("3", [window(30, "Notes")]), item("4", [])
            ], map: normal), 560)
        ]
    }

    private func content(
        workspaces: [WorkspaceBarItem], map: BarPageMap, layout: ActiveLayoutKind = .niri
    ) -> BarContent {
        BarContent(
            snapshot: snapshot(workspaces),
            status: BarStatus(
                layout: layout, padding: "Wide 1", paddings: ["Wide 1"],
                newWindows: layout == .niri ? NewWindowRule(place: .focused) : nil, visibleContainers: 2
            ),
            map: map
        )
    }

    private func snapshot(_ workspaces: [WorkspaceBarItem], secure: Bool = false) -> WorkspaceBarSnapshot {
        WorkspaceBarSnapshot(
            projection: WorkspaceBarProjection(items: workspaces, scratchpads: [
                WorkspaceBarScratchpadItem(
                    index: 1, label: nil, windows: [window(40, "Finder")], isVisible: false
                )
            ]),
            showLabels: true, backgroundOpacity: 1, barHeight: 32, secureInputActive: secure
        )
    }

    private func usual(
        _ first: [WorkspaceBarWindowItem], floating: [WorkspaceBarWindowItem] = []
    ) -> [WorkspaceBarItem] {
        [item("1", first, floating: floating, focused: true), item("2", []), item("3", []), item("4", [])]
    }

    private func item(
        _ name: String, _ tiled: [WorkspaceBarWindowItem], floating: [WorkspaceBarWindowItem] = [],
        focused: Bool = false
    ) -> WorkspaceBarItem {
        WorkspaceBarItem(
            id: UUID(), name: name, rawName: name, isFocused: focused,
            tiledWindows: tiled, floatingWindows: floating
        )
    }

    private func window(
        _ id: Int, _ app: String, focused: Bool = false, count: Int = 1, hidden: Int = 0
    ) -> WorkspaceBarWindowItem {
        let token = WindowToken(pid: pid_t(id), windowId: id)
        return WorkspaceBarWindowItem(
            id: token, handle: WindowHandle(id: token), windowId: id, appName: app, bundleId: nil,
            icon: icon(app), isFocused: focused, windowCount: count, hiddenWindowCount: hidden, allWindows: []
        )
    }

    private func icon(_ app: String) -> NSImage? {
        let paths = [
            "/System/Library/CoreServices/\(app).app",
            "/System/Applications/\(app).app",
            "/System/Applications/Utilities/\(app).app",
            "/Applications/\(app).app"
        ]
        // Safari is a link into the cryptex; its real path has no alias arrow on the icon.
        return paths.first { FileManager.default.fileExists(atPath: $0) }
            .map { NSWorkspace.shared.icon(forFile: URL(fileURLWithPath: $0).resolvingSymlinksInPath().path) }
    }
}
