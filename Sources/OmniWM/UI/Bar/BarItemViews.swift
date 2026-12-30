// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

@MainActor
final class BarBrandMarkView: BarPillView, StatusMenuButtonProviding {
    private let secureInputActive: Bool
    private let metrics: BarMetrics
    private let palette: BarPalette
    private let image: NSImage
    private let onMenu: @MainActor (NSView) -> Void
    private var isPressed = false

    init(
        secureInputActive: Bool,
        metrics: BarMetrics,
        palette: BarPalette,
        onMenu: @escaping @MainActor (NSView) -> Void
    ) {
        self.secureInputActive = secureInputActive
        self.metrics = metrics
        self.palette = palette
        self.onMenu = onMenu
        let pointSize = (16 * metrics.scale).rounded()
        self.image = secureInputActive
            ? OmniWMBrandMark.secureInputStatusImage(pointSize: pointSize, tint: BarPalette.brandTint)
            : OmniWMBrandMark.tintedStatusImage(pointSize: pointSize, tint: BarPalette.brandTint)
        super.init(frame: CGRect(x: 0, y: 0, width: metrics.itemHeight, height: metrics.itemHeight))
        self.toolTip = secureInputActive
            ? "Secure Input is on: Option shortcuts are paused"
            : "OmniPages"
    }

    required init?(coder _: NSCoder) {
        return nil
    }

    func isStatusMenuButton(for _: NSEvent) -> Bool {
        true
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            let path = NSBezierPath(
                roundedRect: bounds,
                xRadius: metrics.pillRadius,
                yRadius: metrics.pillRadius
            )
            palette.text.withAlphaComponent(0.08).setFill()
            path.fill()
        }
        let side = (16 * metrics.scale).rounded()
        let rect = CGRect(
            x: ((bounds.width - side) / 2).rounded(),
            y: ((bounds.height - side) / 2).rounded(),
            width: side,
            height: side
        )
        BarDrawing.drawSharpImage(image, in: rect, of: self)
    }

    override func mouseDown(with _: NSEvent) {
        isPressed = true
    }

    override func mouseUp(with event: NSEvent) {
        defer { isPressed = false }
        guard isPressed else { return }
        let point = convert(event.locationInWindow, from: nil)
        if bounds.contains(point) {
            onMenu(self)
        }
    }

    override func rightMouseDown(with _: NSEvent) {
        onMenu(self)
    }

    override func isAccessibilityElement() -> Bool {
        true
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .button
    }

    override func accessibilityLabel() -> String? {
        secureInputActive
            ? "OmniPages, Secure Input is on"
            : "OmniPages"
    }

    override func accessibilityPerformPress() -> Bool {
        onMenu(self)
        return true
    }
}

@MainActor
final class BarScratchpadView: BarPillView {
    private let item: WorkspaceBarScratchpadItem
    private let metrics: BarMetrics
    private let palette: BarPalette
    private let onClick: @MainActor (NSView) -> Void
    private let onRightClick: @MainActor (NSView) -> Void
    private var isPressed = false

    init(
        item: WorkspaceBarScratchpadItem,
        metrics: BarMetrics,
        palette: BarPalette,
        onClick: @escaping @MainActor (NSView) -> Void,
        onRightClick: @escaping @MainActor (NSView) -> Void
    ) {
        self.item = item
        self.metrics = metrics
        self.palette = palette
        self.onClick = onClick
        self.onRightClick = onRightClick
        let width = Self.preferredWidth(for: item, metrics: metrics)
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: metrics.itemHeight))
        self.toolTip = Self.tooltip(for: item)
    }

    required init?(coder _: NSCoder) {
        return nil
    }

    static func tooltip(for item: WorkspaceBarScratchpadItem) -> String {
        let detail: String
        if item.windowCount == 1, let first = item.windows.first {
            detail = first.appName
        } else {
            detail = "\(item.windowCount) windows"
        }
        let visibility = item.isVisible ? "visible" : "hidden"
        return "Scratchpad \(item.name): \(detail), \(visibility)"
    }

    static func preferredWidth(for item: WorkspaceBarScratchpadItem, metrics: BarMetrics) -> CGFloat {
        let scale = metrics.scale
        let symbolWidth = (11 * scale).rounded()
        let nameFont = NSFont.systemFont(ofSize: 13 * scale, weight: .medium)
        let nameWidth = BarDrawing.textSize(item.name, font: nameFont).width
        var width = metrics.pillPad * 2 + symbolWidth + metrics.separatorGap + nameWidth

        if metrics.fitMode >= .compactScratchpads {
            if item.windowCount > 0 {
                let badge = BarDrawing.countBadgeSize("\(item.windowCount)", scale: scale)
                width += metrics.innerSpacing + badge.width
            }
            return ceil(width)
        }

        let shown = min(3, item.windows.count)
        if shown > 0 {
            width += metrics.innerSpacing + CGFloat(shown) * metrics.iconSize
                + CGFloat(max(0, shown - 1)) * metrics.innerSpacing
        }
        let overflow = item.windows.count - shown
        if overflow > 0 {
            let badge = BarDrawing.countBadgeSize("+\(overflow)", scale: scale)
            width += metrics.innerSpacing + badge.width
        }
        return ceil(width)
    }

    override func draw(_ dirtyRect: NSRect) {
        let scale = metrics.scale
        let path = NSBezierPath(
            roundedRect: bounds.insetBy(dx: 0.6 * scale, dy: 0.6 * scale),
            xRadius: metrics.pillRadius,
            yRadius: metrics.pillRadius
        )
        if item.isFocused {
            palette.text.withAlphaComponent(0.1).setFill()
            path.fill()
            palette.accent.setStroke()
            path.lineWidth = 1.2 * scale
            path.stroke()
        } else if isHovered {
            palette.text.withAlphaComponent(0.08).setFill()
            path.fill()
        }

        let foreground = (item.isRevealed || item.isFocused) ? palette.accent : palette.text
        var x = metrics.pillPad
        let symbolWidth = (11 * scale).rounded()
        if let tray = BarDrawing.symbol("tray.fill", pointSize: 9.5 * scale, weight: .semibold, color: foreground) {
            let size = tray.size
            let rect = CGRect(
                x: x + ((symbolWidth - size.width) / 2).rounded(),
                y: ((bounds.height - size.height) / 2).rounded(),
                width: size.width,
                height: size.height
            )
            BarDrawing.drawSharpImage(tray, in: rect, of: self)
        }
        x += symbolWidth + metrics.separatorGap

        let nameFont = NSFont.systemFont(ofSize: 13 * scale, weight: .medium)
        let nameWidth = BarDrawing.textSize(item.name, font: nameFont).width
        let nameRect = CGRect(x: x, y: 0, width: nameWidth, height: bounds.height)
        BarDrawing.drawText(item.name, in: nameRect, font: nameFont, color: foreground)
        x += nameWidth

        if metrics.fitMode >= .compactScratchpads {
            if item.windowCount > 0 {
                x += metrics.innerSpacing
                let text = "\(item.windowCount)"
                let size = BarDrawing.countBadgeSize(text, scale: scale)
                let rect = CGRect(
                    x: x,
                    y: ((bounds.height - size.height) / 2).rounded(),
                    width: size.width,
                    height: size.height
                )
                BarDrawing.drawCountBadge(text, in: rect, scale: scale, palette: palette)
            }
            return
        }

        let alpha: CGFloat = item.isFocused ? 1 : palette.isLightBar ? 0.95 : 0.82
        let shown = min(3, item.windows.count)
        for index in 0 ..< shown {
            x += metrics.innerSpacing
            let icon = item.windows[index].icon
                ?? BarDrawing.symbol("app.dashed", pointSize: 14 * scale, color: palette.text)
            let rect = CGRect(
                x: x,
                y: ((bounds.height - metrics.iconSize) / 2).rounded(),
                width: metrics.iconSize,
                height: metrics.iconSize
            )
            if let icon {
                BarDrawing.drawSharpImage(icon, in: rect, of: self, fraction: alpha)
            }
            x += metrics.iconSize
        }

        let overflow = item.windows.count - shown
        if overflow > 0 {
            x += metrics.innerSpacing
            let text = "+\(overflow)"
            let size = BarDrawing.countBadgeSize(text, scale: scale)
            let rect = CGRect(
                x: x,
                y: ((bounds.height - size.height) / 2).rounded(),
                width: size.width,
                height: size.height
            )
            BarDrawing.drawCountBadge(text, in: rect, scale: scale, palette: palette)
        }
    }

    override func mouseDown(with _: NSEvent) {
        isPressed = true
    }

    override func mouseUp(with event: NSEvent) {
        defer { isPressed = false }
        guard isPressed else { return }
        let point = convert(event.locationInWindow, from: nil)
        if bounds.contains(point) {
            onClick(self)
        }
    }

    override func rightMouseDown(with _: NSEvent) {
        onRightClick(self)
    }

    override func isAccessibilityElement() -> Bool {
        true
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .button
    }

    override func accessibilityLabel() -> String? {
        Self.tooltip(for: item)
    }

    override func accessibilityPerformPress() -> Bool {
        onClick(self)
        return true
    }
}

@MainActor
final class BarPaddingView: BarPillView {
    private let paddingName: String?
    private let metrics: BarMetrics
    private let palette: BarPalette
    private let onClick: @MainActor (NSView) -> Void
    private let onRightClick: @MainActor (NSView) -> Void
    private var isPressed = false

    init(
        paddingName: String?,
        metrics: BarMetrics,
        palette: BarPalette,
        onClick: @escaping @MainActor (NSView) -> Void,
        onRightClick: @escaping @MainActor (NSView) -> Void
    ) {
        self.paddingName = paddingName
        self.metrics = metrics
        self.palette = palette
        self.onClick = onClick
        self.onRightClick = onRightClick
        let width = Self.preferredWidth(paddingName: paddingName, metrics: metrics)
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: metrics.itemHeight))
        let display = paddingName ?? "Off"
        self.toolTip = "Padding: \(display). Click for the next, right-click to pick."
    }

    required init?(coder _: NSCoder) {
        return nil
    }

    static func preferredWidth(paddingName: String?, metrics: BarMetrics) -> CGFloat {
        let scale = metrics.scale
        let symbolWidth = (12 * scale).rounded()
        let font = NSFont.systemFont(ofSize: 13 * scale)
        let textWidth = BarDrawing.textSize(paddingName ?? "Off", font: font).width
        return ceil(metrics.pillPad * 2 + symbolWidth + metrics.separatorGap + textWidth)
    }

    override func draw(_ dirtyRect: NSRect) {
        let scale = metrics.scale
        if isHovered {
            let path = NSBezierPath(
                roundedRect: bounds,
                xRadius: metrics.pillRadius,
                yRadius: metrics.pillRadius
            )
            palette.text.withAlphaComponent(0.08).setFill()
            path.fill()
        }

        var x = metrics.pillPad
        let symbolWidth = (12 * scale).rounded()
        if let icon = BarDrawing.symbol(
            "square.arrowtriangle.4.outward",
            pointSize: 11 * scale,
            weight: .regular,
            color: palette.text
        ) {
            let size = icon.size
            let rect = CGRect(
                x: x + ((symbolWidth - size.width) / 2).rounded(),
                y: ((bounds.height - size.height) / 2).rounded(),
                width: size.width,
                height: size.height
            )
            BarDrawing.drawSharpImage(icon, in: rect, of: self)
        }
        x += symbolWidth + metrics.separatorGap

        let label = paddingName ?? "Off"
        let font = NSFont.systemFont(ofSize: 13 * scale)
        let textWidth = BarDrawing.textSize(label, font: font).width
        BarDrawing.drawText(
            label,
            in: CGRect(x: x, y: 0, width: textWidth, height: bounds.height),
            font: font,
            color: palette.text
        )
    }

    override func mouseDown(with _: NSEvent) {
        isPressed = true
    }

    override func mouseUp(with event: NSEvent) {
        defer { isPressed = false }
        guard isPressed else { return }
        let point = convert(event.locationInWindow, from: nil)
        if bounds.contains(point) {
            onClick(self)
        }
    }

    override func rightMouseDown(with _: NSEvent) {
        onRightClick(self)
    }

    override func isAccessibilityElement() -> Bool {
        true
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .button
    }

    override func accessibilityLabel() -> String? {
        "Padding: \(paddingName ?? "Off")"
    }

    override func accessibilityPerformPress() -> Bool {
        onClick(self)
        return true
    }
}

@MainActor
final class BarPageMapView: BarPillView {
    private let shapes: BarPageMapShapes
    let vcLabel: String?
    let joinsWhenFull: Bool
    private let descriptionText: String
    private let metrics: BarMetrics
    private let palette: BarPalette
    private let onMenu: @MainActor (NSView) -> Void
    private var isPressed = false

    init(
        map: BarPageMap,
        metrics: BarMetrics,
        palette: BarPalette,
        onMenu: @escaping @MainActor (NSView) -> Void
    ) {
        self.shapes = BarPageMapShapes.make(map)
        self.vcLabel = Self.vcLabel(for: map, fitMode: metrics.fitMode)
        self.joinsWhenFull = if case let .columns(columns) = map { columns.joinsWhenFull } else { false }
        self.descriptionText = BarPageMapShapes.describe(map)
        self.metrics = metrics
        self.palette = palette
        self.onMenu = onMenu
        let width = Self.preferredWidth(for: map, metrics: metrics)
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: metrics.itemHeight))
        self.toolTip = descriptionText
    }

    required init?(coder _: NSCoder) {
        return nil
    }

    static func vcLabel(for map: BarPageMap, fitMode: BarFitMode = .natural) -> String? {
        switch map {
        case let .columns(columns):
            fitMode >= .cappedFocusedWorkspace ? "\(columns.visibleCount)" : "VC\(columns.visibleCount)"
        case .tiles:
            nil
        }
    }

    private static func vcSpacing(for fitMode: BarFitMode) -> CGFloat {
        fitMode >= .cappedFocusedWorkspace ? 3 : 6
    }

    static func vcFont(scale: CGFloat, joinsWhenFull: Bool = false) -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: 12 * scale, weight: joinsWhenFull ? .bold : .medium)
    }

    static func vcColor(joinsWhenFull: Bool, palette: BarPalette) -> NSColor {
        guard joinsWhenFull else { return palette.text.withAlphaComponent(0.85) }
        return palette.isLightBar ? BarPageMapShapes.landingTextColorLight : BarPageMapShapes.landingColor
    }

    static func vcWidth(for label: String, fitMode: BarFitMode, scale: CGFloat) -> CGFloat {
        // Bold is the wider one; always leaving room for it keeps the bar still when the setting changes.
        let font = vcFont(scale: scale, joinsWhenFull: true)
        let prefix = fitMode >= .cappedFocusedWorkspace ? "" : "VC"
        let standard = (1 ... 5).map { BarDrawing.textSize("\(prefix)\($0)", font: font).width }.max() ?? 0
        return max(standard, BarDrawing.textSize(label, font: font).width)
    }

    static func preferredWidth(for map: BarPageMap, metrics: BarMetrics) -> CGFloat {
        let scale = metrics.scale
        var width = BarPageMapShapes.signWidth * scale + 2 * metrics.pillPad
        if let label = vcLabel(for: map, fitMode: metrics.fitMode) {
            width += vcSpacing(for: metrics.fitMode) * scale
                + vcWidth(for: label, fitMode: metrics.fitMode, scale: scale)
        }
        return ceil(width)
    }

    static func alignedShapeRects(
        for shapes: [BarPageMapShapes.Shape],
        originX: CGFloat,
        originY: CGFloat,
        scale: CGFloat,
        backingScale: CGFloat
    ) -> [CGRect] {
        var rects: [CGRect] = []
        rects.reserveCapacity(shapes.count)
        let baseX = (originX * backingScale).rounded() / backingScale
        let baseY = (originY * backingScale).rounded() / backingScale
        var index = 0
        while index < shapes.count {
            let shape = shapes[index]
            // Align folder tabs as a pair so both tabs keep identical device-pixel widths.
            if index + 1 < shapes.count,
               shape.rect.height == 4,
               shapes[index + 1].rect.height == 4,
               shape.rect.minY == shapes[index + 1].rect.minY
            {
                let right = shapes[index + 1]
                let leftPx = ((baseX + shape.rect.minX * scale) * backingScale).rounded()
                let totalPx = ((right.rect.maxX - shape.rect.minX) * scale * backingScale).rounded()
                let gapPx = ceil(1.5 * scale * backingScale)
                let tabPx = floor((totalPx - gapPx) / 2)
                let tabY = baseY + (shape.rect.minY * scale * backingScale).rounded() / backingScale
                let tabHeight = (shape.rect.height * scale * backingScale).rounded() / backingScale
                rects.append(CGRect(x: leftPx / backingScale, y: tabY, width: tabPx / backingScale, height: tabHeight))
                rects.append(CGRect(
                    x: (leftPx + totalPx - tabPx) / backingScale,
                    y: tabY,
                    width: tabPx / backingScale,
                    height: tabHeight
                ))
                index += 2
                continue
            }
            let rectX = baseX + (shape.rect.origin.x * scale * backingScale).rounded() / backingScale
            let rectY = baseY + (shape.rect.origin.y * scale * backingScale).rounded() / backingScale
            let rectWidth = (shape.rect.width * scale * backingScale).rounded() / backingScale
            let rectHeight = (shape.rect.height * scale * backingScale).rounded() / backingScale
            rects.append(CGRect(x: rectX, y: rectY, width: rectWidth, height: rectHeight))
            index += 1
        }
        return rects
    }

    override func draw(_ dirtyRect: NSRect) {
        let scale = metrics.scale
        if isHovered {
            let path = NSBezierPath(
                roundedRect: bounds,
                xRadius: metrics.pillRadius,
                yRadius: metrics.pillRadius
            )
            palette.text.withAlphaComponent(0.08).setFill()
            path.fill()
        }

        let sidePad = metrics.pillPad
        // Shapes use 32pt bar coordinates; this pill is 28pt tall centered in the bar (y offset -2).
        let yOffset = -2 * scale
        let backingScale = BarDrawing.backingScale(for: self)
        let rects = Self.alignedShapeRects(
            for: shapes.shapes,
            originX: sidePad,
            originY: yOffset,
            scale: scale,
            backingScale: backingScale
        )
        for (shape, rect) in zip(shapes.shapes, rects) {
            BarPageMapShapes.color(for: shape.role, palette: palette).setFill()
            rect.fill(using: .sourceOver)
        }

        if let vcLabel {
            let spacing = Self.vcSpacing(for: metrics.fitMode)
            let textX = sidePad + (shapes.size.width + spacing) * scale
            let textWidth = Self.vcWidth(for: vcLabel, fitMode: metrics.fitMode, scale: scale)
            BarDrawing.drawText(
                vcLabel,
                in: CGRect(x: textX, y: 0, width: textWidth, height: bounds.height),
                font: Self.vcFont(scale: scale, joinsWhenFull: joinsWhenFull),
                color: Self.vcColor(joinsWhenFull: joinsWhenFull, palette: palette)
            )
        }
    }

    override func mouseDown(with _: NSEvent) {
        isPressed = true
    }

    override func mouseUp(with event: NSEvent) {
        defer { isPressed = false }
        guard isPressed else { return }
        let point = convert(event.locationInWindow, from: nil)
        if bounds.contains(point) {
            onMenu(self)
        }
    }

    override func rightMouseDown(with _: NSEvent) {
        onMenu(self)
    }

    override func isAccessibilityElement() -> Bool {
        true
    }

    override func accessibilityRole() -> NSAccessibility.Role? {
        .button
    }

    override func accessibilityLabel() -> String? {
        descriptionText
    }

    override func accessibilityPerformPress() -> Bool {
        onMenu(self)
        return true
    }
}
