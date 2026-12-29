// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import SwiftUI

struct SettingsSidebar: View {
    @Bindable var navigation: SettingsNavigationModel
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        List(selection: Binding(
            get: { navigation.section },
            set: { navigation.section = $0 }
        )) {
            if navigation.searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ForEach(SettingsSectionGroup.allCases) { group in
                    Section(group.displayName) {
                        ForEach(group.sections) { section in
                            Label(section.displayName, systemImage: section.icon)
                                .tag(section)
                        }
                    }
                }
            } else {
                let results = SettingsSearchIndex.results(for: navigation.searchText)
                ForEach(results) { result in
                    Button {
                        navigation.request(result.route)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(result.title).foregroundStyle(.primary)
                            Text(result.context).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
                if results.isEmpty {
                    Text("No matching settings").foregroundStyle(.secondary)
                }
            }
        }
        .listStyle(.sidebar)
        .searchable(text: $navigation.searchText, placement: .sidebar, prompt: Text("Search settings"))
        .searchFocused($isSearchFocused)
        .onAppear { isSearchFocused = true }
    }
}
