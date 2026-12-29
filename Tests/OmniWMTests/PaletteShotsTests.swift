// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
@testable import OmniWM
import XCTest

// Pictures of the real palette view, drawn off screen, to be looked at by a person:
// OMNIPAGES_PALETTE_SHOTS=/some/folder swift test --filter PaletteShotsTests
// The window's material can't be drawn off screen; a plain window colour stands in for it.
@MainActor
final class PaletteShotsTests: XCTestCase {
    func testDrawsThePaletteInItsStates() throws {
        guard let path = ProcessInfo.processInfo.environment["OMNIPAGES_PALETTE_SHOTS"] else {
            throw XCTSkip("Set OMNIPAGES_PALETTE_SHOTS to a folder to draw the pictures.")
        }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let controller = InputControllerTestSupport.controller(for: self)
        controller.workspaceManager.applyMonitorConfigurationChange([PaletteTestMonitor.make()])
        controller.workspaceManager.applySettings()
        controller.niriEngine = NiriLayoutEngine()
        controller.niriLayoutHandler.syncMonitorsToNiriEngine()
        let items = NativePalette.listedItems(controller)
        let list = PaletteList(items: items, states: PaletteStates.states(for: items, controller: controller))
        let pins = ["toggleWorkspaceLayout", "toggleWorkspaceBarVisibility", "openSettings", "cycleNewWindowWhere"]
        let long = PaletteEntry.command(PaletteRow(
            id: "long",
            title: "Move Focused Window to the Workspace on the Monitor Above and Follow It There With Focus",
            state: "Stacked", shortcut: "⌃⌥⇧⌘Mouse Button 4", isPinned: true
        ))
        let grey = list.entries(query: "move container", pinned: [])
        let scenes: [(String, String, [PaletteEntry], String?)] = [
            ("empty-favourites", "", list.entries(query: "", pinned: pins), nil),
            ("empty", "", list.entries(query: "", pinned: []), nil),
            (
                "move-window-space",
                "move window space",
                list.entries(query: "move window space", pinned: pins),
                nil
            ),
            ("togle-overveiw", "togle overveiw", list.entries(query: "togle overveiw", pinned: []), nil),
            ("nothing-found", "move banana", list.entries(query: "move banana", pinned: []), nil),
            ("long", "move", [long] + list.entries(query: "move window", pinned: []), "long"),
            ("grey", "move container", grey, nil),
            ("states", "visible", list.entries(query: "visible", pinned: []), nil),
            ("new-windows", "new windows", list.entries(query: "new windows", pinned: pins), nil)
        ]
        for (look, name) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            for (scene, query, entries, selected) in scenes {
                let image = try render(query: query, entries: entries, selecting: selected, appearance: name)
                try XCTUnwrap(image.representation(using: .png, properties: [:]))
                    .write(to: folder.appendingPathComponent("\(scene)-\(look)@2x.png"))
            }
        }
    }

    private func render(
        query: String, entries: [PaletteEntry], selecting id: String?, appearance name: NSAppearance.Name
    ) throws -> NSBitmapImageRep {
        let frame = CGRect(origin: .zero, size: NativePalette.size)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let appearance = try XCTUnwrap(NSAppearance(named: name))
        window.appearance = appearance
        let view = PaletteView(frame: frame)
        view.announce = { _ in }
        window.contentView = view
        // Off screen there is nothing behind the window for the material to blur; it would paint mud.
        let material = try XCTUnwrap(view.subviews.compactMap { $0 as? NSVisualEffectView }.first)
        material.material = .windowBackground
        material.blendingMode = .withinWindow
        view.layoutSubtreeIfNeeded()
        view.query = query
        view.show(entries, selecting: id)
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))

        let drawn = try XCTUnwrap(bitmap(frame.size))
        let image = try XCTUnwrap(bitmap(frame.size))
        appearance.performAsCurrentDrawingAppearance {
            view.cacheDisplay(in: view.bounds, to: drawn)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
            NSColor.windowBackgroundColor.setFill()
            NSBezierPath(roundedRect: frame, xRadius: 12, yRadius: 12).fill()
            drawn.draw(
                in: frame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil
            )
            NSGraphicsContext.restoreGraphicsState()
        }
        return image
    }

    private func bitmap(_ size: CGSize) -> NSBitmapImageRep? {
        let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )
        image?.size = size
        return image
    }
}
