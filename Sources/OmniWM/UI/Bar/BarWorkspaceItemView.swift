// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

@MainActor
final class BarWorkspaceItemView: BarPillView, NSViewToolTipOwner {
    struct IconSlot {
        let window: WorkspaceBarWindowItem
        let rect: CGRect
        let isFloating: Bool
    }

    struct Layout {
        let width: CGFloat
        let nameRect: CGRect?
        let nameSeparatorX: CGFloat?
        let tiledSlots: [IconSlot]
        let pageSeparatorXs: [CGFloat]
        let overflowBadge: (text: String, rect: CGRect)?
        let floatingSeparatorX: CGFloat?
        let floatingSymbolRect: CGRect?
        let floatingSlots: [IconSlot]

        var allSlots: [IconSlot] {
            tiledSlots + floatingSlots
        }
    }

    let item: WorkspaceBarItem
    private let showLabels: Bool
    private let metrics: BarMetrics
    private let palette: BarPalette
    private let computed: Layout

    var dragSources: Set<WindowToken> = [] {
        didSet {
            if oldValue != dragSources {
                needsDisplay = true
            }
        }
    }

    var dropHighlights: [WorkspaceBarDropHighlight] = [] {
        didSet {
            if oldValue != dropHighlights {
                needsDisplay = true
            }
        }
    }

    private let onFocusWorkspace: @MainActor (NSView) -> Void
    private let onWorkspaceMenu: @MainActor (NSView) -> Void
    private let onFocusWindow: @MainActor (WindowToken, NSView) -> Void
    private let onWindowList: @MainActor (WindowToken, NSView) -> Void
    private let onWindowMenu: @MainActor (WindowToken, NSView) -> Void
    private let onDrag: @MainActor (BarDragPhase, CGPoint) -> Void

    private var downPoint: CGPoint?
    private var pressedSlot: IconSlot?
    private var isDragging = false
    private var tooltipTags: [(tag: NSView.ToolTipTag, text: String)] = []

    init(
        item: WorkspaceBarItem,
        showLabels: Bool,
        metrics: BarMetrics,
        palette: BarPalette,
        onFocusWorkspace: @escaping @MainActor (NSView) -> Void,
        onWorkspaceMenu: @escaping @MainActor (NSView) -> Void,
        onFocusWindow: @escaping @MainActor (WindowToken, NSView) -> Void,
        onWindowList: @escaping @MainActor (WindowToken, NSView) -> Void,
        onWindowMenu: @escaping @MainActor (WindowToken, NSView) -> Void,
        onDrag: @escaping @MainActor (BarDragPhase, CGPoint) -> Void
    ) {
        self.item = item
        self.showLabels = showLabels
        self.metrics = metrics
        self.palette = palette
        self.onFocusWorkspace = onFocusWorkspace
        self.onWorkspaceMenu = onWorkspaceMenu
        self.onFocusWindow = onFocusWindow
        self.onWindowList = onWindowList
        self.onWindowMenu = onWindowMenu
        self.onDrag = onDrag
        let layout = Self.computeLayout(item: item, showLabels: showLabels, metrics: metrics)
        self.computed = layout
        super.init(frame: CGRect(x: 0, y: 0, width: layout.width, height: metrics.itemHeight))
        installToolTips()
        installAccessibility()
    }

    required init?(coder _: NSCoder) {
        return nil
    }

    static func preferredWidth(
        for item: WorkspaceBarItem,
        showLabels: Bool,
        metrics: BarMetrics
    ) -> CGFloat {
        computeLayout(item: item, showLabels: showLabels, metrics: metrics).width
    }

    private struct FloatingSection {
        let separatorX: CGFloat?
        let symbolRect: CGRect?
        let slots: [IconSlot]

        static let empty = FloatingSection(separatorX: nil, symbolRect: nil, slots: [])
    }

    static func computeLayout(
        item: WorkspaceBarItem,
        showLabels: Bool,
        metrics: BarMetrics
    ) -> Layout {
        var cursorX = metrics.pillEdges
        let isCollapsed = !item.isFocused && metrics.fitMode >= .collapsedUnfocusedWorkspaces
        let nameRect = layoutNameRect(
            for: item,
            showLabels: showLabels,
            isCollapsed: isCollapsed,
            startX: cursorX,
            metrics: metrics
        )
        if let nameRect {
            cursorX += nameRect.width
        }

        if isCollapsed {
            return collapsedLayout(item: item, nameRect: nameRect, startX: cursorX, metrics: metrics)
        }

        let cap = iconCap(for: item, metrics: metrics)
        let effectiveCap = cap ?? item.tiledWindows.count
        let tiledLimit = min(effectiveCap, item.tiledWindows.count)
        var nameSeparatorX: CGFloat?
        if nameRect != nil, tiledLimit > 0 {
            cursorX += metrics.separatorGap
            nameSeparatorX = cursorX
            cursorX += 1 + metrics.separatorGap
        }
        let tiled = layoutTiledSlots(
            windows: item.tiledWindows,
            limit: tiledLimit,
            hasLeadingContent: false,
            startX: cursorX,
            metrics: metrics
        )
        cursorX = tiled.nextX

        let remainingIconBudget = cap.map { max(0, $0 - tiledLimit) } ?? item.floatingWindows.count
        let floatingLimit = min(remainingIconBudget, item.floatingWindows.count)
        let floating = layoutFloatingSection(
            windows: item.floatingWindows,
            limit: floatingLimit,
            hasLeadingContent: nameRect != nil || !tiled.slots.isEmpty,
            cursorX: &cursorX,
            metrics: metrics
        )

        let hiddenByCap = (item.tiledWindows.count - tiledLimit) + (item.floatingWindows.count - floatingLimit)
        var overflowBadge: (String, CGRect)?
        if hiddenByCap > 0 {
            overflowBadge = makeCountBadge(
                text: "+\(hiddenByCap)",
                cursorX: &cursorX,
                addLeadingSpacing: true,
                metrics: metrics
            )
        }

        return Layout(
            width: ceil(cursorX + metrics.pillEdges),
            nameRect: nameRect,
            nameSeparatorX: nameSeparatorX,
            tiledSlots: tiled.slots,
            pageSeparatorXs: tiled.pageSeparatorXs,
            overflowBadge: overflowBadge,
            floatingSeparatorX: floating.separatorX,
            floatingSymbolRect: floating.symbolRect,
            floatingSlots: floating.slots
        )
    }

    private static func layoutNameRect(
        for item: WorkspaceBarItem,
        showLabels: Bool,
        isCollapsed: Bool,
        startX: CGFloat,
        metrics: BarMetrics
    ) -> CGRect? {
        let hasWindows = !item.windows.isEmpty
        guard !hasWindows || showLabels || isCollapsed else { return nil }
        let scale = metrics.scale
        let font = NSFont.systemFont(
            ofSize: 13 * scale,
            weight: item.isFocused ? .semibold : .medium
        )
        var nameWidth = BarDrawing.textSize(item.name, font: font).width
        if item.name.count == 1 {
            nameWidth = max(nameWidth, ((hasWindows ? 16 : 21) * scale).rounded())
        } else if item.name.count == 2 {
            nameWidth = max(nameWidth, ((hasWindows ? 16 : 30) * scale).rounded())
        }
        return CGRect(x: startX, y: 0, width: nameWidth, height: metrics.itemHeight)
    }

    private static func collapsedLayout(
        item: WorkspaceBarItem,
        nameRect: CGRect?,
        startX: CGFloat,
        metrics: BarMetrics
    ) -> Layout {
        var cursorX = startX
        let totalCount = item.windows.reduce(0) { $0 + $1.windowCount }
        var overflowBadge: (String, CGRect)?
        if totalCount > 0 {
            overflowBadge = makeCountBadge(
                text: "\(totalCount)",
                cursorX: &cursorX,
                addLeadingSpacing: nameRect != nil,
                metrics: metrics
            )
        }
        return Layout(
            width: ceil(cursorX + metrics.pillEdges),
            nameRect: nameRect,
            nameSeparatorX: nil,
            tiledSlots: [],
            pageSeparatorXs: [],
            overflowBadge: overflowBadge,
            floatingSeparatorX: nil,
            floatingSymbolRect: nil,
            floatingSlots: []
        )
    }

    private static func iconCap(for item: WorkspaceBarItem, metrics: BarMetrics) -> Int? {
        if !item.isFocused && metrics.fitMode == .cappedUnfocusedWorkspaces {
            return 3
        }
        guard item.isFocused else { return nil }
        switch metrics.fitMode {
        case .cappedFocusedWorkspace: return 6
        case .barestFocusedWorkspace: return 2
        default: return nil
        }
    }

    private struct TiledSlots {
        let slots: [IconSlot]
        let pageSeparatorXs: [CGFloat]
        let nextX: CGFloat
    }

    private static func layoutTiledSlots(
        windows: [WorkspaceBarWindowItem],
        limit: Int,
        hasLeadingContent: Bool,
        startX: CGFloat,
        metrics: BarMetrics
    ) -> TiledSlots {
        let scale = metrics.scale
        let slotSize = metrics.iconSlot
        let slotY = ((metrics.itemHeight - slotSize) / 2).rounded()
        let sameColumnGap = (1 * scale).rounded()
        let pageGap = 3.5 * scale
        let pageLineWidth = 1.5 * scale
        // The icons kept are the ones around the focused window.
        let focused = windows.firstIndex(where: \.isFocused) ?? 0
        let first = max(0, min(focused - limit / 2, windows.count - limit))
        var cursorX = startX
        var slots: [IconSlot] = []
        var pageSeparatorXs: [CGFloat] = []
        for index in first ..< first + limit {
            if index > first {
                let previous = windows[index - 1]
                let current = windows[index]
                if let prevCol = previous.column, let currCol = current.column, prevCol.index == currCol.index {
                    cursorX += sameColumnGap
                } else if let prevPage = previous.column?.page, let currPage = current.column?.page,
                          prevPage != currPage
                {
                    cursorX += pageGap
                    pageSeparatorXs.append(cursorX)
                    cursorX += pageLineWidth + pageGap
                } else {
                    cursorX += metrics.innerSpacing
                }
            } else if hasLeadingContent {
                cursorX += metrics.innerSpacing
            }
            let rect = CGRect(x: cursorX, y: slotY, width: slotSize, height: slotSize)
            slots.append(IconSlot(window: windows[index], rect: rect, isFloating: false))
            cursorX += slotSize
        }
        return TiledSlots(slots: slots, pageSeparatorXs: pageSeparatorXs, nextX: cursorX)
    }

    private static func layoutFloatingSection(
        windows: [WorkspaceBarWindowItem],
        limit: Int,
        hasLeadingContent: Bool,
        cursorX: inout CGFloat,
        metrics: BarMetrics
    ) -> FloatingSection {
        guard limit > 0 else { return .empty }
        var separatorX: CGFloat?
        if hasLeadingContent {
            cursorX += metrics.separatorGap
            separatorX = cursorX
            cursorX += 1 + metrics.separatorGap
        }
        let symbolWidth = (13 * metrics.scale).rounded()
        let symbolRect = CGRect(x: cursorX, y: 0, width: symbolWidth, height: metrics.itemHeight)
        cursorX += symbolWidth

        let slotSize = metrics.iconSlot
        let slotY = ((metrics.itemHeight - slotSize) / 2).rounded()
        var slots: [IconSlot] = []
        for index in 0 ..< limit {
            cursorX += metrics.innerSpacing
            let rect = CGRect(x: cursorX, y: slotY, width: slotSize, height: slotSize)
            slots.append(IconSlot(window: windows[index], rect: rect, isFloating: true))
            cursorX += slotSize
        }
        return FloatingSection(separatorX: separatorX, symbolRect: symbolRect, slots: slots)
    }

    private static func makeCountBadge(
        text: String,
        cursorX: inout CGFloat,
        addLeadingSpacing: Bool,
        metrics: BarMetrics
    ) -> (text: String, rect: CGRect) {
        if addLeadingSpacing {
            cursorX += metrics.innerSpacing
        }
        let size = BarDrawing.countBadgeSize(text, scale: metrics.scale)
        let rect = CGRect(
            x: cursorX,
            y: ((metrics.itemHeight - size.height) / 2).rounded(),
            width: size.width,
            height: size.height
        )
        cursorX += size.width
        return (text, rect)
    }

    func tiledIconFrames() -> [(token: WindowToken, frame: CGRect)] {
        computed.tiledSlots.map { (token: $0.window.id, frame: $0.rect) }
    }

    override func draw(_ dirtyRect: NSRect) {
        let scale = metrics.scale
        drawPillChrome()

        if let nameRect = computed.nameRect {
            let font = NSFont.systemFont(
                ofSize: 13 * scale,
                weight: item.isFocused ? .semibold : .medium
            )
            BarDrawing.drawText(item.name, in: nameRect, font: font, color: palette.text)
        }

        for slot in computed.tiledSlots {
            drawIconSlot(slot)
        }

        drawPageDividers()
        drawFloatingDivider()

        for slot in computed.floatingSlots {
            drawIconSlot(slot)
        }

        if let badge = computed.overflowBadge {
            BarDrawing.drawCountBadge(badge.text, in: badge.rect, scale: scale, palette: palette)
        }

        drawGapHighlights()
    }

    private func drawPillChrome() {
        let scale = metrics.scale
        let pillPath = NSBezierPath(
            roundedRect: bounds,
            xRadius: metrics.pillRadius,
            yRadius: metrics.pillRadius
        )
        if isHovered {
            palette.text.withAlphaComponent(0.08).setFill()
            pillPath.fill()
        }

        if dropHighlights.contains(.workspace(item.id)) {
            let strokePath = NSBezierPath(
                roundedRect: bounds.insetBy(dx: 0.75 * scale, dy: 0.75 * scale),
                xRadius: metrics.pillRadius,
                yRadius: metrics.pillRadius
            )
            palette.accent.setStroke()
            strokePath.lineWidth = 1.5 * scale
            strokePath.stroke()
        }

        if item.isFocused {
            let underlineWidth = (bounds.width * 0.8).rounded()
            let underlineRect = CGRect(
                x: ((bounds.width - underlineWidth) / 2).rounded(),
                y: 0,
                width: underlineWidth,
                height: (2 * scale).rounded()
            )
            palette.accent.setFill()
            underlineRect.fill()
        }
    }

    static func pageDividerRect(
        at sepX: CGFloat,
        barHeight: CGFloat,
        scale: CGFloat,
        backingScale: CGFloat
    ) -> CGRect {
        let lineWidth = ceil(1.5 * scale * backingScale) / backingScale
        let lineHeight = (9 * scale * backingScale).rounded() / backingScale
        let x = (sepX * backingScale).rounded() / backingScale
        let y = (((barHeight - lineHeight) / 2) * backingScale).rounded() / backingScale
        return CGRect(x: x, y: y, width: lineWidth, height: lineHeight)
    }

    private func drawPageDividers() {
        guard !computed.pageSeparatorXs.isEmpty else { return }
        let backingScale = BarDrawing.backingScale(for: self)
        palette.text.withAlphaComponent(item.isFocused ? 0.6 : 0.35).setFill()
        for sepX in computed.pageSeparatorXs {
            Self.pageDividerRect(
                at: sepX,
                barHeight: bounds.height,
                scale: metrics.scale,
                backingScale: backingScale
            ).fill()
        }
    }

    private func drawFloatingDivider() {
        let scale = metrics.scale
        for sepX in [computed.nameSeparatorX, computed.floatingSeparatorX].compactMap(\.self) {
            let sepHeight = (18 * scale).rounded()
            let sepRect = CGRect(
                x: sepX.rounded(),
                y: ((bounds.height - sepHeight) / 2).rounded(),
                width: 1,
                height: sepHeight
            )
            palette.text.withAlphaComponent(0.2).setFill()
            sepRect.fill()
        }

        if let symbolRect = computed.floatingSymbolRect,
           let icon = BarDrawing.symbol(
               "rectangle.on.rectangle",
               pointSize: 10.5 * scale,
               weight: .medium,
               color: palette.text.withAlphaComponent(0.6)
           )
        {
            let size = icon.size
            let rect = CGRect(
                x: symbolRect.minX + ((symbolRect.width - size.width) / 2).rounded(),
                y: ((bounds.height - size.height) / 2).rounded(),
                width: size.width,
                height: size.height
            )
            BarDrawing.drawSharpImage(icon, in: rect, of: self)
        }
    }

    private func drawGapHighlights() {
        for highlight in dropHighlights {
            if case let .gap(workspaceId, beforeIcon) = highlight, workspaceId == item.id {
                drawGapHighlight(beforeIcon: beforeIcon)
            }
        }
    }

    private func drawIconSlot(_ slot: IconSlot) {
        let scale = metrics.scale
        let window = slot.window
        let isDragSource = dragSources.contains(window.id)
        let isDropTarget = dropHighlights.contains(.icon(item.id, window.id))

        let iconSide = window.isFocused ? (metrics.iconSize * 1.1).rounded() : metrics.iconSize
        let iconRect = CGRect(
            x: (slot.rect.midX - iconSide / 2).rounded(),
            y: (slot.rect.midY - iconSide / 2).rounded(),
            width: iconSide,
            height: iconSide
        )

        let alpha = iconAlpha(for: window, isDragSource: isDragSource)
        let icon = window.icon ?? BarDrawing.symbol("app.dashed", pointSize: 14 * scale, color: palette.text)
        if let icon {
            drawSlotIcon(icon, in: iconRect, for: window, isDragSource: isDragSource, alpha: alpha)
        }

        drawSlotOverlays(in: slot.rect, for: window, isHighlighted: isDragSource || isDropTarget)
    }

    private var activePage: Int? {
        guard item.isFocused else { return nil }
        return item.activePage ?? item.tiledWindows.first(where: \.isFocused)?.column?.page
    }

    func iconAlpha(for window: WorkspaceBarWindowItem, isDragSource: Bool = false) -> CGFloat {
        if isDragSource {
            return 0.35
        } else if window.isAppHidden {
            return 0.9
        } else if window.isFocused {
            return 1
        } else if item.isFocused {
            if let page = window.column?.page, let activePage {
                if page == activePage {
                    return palette.isLightBar ? 0.9 : 0.75
                }
                return palette.isLightBar ? 0.65 : 0.45
            }
            return palette.isLightBar ? 0.75 : 0.4
        } else {
            return palette.isLightBar ? 0.8 : 0.5
        }
    }

    private func drawSlotIcon(
        _ icon: NSImage,
        in iconRect: CGRect,
        for window: WorkspaceBarWindowItem,
        isDragSource: Bool,
        alpha: CGFloat
    ) {
        let scale = metrics.scale
        NSGraphicsContext.saveGraphicsState()
        if window.isFocused && !isDragSource {
            let shadow = NSShadow()
            shadow.shadowColor = palette.accent.withAlphaComponent(0.5)
            shadow.shadowBlurRadius = 4 * scale
            shadow.shadowOffset = .zero
            shadow.set()
        }
        if window.isAppHidden && !isDragSource, let cgContext = NSGraphicsContext.current?.cgContext {
            let aligned = backingAlignedRect(iconRect, options: .alignAllEdgesNearest)
            cgContext.beginTransparencyLayer(in: aligned, auxiliaryInfo: nil)
            BarDrawing.drawSharpImage(icon, in: aligned, of: self, fraction: alpha)
            cgContext.setBlendMode(.sourceAtop)
            cgContext.setFillColor(NSColor.systemRed.withAlphaComponent(0.32).cgColor)
            cgContext.fill(aligned)
            cgContext.endTransparencyLayer()
        } else {
            BarDrawing.drawSharpImage(icon, in: iconRect, of: self, fraction: alpha)
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawSlotOverlays(
        in slotRect: CGRect,
        for window: WorkspaceBarWindowItem,
        isHighlighted: Bool
    ) {
        let scale = metrics.scale
        if isHighlighted {
            let borderPath = NSBezierPath(
                roundedRect: slotRect.insetBy(dx: 0.75 * scale, dy: 0.75 * scale),
                xRadius: (4 * scale).rounded(),
                yRadius: (4 * scale).rounded()
            )
            palette.accent.setStroke()
            borderPath.lineWidth = 1.5 * scale
            borderPath.stroke()
        }

        if window.isAppHidden {
            drawHiddenBadge(in: slotRect, allHidden: true)
        } else if window.hiddenWindowCount > 0 {
            drawHiddenBadge(in: slotRect, allHidden: false)
        }

        if window.windowCount > 1 {
            let text = "\(window.windowCount)"
            let badgeSize = BarDrawing.countBadgeSize(text, scale: scale)
            let badgeX = min(bounds.maxX - badgeSize.width, slotRect.maxX - badgeSize.width + 2 * scale)
            let badgeY = min(bounds.maxY - badgeSize.height, slotRect.maxY - badgeSize.height + 2 * scale)
            let badgeRect = CGRect(
                x: max(0, badgeX.rounded()),
                y: max(0, badgeY.rounded()),
                width: badgeSize.width,
                height: badgeSize.height
            )
            BarDrawing.drawCountBadge(text, in: badgeRect, scale: scale, palette: palette)
        }
    }

    private func drawHiddenBadge(in slotRect: CGRect, allHidden: Bool) {
        let scale = metrics.scale
        let diameter = (9 * scale).rounded()
        let badgeRect = CGRect(
            x: min(bounds.maxX - diameter, (slotRect.maxX - diameter).rounded()),
            y: max(0, slotRect.minY.rounded()),
            width: diameter,
            height: diameter
        )
        let circle = NSBezierPath(ovalIn: badgeRect)
        (allHidden ? NSColor.systemRed : NSColor.black.withAlphaComponent(0.75)).setFill()
        circle.fill()

        let symbolName = allHidden ? "eye.slash.fill" : "eye.slash"
        let symbolColor: NSColor = allHidden ? .white : palette.text
        if let eye = BarDrawing.symbol(symbolName, pointSize: 5.5 * scale, weight: .semibold, color: symbolColor) {
            let side = (6 * scale).rounded()
            let rect = CGRect(
                x: (badgeRect.midX - side / 2).rounded(),
                y: (badgeRect.midY - side / 2).rounded(),
                width: side,
                height: side
            )
            BarDrawing.drawSharpImage(eye, in: rect, of: self)
        }
    }

    private func drawGapHighlight(beforeIcon index: Int) {
        let scale = metrics.scale
        let lineWidth = (2 * scale).rounded()
        let lineHeight = (20 * scale).rounded()
        let x: CGFloat
        if computed.tiledSlots.indices.contains(index) {
            if index > 0 {
                let prevMaxX = computed.tiledSlots[index - 1].rect.maxX
                let currMinX = computed.tiledSlots[index].rect.minX
                x = (prevMaxX + currMinX) / 2 - lineWidth / 2
            } else {
                x = computed.tiledSlots[index].rect.minX - lineWidth / 2
            }
        } else if let last = computed.tiledSlots.last {
            x = last.rect.maxX - lineWidth / 2
        } else {
            x = bounds.midX - lineWidth / 2
        }
        let clampedX = min(max(0, x.rounded()), max(0, bounds.width - lineWidth))
        let rect = CGRect(
            x: clampedX,
            y: ((bounds.height - lineHeight) / 2).rounded(),
            width: lineWidth,
            height: lineHeight
        )
        palette.accent.setFill()
        rect.fill()
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        downPoint = point
        pressedSlot = iconSlot(at: point)
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let downPoint, let pressedSlot else { return }
        let point = convert(event.locationInWindow, from: nil)
        let screenPoint = screenLocation(for: event)
        if !isDragging {
            let distance = hypot(point.x - downPoint.x, point.y - downPoint.y)
            guard distance > 4 else { return }
            isDragging = true
            onDrag(.began(item.id, pressedSlot.window.id), screenPoint)
        } else {
            onDrag(.moved, screenPoint)
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            downPoint = nil
            pressedSlot = nil
            isDragging = false
        }
        if isDragging {
            onDrag(.ended, screenLocation(for: event))
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        if let pressedSlot, pressedSlot.rect.contains(point) {
            if pressedSlot.window.windowCount > 1 {
                onWindowList(pressedSlot.window.id, self)
            } else {
                onFocusWindow(pressedSlot.window.id, self)
            }
        } else if pressedSlot == nil {
            onFocusWorkspace(self)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let slot = iconSlot(at: point) {
            onWindowMenu(slot.window.id, self)
        } else {
            onWorkspaceMenu(self)
        }
    }

    private func iconSlot(at point: CGPoint) -> IconSlot? {
        computed.allSlots.first { $0.rect.contains(point) }
    }

    private func screenLocation(for event: NSEvent) -> CGPoint {
        window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
    }

    private func installToolTips() {
        removeAllToolTips()
        tooltipTags.removeAll(keepingCapacity: true)
        for slot in computed.allSlots {
            let tag = addToolTip(slot.rect, owner: self, userData: nil)
            tooltipTags.append((tag, Self.iconTooltip(for: slot.window, isFloating: slot.isFloating)))
        }
        let pillTag = addToolTip(bounds, owner: self, userData: nil)
        tooltipTags.append((pillTag, "Focus workspace \(item.name)"))
    }

    func view(
        _: NSView,
        stringForToolTip tag: NSView.ToolTipTag,
        point _: NSPoint,
        userData _: UnsafeMutableRawPointer?
    ) -> String {
        tooltipTags.first(where: { $0.tag == tag })?.text ?? "Focus workspace \(item.name)"
    }

    static func iconTooltip(for window: WorkspaceBarWindowItem, isFloating: Bool) -> String {
        let kind = isFloating ? "floating window" : "window"
        if window.windowCount > 1 {
            return "\(window.appName), \(window.windowCount) \(kind)s"
        }
        return "\(window.appName) \(kind)"
    }

    override func isAccessibilityElement() -> Bool {
        false
    }

    private func installAccessibility() {
        addSubview(BarAccessibilityButton(frame: bounds, label: "Focus workspace \(item.name)") { [weak self] in
            guard let self else { return }
            onFocusWorkspace(self)
        })
        for slot in computed.allSlots {
            let token = slot.window.id
            let isMulti = slot.window.windowCount > 1
            let label = Self.iconTooltip(for: slot.window, isFloating: slot.isFloating)
            addSubview(BarAccessibilityButton(frame: slot.rect, label: label) { [weak self] in
                guard let self else { return }
                if isMulti {
                    onWindowList(token, self)
                } else {
                    onFocusWindow(token, self)
                }
            })
        }
    }
}
