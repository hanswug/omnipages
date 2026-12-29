// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import ApplicationServices
import Carbon
import Observation

@MainActor
enum CommandPaletteSearch {
    private static let unassignedShortcut = "Unassigned"
    private static let noShortcut = "No shortcut"
    private static let commandCategoryOrder = Dictionary(
        uniqueKeysWithValues: HotkeyCategory.allCases.enumerated().map { ($0.element, $0.offset) }
    )

    // Nothing typed: the catalog's order. Typed: best match first; among equals, a favourite.
    static func filterCommandItems(
        _ items: [CommandPaletteCommandItem],
        query: String,
        pinned: Set<String> = [],
        prepared: [String: CommandMatch.Prepared] = [:]
    ) -> [CommandPaletteCommandItem] {
        if query.allSatisfy(\.isWhitespace) {
            return items.sorted(by: commandCatalogOrder)
        }
        let typed = CommandMatch.Query(query)
        return items.compactMap { item -> (CommandPaletteCommandItem, CommandMatch.Rank)? in
            CommandMatch.rank(prepared[item.id] ?? CommandMatch.Prepared(matchFields(item)), query: typed)
                .map { (item, $0) }
        }
        .sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
            let left = pinned.contains(lhs.0.id)
            return left == pinned.contains(rhs.0.id) ? commandTitleOrder(lhs.0, rhs.0) : left
        }
        .map(\.0)
    }

    static func matchFields(_ item: CommandPaletteCommandItem) -> CommandMatch.Fields {
        let keys = ActionCatalog.searchKeys(for: item.spec)
        return CommandMatch.Fields(
            title: item.spec.title,
            terms: keys.terms,
            category: keys.categoryTerms + keys.layoutTerms,
            shortcut: item.shortcutSearchTerms
        )
    }

    static func buildCommandItems(from wmController: WMController) -> [CommandPaletteCommandItem] {
        let layoutType = wmController.activeWorkspace().map {
            wmController.settings.workspaces.layoutType(for: $0.name)
        } ?? .niri
        let triggersByID = Dictionary(
            wmController.settings.hotkeyBindings.map { ($0.id, $0.binding) },
            uniquingKeysWith: { first, _ in first }
        )

        return ActionCatalog.allSpecs().filter {
            !$0.command.isPresentationLocal && wmController.settings.isCommandFeatureEnabled($0.command)
        }.map { spec in
            let trigger = spec.visibility == .unassignable ? nil : triggersByID[spec.id]
            let hasShortcut = trigger?.isUnassigned == false
            let shortcut = if spec.visibility == .unassignable {
                noShortcut
            } else if let trigger, hasShortcut {
                trigger.displayString
            } else {
                unassignedShortcut
            }
            let canonicalShortcut = if spec.visibility == .unassignable {
                "No shortcut"
            } else if hasShortcut {
                trigger?.humanReadableString ?? shortcut
            } else {
                "Unassigned"
            }
            return CommandPaletteCommandItem(
                spec: spec,
                shortcut: shortcut,
                hasShortcut: hasShortcut,
                shortcutSearchTerms: ActionCatalog.uniqueTerms([
                    shortcut,
                    canonicalShortcut
                ]).map(ActionCatalog.normalizedSearchTerm),
                isLayoutCompatible: CommandHandler.isLayoutCompatible(
                    spec.layoutCompatibility,
                    with: layoutType
                )
            )
        }
        .sorted(by: commandCatalogOrder)
    }

    private static func commandCatalogOrder(_ lhs: CommandPaletteCommandItem, _ rhs: CommandPaletteCommandItem)
        -> Bool
    {
        let leftCategory = commandCategoryOrder[lhs.spec.category] ?? .max
        let rightCategory = commandCategoryOrder[rhs.spec.category] ?? .max
        return leftCategory == rightCategory ? commandTitleOrder(lhs, rhs) : leftCategory < rightCategory
    }

    private static func commandTitleOrder(_ lhs: CommandPaletteCommandItem, _ rhs: CommandPaletteCommandItem)
        -> Bool
    {
        let titleOrder = lhs.spec.title.localizedStandardCompare(rhs.spec.title)
        return titleOrder == .orderedSame ? lhs.id < rhs.id : titleOrder == .orderedAscending
    }
}
