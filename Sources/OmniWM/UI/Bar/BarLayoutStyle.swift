// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

enum BarFitMode: Int, CaseIterable, Comparable, Equatable, Sendable {
    case natural
    case tighter
    case compactScratchpads
    case cappedUnfocusedWorkspaces
    case collapsedUnfocusedWorkspaces
    // The workspace you're on gives up icons last, so the items after it are never cut off.
    case cappedFocusedWorkspace
    case barestFocusedWorkspace

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

struct BarFitDecision: Equatable, Sendable {
    let mode: BarFitMode
    let preferredWidth: CGFloat

    static func choose(
        maximumWidth: CGFloat,
        measure: (BarFitMode) -> CGFloat
    ) -> BarFitDecision {
        for mode in BarFitMode.allCases {
            let width = measure(mode)
            if width <= maximumWidth {
                return BarFitDecision(mode: mode, preferredWidth: width)
            }
        }
        return BarFitDecision(
            mode: .barestFocusedWorkspace,
            preferredWidth: max(0, maximumWidth)
        )
    }
}

struct BarMetrics: Equatable, Sendable {
    let scale: CGFloat
    let barHeight: CGFloat
    let itemHeight: CGFloat
    let itemSpacing: CGFloat
    let sectionSpacing: CGFloat
    let leadingPadding: CGFloat
    let trailingPadding: CGFloat
    let pillPad: CGFloat
    let separatorGap: CGFloat
    let pillRadius: CGFloat
    let iconSlot: CGFloat
    let iconSize: CGFloat
    let innerSpacing: CGFloat
    let pillEdges: CGFloat
    let fitMode: BarFitMode

    init(barHeight: CGFloat, fitMode: BarFitMode) {
        let clampedHeight = max(1, barHeight)
        let scale = clampedHeight / 32
        self.scale = scale
        self.barHeight = clampedHeight
        self.itemHeight = (28 * scale).rounded()
        let isTighter = fitMode >= .tighter
        let isBarest = fitMode == .barestFocusedWorkspace
        self.itemSpacing = ((isBarest ? 2 : 3) * scale).rounded()
        self.pillRadius = (6 * scale).rounded()
        self.iconSlot = ((isTighter ? 19 : 22) * scale).rounded()
        self.iconSize = (18 * scale).rounded()
        self.innerSpacing = ((isTighter ? 1 : 3) * scale).rounded()
        self.pillEdges = ((isBarest ? 2 : isTighter ? 3 : 4) * scale).rounded()
        self.fitMode = fitMode
        // The air of the bar this one replaces, measured on a picture of it.
        sectionSpacing = ((isBarest ? 2 : isTighter ? 4 : 10) * scale).rounded()
        leadingPadding = (2 * scale).rounded()
        trailingPadding = (4 * scale).rounded()
        pillPad = ((isBarest ? 3 : isTighter ? 4 : 8) * scale).rounded()
        separatorGap = ((isBarest ? 1 : isTighter ? 2 : 5) * scale).rounded()
    }
}

struct BarPalette: Equatable, Sendable {
    static let defaultAccent = NSColor(srgbRed: 0.25, green: 0.61, blue: 1, alpha: 1)
    static let brandTint = NSColor(srgbRed: 0x6D / 255.0, green: 0x7C / 255.0, blue: 1, alpha: 1)

    let text: NSColor
    let accent: NSColor

    // Dark text means a light bar, where faded icons all but vanish.
    var isLightBar: Bool {
        (text.usingColorSpace(.sRGB)?.brightnessComponent ?? 1) < 0.5
    }

    static func make(textColor: SettingsColor?, accentColor: SettingsColor?) -> BarPalette {
        BarPalette(
            text: textColor.map(BarDrawing.nsColor) ?? .white,
            accent: accentColor.map(BarDrawing.nsColor) ?? defaultAccent
        )
    }
}

@MainActor
enum BarDrawing {
    nonisolated static func nsColor(_ color: SettingsColor) -> NSColor {
        NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
    }

    static func backingScale(for view: NSView) -> CGFloat {
        if let cgContext = NSGraphicsContext.current?.cgContext {
            let device = abs(cgContext.convertToDeviceSpace(CGSize(width: 1, height: 1)).width)
            if device >= 1 {
                return device.rounded()
            }
        }
        return max(1, view.window?.backingScaleFactor ?? 1)
    }

    static func symbol(
        _ name: String,
        pointSize: CGFloat,
        weight: NSFont.Weight = .regular,
        color: NSColor
    ) -> NSImage? {
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else {
            return nil
        }
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        return base.withSymbolConfiguration(config)
    }

    static func textSize(_ string: String, font: NSFont) -> CGSize {
        let size = (string as NSString).size(withAttributes: [.font: font])
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }

    static func drawText(_ string: String, in rect: CGRect, font: NSFont, color: NSColor) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color
        ]
        let size = (string as NSString).size(withAttributes: attributes)
        let origin = CGPoint(
            x: (rect.minX + (rect.width - size.width) / 2).rounded(),
            y: (rect.minY + (rect.height - size.height) / 2).rounded()
        )
        (string as NSString).draw(at: origin, withAttributes: attributes)
    }

    static func drawSharpImage(
        _ image: NSImage,
        in rect: CGRect,
        of view: NSView,
        fraction: CGFloat = 1
    ) {
        let whole = CGRect(
            x: rect.origin.x.rounded(),
            y: rect.origin.y.rounded(),
            width: rect.size.width.rounded(),
            height: rect.size.height.rounded()
        )
        let aligned = view.backingAlignedRect(whole, options: .alignAllEdgesNearest)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(
            in: aligned,
            from: .zero,
            operation: .sourceOver,
            fraction: fraction,
            respectFlipped: true,
            hints: [.interpolation: NSImageInterpolation.high.rawValue]
        )
        NSGraphicsContext.restoreGraphicsState()
    }

    static func countBadgeFont(scale: CGFloat) -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: max(7, 10 * scale), weight: .semibold)
    }

    static func countBadgeSize(_ text: String, scale: CGFloat) -> CGSize {
        let height = (12 * scale).rounded()
        let textW = textSize(text, font: countBadgeFont(scale: scale)).width
        let width = max(height, ceil(textW + 6 * scale))
        return CGSize(width: width, height: height)
    }

    static func drawCountBadge(_ text: String, in rect: CGRect, scale: CGFloat, palette: BarPalette) {
        let radius = (6 * scale).rounded()
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        // The badge stands against its own text, whichever colour the bar is.
        (palette.isLightBar ? NSColor.white : .black).withAlphaComponent(0.75).setFill()
        path.fill()
        palette.text.withAlphaComponent(0.25).setStroke()
        path.lineWidth = max(0.5, 0.75 * scale)
        path.stroke()
        drawText(text, in: rect, font: countBadgeFont(scale: scale), color: palette.text)
    }
}

// A button only VoiceOver sees, over a part its parent draws and clicks itself.
final class BarAccessibilityButton: NSView {
    private let labelText: String
    private let onPress: @MainActor () -> Void

    init(frame: CGRect, label: String, onPress: @escaping @MainActor () -> Void) {
        labelText = label
        self.onPress = onPress
        super.init(frame: frame)
    }

    required init?(coder _: NSCoder) {
        return nil
    }

    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }

    override func isAccessibilityElement() -> Bool {
        true
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .button
    }

    override func accessibilityLabel() -> String? {
        labelText
    }

    override func accessibilityPerformPress() -> Bool {
        onPress()
        return true
    }
}

@MainActor
class BarPillView: NSView {
    private var hoverTrackingArea: NSTrackingArea?
    private(set) var isHovered = false

    override var isOpaque: Bool {
        false
    }

    // The bar's panel is never active: the first click has to count.
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        guard !isHovered else { return }
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        guard isHovered else { return }
        isHovered = false
        needsDisplay = true
    }
}
