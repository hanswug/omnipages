// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

@MainActor protocol PaletteViewDelegate: AnyObject {
    func paletteView(_ view: PaletteView, didType query: String)
    func paletteView(_ view: PaletteView, run id: String)
    func paletteViewCancel(_ view: PaletteView)
    func paletteView(_ view: PaletteView, togglePin id: String)
    func paletteView(_ view: PaletteView, menuFor id: String) -> NSMenu?
}

@MainActor final class PaletteView: NSView {
    weak var delegate: PaletteViewDelegate?
    let searchField: NSTextField
    let tableView: NSTableView
    private(set) var entries: [PaletteEntry] = []

    var selectedID: String? {
        let row = tableView.selectedRow
        guard row >= 0, row < entries.count, let item = entries[row].row, item.isEnabled else {
            return nil
        }
        return item.id
    }

    var query: String {
        get { searchField.stringValue }
        set {
            guard searchField.stringValue != newValue else { return }
            isUpdatingQuery = true
            searchField.stringValue = newValue
            isUpdatingQuery = false
        }
    }

    var announce: (String) -> Void = { message in
        guard let app = NSApp else { return }
        NSAccessibility.post(
            element: app,
            notification: .announcementRequested,
            userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue]
        )
    }

    // The mouse only takes the selection once it has left this point.
    var pointerLocation: () -> CGPoint = { NSEvent.mouseLocation }

    private let backgroundView = NSVisualEffectView()
    private let scrollView = NSScrollView()
    private let emptyLabel = NSTextField(labelWithString: "No commands found")
    private let contextMenu = NSMenu()
    private var isUpdatingQuery = false
    private var ignoredPointerLocation: CGPoint?

    override init(frame frameRect: NSRect) {
        searchField = NSTextField()
        tableView = NSTableView()
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder _: NSCoder) {
        return nil
    }

    func show(_ entries: [PaletteEntry], selecting id: String?) {
        let previousSelectedID = selectedID
        self.entries = entries
        emptyLabel.isHidden = !entries.isEmpty
        tableView.reloadData()
        // At the first opening nothing has a size yet, and scrolling would land a row too far down.
        layoutSubtreeIfNeeded()
        ignoredPointerLocation = pointerLocation()

        let targetRow: Int? = if let id {
            entries.firstIndex { entry in
                guard let row = entry.row else { return false }
                return row.id == id && row.isEnabled
            } ?? firstSelectableRow()
        } else {
            firstSelectableRow()
        }

        if let targetRow, let item = entries[targetRow].row {
            tableView.selectRowIndexes(IndexSet(integer: targetRow), byExtendingSelection: false)
            if id == nil {
                scrollToTop()
            } else {
                scrollRowIntoView(targetRow)
            }
            if item.id != previousSelectedID {
                announce(Self.accessibilityText(for: item))
            }
        } else {
            tableView.deselectAll(nil)
            scrollToTop()
        }
    }

    func moveSelection(by step: Int) {
        guard step != 0 else { return }
        let selectable = selectableRowIndices()
        guard !selectable.isEmpty else { return }
        ignoredPointerLocation = pointerLocation()

        let currentRow = tableView.selectedRow
        let targetRow: Int
        if let position = selectable.firstIndex(of: currentRow) {
            let count = selectable.count
            let nextPosition = ((position + step) % count + count) % count
            targetRow = selectable[nextPosition]
        } else {
            targetRow = step > 0 ? selectable[0] : selectable[selectable.count - 1]
        }

        guard targetRow != currentRow, let item = entries[targetRow].row else { return }
        tableView.selectRowIndexes(IndexSet(integer: targetRow), byExtendingSelection: false)
        scrollRowIntoView(targetRow)
        announce(Self.accessibilityText(for: item))
    }

    func movePage(by direction: Int) {
        guard direction != 0 else { return }
        let selectable = selectableRowIndices()
        guard !selectable.isEmpty else { return }
        ignoredPointerLocation = pointerLocation()

        let pageHeight: CGFloat
        if tableView.visibleRect.height > 0 {
            pageHeight = tableView.visibleRect.height
        } else if scrollView.contentView.bounds.height > 0 {
            pageHeight = scrollView.contentView.bounds.height
        } else {
            pageHeight = bounds.height
        }
        let stride = max(1, tableView.rowHeight + tableView.intercellSpacing.height)
        let pageSize = max(1, Int(floor(pageHeight / stride)))

        let currentRow = tableView.selectedRow
        let targetRow: Int
        if let position = selectable.firstIndex(of: currentRow) {
            let nextPosition = min(max(0, position + direction * pageSize), selectable.count - 1)
            targetRow = selectable[nextPosition]
        } else {
            targetRow = direction > 0 ? selectable[0] : selectable[selectable.count - 1]
        }

        guard targetRow != currentRow, let item = entries[targetRow].row else { return }
        tableView.selectRowIndexes(IndexSet(integer: targetRow), byExtendingSelection: false)
        scrollRowIntoView(targetRow)
        announce(Self.accessibilityText(for: item))
    }

    func runSelected() {
        guard let id = selectedID else { return }
        delegate?.paletteView(self, run: id)
    }

    func focusSearchField() {
        window?.makeFirstResponder(searchField)
    }

    static func accessibilityText(for row: PaletteRow) -> String {
        var parts = [row.title]
        if let state = row.state, !state.isEmpty {
            parts.append(state)
        }
        if let shortcut = row.shortcut, !shortcut.isEmpty {
            parts.append(shortcut)
        }
        if row.isPinned {
            parts.append("pinned")
        }
        if !row.isEnabled {
            parts.append("not available in this layout")
        }
        return parts.joined(separator: ", ")
    }

    override func mouseMoved(with event: NSEvent) {
        let current = pointerLocation()
        if let ignored = ignoredPointerLocation, current == ignored {
            return
        }
        ignoredPointerLocation = nil

        let pointInTable = tableView.convert(event.locationInWindow, from: nil)
        guard tableView.visibleRect.contains(pointInTable) else { return }
        let row = tableView.row(at: pointInTable)
        guard isSelectableRow(row), row != tableView.selectedRow else { return }
        tableView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "d" {
            if let id = selectedID {
                delegate?.paletteView(self, togglePin: id)
            }
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    private func setupViews() {
        backgroundView.translatesAutoresizingMaskIntoConstraints = false
        backgroundView.material = .popover
        backgroundView.blendingMode = .behindWindow
        backgroundView.state = .active
        addSubview(backgroundView)

        let searchIcon = NSImageView()
        searchIcon.translatesAutoresizingMaskIntoConstraints = false
        searchIcon.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 16, weight: .medium))
        searchIcon.contentTintColor = .secondaryLabelColor
        searchIcon.setAccessibilityElement(false)
        backgroundView.addSubview(searchIcon)

        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.isBordered = false
        searchField.isBezeled = false
        searchField.drawsBackground = false
        searchField.focusRingType = .none
        searchField.font = .systemFont(ofSize: 19)
        searchField.placeholderString = "Search commands"
        searchField.usesSingleLineMode = true
        searchField.lineBreakMode = .byTruncatingTail
        searchField.cell?.isScrollable = true
        searchField.cell?.wraps = false
        searchField.delegate = self
        searchField.setAccessibilityLabel("Search commands")
        backgroundView.addSubview(searchField)

        let separator = NSBox()
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.boxType = .separator
        backgroundView.addSubview(separator)

        let column = NSTableColumn(identifier: Self.columnID)
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .inset
        tableView.backgroundColor = .clear
        tableView.rowHeight = 30
        tableView.intercellSpacing = NSSize(width: 0, height: 2)
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.allowsMultipleSelection = false
        tableView.allowsEmptySelection = true
        tableView.allowsTypeSelect = false
        tableView.focusRingType = .none
        // A click in the list must not take the cursor out of the search field.
        tableView.refusesFirstResponder = true
        tableView.delegate = self
        tableView.dataSource = self
        tableView.target = self
        tableView.action = #selector(handleTableClick)

        contextMenu.delegate = self
        contextMenu.autoenablesItems = false
        tableView.menu = contextMenu

        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.documentView = tableView
        backgroundView.addSubview(scrollView)
        // Also while the app isn't the active one, which it never is with this panel.
        scrollView.addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self
        ))

        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.isHidden = true
        backgroundView.addSubview(emptyLabel)

        NSLayoutConstraint.activate([
            backgroundView.leadingAnchor.constraint(equalTo: leadingAnchor),
            backgroundView.trailingAnchor.constraint(equalTo: trailingAnchor),
            backgroundView.topAnchor.constraint(equalTo: topAnchor),
            backgroundView.bottomAnchor.constraint(equalTo: bottomAnchor),

            searchIcon.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor, constant: 16),
            searchIcon.centerYAnchor.constraint(equalTo: searchField.centerYAnchor),
            searchIcon.widthAnchor.constraint(equalToConstant: 20),
            searchIcon.heightAnchor.constraint(equalToConstant: 20),

            searchField.leadingAnchor.constraint(equalTo: searchIcon.trailingAnchor, constant: 8),
            searchField.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor, constant: -16),
            searchField.topAnchor.constraint(equalTo: backgroundView.topAnchor, constant: 12),

            separator.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor),
            separator.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 12),

            scrollView.leadingAnchor.constraint(equalTo: backgroundView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: backgroundView.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: separator.bottomAnchor),
            scrollView.bottomAnchor.constraint(equalTo: backgroundView.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor)
        ])
    }

    @objc private func handleTableClick() {
        let row = tableView.clickedRow
        guard isSelectableRow(row), let item = entries[row].row else { return }
        delegate?.paletteView(self, run: item.id)
    }

    private func isSelectableRow(_ index: Int) -> Bool {
        guard index >= 0, index < entries.count, let item = entries[index].row else {
            return false
        }
        return item.isEnabled
    }

    private func selectableRowIndices() -> [Int] {
        entries.indices.filter { isSelectableRow($0) }
    }

    private func firstSelectableRow() -> Int? {
        entries.indices.first { isSelectableRow($0) }
    }

    // From the first command on up, what's above it (its heading) shows too.
    private func scrollRowIntoView(_ row: Int) {
        if row == firstSelectableRow() {
            scrollToTop()
        } else {
            tableView.scrollRowToVisible(row)
        }
    }

    private func scrollToTop() {
        let clip = scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: -clip.contentInsets.top))
        scrollView.reflectScrolledClipView(clip)
    }

    private static let columnID = NSUserInterfaceItemIdentifier("command")
    private static let headingCellID = NSUserInterfaceItemIdentifier("heading")
    private static let commandCellID = NSUserInterfaceItemIdentifier("commandCell")
}

extension PaletteView: NSTextFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        guard !isUpdatingQuery else { return }
        delegate?.paletteView(self, didType: searchField.stringValue)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.moveUp(_:)):
            moveSelection(by: -1)
            return true
        case #selector(NSResponder.moveDown(_:)):
            moveSelection(by: 1)
            return true
        case #selector(NSResponder.insertNewline(_:)):
            runSelected()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            delegate?.paletteViewCancel(self)
            return true
        case #selector(NSResponder.scrollPageUp(_:)),
             #selector(NSResponder.pageUp(_:)):
            movePage(by: -1)
            return true
        case #selector(NSResponder.scrollPageDown(_:)),
             #selector(NSResponder.pageDown(_:)):
            movePage(by: 1)
            return true
        default:
            return false
        }
    }
}

extension PaletteView: NSTableViewDataSource, NSTableViewDelegate {
    func numberOfRows(in tableView: NSTableView) -> Int {
        entries.count
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowView = PaletteTableRowView()
        switch entries[row] {
        case let .heading(title):
            rowView.setAccessibilityLabel(title)
        case let .command(item):
            rowView.setAccessibilityLabel(Self.accessibilityText(for: item))
        }
        return rowView
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        switch entries[row] {
        case .heading: 24
        case .command: 30
        }
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        isSelectableRow(row)
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch entries[row] {
        case let .heading(title):
            let reused = tableView.makeView(withIdentifier: Self.headingCellID, owner: self)
            let cell = (reused as? PaletteHeadingCellView)
                ?? PaletteHeadingCellView(identifier: Self.headingCellID)
            cell.configure(title: title)
            return cell
        case let .command(item):
            let reused = tableView.makeView(withIdentifier: Self.commandCellID, owner: self)
            let cell = (reused as? PaletteCommandCellView)
                ?? PaletteCommandCellView(identifier: Self.commandCellID)
            cell.configure(row: item, accessibilityLabel: Self.accessibilityText(for: item))
            return cell
        }
    }
}

extension PaletteView: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let row = tableView.clickedRow
        guard row >= 0, row < entries.count, let item = entries[row].row else { return }
        guard let provided = delegate?.paletteView(self, menuFor: item.id) else { return }
        for menuItem in provided.items {
            provided.removeItem(menuItem)
            menu.addItem(menuItem)
        }
    }
}

// Keeps the accent highlight active while the search field owns keyboard focus.
@MainActor private final class PaletteTableRowView: NSTableRowView {
    override var isEmphasized: Bool {
        get { true }
        set {}
    }
}

@MainActor private final class PaletteHeadingCellView: NSTableCellView {
    private let label = NSTextField(labelWithString: "")

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: 11, weight: .semibold)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)

        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -3)
        ])
    }

    required init?(coder _: NSCoder) {
        return nil
    }

    func configure(title: String) {
        label.stringValue = title
        setAccessibilityLabel(title)
    }
}

@MainActor private final class PaletteCommandCellView: NSTableCellView {
    private let pinImageView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let stateLabel = NSTextField(labelWithString: "")
    private let capsStack = NSStackView()
    private let trailingStack = NSStackView()
    private var capViews: [PaletteKeyCapView] = []
    private var currentRow: PaletteRow?

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { updateColors() }
    }

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        setupViews()
    }

    required init?(coder _: NSCoder) {
        return nil
    }

    func configure(row: PaletteRow, accessibilityLabel: String) {
        currentRow = row
        setAccessibilityLabel(accessibilityLabel)
        pinImageView.isHidden = !row.isPinned

        if let state = row.state, !state.isEmpty {
            stateLabel.stringValue = state
            stateLabel.isHidden = false
        } else {
            stateLabel.stringValue = ""
            stateLabel.isHidden = true
        }

        let tokens = row.shortcut.map(Self.keyCapTokens) ?? []
        rebuildCaps(tokens)
        capsStack.isHidden = tokens.isEmpty
        updateColors()
    }

    private func setupViews() {
        pinImageView.translatesAutoresizingMaskIntoConstraints = false
        pinImageView.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        pinImageView.setAccessibilityElement(false)
        addSubview(pinImageView)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.maximumNumberOfLines = 1
        titleLabel.cell?.truncatesLastVisibleLine = true
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        addSubview(titleLabel)

        stateLabel.font = .systemFont(ofSize: 12)
        stateLabel.lineBreakMode = .byClipping
        stateLabel.maximumNumberOfLines = 1
        stateLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        stateLabel.setContentHuggingPriority(.required, for: .horizontal)

        capsStack.orientation = .horizontal
        capsStack.alignment = .centerY
        capsStack.spacing = 3
        capsStack.setContentCompressionResistancePriority(.required, for: .horizontal)
        capsStack.setContentHuggingPriority(.required, for: .horizontal)
        capsStack.setAccessibilityElement(false)

        trailingStack.translatesAutoresizingMaskIntoConstraints = false
        trailingStack.orientation = .horizontal
        trailingStack.alignment = .centerY
        trailingStack.spacing = 8
        trailingStack.setContentCompressionResistancePriority(.required, for: .horizontal)
        trailingStack.setContentHuggingPriority(.required, for: .horizontal)
        trailingStack.addArrangedSubview(stateLabel)
        trailingStack.addArrangedSubview(capsStack)
        addSubview(trailingStack)

        NSLayoutConstraint.activate([
            pinImageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            pinImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            pinImageView.widthAnchor.constraint(equalToConstant: 14),
            pinImageView.heightAnchor.constraint(equalToConstant: 14),

            titleLabel.leadingAnchor.constraint(equalTo: pinImageView.trailingAnchor, constant: 6),
            titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingStack.leadingAnchor, constant: -12),

            trailingStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            trailingStack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    private func rebuildCaps(_ tokens: [String]) {
        for view in capViews {
            capsStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        capViews = tokens.map { token in
            let cap = PaletteKeyCapView(text: token)
            capsStack.addArrangedSubview(cap)
            return cap
        }
    }

    private func updateColors() {
        guard let row = currentRow else { return }
        let isEmphasized = backgroundStyle == .emphasized
        let isEnabled = row.isEnabled

        let titleColor: NSColor
        let secondaryColor: NSColor
        if isEmphasized {
            titleColor = .alternateSelectedControlTextColor
            secondaryColor = .alternateSelectedControlTextColor.withAlphaComponent(0.85)
        } else if !isEnabled {
            titleColor = .tertiaryLabelColor
            secondaryColor = .tertiaryLabelColor
        } else {
            titleColor = .labelColor
            secondaryColor = .secondaryLabelColor
        }

        pinImageView.contentTintColor = secondaryColor
        stateLabel.textColor = secondaryColor
        titleLabel.attributedStringValue = Self.attributedTitle(for: row, color: titleColor)

        for cap in capViews {
            cap.updateStyle(isEmphasized: isEmphasized, isEnabled: isEnabled)
        }
    }

    private static func attributedTitle(for row: PaletteRow, color: NSColor) -> NSAttributedString {
        let regularFont = NSFont.systemFont(ofSize: 13)
        let boldFont = NSFont.boldSystemFont(ofSize: 13)
        let attributed = NSMutableAttributedString(
            string: row.title,
            attributes: [.font: regularFont, .foregroundColor: color]
        )
        for range in row.bold
            where range.lowerBound >= row.title.startIndex && range.upperBound <= row.title.endIndex
        {
            attributed.addAttribute(.font, value: boldFont, range: NSRange(range, in: row.title))
        }
        return attributed
    }

    private static func keyCapTokens(for shortcut: String) -> [String] {
        guard !shortcut.isEmpty else { return [] }
        let modifiers: Set<Character> = ["⌃", "⌥", "⇧", "⌘"]
        var index = shortcut.startIndex
        var tokens: [String] = []
        while index < shortcut.endIndex, modifiers.contains(shortcut[index]) {
            tokens.append(String(shortcut[index]))
            index = shortcut.index(after: index)
        }
        if index < shortcut.endIndex {
            tokens.append(String(shortcut[index...]))
        }
        return tokens
    }
}

@MainActor private final class PaletteKeyCapView: NSView {
    private let label = NSTextField(labelWithString: "")
    private var isEmphasized = false
    private var isEnabled = true

    override var wantsUpdateLayer: Bool {
        true
    }

    init(text: String) {
        super.init(frame: .zero)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(false)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .horizontal)

        label.translatesAutoresizingMaskIntoConstraints = false
        label.stringValue = text
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.alignment = .center
        label.setAccessibilityElement(false)
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        label.setContentHuggingPriority(.required, for: .horizontal)
        addSubview(label)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 20),
            widthAnchor.constraint(greaterThanOrEqualToConstant: 20),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    required init?(coder _: NSCoder) {
        return nil
    }

    func updateStyle(isEmphasized: Bool, isEnabled: Bool) {
        self.isEmphasized = isEmphasized
        self.isEnabled = isEnabled
        if isEmphasized {
            label.textColor = .alternateSelectedControlTextColor
        } else if !isEnabled {
            label.textColor = .tertiaryLabelColor
        } else {
            label.textColor = .secondaryLabelColor
        }
        needsDisplay = true
    }

    override func updateLayer() {
        guard let layer else { return }
        layer.cornerRadius = 4
        layer.borderWidth = 0.5
        if isEmphasized {
            layer.backgroundColor = NSColor.alternateSelectedControlTextColor.withAlphaComponent(0.18).cgColor
            layer.borderColor = NSColor.alternateSelectedControlTextColor.withAlphaComponent(0.32).cgColor
        } else if !isEnabled {
            layer.backgroundColor = NSColor.quaternaryLabelColor.withAlphaComponent(0.25).cgColor
            layer.borderColor = NSColor.tertiaryLabelColor.withAlphaComponent(0.25).cgColor
        } else {
            layer.backgroundColor = NSColor.quaternaryLabelColor.cgColor
            layer.borderColor = NSColor.separatorColor.cgColor
        }
    }
}
