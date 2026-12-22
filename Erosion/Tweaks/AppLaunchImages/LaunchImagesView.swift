// SPDX-License-Identifier: GPL-3.0-only
//
//  LaunchImagesView.swift
//  ErosionX
//
//  App Launch Screen (SplashBoard) Snapshot Customizer:
//  Preview, export full-resolution launch image to Photos, replace with custom photo, and restore original.
//  Ported from GestaltX (GPL-3.0) and integrated with ErosionX's CSStoreEngine & unified sandbox routes.

import CoreGraphics
import Darwin
import Foundation
import ImageIO
import Photos
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

nonisolated enum LaunchArtworkImageCodec {
    nonisolated static let maximumPhoto = 32 * 1024 * 1024

    nonisolated static func dimensions(_ data: Data) throws -> (width: Int, height: Int) {
        let width: Int
        let height: Int
        if data.count >= 48, data.prefix(8) == Data([0x41, 0x41, 0x50, 0x4c, 0x0d, 0x0a, 0x1a, 0x0a]) {
            func word(_ offset: Int) -> Int {
                data[offset..<(offset + 4)].enumerated().reduce(0) { $0 | Int($1.element) << ($1.offset * 8) }
            }
            guard data[12..<16] == Data("HEAD".utf8), word(16) == 1 else { throw invalidError }
            width = word(40)
            height = word(44)
        } else {
            guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = properties[kCGImagePropertyPixelWidth] as? Int,
                  let h = properties[kCGImagePropertyPixelHeight] as? Int else {
                throw invalidError
            }
            width = w
            height = h
        }
        guard width > 0, height > 0, width <= 4096, height <= 4096 else { throw invalidError }
        return (width, height)
    }

    nonisolated static func render(_ photo: Data, width: Int, height: Int) throws -> Data {
        guard !photo.isEmpty,
              photo.count <= maximumPhoto,
              width > 0, height > 0, width <= 4096, height <= 4096,
              let source = CGImageSourceCreateWithData(photo as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let sourceWidth = properties[kCGImagePropertyPixelWidth] as? Int,
              let sourceHeight = properties[kCGImagePropertyPixelHeight] as? Int,
              sourceWidth > 0, sourceHeight > 0, sourceWidth <= 15000, sourceHeight <= 15000,
              sourceWidth * sourceHeight <= 120_000_000,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: max(width, height),
                  kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: width * 4,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            throw invalidError
        }

        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let scale = max(CGFloat(width) / CGFloat(image.width), CGFloat(height) / CGFloat(image.height))
        let w = CGFloat(image.width) * scale
        let h = CGFloat(image.height) * scale
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: (CGFloat(width) - w) / 2, y: (CGFloat(height) - h) / 2, width: w, height: h))
        guard let result = context.makeImage() else { throw invalidError }
        return try encodePNG(result)
    }

    nonisolated static func preview(_ data: Data) -> Data? {
        guard let size = try? dimensions(data) else { return nil }
        if data.prefix(4) == Data([0x41, 0x41, 0x50, 0x4c]), let image = UIImage(data: data)?.cgImage {
            return try? encodePNG(image)
        }
        let ratio = min(1.0, 900.0 / Double(max(size.width, size.height)))
        return try? render(
            data,
            width: max(1, Int(Double(size.width) * ratio)),
            height: max(1, Int(Double(size.height) * ratio))
        )
    }

    nonisolated static func exportFullPNG(_ data: Data) -> Data? {
        guard (try? dimensions(data)) != nil else { return nil }
        if let image = UIImage(data: data)?.cgImage {
            return try? encodePNG(image)
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return nil
        }
        return try? encodePNG(image)
    }

    nonisolated private static func encodePNG(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw invalidError
        }
        CGImageDestinationAddImage(output, image, nil)
        guard CGImageDestinationFinalize(output) else { throw invalidError }
        return data as Data
    }

    nonisolated private static var invalidError: ErosionCustomizationError {
        ErosionCustomizationError(
            LocalizationManager.isEnglish
                ? "This image format could not be processed. Please choose another image."
                : "无法解析该图片格式，请重新选择其他图片。"
        )
    }
}

nonisolated final class PinnedLaunchSnapshotDir {
    nonisolated struct SnapshotFile: Sendable {
        let data: Data
        let device: UInt64
        let inode: UInt64
        let mode: mode_t
        let protection: Int32?
    }

    nonisolated static let maximumFile = 20 * 1024 * 1024
    private let descriptors: [Int32]
    private let components: [String]
    private let identifier: String
    private var directoryFD: Int32 { descriptors.last! }

    nonisolated init(containerURL: URL, identifier: String) throws {
        self.identifier = identifier
        let parts = ["Library", "SplashBoard", "Snapshots", "\(identifier) - {DEFAULT GROUP}"]
        var handles: [Int32] = []
        do {
            let root = open(containerURL.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard root >= 0 else { throw Self.posixError() }
            handles.append(root)
            for part in parts {
                let child = openat(handles.last!, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard child >= 0 else { throw Self.posixError() }
                handles.append(child)
            }
        } catch {
            handles.forEach { close($0) }
            throw error
        }
        self.descriptors = handles
        self.components = parts
    }

    deinit {
        descriptors.forEach { close($0) }
    }

    nonisolated static func validSnapshotName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\\") && !name.contains("\0")
            && name.utf8.count <= 255
            && ["ktx", "png", "jpg", "jpeg"].contains((name as NSString).pathExtension.lowercased())
    }

    nonisolated static func hasLaunchSnapshots(at containerURL: URL, identifier: String) -> Int {
        guard let dir = try? PinnedLaunchSnapshotDir(containerURL: containerURL, identifier: identifier),
              let names = try? dir.snapshotNames() else {
            return 0
        }
        return names.count
    }

    nonisolated func snapshotNames() throws -> [String] {
        let duplicate = dup(directoryFD)
        guard duplicate >= 0 else { throw Self.posixError() }
        guard let stream = fdopendir(duplicate) else {
            close(duplicate)
            throw Self.posixError()
        }
        defer { closedir(stream) }
        rewinddir(stream)
        var names: [String] = []
        var count = 0
        errno = 0
        while let entry = readdir(stream) {
            count += 1
            guard count <= 256 else { break }
            let cap = MemoryLayout.size(ofValue: entry.pointee.d_name)
            let name = withUnsafePointer(to: &entry.pointee.d_name) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: cap) { String(cString: $0) }
            }
            if Self.validSnapshotName(name) {
                names.append(name)
            }
            errno = 0
        }
        return names.sorted()
    }

    nonisolated func readSnapshot(_ name: String) throws -> SnapshotFile? {
        guard Self.validSnapshotName(name) else { throw Self.changedError }
        let fd = openat(directoryFD, name, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        if fd < 0, errno == ENOENT { return nil }
        guard fd >= 0 else { throw Self.posixError() }
        defer { close(fd) }
        var info = stat(), after = stat()
        guard fstat(fd, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size > 0,
              info.st_size <= Self.maximumFile else {
            throw Self.changedError
        }
        let data = try FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: Self.maximumFile + 1) ?? Data()
        guard data.count == info.st_size,
              fstat(fd, &after) == 0,
              after.st_size == info.st_size,
              after.st_mtimespec.tv_sec == info.st_mtimespec.tv_sec,
              after.st_mtimespec.tv_nsec == info.st_mtimespec.tv_nsec else {
            throw Self.changedError
        }
        var protection: Int32?
        #if os(iOS)
        let prot = fcntl(fd, F_GETPROTECTIONCLASS)
        if prot >= 0 { protection = prot }
        #endif
        return SnapshotFile(
            data: data,
            device: UInt64(UInt32(bitPattern: info.st_dev)),
            inode: UInt64(info.st_ino),
            mode: info.st_mode & 0o777,
            protection: protection
        )
    }

    nonisolated func readBackup(_ name: String) throws -> ContainerOriginalsHelper.Backup? {
        try validateHierarchy()
        return try ContainerOriginalsHelper.read(
            in: directoryFD,
            name: name,
            app: identifier,
            kind: "launch",
            path: name,
            limit: Self.maximumFile
        )
    }

    nonisolated func saveOriginalBackup(_ name: String, file: SnapshotFile, replacement: Data) throws {
        try validateHierarchy()
        _ = try ContainerOriginalsHelper.prepare(
            in: directoryFD,
            name: name,
            app: identifier,
            kind: "launch",
            path: name,
            original: file.data,
            mode: file.mode,
            protection: file.protection,
            current: file.data,
            replacement: replacement,
            limit: Self.maximumFile
        )
    }

    nonisolated func replaceSnapshot(
        _ name: String,
        expected: SnapshotFile,
        data: Data,
        mode: mode_t? = nil,
        protection: Int32? = nil
    ) throws {
        guard data.count <= Self.maximumFile,
              let current = try readSnapshot(name),
              current.device == expected.device,
              current.inode == expected.inode,
              current.data == expected.data else {
            throw Self.changedError
        }
        try validateHierarchy()
        let temporary = ".ErosionX-\(UUID().uuidString)"
        let fd = openat(directoryFD, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Self.posixError() }
        defer { close(fd); unlinkat(directoryFD, temporary, 0) }
        try data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let count = Darwin.write(fd, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw Self.posixError() }
                offset += count
            }
        }
        guard fchmod(fd, mode ?? current.mode) == 0 else { throw Self.posixError() }
        #if os(iOS)
        if let value = protection ?? current.protection {
            guard fcntl(fd, F_SETPROTECTIONCLASS, value) == 0 else { throw Self.posixError() }
        }
        #endif
        guard fsync(fd) == 0 else { throw Self.posixError() }
        try validateHierarchy()
        guard let latest = try readSnapshot(name),
              latest.inode == expected.inode,
              latest.device == expected.device,
              latest.data == expected.data else {
            throw Self.changedError
        }
        guard renameat(directoryFD, temporary, directoryFD, name) == 0 else { throw Self.posixError() }
        guard try readSnapshot(name)?.data == data else { throw Self.changedError }
    }

    nonisolated private func validateHierarchy() throws {
        for (idx, part) in components.enumerated() {
            var pathSt = stat(), pinnedSt = stat()
            guard fstatat(descriptors[idx], part, &pathSt, AT_SYMLINK_NOFOLLOW) == 0,
                  fstat(descriptors[idx + 1], &pinnedSt) == 0,
                  (pathSt.st_mode & S_IFMT) == S_IFDIR,
                  pathSt.st_dev == pinnedSt.st_dev,
                  pathSt.st_ino == pinnedSt.st_ino else {
                throw Self.changedError
            }
        }
    }

    nonisolated private static var changedError: ErosionCustomizationError {
        ErosionCustomizationError(
            LocalizationManager.isEnglish
                ? "The launch image files changed concurrently. Refresh and try again."
                : "启动图缓存文件在操作期间发生变化，请刷新后重试。"
        )
    }

    nonisolated private static func posixError() -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
}

struct LaunchImageAppItem: Identifiable, Hashable {
    let id: String
    let bundleID: String
    let displayName: String
    let containerPath: String
    let snapshotCount: Int
}

struct LaunchImagesView: View {
    @State private var apps: [LaunchImageAppItem] = []
    @State private var isScanning = false
    @State private var searchText = ""
    @State private var includeSystemApps = false

    private var filteredApps: [LaunchImageAppItem] {
        guard !searchText.isEmpty else { return apps }
        return apps.filter {
            $0.displayName.localizedCaseInsensitiveContains(searchText) ||
            $0.bundleID.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        List {
            Section {
                Toggle(Bi("包含系统内置应用", "Include Apple System Apps"), isOn: $includeSystemApps)
                    .onChange(of: includeSystemApps) { _, _ in
                        scanLaunchApps(forceRefresh: false)
                    }
            } footer: {
                Text(Bi(
                    "仅展示已生成 SplashBoard 启动快照缓存的应用。若目标应用未显示，请先打开该应用一次并上滑关闭后台，再点击右上角刷新；iOS 系统更新应用时可能会自动刷新启动图。",
                    "Only apps with cached SplashBoard launch snapshots are listed. If an app is missing, open and close it once, then refresh."
                ))
            }

            Section {
                if isScanning {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(Bi("正在扫描应用启动图快照…", "Scanning app launch snapshots…"))
                            .foregroundStyle(.secondary)
                    }
                } else if filteredApps.isEmpty {
                    ContentUnavailableView(
                        Bi("未找到可修改的启动图", "No Launch Images Found"),
                        systemImage: "app.badge",
                        description: Text(Bi("打开目标应用一次后再回来刷新列表。", "Open the target app once, then refresh."))
                    )
                } else {
                    ForEach(filteredApps) { item in
                        NavigationLink {
                            LaunchImageEditorView(app: item)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.displayName)
                                        .font(.body.weight(.medium))
                                        .lineLimit(1)
                                    Text(item.bundleID)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 6)
                                Text("\(item.snapshotCount)")
                                    .font(.caption.monospacedDigit())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    }
                }
            } header: {
                HeaderLabel(
                    Bi("可定制启动图应用 (\(filteredApps.count))", "Apps with Launch Images (\(filteredApps.count))"),
                    symbol: "app.badge"
                )
            }
        }
        .navigationTitle(Bi("应用启动图定制", "App Launch Images"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: Bi("搜索应用名称或 Bundle ID", "Search app name or Bundle ID"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    scanLaunchApps(forceRefresh: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isScanning)
            }
        }
        .onAppear {
            if apps.isEmpty && !isScanning {
                scanLaunchApps(forceRefresh: false)
            }
        }
    }

    private func scanLaunchApps(forceRefresh: Bool) {
        guard !isScanning else { return }
        let wantSystem = includeSystemApps
        let ownBID = Bundle.main.bundleIdentifier ?? "com.altion.ErosionX"
        isScanning = true

        Task {
            let discovered: [LaunchImageAppItem] = await Task.detached(priority: .userInitiated) {
                if forceRefresh {
                    CSStoreEngine.shared.invalidate()
                }
                let rawPaths = fsHandlers.getDirPaths(FSURL.appContainers.path, forceRefresh: forceRefresh)
                var list: [LaunchImageAppItem] = []
                for rawPath in rawPaths {
                    let url = URL(fileURLWithPath: rawPath)
                    if let fastBID = CSStoreEngine.shared.bundleID(forContainerPath: url.path, allowDiscovery: false) {
                        if fastBID == ownBID { continue }
                        if !wantSystem && fastBID.hasPrefix("com.apple.") { continue }
                    }
                    guard let bid = getBIDFromXattr(url), !bid.isEmpty, bid != ownBID else { continue }
                    if !wantSystem && bid.hasPrefix("com.apple.") { continue }

                    let wasActive = wq.hasActiveAccess(path: url.path)
                    guard wq.grantAccess(path: url.path, requireWrite: false).0 else { continue }
                    let count = PinnedLaunchSnapshotDir.hasLaunchSnapshots(at: url, identifier: bid)
                    if !wasActive {
                        wq.releaseAccess(path: url.path)
                    }
                    guard count > 0 else { continue }

                    let shortName: String
                    if let known = AppContainerDirectoryHelper.knownAppNames[bid]?.loc {
                        shortName = known
                    } else if let csName = CSStoreEngine.shared.localizedName(forBundleID: bid), !csName.isEmpty {
                        shortName = csName
                    } else {
                        shortName = bid
                    }
                    list.append(LaunchImageAppItem(
                        id: bid,
                        bundleID: bid,
                        displayName: shortName,
                        containerPath: url.path,
                        snapshotCount: count
                    ))
                }
                list.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
                return list
            }.value

            apps = discovered
            isScanning = false
        }
    }
}

private struct LoadedLaunchState: Sendable {
    let count: Int
    let canRestore: Bool
    let previewData: Data?
    let width: Int
    let height: Int
}

struct LaunchImageEditorView: View {
    let app: LaunchImageAppItem

    @State private var state: LoadedLaunchState?
    @State private var draftPhotoData: Data?
    @State private var previewData: Data?
    @State private var pickerItem: PhotosPickerItem?
    @State private var isBusy = false

    var body: some View {
        List {
            Section {
                HStack {
                    Spacer()
                    Group {
                        if let data = previewData, let uiImg = UIImage(data: data) {
                            Image(uiImage: uiImg)
                                .resizable()
                                .scaledToFill()
                        } else {
                            RoundedRectangle(cornerRadius: 18)
                                .fill(Color(.tertiarySystemFill))
                                .overlay {
                                    Image(systemName: "photo")
                                        .font(.largeTitle)
                                        .foregroundStyle(.secondary)
                                }
                        }
                    }
                    .frame(
                        width: 184,
                        height: min(410, max(120, 184 * CGFloat(state?.height ?? 2) / CGFloat(max(state?.width ?? 1, 1))))
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18)
                            .strokeBorder(Color.secondary.opacity(0.25), lineWidth: 1)
                    )
                    Spacer()
                }
                .padding(.vertical, 8)

                if let state {
                    LabeledContent(Bi("快照分辨率", "Resolution"), value: "\(state.width) × \(state.height)")
                    LabeledContent(Bi("缓存快照数量", "Snapshot Count"), value: "\(state.count)")
                    LabeledContent(
                        Bi("备份状态", "Original Backup"),
                        value: state.canRestore ? Bi("已备份原厂快照（可还原）", "Backed Up (Restorable)") : Bi("当前为原始状态", "Original / Unmodified")
                    )
                }
            } header: {
                HeaderLabel(app.displayName, symbol: "iphone")
            }

            Section {
                PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                    Label(Bi("从相册选择新启动图", "Choose New Image from Photos"), systemImage: "photo.badge.plus")
                }
                .disabled(isBusy || state == nil)

                if draftPhotoData != nil {
                    Button {
                        applyReplacement()
                    } label: {
                        Label(Bi("写入并替换启动图", "Apply Custom Launch Image"), systemImage: "checkmark.circle.fill")
                    }
                    .disabled(isBusy)

                    Button(role: .destructive) {
                        draftPhotoData = nil
                        previewData = state?.previewData
                    } label: {
                        Label(Bi("放弃所选草稿", "Discard Draft"), systemImage: "xmark.circle")
                    }
                    .disabled(isBusy)
                }

                Button {
                    saveCurrentToPhotos()
                } label: {
                    Label(Bi("将当前启动图以原尺寸存入相册", "Save Current Launch Image to Photos"), systemImage: "square.and.arrow.down")
                }
                .disabled(isBusy || state == nil)

                if state?.canRestore == true {
                    Button(role: .destructive) {
                        restoreOriginals()
                    } label: {
                        Label(Bi("一键还原原厂启动图", "Restore Original Launch Image"), systemImage: "arrow.uturn.backward")
                    }
                    .disabled(isBusy)
                }
            } header: {
                HeaderLabel(Bi("操作", "Actions"), symbol: "wand.and.stars")
            } footer: {
                Text(Bi(
                    "写入前会自动在快照同目录生成带 SHA-256 校验的 .bak 原厂备份。替换完成后请将该应用从后台上滑关闭再重新打开即可看到效果。",
                    "A SHA-256 verified .bak original backup is created beside each snapshot before writing. Close and reopen the target app afterward."
                ))
            }
        }
        .navigationTitle(app.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if isBusy {
                    ProgressView()
                } else {
                    Button {
                        Task { await reloadState() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
        .task {
            await reloadState()
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            pickerItem = nil
            Task { await pickDraft(item) }
        }
    }

    private func reloadState() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        let cPath = app.containerPath
        let bid = app.bundleID
        do {
            let loaded: LoadedLaunchState = try await Task.detached(priority: .userInitiated) {
                let grant = wq.grantAccess(path: cPath, requireWrite: false)
                guard grant.0 else { throw ErosionCustomizationError(grant.2) }
                let dir = try PinnedLaunchSnapshotDir(containerURL: URL(fileURLWithPath: cPath), identifier: bid)
                let names = try dir.snapshotNames()
                var canRestore = false
                var preview: Data?
                var w = 1, h = 2
                for name in names {
                    guard let file = try dir.readSnapshot(name) else { continue }
                    let dims = try LaunchArtworkImageCodec.dimensions(file.data)
                    if preview == nil {
                        preview = LaunchArtworkImageCodec.preview(file.data)
                        w = dims.width
                        h = dims.height
                    }
                    if let bak = try dir.readBackup(name), bak.matches(file.data), file.data != bak.data {
                        canRestore = true
                    }
                }
                return LoadedLaunchState(count: names.count, canRestore: canRestore, previewData: preview, width: w, height: h)
            }.value
            state = loaded
            if draftPhotoData == nil {
                previewData = loaded.previewData
            }
        } catch {
            Alertinator.shared.alert(title: Bi("读取启动图失败", "Failed to Read Launch Image"), body: error.localizedDescription)
        }
    }

    private func pickDraft(_ item: PhotosPickerItem) async {
        guard let state, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            guard let raw = try await item.loadTransferable(type: Data.self),
                  raw.count <= LaunchArtworkImageCodec.maximumPhoto else {
                throw ErosionCustomizationError(Bi("图片体积过大或无法读取。", "Image is too large or unreadable."))
            }
            let targetW = state.width
            let targetH = state.height
            let thumb = try await Task.detached(priority: .userInitiated) {
                let ratio = min(1.0, 900.0 / Double(max(targetW, targetH)))
                return try LaunchArtworkImageCodec.render(
                    raw,
                    width: max(1, Int(Double(targetW) * ratio)),
                    height: max(1, Int(Double(targetH) * ratio))
                )
            }.value
            draftPhotoData = raw
            previewData = thumb
        } catch {
            Alertinator.shared.alert(title: Bi("加载图片失败", "Failed to Load Image"), body: error.localizedDescription)
        }
    }

    private func applyReplacement() {
        guard let photo = draftPhotoData, !isBusy else { return }
        isBusy = true
        let cPath = app.containerPath
        let bid = app.bundleID
        Task {
            do {
                let count: Int = try await Task.detached(priority: .userInitiated) {
                    let grant = wq.grantAccess(path: cPath, requireWrite: true)
                    guard grant.0 else { throw ErosionCustomizationError(grant.2) }
                    let dir = try PinnedLaunchSnapshotDir(containerURL: URL(fileURLWithPath: cPath), identifier: bid)
                    let names = try dir.snapshotNames()
                    guard !names.isEmpty else {
                        throw ErosionCustomizationError(Bi("未找到可替换的启动快照。", "No launch snapshots found."))
                    }
                    var before: [String: PinnedLaunchSnapshotDir.SnapshotFile] = [:]
                    var rendered: [String: Data] = [:]
                    for name in names {
                        guard let file = try dir.readSnapshot(name) else { continue }
                        let dims = try LaunchArtworkImageCodec.dimensions(file.data)
                        let png = try LaunchArtworkImageCodec.render(photo, width: dims.width, height: dims.height)
                        before[name] = file
                        rendered[name] = png
                    }
                    for (name, file) in before {
                        try dir.saveOriginalBackup(name, file: file, replacement: rendered[name]!)
                    }
                    for name in rendered.keys.sorted() {
                        try dir.replaceSnapshot(name, expected: before[name]!, data: rendered[name]!)
                    }
                    return rendered.count
                }.value

                draftPhotoData = nil
                isBusy = false
                Haptic.shared.play(.soft)
                await reloadState()
                Alertinator.shared.alert(
                    title: Bi("启动图替换成功", "Launch Image Replaced"),
                    body: Bi(
                        "已安全替换 \(count) 张启动快照（原厂文件已自动备份）。请上滑关闭「\(app.displayName)」后台并重新打开查看新启动图。",
                        "Replaced \(count) launch snapshot(s). Force-close and reopen \(app.displayName) to view it."
                    )
                )
            } catch {
                isBusy = false
                Alertinator.shared.alert(title: Bi("替换启动图失败", "Failed to Apply Launch Image"), body: error.localizedDescription)
            }
        }
    }

    private func restoreOriginals() {
        guard !isBusy else { return }
        isBusy = true
        let cPath = app.containerPath
        let bid = app.bundleID
        Task {
            do {
                let restoredCount: Int = try await Task.detached(priority: .userInitiated) {
                    let grant = wq.grantAccess(path: cPath, requireWrite: true)
                    guard grant.0 else { throw ErosionCustomizationError(grant.2) }
                    let dir = try PinnedLaunchSnapshotDir(containerURL: URL(fileURLWithPath: cPath), identifier: bid)
                    var count = 0
                    for name in try dir.snapshotNames() {
                        guard let current = try dir.readSnapshot(name),
                              let bak = try dir.readBackup(name),
                              bak.matches(current.data),
                              bak.data != current.data else { continue }
                        _ = try LaunchArtworkImageCodec.dimensions(bak.data)
                        try dir.replaceSnapshot(name, expected: current, data: bak.data, mode: bak.mode, protection: bak.protection)
                        count += 1
                    }
                    return count
                }.value

                draftPhotoData = nil
                isBusy = false
                Haptic.shared.play(.soft)
                await reloadState()
                Alertinator.shared.alert(
                    title: Bi("已还原原厂启动图", "Restored Original Launch Image"),
                    body: Bi("已成功还原 \(restoredCount) 张原厂启动图快照。", "Restored \(restoredCount) launch snapshot(s).")
                )
            } catch {
                isBusy = false
                Alertinator.shared.alert(title: Bi("还原启动图失败", "Restore Failed"), body: error.localizedDescription)
            }
        }
    }

    private func saveCurrentToPhotos() {
        guard !isBusy else { return }
        isBusy = true
        let cPath = app.containerPath
        let bid = app.bundleID
        Task {
            do {
                let pngData: Data = try await Task.detached(priority: .userInitiated) {
                    let grant = wq.grantAccess(path: cPath, requireWrite: false)
                    guard grant.0 else { throw ErosionCustomizationError(grant.2) }
                    let dir = try PinnedLaunchSnapshotDir(containerURL: URL(fileURLWithPath: cPath), identifier: bid)
                    for name in try dir.snapshotNames() {
                        if let file = try dir.readSnapshot(name),
                           let png = LaunchArtworkImageCodec.exportFullPNG(file.data) {
                            return png
                        }
                    }
                    throw ErosionCustomizationError(Bi("未找到可导出的启动图快照。", "No exportable launch image found."))
                }.value

                var auth = PHPhotoLibrary.authorizationStatus(for: .addOnly)
                if auth == .notDetermined {
                    auth = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                }
                if auth == .authorized || auth == .limited {
                    try await PHPhotoLibrary.shared().performChanges {
                        let req = PHAssetCreationRequest.forAsset()
                        let opts = PHAssetResourceCreationOptions()
                        opts.originalFilename = "\(bid.prefix(100))-launch.png"
                        req.addResource(with: .photo, data: pngData, options: opts)
                    }
                    isBusy = false
                    Haptic.shared.play(.soft)
                    Alertinator.shared.alert(
                        title: Bi("已保存到相册", "Saved to Photos"),
                        body: Bi("当前启动图已按原始像素分辨率保存至系统相册。", "Full-resolution launch image saved to Photos.")
                    )
                } else {
                    let tmpURL = fm.temporaryDirectory.appendingPathComponent("\(bid)-launch.png")
                    try pngData.write(to: tmpURL, options: .atomic)
                    isBusy = false
                    presentShareSheet(with: tmpURL)
                }
            } catch {
                isBusy = false
                Alertinator.shared.alert(title: Bi("导出启动图失败", "Export Failed"), body: error.localizedDescription)
            }
        }
    }
}
