// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var mgr: ErosionManager
    @AppStorage("ErosionX.tweaks.layoutMode.v1") private var showAllTools = false
    @AppStorage("ErosionX.tweaks.pinned.v1") private var pins = PinnedTools.standard
    @State private var searchText = ""
    @State private var path = NavigationPath()
    private let catalog = TweakCatalog()

    var body: some View {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        NavigationStack(path: $path) {
            List {
                DeviceStatusCard(searching: !query.isEmpty)

                if query.isEmpty {
                    PinnedToolsView(catalog: catalog, pins: $pins) { id in
                        path.append(id)
                    }

                    if showAllTools {
                        ForEach(TweakCategoryID.allCases) { category in
                            Section(category.title) {
                                ToolLinks(items: catalog.items(in: category), pins: $pins)
                            }
                        }
                    } else {
                        Section(Bi("全部功能", "All Tools")) {
                            ForEach(TweakCategoryID.allCases.filter { $0 != .advanced }) { category in
                                categoryLink(category)
                            }
                        }
                        Section {
                            categoryLink(.advanced)
                        }
                    }
                } else {
                    ToolSearchView(query: query, results: catalog.search(query), pins: $pins)
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(18)
            .navigationTitle("ErosionX")
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: Bi("搜索功能", "Search tools")
            )
            .toolbar {
                if query.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            showAllTools.toggle()
                        } label: {
                            Label(
                                showAllTools ? Bi("按分类浏览", "Browse Categories") : Bi("展开全部功能", "Expand All Tools"),
                                systemImage: showAllTools ? "rectangle.grid.1x2" : "list.bullet"
                            )
                        }
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { mgr.showConsole = true } label: {
                        Label(Bi("运行终端", "Console"), systemImage: "apple.terminal")
                    }
                    Button { mgr.showSettings = true } label: {
                        Label(Bi("设置", "Settings"), systemImage: "gearshape")
                    }
                }
            }
            .navigationDestination(for: TweakCategoryID.self) { category in
                ToolCategoryView(category: category, items: catalog.items(in: category), pins: $pins)
            }
            .navigationDestination(for: TweakItemID.self) { id in
                TweakDestinationView(itemID: id)
            }
            .onReceive(NotificationCenter.default.publisher(for: .openDataBridgeFromIsland)) { _ in
                var next = NavigationPath()
                next.append(TweakItemID.agentBridge)
                path = next
            }
        }
    }

    private func categoryLink(_ category: TweakCategoryID) -> some View {
        NavigationLink(value: category) {
            HStack(spacing: 12) {
                ToolIcon(symbol: category.symbol, tint: category.tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(category.title)
                        .font(.body.weight(.medium))
                    Text(category.subtitle)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Text(String(catalog.items(in: category).count))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 5)
        }
    }
}
