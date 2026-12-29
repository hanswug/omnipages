// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import ImageIO
@testable import OmniWM
import UniformTypeIdentifiers
import XCTest

@MainActor
final class LaunchOverlayTests: XCTestCase {
    func testWithNothingToShowItCompletesAtOnce() {
        let controller = LaunchOverlayController()
        var completions = 0
        controller.play(screen: nil, still: false) { completions += 1 }
        XCTAssertEqual(completions, 1)
    }

    func testItCompletesWhenItsTimeIsUp() async throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let controller = LaunchOverlayController()
        let completed = expectation(description: "completed")
        controller.play(screen: screen, still: false) { completed.fulfill() }
        await fulfillment(of: [completed], timeout: failureBound)
    }

    func testALostDisplayCompletesItOnceAndOtherChangesDoNot() async throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let shownOn = try XCTUnwrap(screen.displayId)
        let controller = LaunchOverlayController()
        var completions = 0
        controller.play(screen: screen, still: false) { completions += 1 }

        controller.screensChanged(to: [shownOn, shownOn &+ 1])
        XCTAssertEqual(completions, 0)
        controller.screensChanged(to: [shownOn &+ 1])
        XCTAssertEqual(completions, 1)

        try await Task.sleep(for: .seconds(LaunchChoreography.totalDuration * 2))
        XCTAssertEqual(completions, 1)
    }

    func testPlaysOncePerVersionWhileAnimationsAreEnabled() {
        XCTAssertTrue(shouldPlay(playedVersion: nil, currentVersion: "0.7.6", animationsEnabled: true))
        XCTAssertTrue(shouldPlay(playedVersion: "0.7.5", currentVersion: "0.7.6", animationsEnabled: true))
        XCTAssertFalse(shouldPlay(playedVersion: "0.7.6", currentVersion: "0.7.6", animationsEnabled: true))
    }

    func testSkipsWhileAnimationsAreDisabled() {
        XCTAssertFalse(shouldPlay(playedVersion: nil, currentVersion: "0.7.6", animationsEnabled: false))
        XCTAssertFalse(shouldPlay(playedVersion: "0.7.5", currentVersion: "0.7.6", animationsEnabled: false))
    }

    func testPlayedVersionPersistsAcrossRuntimeStateReloads() {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniWMLaunchOverlay-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let writer = RuntimeStateStore(directory: root, deferSaves: false)
        XCTAssertNil(writer.launchOverlayPlayedVersion)

        writer.launchOverlayPlayedVersion = "0.7.6"

        XCTAssertEqual(RuntimeStateStore(directory: root, deferSaves: false).launchOverlayPlayedVersion, "0.7.6")
    }

    func testStatusItemImageIsAdaptiveTemplateCopy() {
        let first = OmniWMBrandMark.statusItemImage(pointSize: 18)
        let second = OmniWMBrandMark.statusItemImage(pointSize: 18)
        let compact = OmniWMBrandMark.statusItemImage(pointSize: 14)
        XCTAssertTrue(first.isTemplate)
        XCTAssertTrue(second.isTemplate)
        XCTAssertTrue(compact.isTemplate)
        XCTAssertTrue(first.representations.contains { $0 is NSPDFImageRep })
        XCTAssertTrue(second.representations.contains { $0 is NSPDFImageRep })
        XCTAssertTrue(compact.representations.contains { $0 is NSPDFImageRep })
        XCTAssertFalse(first === second)
        XCTAssertEqual(first.size, NSSize(width: 18, height: 18))
        XCTAssertEqual(second.size, NSSize(width: 18, height: 18))
        XCTAssertEqual(compact.size, NSSize(width: 14, height: 14))
    }

    func testTheSlideEndsOnThePictureItStartedFrom() {
        func visible(_ progress: CGFloat) -> [LaunchColumn] {
            LaunchStrip.columns.map { LaunchStrip.column($0, progress: progress) }
                .filter { $0.opacity > 0 }
        }
        XCTAssertEqual(visible(0).count, LaunchStrip.columnsPerPage + 2)
        XCTAssertEqual(visible(1), visible(0))
    }

    func testTheSlideRunsBetweenTheFades() {
        XCTAssertLessThan(LaunchChoreography.fadeInEnd, LaunchChoreography.slide.lowerBound)
        XCTAssertLessThan(LaunchChoreography.slide.upperBound, LaunchChoreography.fadeOutStart)
        XCTAssertLessThan(LaunchChoreography.fadeOutStart, LaunchChoreography.totalDuration)
    }

    func testReducedMotionMovesNothing() {
        let still = overlayView()
        still.startAnimation(at: CACurrentMediaTime(), still: true)
        XCTAssertTrue(still.columnLayers.allSatisfy { $0.animationKeys() == nil })

        let moving = overlayView()
        moving.startAnimation(at: CACurrentMediaTime(), still: false)
        XCTAssertTrue(moving.columnLayers.allSatisfy { $0.animationKeys()?.contains("position") == true })
    }

    func testTheCardIsCenteredAndFitsASmallScreen() {
        for bounds in [CGRect(x: 0, y: 0, width: 640, height: 480), CGRect(x: -1728, y: 0, width: 1728, height: 1117)] {
            let layout = LaunchOverlayLayout(bounds: bounds)
            XCTAssertEqual(layout.cardRect.midX, bounds.midX)
            XCTAssertEqual(layout.cardRect.midY, bounds.midY)
            XCTAssertTrue(bounds.contains(layout.panelRect))
        }
    }

    // Set OMNIPAGES_STILLS to a folder to keep the frames and look at them.
    func testTheFramesShowTheCardWithItsColumns() throws {
        let view = overlayView()
        let frames = try [0, 0.25, 0.5, 0.75, 1].map { try frame(of: view, progress: $0) }

        let colors = frames.map(colors(of:))
        XCTAssertTrue(colors.allSatisfy { $0.contains(OmniWMBrandMark.tileRGB) })
        // At rest a page is in front, in the full colour; halfway none is.
        XCTAssertEqual(colors.map { $0.contains(OmniWMBrandMark.pageRGB) }, [true, false, false, false, true])
        if let folder = ProcessInfo.processInfo.environment["OMNIPAGES_STILLS"] {
            try write(frames, to: URL(fileURLWithPath: folder).appendingPathComponent("opening-frames.png"))
        }
    }

    private func overlayView() -> LaunchOverlayView {
        let size = LaunchOverlayLayout(bounds: CGRect(x: 0, y: 0, width: 1710, height: 1112)).panelRect.size
        return LaunchOverlayView(frame: CGRect(origin: .zero, size: size), scale: 2)
    }

    private func context(width: Int, height: Int) throws -> CGContext {
        try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
    }

    private func frame(of view: LaunchOverlayView, progress: CGFloat) throws -> CGImage {
        view.apply(progress: progress)
        let context = try context(width: Int(view.bounds.width) * 2, height: Int(view.bounds.height) * 2)
        context.setFillColor(CGColor(srgbRed: 0.42, green: 0.45, blue: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.scaleBy(x: 2, y: 2)
        try XCTUnwrap(view.layer).render(in: context)
        return try XCTUnwrap(context.makeImage())
    }

    private func colors(of image: CGImage) -> Set<UInt32> {
        guard let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return [] }
        var found: Set<UInt32> = []
        for row in 0 ..< image.height {
            for column in 0 ..< image.width {
                let offset = row * image.bytesPerRow + column * 4
                found.insert(UInt32(bytes[offset]) << 16 | UInt32(bytes[offset + 1]) << 8 | UInt32(bytes[offset + 2]))
            }
        }
        return found
    }

    private func write(_ frames: [CGImage], to url: URL) throws {
        let gap = 16
        let width = frames.reduce(gap) { $0 + $1.width + gap }
        let sheet = try context(width: width, height: (frames.first?.height ?? 0) + gap * 2)
        sheet.setFillColor(CGColor(gray: 1, alpha: 1))
        sheet.fill(CGRect(x: 0, y: 0, width: sheet.width, height: sheet.height))
        var x = gap
        for image in frames {
            sheet.draw(image, in: CGRect(x: x, y: gap, width: image.width, height: image.height))
            x += image.width + gap
        }
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, try XCTUnwrap(sheet.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }

    private func shouldPlay(playedVersion: String?, currentVersion: String, animationsEnabled: Bool) -> Bool {
        LaunchOverlayController.shouldPlay(
            playedVersion: playedVersion,
            currentVersion: currentVersion,
            animationsEnabled: animationsEnabled
        )
    }
}
