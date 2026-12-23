// SPDX-License-Identifier: GPL-3.0-only
//
//  WalletCardTool.swift
//  Wallet pass artwork replacement, card detail page, and interactive crop.
//

import SwiftUI
import PhotosUI
import UIKit

struct WalletCardTool: View {
    @EnvironmentObject private var model: AppModel
    @State private var bulkPickerItem: PhotosPickerItem?
    @State private var showBulkPicker = false
    @State private var bulkImage: CardDetailView.IdentifiableImage?

    var body: some View {
        List {
            if let error = model.errorText {
                Section {
                    Text(error).font(.callout).foregroundStyle(.secondary)
                    Button(FL("Retry")) { Task { await model.rescan() } }
                } header: {
                    Label(FL("Not connected"), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            }

            if !model.cards.isEmpty {
                Section {
                    ForEach(model.cards) { card in
                        NavigationLink {
                            CardDetailView(cardID: card.id)
                        } label: {
                            CardRowContent(card: card)
                        }
                    }
                } header: {
                    Text(FL("Cards"))
                }
            } else if model.errorText == nil {
                Section {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
            }

            if !model.cards.isEmpty {
                Section {
                    NavigationLink {
                        CardGalleryView()
                    } label: {
                        Label(FL("Design Gallery"), systemImage: "rectangle.stack.badge.plus")
                    }
                    NavigationLink {
                        SkinPacksView()
                    } label: {
                        Label(FL("Skin Packs"), systemImage: "archivebox")
                    }
                    Button {
                        showBulkPicker = true
                    } label: {
                        Label(FL("Apply a photo to all cards"), systemImage: "square.stack.3d.up")
                    }
                    .disabled(model.busy)
                } header: {
                    Text(FL("Extras"))
                }
            }
        }
        .photosPicker(isPresented: $showBulkPicker, selection: $bulkPickerItem, matching: .images)
        .onChange(of: bulkPickerItem) { item in
            guard let item else { return }
            Task {
                defer { bulkPickerItem = nil }
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    bulkImage = CardDetailView.IdentifiableImage(image: image)
                } else {
                    model.alertMessage = FL("Could not load the selected image.")
                }
            }
        }
        .background(
            Color.clear.sheet(item: $bulkImage) { payload in
                if let first = model.cards.first {
                    SkinPreviewSheet(card: first, image: payload.image, bulkCount: model.cards.count) { png in
                        let jobs = model.cards.map { (card: $0, png: png) }
                        Task { await model.applyBulk(jobs, title: FL("Applying to all cards…")) }
                    }
                }
            }
        )
        .navigationTitle(FL("Wallet Card Face"))
        .task { await model.bootstrap() }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { Task { await model.rescan() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(model.busy)
            }
        }
        .overlay { if model.busy { BusyOverlay(title: model.busyTitle, log: model.log) } }
        .animation(.easeInOut(duration: 0.18), value: model.busy)
        .alert(Brand.name, isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil } }
        )) {
            Button(FL("OK")) { model.alertMessage = nil }
        } message: {
            Text(model.alertMessage ?? "")
        }
    }
}

// MARK: - Card detail (second-level page)

struct CardDetailView: View {
    let cardID: String

    @EnvironmentObject private var model: AppModel
    @State private var pickerItem: PhotosPickerItem?
    @State private var showPicker = false
    @State private var pickedImage: IdentifiableImage?
    @State private var pendingRestore: BackupEntry?

    struct IdentifiableImage: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    private var card: WalletCard? {
        model.cards.first { $0.id == cardID }
    }

    private var cardBackups: [BackupEntry] {
        model.backups.filter { $0.cardID == cardID }
    }

    /// Earliest backup for this card (its original artwork before the first edit).
    private var originalBackup: BackupEntry? {
        cardBackups.last
    }

    var body: some View {
        List {
            if let card {
                Section {
                    ZStack {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemFill))
                        if let data = card.thumbnailPNG, let image = UIImage(data: data) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                        } else {
                            Image(systemName: "creditcard")
                                .font(.system(size: 40, weight: .light))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .aspectRatio(1536.0 / 969.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    )
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }

                Section {
                    Button {
                        showPicker = true
                    } label: {
                        Label(FL("Change Card Face"), systemImage: "photo.on.rectangle")
                    }
                    .disabled(model.busy)

                    NavigationLink {
                        CardGalleryView(targetCardID: card.id)
                    } label: {
                        Label(FL("Design Gallery"), systemImage: "rectangle.stack.badge.plus")
                    }
                    .disabled(model.busy)

                    if let original = originalBackup {
                        Button(role: .destructive) {
                            pendingRestore = original
                        } label: {
                            Label(FL("Restore Original Card Face"), systemImage: "arrow.uturn.backward")
                        }
                        .disabled(model.busy)
                    }
                }

                Section(FL("Card Info")) {
                    LabeledContent(FL("Name"), value: card.displayName)
                    if !card.subtitle.isEmpty {
                        LabeledContent(FL("Subtitle"), value: card.subtitle)
                    }
                    if !card.passType.isEmpty {
                        LabeledContent(FL("Type"), value: card.passType)
                    }
                    LabeledContent(FL("Backups"), value: "\(cardBackups.count)")
                }

                if cardBackups.count > 1 {
                    Section(FL("Backup History")) {
                        ForEach(cardBackups) { entry in
                            Button {
                                pendingRestore = entry
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.createdAt, style: .date)
                                            .font(.subheadline)
                                            .foregroundStyle(.primary)
                                        Text(entry.createdAt, style: .time)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(FL("Restore"))
                                        .font(.subheadline)
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .disabled(model.busy)
                        }
                    }
                }

                if card.organization.contains("Apple") {
                    Section {
                        Label(FL("Apple Card and Apple Cash render in real time with Metal and have no static artwork, so a replacement will not show."), systemImage: "exclamationmark.circle")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle(card?.displayName ?? FL("Card"))
        .navigationBarTitleDisplayMode(.inline)
        .photosPicker(isPresented: $showPicker, selection: $pickerItem, matching: .images)
        .onChange(of: pickerItem) { item in
            guard let item else { return }
            Task {
                defer { pickerItem = nil }
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    // Let PhotosPicker finish dismissing on iOS 16 before presenting the crop sheet.
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    pickedImage = IdentifiableImage(image: image)
                } else {
                    model.alertMessage = FL("Could not load the selected image.")
                }
            }
        }
        .background(
            Color.clear.sheet(item: $pickedImage) { payload in
                if let card {
                    SkinPreviewSheet(card: card, image: payload.image) { png in
                        Task { await model.apply(pngData: png, to: card) }
                    }
                }
            }
        )
        .alert(FL("Restore this backup?"), isPresented: Binding(
            get: { pendingRestore != nil },
            set: { if !$0 { pendingRestore = nil } }
        )) {
            Button(FL("Restore"), role: .destructive) {
                if let entry = pendingRestore {
                    pendingRestore = nil
                    Task { await model.restore(entry) }
                }
            }
            Button(FL("Cancel"), role: .cancel) { pendingRestore = nil }
        } message: {
            if let entry = pendingRestore {
                Text(entry.cardName)
            }
        }
        .overlay { if model.busy { BusyOverlay(title: model.busyTitle, log: model.log) } }
        .animation(.easeInOut(duration: 0.18), value: model.busy)
        .background(
            Color.clear.alert(Brand.name, isPresented: Binding(
                get: { model.alertMessage != nil },
                set: { if !$0 { model.alertMessage = nil } }
            )) {
                Button(FL("OK")) { model.alertMessage = nil }
            } message: {
                Text(model.alertMessage ?? "")
            }
        )
    }
}

struct CardRowContent: View {
    let card: WalletCard

    var body: some View {
        HStack(spacing: 14) {
            CardThumbnail(data: card.thumbnailPNG)
            VStack(alignment: .leading, spacing: 3) {
                Text(card.displayName)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                let sub = card.subtitle.isEmpty ? card.passType : card.subtitle
                if !sub.isEmpty {
                    Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
        }
        .padding(.vertical, 6)
    }
}

struct CardThumbnail: View {
    let data: Data?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(uiColor: .secondarySystemFill))
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "creditcard")
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 100, height: 63)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

// MARK: - Interactive crop & write

struct SkinPreviewSheet: View {
    let card: WalletCard
    let image: UIImage
    var bulkCount: Int? = nil
    let onApply: (Data) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var normalized: UIImage?
    @State private var zoom: CGFloat = 1.0
    @State private var lastZoom: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var viewportSize: CGSize = .zero
    @State private var isInteracting = false
    @State private var rendering = false
    @State private var confirmBulk = false
    @State private var overlayEnabled = false
    @State private var overlayText = ""
    @State private var overlaySize: CGFloat = 110
    @State private var overlayColor: Color = .white
    @State private var overlayPosition: TextOverlayPosition = .bottom

    private let minZoom: CGFloat = 1.0
    private let maxZoom: CGFloat = 5.0
    private let cardAspect: CGFloat = 1536.0 / 969.0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    GeometryReader { geo in
                        let vp = geo.size
                        ZStack {
                            Color(uiColor: .secondarySystemBackground)
                            if let img = normalized {
                                let base = max(vp.width / img.size.width, vp.height / img.size.height)
                                let w = img.size.width * base * zoom
                                let h = img.size.height * base * zoom
                                Image(uiImage: img)
                                    .resizable()
                                    .frame(width: w, height: h)
                                    .offset(offset)
                            } else {
                                ProgressView()
                            }

                            if overlayEnabled, !overlayText.isEmpty {
                                Text(overlayText)
                                    .font(.system(size: max(10, overlaySize * vp.width / 1536), weight: .heavy))
                                    .foregroundStyle(overlayColor)
                                    .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
                                    .multilineTextAlignment(.center)
                                    .padding(.horizontal, 24)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity,
                                           alignment: overlayPosition == .top ? .top
                                               : overlayPosition == .centre ? .center : .bottom)
                                    .padding(.vertical, 14)
                                    .allowsHitTesting(false)
                            }

                            if isInteracting {
                                CropGridOverlay()
                            }
                        }
                        .frame(width: vp.width, height: vp.height)
                        .clipped()
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Color.primary.opacity(isInteracting ? 0.35 : 0.12), lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    isInteracting = true
                                    let candidate = CGSize(
                                        width: lastOffset.width + value.translation.width,
                                        height: lastOffset.height + value.translation.height
                                    )
                                    offset = clampedOffset(candidate, zoom: zoom, viewport: vp)
                                }
                                .onEnded { _ in
                                    lastOffset = offset
                                    isInteracting = false
                                }
                        )
                        .simultaneousGesture(
                            MagnificationGesture()
                                .onChanged { value in
                                    isInteracting = true
                                    let nextZoom = min(maxZoom, max(minZoom, lastZoom * value))
                                    zoom = nextZoom
                                    offset = clampedOffset(offset, zoom: nextZoom, viewport: vp)
                                }
                                .onEnded { _ in
                                    lastZoom = zoom
                                    lastOffset = offset
                                    isInteracting = false
                                }
                        )
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { resizeViewport(to: $0) }
                    }
                    .aspectRatio(cardAspect, contentMode: .fit)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                } footer: {
                    Text(FL("Drag to reposition and pinch to zoom."))
                }

                Section {
                    HStack {
                        Text(FL("Zoom"))
                        Slider(value: Binding(
                            get: { zoom },
                            set: { next in
                                zoom = next
                                lastZoom = next
                                offset = clampedOffset(offset, zoom: next, viewport: viewportSize)
                                lastOffset = offset
                            }
                        ), in: minZoom...maxZoom)
                        Text(String(format: "%.1f×", zoom))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 36, alignment: .trailing)
                    }

                    if zoom > 1.001 || offset != .zero {
                        Button(FL("Reset Crop")) {
                            withAnimation(.easeOut(duration: 0.2)) {
                                zoom = 1.0
                                lastZoom = 1.0
                                offset = .zero
                                lastOffset = .zero
                            }
                        }
                    }

                    LabeledContent(FL("Card"), value: card.displayName)
                    LabeledContent(FL("Output"), value: "1536×969 · PNG / PDF")
                }

                Section {
                    Toggle(FL("Add text"), isOn: $overlayEnabled)
                    if overlayEnabled {
                        TextField(FL("Your text"), text: $overlayText, axis: .vertical)
                            .lineLimit(1...3)
                        HStack {
                            Text(FL("Size"))
                            Slider(value: $overlaySize, in: 48...220)
                            Text("\(Int(overlaySize))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 32, alignment: .trailing)
                        }
                        ColorPicker(FL("Color"), selection: $overlayColor, supportsOpacity: false)
                        Picker(FL("Position"), selection: $overlayPosition) {
                            ForEach(TextOverlayPosition.allCases) { position in
                                Text(FL(position.rawValue)).tag(position)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                } header: {
                    Text(FL("Text Overlay"))
                }

                if card.organization.contains("Apple") {
                    Section {
                        Label(FL("Apple Card and Apple Cash render in real time with Metal and have no static artwork, so a replacement will not show."), systemImage: "exclamationmark.circle")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(FL("Crop & Preview"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(FL("Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(FL("Write")) {
                        if bulkCount != nil {
                            confirmBulk = true
                        } else {
                            renderAndCommit()
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(normalized == nil || rendering)
                    .confirmationDialog(
                        String(format: FL("Apply this artwork to all %d cards?"), bulkCount ?? 0),
                        isPresented: $confirmBulk,
                        titleVisibility: .visible
                    ) {
                        Button(FL("Apply to all cards")) { renderAndCommit() }
                        Button(FL("Cancel"), role: .cancel) {}
                    } message: {
                        Text(FL("Each card's current artwork is backed up first."))
                    }
                }
            }
        }
        .task {
            let prep = await Task.detached(priority: .userInitiated) {
                Skins.normalize(image)
            }.value
            normalized = prep
        }
    }

    private func renderAndCommit() {
        guard let img = normalized, !rendering else { return }
        rendering = true
        let z = zoom, off = offset, vp = viewportSize
        let useOverlay = overlayEnabled
        let text = overlayText
        let textSize = overlaySize
        let textColor = UIColor(overlayColor)
        let textPosition = overlayPosition
        Task {
            let png = await Task.detached(priority: .userInitiated) { () -> Data? in
                guard let cropped = Skins.cropAndRender(img, zoom: z, offset: off, viewportSize: vp, outputSize: Skins.cardSize) else {
                    return nil
                }
                guard useOverlay else { return cropped }
                return CardTextOverlay.applyingText(to: cropped, text: text,
                                                    fontSize: textSize, color: textColor,
                                                    position: textPosition) ?? cropped
            }.value
            rendering = false
            if let png {
                onApply(png)
                dismiss()
            }
        }
    }

    private func resizeViewport(to size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let previous = viewportSize
        viewportSize = size
        guard previous.width > 0, previous.height > 0 else { return }
        // Preserve the crop center when the fixed-aspect preview changes size.
        let scaled = CGSize(width: offset.width * size.width / previous.width,
                            height: offset.height * size.height / previous.height)
        offset = clampedOffset(scaled, zoom: zoom, viewport: size)
        lastOffset = offset
    }

    private func clampedOffset(_ proposed: CGSize, zoom: CGFloat, viewport: CGSize) -> CGSize {
        guard let img = normalized,
              img.size.width > 0, img.size.height > 0,
              viewport.width > 0, viewport.height > 0 else { return .zero }
        let base = max(viewport.width / img.size.width, viewport.height / img.size.height)
        let displayedW = img.size.width * base * zoom
        let displayedH = img.size.height * base * zoom
        let maxX = max(0, (displayedW - viewport.width) / 2)
        let maxY = max(0, (displayedH - viewport.height) / 2)
        return CGSize(
            width: min(maxX, max(-maxX, proposed.width)),
            height: min(maxY, max(-maxY, proposed.height))
        )
    }
}

private struct CropGridOverlay: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            Path { path in
                for i in 1...2 {
                    let x = w * CGFloat(i) / 3
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: h))
                    let y = h * CGFloat(i) / 3
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: w, y: y))
                }
            }
            .stroke(Color.white.opacity(0.45), lineWidth: 0.75)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Busy overlay

struct BusyOverlay: View {
    let title: String
    let log: [String]

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(title).font(.subheadline.weight(.medium))
                }
                if !log.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(Array(log.enumerated()), id: \.offset) { _, line in
                                Text(line).font(.caption2.monospaced()).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 150)
                }
            }
            .padding(18)
            .frame(maxWidth: 300, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 16)
        }
    }
}
