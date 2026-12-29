// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

// OmniPages' icons: the page you are on, as two columns, with the pages beside
// it showing at the edges. This file is the only source. Edit it, then
// `make icons`.

// macOS's system indigo, as Dark mode shows it: the colour of the app icon, the
// mark, the bar button and the opening. `make icons` also writes it into the
// button's widget and the app.
let pageHex = "#6D7CFF"
// How much of that colour the neighbouring pages keep against the tile.
let neighbourStrength: CGFloat = 0.38
// The bar's own background, so the tile sits with it.
let tileHex = "#262627"

func channels(_ hex: String) -> [CGFloat] {
    guard hex.count == 7, let value = UInt32(hex.dropFirst(), radix: 16) else {
        fatalError("\(hex) is not a #RRGGBB colour")
    }
    return [16, 8, 0].map { CGFloat((value >> $0) & 0xFF) / 255 }
}

func color(_ parts: [CGFloat]) -> CGColor {
    CGColor(srgbRed: parts[0], green: parts[1], blue: parts[2], alpha: 1)
}

let pageColor = color(channels(pageHex))
let tileColor = color(channels(tileHex))
let neighbourColor = color(zip(channels(pageHex), channels(tileHex)).map { page, tile in
    page * neighbourStrength + tile * (1 - neighbourStrength)
})

struct Mark {
    var canvas: CGFloat
    var tile: CGRect
    var tileRadius: CGFloat
    var columns: [CGRect]
    var neighbours: [CGRect]
    var radius: CGFloat
}

// Every edge of the small cut is a whole pixel at 16 and 32 px, where the large
// one would blur the two columns into one.
let smallCut = Mark(
    canvas: 16,
    tile: CGRect(x: 1, y: 1, width: 14, height: 14),
    tileRadius: 3.5,
    columns: [CGRect(x: 4, y: 4, width: 3, height: 8), CGRect(x: 9, y: 4, width: 3, height: 8)],
    neighbours: [CGRect(x: 2, y: 6, width: 1, height: 4), CGRect(x: 13, y: 6, width: 1, height: 4)],
    radius: 0.5
)

// Apple's icon grid: an 824 tile centred on a 1024 canvas.
let largeCut = Mark(
    canvas: 1024,
    tile: CGRect(x: 100, y: 100, width: 824, height: 824),
    tileRadius: 186,
    columns: [CGRect(x: 292, y: 262, width: 196, height: 500), CGRect(x: 536, y: 262, width: 196, height: 500)],
    neighbours: [CGRect(x: 178, y: 352, width: 58, height: 320), CGRect(x: 788, y: 352, width: 58, height: 320)],
    radius: 36
)

// The bar button and menu bar mark, drawn as a template on a 16 point grid: the
// size the bar button shows it at, so its edges land on pixels there.
let statusCanvas: CGFloat = 16
let statusColumns = [CGRect(x: 3, y: 2, width: 4, height: 12), CGRect(x: 9, y: 2, width: 4, height: 12)]
let statusNeighbours = [CGRect(x: 0, y: 4, width: 2, height: 8), CGRect(x: 14, y: 4, width: 2, height: 8)]

func fill(_ rects: [CGRect], radius: CGFloat, color: CGColor, in context: CGContext) {
    context.setFillColor(color)
    for rect in rects {
        let corner = min(radius, rect.width / 2)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil))
    }
    context.fillPath()
}

func appIcon(pixels: Int) -> CGImage {
    let mark = pixels <= 32 ? smallCut : largeCut
    let context = bitmap(width: pixels, height: pixels)
    let scale = CGFloat(pixels) / mark.canvas
    context.scaleBy(x: scale, y: scale)
    fill([mark.tile], radius: mark.tileRadius, color: tileColor, in: context)
    fill(mark.neighbours, radius: mark.radius, color: neighbourColor, in: context)
    fill(mark.columns, radius: mark.radius, color: pageColor, in: context)
    return context.makeImage()!
}

func drawStatusMark(color: CGColor, in context: CGContext) {
    fill(statusNeighbours, radius: 0.75, color: color.copy(alpha: neighbourStrength)!, in: context)
    fill(statusColumns, radius: 1, color: color, in: context)
}

func bitmap(width: Int, height: Int) -> CGContext {
    CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
}

func writePNG(_ image: CGImage, to url: URL) throws {
    let representation = NSBitmapImageRep(cgImage: image)
    try representation.representation(using: .png, properties: [:])!.write(to: url)
}

func writeIcns(to url: URL) throws {
    let iconset = FileManager.default.temporaryDirectory
        .appendingPathComponent("omnipages-\(UUID().uuidString).iconset", isDirectory: true)
    try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: iconset) }
    for points in [16, 32, 128, 256, 512] {
        try writePNG(appIcon(pixels: points), to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
        try writePNG(
            appIcon(pixels: points * 2),
            to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png")
        )
    }
    let iconutil = Process()
    iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    iconutil.arguments = ["--convert", "icns", "--output", url.path, iconset.path]
    try iconutil.run()
    iconutil.waitUntilExit()
    guard iconutil.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
}

func writeStatusPDF(to url: URL) throws {
    var box = CGRect(x: 0, y: 0, width: statusCanvas, height: statusCanvas)
    // Without fixed dates every run would change the file.
    let data = NSMutableData()
    let consumer = CGDataConsumer(data: data)!
    let info = [kCGPDFContextCreator: "generate-icons.swift"] as CFDictionary
    let context = CGContext(consumer: consumer, mediaBox: &box, info)!
    context.beginPDFPage(nil)
    drawStatusMark(color: CGColor(gray: 0, alpha: 1), in: context)
    context.endPDFPage()
    context.closePDF()
    var text = String(data: data as Data, encoding: .isoLatin1)!
    for key in ["CreationDate", "ModDate"] {
        text = text.replacingOccurrences(
            of: "/\(key) \\(D:[0-9]{14}Z00'00'\\)",
            with: "/\(key) (D:20260101000000Z00'00')",
            options: .regularExpression
        )
    }
    text = text.replacingOccurrences(
        of: "/ID \\[ <[0-9a-f]+>\\s*<[0-9a-f]+> \\]",
        with: "/ID [ <00000000000000000000000000000000>\n<00000000000000000000000000000000> ]",
        options: .regularExpression
    )
    try text.data(using: .isoLatin1)!.write(to: url)
}

// A sheet to judge the result by: the icon at 512, 32 and 16 pixels, the small
// sizes again enlarged, and the status mark on the bar colour. With --compare,
// another app's icon sits beside each size.
func writePreview(to url: URL, comparing other: NSImage?) throws {
    let context = bitmap(width: 1200, height: 900)
    context.setFillColor(CGColor(gray: 0.82, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 1200, height: 900))
    context.interpolationQuality = .none

    func rendering(_ image: NSImage, pixels: Int) -> CGImage {
        var proposed = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        return image.cgImage(forProposedRect: &proposed, context: nil, hints: nil)!
    }
    func row(_ icon: (Int) -> CGImage, x: CGFloat) {
        context.draw(icon(512), in: CGRect(x: x, y: 360, width: 512, height: 512))
        context.draw(icon(32), in: CGRect(x: x, y: 290, width: 32, height: 32))
        context.draw(icon(16), in: CGRect(x: x + 48, y: 298, width: 16, height: 16))
        context.draw(icon(32), in: CGRect(x: x, y: 100, width: 160, height: 160))
        context.draw(icon(16), in: CGRect(x: x + 180, y: 100, width: 160, height: 160))
    }
    row(appIcon(pixels:), x: 40)
    if let other {
        row({ rendering(other, pixels: $0) }, x: 640)
    }

    context.setFillColor(tileColor)
    context.fill(CGRect(x: 0, y: 0, width: 1200, height: 70))
    var actual: CGFloat = 40
    var enlarged: CGFloat = 340
    for pixels in [16, 18, 32, 36] {
        let small = bitmap(width: pixels, height: pixels)
        small.scaleBy(x: CGFloat(pixels) / statusCanvas, y: CGFloat(pixels) / statusCanvas)
        drawStatusMark(color: pageColor, in: small)
        let image = small.makeImage()!
        context.draw(image, in: CGRect(x: actual, y: 20, width: CGFloat(pixels), height: CGFloat(pixels)))
        context.draw(image, in: CGRect(x: enlarged, y: 3, width: 64, height: 64))
        actual += CGFloat(pixels) + 24
        enlarged += 90
    }
    try writePNG(context.makeImage()!, to: url)
}

// The app can't read this script, so the colour is written into its brand mark.
func writePageColor(in sources: URL) throws {
    let lines = [
        (
            "UI/Brand/OmniWMBrandMark.swift",
            "pageRGB: UInt32 = 0x[0-9A-F]{6}",
            "pageRGB: UInt32 = 0x\(pageHex.dropFirst())"
        )
    ]
    for (name, pattern, line) in lines {
        let url = sources.appendingPathComponent(name)
        let source = try String(contentsOf: url, encoding: .utf8)
        guard source.range(of: pattern, options: .regularExpression) != nil else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSFilePathErrorKey: url.path])
        }
        try source.replacingOccurrences(of: pattern, with: line, options: .regularExpression)
            .write(to: url, atomically: true, encoding: .utf8)
    }
}

let arguments = CommandLine.arguments
func value(after flag: String) -> String? {
    guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
    return arguments[index + 1]
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
do {
    if let preview = value(after: "--preview") {
        try writePreview(
            to: URL(fileURLWithPath: preview),
            comparing: value(after: "--compare").flatMap { NSImage(contentsOfFile: $0) }
        )
    } else {
        try writeIcns(to: root.appendingPathComponent("Resources/AppIcon.icns"))
        try writeStatusPDF(to: root.appendingPathComponent("Sources/OmniWM/Resources/OmniWMStatusTemplate.pdf"))
        try writePageColor(in: root.appendingPathComponent("Sources/OmniWM"))
    }
} catch {
    FileHandle.standardError.write(Data("generate-icons: \(error)\n".utf8))
    exit(1)
}
