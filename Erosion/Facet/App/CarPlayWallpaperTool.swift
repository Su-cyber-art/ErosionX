// SPDX-License-Identifier: GPL-3.0-only
//
//  CarPlayWallpaperTool.swift
//  Replace CarPlay wallpapers by overwriting .cpbitmap cache files in place.
//

import SwiftUI
import PhotosUI

struct CarPlayWallpaperTool: View {
    @AppStorage("Facet.carplay.channelOrder") private var channelOrderRaw = CPBitmapTemplate.ChannelOrder.bgra.rawValue

    private enum PickTarget: Equatable {
        case single(CarPlayWallpaperItem)
        case allDark
        case allLight
        case allSlots
    }

    @State private var items: [CarPlayWallpaperItem] = []
    @State private var previews: [String: UIImage] = [:]
    @State private var loading = true
    @State private var busy = false
    @State private var busyTitle = FL("Working…")
    @State private var loadError: String?
    @State private var pickTarget: PickTarget?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showPicker = false
    @State private var showGuide = false
    @State private var confirmRestoreAll = false
    @State private var alertMessage: String?

    private var order: CPBitmapTemplate.ChannelOrder {
        CPBitmapTemplate.ChannelOrder(rawValue: channelOrderRaw) ?? .bgra
    }

    private var darkItems: [CarPlayWallpaperItem] { items.filter { $0.appearance == .dark } }
    private var lightItems: [CarPlayWallpaperItem] { items.filter { $0.appearance == .light } }

    var body: some View {
        List {
            Section {
                Button {
                    showGuide = true
                } label: {
                    Label(FL("How CarPlay Wallpapers Work"), systemImage: "info.circle")
                }
            } footer: {
                Text(FL("Pick a photo for any Dark or Light wallpaper slot. Facet crops it to the slot's exact native resolution, backs up the original, and writes the .cpbitmap in place. Reconnect CarPlay to apply."))
            }

            if loading {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(FL("Scanning CarPlay cache…"))
                    }
                }
            } else if let loadError {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "car.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(loadError)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button(FL("Retry")) {
                            Task { await load() }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
            } else if items.isEmpty {
                Section {
                    Text(FL("No CarPlay wallpaper cache was found yet. Connect to CarPlay once so iOS generates the wallpapers."))
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    if !darkItems.isEmpty {
                        Button {
                            pickTarget = .allDark
                            showPicker = true
                        } label: {
                            Label(String(format: FL("Replace All Dark Wallpapers (%d)"), darkItems.count),
                                  systemImage: "moon.stars.fill")
                        }
                        .disabled(busy)
                    }
                    if !lightItems.isEmpty {
                        Button {
                            pickTarget = .allLight
                            showPicker = true
                        } label: {
                            Label(String(format: FL("Replace All Light Wallpapers (%d)"), lightItems.count),
                                  systemImage: "sun.max.fill")
                        }
                        .disabled(busy)
                    }
                    Button {
                        pickTarget = .allSlots
                        showPicker = true
                    } label: {
                        Label(String(format: FL("Replace All Wallpapers (%d)"), items.count),
                              systemImage: "photo.on.rectangle.angled")
                    }
                    .disabled(busy)
                } header: {
                    Text(FL("Quick Batch Replace"))
                }

                Section {
                    ForEach(items) { item in
                        slotRow(item)
                    }
                } header: {
                    Text(FL("Wallpaper Slots"))
                } footer: {
                    Text(FL("Dark and Light correspond to CarPlay's appearance modes. Each slot automatically keeps an untouched original backup."))
                }
            }

            Section {
                Picker(FL("Color channel order"), selection: $channelOrderRaw) {
                    ForEach(CPBitmapTemplate.ChannelOrder.allCases) { o in
                        Text(o.label).tag(o.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: channelOrderRaw) { _ in
                    Task { await refreshPreviews() }
                }
            } header: {
                Text(FL("Encoding"))
            } footer: {
                Text(FL("If red and blue channels appear swapped on your head unit, switch between BGRA and RGBA and apply again."))
            }

            if CarPlayWallpaperStore.hasAnyBackup {
                Section {
                    Button(role: .destructive) {
                        confirmRestoreAll = true
                    } label: {
                        Label(FL("Restore all original CarPlay wallpapers"), systemImage: "arrow.uturn.backward")
                    }
                    .disabled(busy || loading)
                    .confirmationDialog(FL("Restore all original CarPlay wallpapers?"),
                                        isPresented: $confirmRestoreAll,
                                        titleVisibility: .visible) {
                        Button(FL("Restore All"), role: .destructive) {
                            Task { await restoreAll() }
                        }
                        Button(FL("Cancel"), role: .cancel) {}
                    }
                }
            }
        }
        .navigationTitle(FL("CarPlay Wallpaper"))
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if busy { BusyOverlay(title: busyTitle, log: []) } }
        .animation(.easeInOut(duration: 0.18), value: busy)
        .task { await load() }
        .photosPicker(isPresented: $showPicker, selection: $pickerItem, matching: .images)
        .onChange(of: pickerItem) { newItem in
            guard let newItem, let target = pickTarget else { return }
            Task {
                do {
                    if let data = try await newItem.loadTransferable(type: Data.self), !data.isEmpty {
                        await applyPicked(data, target: target)
                    } else {
                        alertMessage = FL("Could not load the selected photo.")
                    }
                } catch {
                    alertMessage = error.localizedDescription
                }
                pickerItem = nil
                pickTarget = nil
            }
        }
        .background {
            Color.clear.sheet(isPresented: $showGuide) {
                guideSheet
            }
        }
        .alert(Brand.name, isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button(FL("OK")) { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
    }

    @ViewBuilder
    private func slotRow(_ item: CarPlayWallpaperItem) -> some View {
        HStack(spacing: 12) {
            Group {
                if let img = previews[item.fileName] {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 58, height: 38)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(item.appearance == .dark ? FL("Dark") : (item.appearance == .light ? FL("Light") : item.fileName))
                    .font(.subheadline.weight(.medium))
                Text(verbatim: item.fileName)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if CarPlayWallpaperStore.hasBackup(item.fileName) {
                CarPlaySlotRestoreButton(fileName: item.fileName, disabled: busy) {
                    Task { await restore(item) }
                }
            }

            Button(FL("Choose")) {
                pickTarget = .single(item)
                showPicker = true
            }
            .buttonStyle(.bordered)
            .disabled(busy)
        }
    }

    private var guideSheet: some View {
        NavigationStack {
            List {
                Section {
                    guideStep("car.fill",
                              FL("1. Connect to CarPlay once"),
                              FL("Connect your iPhone to wired or wireless CarPlay at least once so iOS populates the CarPlay wallpaper cache."))
                    guideStep("photo.on.rectangle",
                              FL("2. Choose your wallpaper"),
                              FL("Pick a photo for individual Dark / Light slots or batch-replace all Dark / Light slots at once."))
                    guideStep("arrow.clockwise",
                              FL("3. Reconnect CarPlay"),
                              FL("Disconnect and reconnect CarPlay (or open Settings → Wallpaper on your CarPlay screen) to see the new wallpaper."))
                }
            }
            .navigationTitle(FL("CarPlay Guide"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(FL("Done")) { showGuide = false }
                }
            }
        }
    }

    @ViewBuilder
    private func guideStep(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 32, height: 32)
                .background(Color.accentColor.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func load() async {
        loading = true
        loadError = nil
        let result: Result<[CarPlayWallpaperItem], Error> = await Task.detached(priority: .userInitiated) {
            do {
                return .success(try CarPlayWallpaperStore.list { FacetLog.shared.append("[carplay] \($0)") })
            } catch {
                return .failure(error)
            }
        }.value
        loading = false
        switch result {
        case .success(let list):
            items = list
            await refreshPreviews()
        case .failure(let error):
            items = []
            loadError = error.localizedDescription
        }
    }

    private func refreshPreviews() async {
        let ord = order
        let current = items
        for item in current {
            let img = await Task.detached(priority: .utility) {
                CarPlayWallpaperStore.preview(of: item, order: ord)
            }.value
            if let img { previews[item.fileName] = img }
        }
    }

    private func applyPicked(_ data: Data, target: PickTarget) async {
        guard !busy else { return }
        let targets: [CarPlayWallpaperItem]
        switch target {
        case .single(let item): targets = [item]
        case .allDark: targets = darkItems
        case .allLight: targets = lightItems
        case .allSlots: targets = items
        }
        guard !targets.isEmpty else { return }

        busy = true
        busyTitle = FL("Writing CarPlay wallpaper…")
        let ord = order
        let result: Result<Int, Error> = await Task.detached(priority: .userInitiated) {
            do {
                for item in targets {
                    try CarPlayWallpaperStore.apply(imageData: data, to: item, order: ord) {
                        FacetLog.shared.append("[carplay] \($0)")
                    }
                }
                return .success(targets.count)
            } catch {
                return .failure(error)
            }
        }.value
        busy = false
        switch result {
        case .success(let count):
            await refreshPreviews()
            alertMessage = String(format: FL("Applied CarPlay wallpaper to %d slot(s). Reconnect CarPlay to view the change."), count)
        case .failure(let error):
            alertMessage = error.localizedDescription
        }
    }

    private func restore(_ item: CarPlayWallpaperItem) async {
        guard !busy else { return }
        busy = true
        busyTitle = FL("Restoring…")
        let ord = order
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do {
                try CarPlayWallpaperStore.restore(item) { FacetLog.shared.append("[carplay] \($0)") }
                return .success(())
            } catch {
                return .failure(error)
            }
        }.value
        busy = false
        switch result {
        case .success:
            if let img = await Task.detached(priority: .utility, operation: { CarPlayWallpaperStore.preview(of: item, order: ord) }).value {
                previews[item.fileName] = img
            }
            alertMessage = FL("Original CarPlay wallpaper restored. Reconnect CarPlay to view the change.")
        case .failure(let error):
            alertMessage = error.localizedDescription
        }
    }

    private func restoreAll() async {
        guard !busy else { return }
        busy = true
        busyTitle = FL("Restoring…")
        let result: Result<Int, Error> = await Task.detached(priority: .userInitiated) {
            do {
                return .success(try CarPlayWallpaperStore.restoreAll { FacetLog.shared.append("[carplay] \($0)") })
            } catch {
                return .failure(error)
            }
        }.value
        busy = false
        switch result {
        case .success:
            await refreshPreviews()
            alertMessage = FL("All backed-up CarPlay wallpapers restored. Reconnect CarPlay to view the change.")
        case .failure(let error):
            alertMessage = error.localizedDescription
        }
    }
}

/// Encapsulated per-row Restore button + confirmationDialog so each slot's
/// popover bubble anchors to its own button on iOS 26+.
private struct CarPlaySlotRestoreButton: View {
    let fileName: String
    let disabled: Bool
    let action: () -> Void
    @State private var confirm = false

    var body: some View {
        Button {
            confirm = true
        } label: {
            Image(systemName: "arrow.uturn.backward")
        }
        .buttonStyle(.borderless)
        .tint(.orange)
        .disabled(disabled)
        .confirmationDialog(fileName, isPresented: $confirm, titleVisibility: .visible) {
            Button(FL("Restore"), role: .destructive, action: action)
            Button(FL("Cancel"), role: .cancel) {}
        }
    }
}
