// SPDX-License-Identifier: GPL-3.0-only

import SwiftUI

nonisolated struct PinnedTools: RawRepresentable, Equatable {
    static let standard = PinnedTools(ids: [.mobileGestalt, .statusBar, .liquidGlass, .airdrop])
    private(set) var ids: [TweakItemID]

    private init(ids: [TweakItemID]) {
        self.ids = ids
    }

    init(rawValue: String) {
        ids = rawValue.split(separator: ",").compactMap { TweakItemID(rawValue: String($0)) }
    }

    var rawValue: String {
        ids.map(\.rawValue).joined(separator: ",")
    }

    mutating func toggle(_ id: TweakItemID) {
        if let index = ids.firstIndex(of: id) {
            ids.remove(at: index)
        } else {
            ids.append(id)
        }
    }

    func visibleItems(in catalog: TweakCatalog) -> [TweakItemSpec] {
        ids.compactMap { id in catalog.items.first { $0.id == id } }
    }

    mutating func move(_ source: IndexSet, to destination: Int, visible: [TweakItemID]) {
        // Keep unavailable tools in their stored slots when editing on another OS.
        var reordered = visible
        reordered.move(fromOffsets: source, toOffset: destination)
        let slots = ids.indices.filter { visible.contains(ids[$0]) }
        for (index, id) in zip(slots, reordered) {
            ids[index] = id
        }
    }
}

struct PinnedToolsView: View {
    let catalog: TweakCatalog
    @Binding var pins: PinnedTools
    let open: (TweakItemID) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editing = false
    @State private var expanded = false

    var body: some View {
        let items = pins.visibleItems(in: catalog)
        let columns = typeSize.isAccessibilitySize ? 1 : (typeSize > .xLarge ? 2 : 4)
        let limit = columns * 2

        Section {
            if items.isEmpty {
                Button { editing = true } label: {
                    Label(Bi("添加常用功能", "Add Shortcuts"), systemImage: "plus.circle")
                }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .top), count: columns), spacing: 16) {
                    ForEach(items.prefix(expanded ? items.count : limit)) { item in
                        shortcut(item)
                    }
                }
                .padding(.vertical, 5)
                .listRowInsets(EdgeInsets(top: 10, leading: 8, bottom: 10, trailing: 8))

                if items.count > limit {
                    Button {
                        withAnimation { expanded.toggle() }
                    } label: {
                        Label(
                            expanded ? Bi("收起", "Show Less") : Bi("查看全部（\(items.count)）", "Show All (\(items.count))"),
                            systemImage: expanded ? "chevron.up" : "chevron.down"
                        )
                        .font(.subheadline)
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        } header: {
            HStack {
                Text(Bi("常用功能", "Pinned"))
                Spacer()
                Button(Bi("编辑", "Edit")) { editing = true }
                    .font(.subheadline)
                    .textCase(nil)
            }
        }
        .sheet(isPresented: $editing) {
            PinEditor(catalog: catalog, draft: pins) { pins = $0 }
        }
    }

    private func shortcut(_ item: TweakItemSpec) -> some View {
        Button {
            open(item.id)
        } label: {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(HStackLayout(spacing: 12))
                : AnyLayout(VStackLayout(spacing: 7))
            layout {
                ToolIcon(symbol: item.symbol, tint: item.tint, size: 44)
                Text(item.shortTitle)
                    .font(.caption.weight(.medium))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: typeSize.isAccessibilitySize ? .leading : .center)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .contextMenu {
            Button {
                pins.toggle(item.id)
                Haptic.shared.play(.soft)
            } label: {
                Label(Bi("移出常用", "Unpin"), systemImage: "pin.slash")
            }
        }
    }
}

private struct PinEditor: View {
    let catalog: TweakCatalog
    @State var draft: PinnedTools
    let save: (PinnedTools) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let selected = draft.visibleItems(in: catalog)
        let available = catalog.items.filter { !draft.ids.contains($0.id) }
        NavigationStack {
            List {
                if !selected.isEmpty {
                    Section(Bi("常用功能", "Pinned")) {
                        ForEach(selected) { item in
                            editorRow(item)
                        }
                        .onDelete { offsets in
                            for index in offsets { draft.toggle(selected[index].id) }
                        }
                        .onMove { source, destination in
                            draft.move(source, to: destination, visible: selected.map(\.id))
                        }
                    }
                }
                if !available.isEmpty {
                    Section(Bi("更多功能", "More Tools")) {
                        ForEach(available) { item in
                            Button {
                                draft.toggle(item.id)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "plus.circle.fill").foregroundStyle(.green)
                                    editorRow(item)
                                }
                            }
                            .accessibilityHint(Bi("加入常用功能", "Pin to Home"))
                        }
                    }
                }
                if draft != .standard {
                    Section {
                        Button(Bi("恢复默认常用功能", "Reset to Defaults")) { draft = .standard }
                    }
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle(Bi("编辑常用功能", "Edit Shortcuts"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(Bi("取消", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(Bi("完成", "Done")) {
                        save(draft)
                        dismiss()
                    }
                }
            }
        }
    }

    private func editorRow(_ item: TweakItemSpec) -> some View {
        HStack(spacing: 10) {
            ToolIcon(symbol: item.symbol, tint: item.tint, size: 28)
            Text(item.title).foregroundStyle(.primary)
        }
    }
}
