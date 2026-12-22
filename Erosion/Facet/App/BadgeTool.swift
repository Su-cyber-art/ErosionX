// SPDX-License-Identifier: GPL-3.0-only
//
//  BadgeTool.swift
//  Customize or clear Home Screen red notification badges for any app.
//

import SwiftUI

struct BadgeTool: View {
    @EnvironmentObject private var model: BadgeModel
    @EnvironmentObject private var app: AppModel
    @State private var query = ""
    @State private var editingApp: AppBadgeItem?
    @State private var badgeDraft = ""
    @State private var confirmClearAll = false

    private var filtered: [AppBadgeItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return model.items }
        return model.items.filter {
            $0.displayName.localizedCaseInsensitiveContains(q) ||
            $0.bundleID.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        List {
            if !model.items.isEmpty {
                Section {
                    Button(role: .destructive) {
                        confirmClearAll = true
                    } label: {
                        Label(FL("Clear All App Badges"), systemImage: "bell.slash")
                    }
                    .disabled(model.busy)
                    .confirmationDialog(FL("Clear all app badges?"), isPresented: $confirmClearAll, titleVisibility: .visible) {
                        Button(FL("Clear All"), role: .destructive) {
                            Task { await model.clearAll() }
                        }
                        Button(FL("Cancel"), role: .cancel) {}
                    }
                }
            }

            Section(FL("Apps")) {
                ForEach(filtered) { item in
                    Button {
                        editingApp = item
                        badgeDraft = item.badge
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.displayName).foregroundStyle(.primary)
                                Text(item.bundleID).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !item.badge.isEmpty {
                                Text(item.badge)
                                    .font(.caption.bold().monospacedDigit())
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.red, in: Capsule())
                            } else {
                                Text(FL("None"))
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
            }
        }
        .searchable(text: $query, prompt: FL("Search apps or Bundle ID"))
        .navigationTitle(FL("App Badges"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await model.load(force: true) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(model.busy)
            }
        }
        .task { await model.load() }
        .overlay { if model.busy { BusyOverlay(title: model.busyTitle, log: model.log) } }
        .animation(.easeInOut(duration: 0.18), value: model.busy)
        .alert(editingApp?.displayName ?? FL("App Badges"), isPresented: Binding(
            get: { editingApp != nil },
            set: { if !$0 { editingApp = nil } }
        )) {
            TextField(FL("Number or text (empty to clear)"), text: $badgeDraft)
            Button(FL("Apply")) {
                if let target = editingApp {
                    let val = badgeDraft
                    editingApp = nil
                    Task { await model.setBadge(val, for: target.bundleID) }
                }
            }
            Button(FL("Clear"), role: .destructive) {
                if let target = editingApp {
                    editingApp = nil
                    Task { await model.setBadge("", for: target.bundleID) }
                }
            }
            Button(FL("Cancel"), role: .cancel) { editingApp = nil }
        } message: {
            Text(editingApp?.bundleID ?? "")
        }
        .alert(Brand.name, isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil; model.suggestRespring = false } }
        )) {
            if model.suggestRespring {
                Button(FL("Refresh SpringBoard")) {
                    model.alertMessage = nil
                    model.suggestRespring = false
                    app.respring()
                }
                Button(FL("Later"), role: .cancel) {
                    model.alertMessage = nil
                    model.suggestRespring = false
                }
            } else {
                Button(FL("OK")) { model.alertMessage = nil }
            }
        } message: {
            Text(model.alertMessage ?? "")
        }
    }
}
