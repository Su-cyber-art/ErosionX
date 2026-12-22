// SPDX-License-Identifier: GPL-3.0-only
// Preview PNGs named after bundle identifiers before applying a theme.
import SwiftUI
import ImageIO
import UniformTypeIdentifiers

nonisolated struct IconImport: Identifiable {
    let id: String
    var title: String
    let png: Data

    /// Downsample while the picker URL is scoped. Keep only the rendered icon in memory.
    static func read(_ urls: [URL], titles: [String: String]) throws -> [IconImport] {
        var seen = Set<String>()
        var icons: [IconImport] = []
        for url in urls {
            try Task.checkCancellation()
            let id = url.deletingPathExtension().lastPathComponent
            guard IconLayout.validBundleID(id), seen.insert(id.lowercased()).inserted else {
                throw IconThemeError.invalidInput(FL("Invalid or duplicate Bundle ID") + " · " + id)
            }
            let png = try autoreleasepool {
                let scoped = url.startAccessingSecurityScopedResource()
                defer {
                    if scoped {
                        url.stopAccessingSecurityScopedResource()
                    }
                }
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 512,
                ]
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      CGImageSourceGetType(source) as String? == UTType.png.identifier,
                      let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
                      let data = Skins.png(from: UIImage(cgImage: cg), size: CGSize(width: 256, height: 256)) else {
                    throw IconThemeError.invalidInput(FL("Cannot read PNG") + " · " + url.lastPathComponent)
                }
                return data
            }
            let title = titles[id] ?? IconThemeStore.friendlyName(for: id)
            icons.append(IconImport(id: id, title: title, png: png))
        }
        return icons
    }
}

struct IconBatchView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: IconThemeModel
    @State private var picking = false
    @State private var reading = false
    @State private var icons: [IconImport] = []
    @State private var hideOriginal = true
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(FL("Select PNG files")) {
                        picking = true
                    }
                    .disabled(reading)
                    if reading {
                        ProgressView()
                    }
                    Toggle(FL("Auto-hide original app & replace in place"), isOn: $hideOriginal)
                } footer: {
                    Text(FL("Select PNGs named by Bundle ID, for example com.apple.Maps.png. Review titles before applying."))
                }
                if let failure {
                    Text(failure).foregroundStyle(.red)
                }
                ForEach($icons) { $icon in
                    HStack {
                        IconThumb(data: icon.png)
                        VStack(alignment: .leading) {
                            TextField(FL("Title"), text: $icon.title)
                            Text(icon.id).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { offsets in
                    icons.remove(atOffsets: offsets)
                }
            }
            .navigationTitle(FL("Import icon theme"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(FL("Cancel")) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(FL("Apply") + " (\(icons.count))") {
                        let selected = icons
                        let hide = hideOriginal
                        dismiss()
                        Task {
                            await model.applyBatch(selected, hideOriginal: hide)
                        }
                    }
                    .disabled(reading || model.busy || icons.isEmpty || icons.contains {
                        $0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    })
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.png], allowsMultipleSelection: true) { result in
                reading = true
                icons = []
                failure = nil
                var titles: [String: String] = [:]
                for record in model.records {
                    titles[record.bundleID] = record.title
                }
                let existing = titles
                Task {
                    defer { reading = false }
                    do {
                        let urls = try result.get()
                        icons = try await Task.detached(priority: .userInitiated) {
                            try IconImport.read(urls, titles: existing)
                        }.value
                    } catch {
                        failure = error.localizedDescription
                    }
                }
            }
        }
    }
}
