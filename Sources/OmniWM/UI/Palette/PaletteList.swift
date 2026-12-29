// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation

// One command as the palette draws it.
struct PaletteRow: Equatable {
    var id: String
    var title: String
    var bold: [Range<String.Index>] = []
    // "On", "Dwindle", "3 columns": only where it's cheap and certain to read.
    var state: String?
    var shortcut: String?
    var isPinned = false
    // False for a command that doesn't fit the current layout: grey, and it doesn't run.
    var isEnabled = true
}

enum PaletteEntry: Equatable {
    case heading(String)
    case command(PaletteRow)

    var row: PaletteRow? {
        if case let .command(row) = self { return row }
        return nil
    }
}

// What the list holds for what was typed. Built once per opening.
@MainActor
struct PaletteList {
    let items: [CommandPaletteCommandItem]
    var states: [String: String] = [:]
    private let prepared: [String: CommandMatch.Prepared]

    init(items: [CommandPaletteCommandItem], states: [String: String] = [:]) {
        self.items = items
        self.states = states
        prepared = Dictionary(
            items.map { ($0.id, CommandMatch.Prepared(CommandPaletteSearch.matchFields($0))) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    func entries(query: String, pinned: [String]) -> [PaletteEntry] {
        let favourites = Set(pinned)
        let found = CommandPaletteSearch.filterCommandItems(
            items, query: query, pinned: favourites, prepared: prepared
        )
        guard query.allSatisfy(\.isWhitespace) else {
            return found.map { .command(row($0, query: query, favourites: favourites)) }
        }
        var entries: [PaletteEntry] = []
        let shown = shownPins(pinned)
        if !shown.isEmpty {
            entries.append(.heading("Favorites"))
            entries += shown.compactMap { id in found.first { $0.id == id } }
                .map { .command(row($0, query: "", favourites: favourites)) }
        }
        var category: HotkeyCategory?
        for item in found where !favourites.contains(item.id) {
            if item.spec.category != category {
                category = item.spec.category
                entries.append(.heading(item.spec.category.localizedDisplayName))
            }
            entries.append(.command(row(item, query: "", favourites: favourites)))
        }
        return entries
    }

    // Pins that have a row, in the order they were pinned.
    func shownPins(_ pinned: [String]) -> [String] {
        var seen: Set<String> = []
        return pinned.filter { prepared[$0] != nil && seen.insert($0).inserted }
    }

    private func row(_ item: CommandPaletteCommandItem, query: String, favourites: Set<String>) -> PaletteRow {
        PaletteRow(
            id: item.id,
            title: item.spec.title,
            bold: CommandMatch.titleRanges(item.spec.title, query: query),
            state: states[item.id],
            shortcut: item.hasShortcut ? item.shortcut : nil,
            isPinned: favourites.contains(item.id),
            isEnabled: item.isLayoutCompatible
        )
    }
}
