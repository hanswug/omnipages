// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

struct BarDropTarget {
    let id: UUID
    let frame: CGRect
    let icons: [(token: WindowToken, frame: CGRect)]
}

@MainActor
final class BarContentView: NSView {
    weak var delegate: BarContentViewDelegate?

    var maximumWidth: CGFloat = .greatestFiniteMagnitude {
        didSet {
            guard maximumWidth != oldValue else { return }
            rebuildAndLayout()
        }
    }

    private(set) var preferredWidth: CGFloat = 0

    var dragSources: Set<WindowToken> = [] {
        didSet {
            guard dragSources != oldValue else { return }
            for view in workspaceViews {
                view.dragSources = dragSources
            }
        }
    }

    var dropHighlights: [WorkspaceBarDropHighlight] = [] {
        didSet {
            guard dropHighlights != oldValue else { return }
            for view in workspaceViews {
                view.dropHighlights = dropHighlights
            }
        }
    }

    private(set) var content: BarContent?
    // A rebuild would take away the view that is being dragged from.
    private var isDragging = false
    private var waiting: BarContent?
    private var orderedItems: [(view: NSView, naturalWidth: CGFloat)] = []
    private var workspaceViews: [BarWorkspaceItemView] = []
    private var activeMetrics = BarMetrics(barHeight: 32, fitMode: .natural)

    override var isOpaque: Bool {
        false
    }

    func update(_ next: BarContent) {
        guard !isDragging else {
            waiting = next
            return
        }
        guard next != content else { return }
        content = next
        rebuildAndLayout()
    }

    private func dragged(_ phase: BarDragPhase, at location: CGPoint) {
        if case .began = phase { isDragging = true }
        delegate?.barView(self, drag: phase, at: location)
        guard phase == .ended else { return }
        isDragging = false
        if let waiting {
            self.waiting = nil
            update(waiting)
        }
    }

    func dropWorkspaces() -> [BarDropTarget] {
        workspaceViews.compactMap { view in
            guard !view.isHidden else { return nil }
            let icons = view.tiledIconFrames().map { entry in
                (token: entry.token, frame: convert(entry.frame, from: view))
            }
            return BarDropTarget(id: view.item.id, frame: view.frame, icons: icons)
        }
    }

    override func layout() {
        super.layout()
        positionItems()
    }

    private func rebuildAndLayout() {
        guard let content else {
            clearSubviews()
            preferredWidth = 0
            return
        }

        let decision = BarFitDecision.choose(maximumWidth: maximumWidth) { mode in
            Self.measureContentWidth(content, fitMode: mode)
        }
        preferredWidth = decision.preferredWidth
        let metrics = BarMetrics(barHeight: content.snapshot.barHeight, fitMode: decision.mode)
        activeMetrics = metrics
        let palette = BarPalette.make(textColor: content.textColor, accentColor: content.accentColor)

        clearSubviews()

        var built: [NSView] = []
        built.append(contentsOf: buildAppMenuViews(from: content, metrics: metrics, palette: palette))
        built.append(buildBrandMarkView(from: content, metrics: metrics, palette: palette))

        let workspaces = buildWorkspaceViews(from: content, metrics: metrics, palette: palette)
        built.append(contentsOf: workspaces)
        built.append(contentsOf: buildScratchpadViews(from: content, metrics: metrics, palette: palette))

        if let paddingView = buildPaddingView(from: content, metrics: metrics, palette: palette) {
            built.append(paddingView)
        }
        if let pageMapView = buildPageMapView(from: content, metrics: metrics, palette: palette) {
            built.append(pageMapView)
        }

        orderedItems = built.map { ($0, $0.frame.width) }
        workspaceViews = workspaces
        for view in built {
            addSubview(view)
        }
        positionItems()
    }

    // (a) Apple and App menu buttons when macOS menu bar is hidden.
    private func buildAppMenuViews(
        from content: BarContent,
        metrics: BarMetrics,
        palette: BarPalette
    ) -> [NSView] {
        guard let app = content.appMenu else { return [] }
        let appleIcon = BarDrawing.symbol("apple.logo", pointSize: 14 * metrics.scale, color: palette.text)
        let appleButton = BarIconButtonView(
            image: appleIcon,
            label: "Apple Menu",
            tooltip: "Apple Menu",
            metrics: metrics,
            palette: palette
        ) { [weak self] anchor in
            guard let self else { return }
            self.delegate?.barView(self, perform: .showAppleMenu, from: anchor)
        }

        let appIcon = app.icon
            ?? BarDrawing.symbol("app.dashed", pointSize: 14 * metrics.scale, color: palette.text)
        let appButton = BarIconButtonView(
            image: appIcon,
            label: app.name,
            tooltip: app.name,
            metrics: metrics,
            palette: palette
        ) { [weak self] anchor in
            guard let self else { return }
            self.delegate?.barView(self, perform: .showAppMenu, from: anchor)
        }
        return [appleButton, appButton]
    }

    // (b) OmniPages brand mark.
    private func buildBrandMarkView(
        from content: BarContent,
        metrics: BarMetrics,
        palette: BarPalette
    ) -> NSView {
        BarBrandMarkView(
            secureInputActive: content.snapshot.secureInputActive,
            metrics: metrics,
            palette: palette
        ) { [weak self] anchor in
            guard let self else { return }
            self.delegate?.barView(self, showMenuFor: .mark, from: anchor)
        }
    }

    // (c) Workspaces.
    private func buildWorkspaceViews(
        from content: BarContent,
        metrics: BarMetrics,
        palette: BarPalette
    ) -> [BarWorkspaceItemView] {
        content.snapshot.items.map { item in
            buildWorkspaceView(
                for: item,
                showLabels: content.snapshot.showLabels,
                metrics: metrics,
                palette: palette
            )
        }
    }

    private func buildWorkspaceView(
        for item: WorkspaceBarItem,
        showLabels: Bool,
        metrics: BarMetrics,
        palette: BarPalette
    ) -> BarWorkspaceItemView {
        let workspaceView = BarWorkspaceItemView(
            item: item,
            showLabels: showLabels,
            metrics: metrics,
            palette: palette,
            onFocusWorkspace: { [weak self] anchor in
                guard let self else { return }
                self.delegate?.barView(self, perform: .focusWorkspace(item.id), from: anchor)
            },
            onWorkspaceMenu: { [weak self] anchor in
                guard let self else { return }
                self.delegate?.barView(self, showMenuFor: .workspace(item.id), from: anchor)
            },
            onFocusWindow: { [weak self] token, anchor in
                guard let self else { return }
                self.delegate?.barView(self, perform: .focusWindow(token), from: anchor)
            },
            onWindowList: { [weak self] token, anchor in
                guard let self else { return }
                self.delegate?.barView(self, showMenuFor: .windowList(item.id, token), from: anchor)
            },
            onWindowMenu: { [weak self] token, anchor in
                guard let self else { return }
                self.delegate?.barView(self, showMenuFor: .window(item.id, token), from: anchor)
            },
            onDrag: { [weak self] phase, screenPoint in
                guard let self else { return }
                self.dragged(phase, at: screenPoint)
            }
        )
        workspaceView.dragSources = dragSources
        workspaceView.dropHighlights = dropHighlights
        return workspaceView
    }

    // (d) Scratchpads.
    private func buildScratchpadViews(
        from content: BarContent,
        metrics: BarMetrics,
        palette: BarPalette
    ) -> [NSView] {
        content.snapshot.scratchpads.map { scratchpad in
            BarScratchpadView(
                item: scratchpad,
                metrics: metrics,
                palette: palette,
                onClick: { [weak self] anchor in
                    guard let self else { return }
                    self.delegate?.barView(self, perform: .toggleScratchpad(scratchpad.index), from: anchor)
                },
                onRightClick: { [weak self] anchor in
                    guard let self else { return }
                    self.delegate?.barView(self, showMenuFor: .scratchpad(scratchpad.index), from: anchor)
                }
            )
        }
    }

    // (e) Padding.
    private func buildPaddingView(
        from content: BarContent,
        metrics: BarMetrics,
        palette: BarPalette
    ) -> NSView? {
        guard let status = content.status else { return nil }
        return BarPaddingView(
            paddingName: status.padding,
            metrics: metrics,
            palette: palette,
            onClick: { [weak self] anchor in
                guard let self else { return }
                self.delegate?.barView(self, perform: .cyclePadding, from: anchor)
            },
            onRightClick: { [weak self] anchor in
                guard let self else { return }
                self.delegate?.barView(self, showMenuFor: .padding, from: anchor)
            }
        )
    }

    // (f) Page map.
    private func buildPageMapView(
        from content: BarContent,
        metrics: BarMetrics,
        palette: BarPalette
    ) -> NSView? {
        guard let map = content.map else { return nil }
        return BarPageMapView(
            map: map,
            status: content.status,
            metrics: metrics,
            palette: palette
        ) { [weak self] anchor in
            guard let self else { return }
            self.delegate?.barView(self, showMenuFor: .pageMap, from: anchor)
        }
    }

    private func positionItems() {
        let metrics = activeMetrics
        let height = bounds.height > 0 ? bounds.height : metrics.barHeight
        let itemHeight = min(metrics.itemHeight, height)
        let y = max(0, ((height - itemHeight) / 2).rounded())
        let limitWidth = bounds.width > 0 ? bounds.width : preferredWidth
        let maxRight = max(0, limitWidth - metrics.trailingPadding)

        var x = metrics.leadingPadding
        for (index, entry) in orderedItems.enumerated() {
            let view = entry.view
            if index > 0 {
                x += Self.spacing(Self.section(of: orderedItems[index - 1].view), Self.section(of: view), metrics)
            }
            if x >= maxRight {
                view.isHidden = true
                view.frame = CGRect(x: maxRight, y: y, width: 0, height: itemHeight)
                continue
            }
            let clampedWidth = min(entry.naturalWidth, maxRight - x)
            view.isHidden = false
            view.frame = CGRect(x: x.rounded(), y: y, width: floor(clampedWidth), height: itemHeight)
            x += entry.naturalWidth
        }
    }

    private func clearSubviews() {
        for entry in orderedItems {
            entry.view.removeFromSuperview()
        }
        orderedItems.removeAll(keepingCapacity: true)
        workspaceViews.removeAll(keepingCapacity: true)
    }

    static func measureContentWidth(_ content: BarContent, fitMode: BarFitMode) -> CGFloat {
        let metrics = BarMetrics(barHeight: content.snapshot.barHeight, fitMode: fitMode)
        var widths: [(section: Section, width: CGFloat)] = []

        if content.appMenu != nil {
            widths.append((.appMenu, metrics.itemHeight))
            widths.append((.appMenu, metrics.itemHeight))
        }
        widths.append((.mark, metrics.itemHeight))

        for item in content.snapshot.items {
            widths.append((.workspaces, BarWorkspaceItemView.preferredWidth(
                for: item,
                showLabels: content.snapshot.showLabels,
                metrics: metrics
            )))
        }

        for scratchpad in content.snapshot.scratchpads {
            widths.append((.scratchpads, BarScratchpadView.preferredWidth(for: scratchpad, metrics: metrics)))
        }

        if let status = content.status {
            widths.append((.padding, BarPaddingView.preferredWidth(paddingName: status.padding, metrics: metrics)))
        }

        if let map = content.map {
            let shapes = BarPageMapShapes.make(map)
            widths.append((.pageMap, BarPageMapView.preferredWidth(for: shapes, metrics: metrics)))
        }

        guard !widths.isEmpty else { return 0 }
        var total = metrics.leadingPadding + metrics.trailingPadding
        for (index, entry) in widths.enumerated() {
            if index > 0 { total += spacing(widths[index - 1].section, entry.section, metrics) }
            total += entry.width
        }
        return ceil(total)
    }

    // Items of one kind sit close; between kinds there is air.
    private enum Section {
        case appMenu, mark, workspaces, scratchpads, padding, pageMap
    }

    private static func section(of view: NSView) -> Section {
        switch view {
        case is BarIconButtonView: .appMenu
        case is BarBrandMarkView: .mark
        case is BarWorkspaceItemView: .workspaces
        case is BarScratchpadView: .scratchpads
        case is BarPaddingView: .padding
        default: .pageMap
        }
    }

    private static func spacing(_ first: Section, _ second: Section, _ metrics: BarMetrics) -> CGFloat {
        first == second ? metrics.itemSpacing : metrics.sectionSpacing
    }
}
