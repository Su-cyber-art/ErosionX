// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

struct ToolCategoryView: View {
    let category: TweakCategoryID
    let items: [TweakItemSpec]
    @Binding var pins: PinnedTools

    var body: some View {
        List {
            Section {
                ToolLinks(items: items, pins: $pins)
            } footer: {
                Text(Bi("左滑或长按功能，可将它添加到主页常用功能。", "Swipe left or touch and hold a tool to pin it to Home."))
            }
        }
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ToolSearchView: View {
    let query: String
    let results: [TweakItemSpec]
    @Binding var pins: PinnedTools

    var body: some View {
        if results.isEmpty {
            ContentUnavailableView.search(text: query)
                .listRowBackground(Color.clear)
        } else {
            Section(Bi("搜索结果（\(results.count)）", "Results (\(results.count))")) {
                ToolLinks(items: results, pins: $pins)
            }
        }
    }
}

struct ToolLinks: View {
    let items: [TweakItemSpec]
    @Binding var pins: PinnedTools

    var body: some View {
        ForEach(items) { item in
            let pinned = pins.ids.contains(item.id)
            NavigationLink(value: item.id) {
                HStack(spacing: 12) {
                    ToolIcon(symbol: item.symbol, tint: item.tint)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                        Text(item.subtitle)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if pinned {
                        Spacer(minLength: 0)
                        Image(systemName: "pin.fill")
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                            .accessibilityLabel(Bi("常用功能", "Pinned"))
                    }
                }
                .padding(.vertical, 4)
            }
            .swipeActions {
                pinButton(item.id, pinned: pinned)
                    .tint(pinned ? Color.gray : Color.accentColor)
            }
            .contextMenu { pinButton(item.id, pinned: pinned) }
        }
    }

    private func pinButton(_ id: TweakItemID, pinned: Bool) -> some View {
        Button {
            pins.toggle(id)
            Haptic.shared.play(.soft)
        } label: {
            Label(
                pinned ? Bi("移出常用", "Unpin") : Bi("加入常用", "Pin to Home"),
                systemImage: pinned ? "pin.slash" : "pin"
            )
        }
    }
}

struct ToolIcon: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 32

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.47, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
            .accessibilityHidden(true)
    }
}
