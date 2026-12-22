// SPDX-License-Identifier: GPL-3.0-only
//
//  CarPlayWallpaperStore.swift
//  Overwrites CarPlay wallpaper cache (.cpbitmap) files in place via Hotd0g,
//  rendering user photos into each slot's exact original geometry and backing
//  up untouched originals before the first edit.
//  Reference architecture: CarCanvas (leminlimez/CarCanvas).
//

import Foundation
import Darwin
import CoreGraphics
import ImageIO
import UIKit

nonisolated struct CarPlayWallpaperItem: Identifiable, Hashable {
    enum Appearance: String { case dark, light, unknown }
    let path: String
    let fileName: String
    let appearance: Appearance
    let bytes: Int
    var id: String { path }
}

nonisolated enum CarPlayWallpaperStore {
    static let bundleID = "com.apple.CarPlayWallpaper"
    static let cacheRelative = "Library/Caches/MappedImageCache/com.apple.CarPlayApp.wallpaper-images"
    private static let appContainers = "/private/var/mobile/Containers/Data/Application"
    private static let filePattern = #"^CARWallpaper[A-Za-z]+-(Dark|Light)(-\d+)?\.cpbitmap$"#
    private static let fm = FileManager.default
    private static let cacheLock = NSLock()
    private static var cachedDir: String?

    // MARK: - Discovery

    static func locateCacheDir(log: (String) -> Void = { _ in }) throws -> String {
        try Hotd0g.grant(appContainers)

        cacheLock.lock()
        let remembered = cachedDir
        cacheLock.unlock()
        if let remembered, dirExists(remembered) {
            return remembered
        }

        let uuids = Hotd0g.listDirectory(appContainers)
        // Fast pass: parent grant on Data/Application covers the entire subtree without 200 XPC calls.
        for uuid in uuids {
            let dir = appContainers + "/" + uuid + "/" + cacheRelative
            if dirExists(dir) {
                cacheLock.lock()
                cachedDir = dir
                cacheLock.unlock()
                log("found CarPlay cache: \(uuid)")
                return dir
            }
        }
        // Fallback pass: only if EACCES/EPERM prevented traversing a container without an explicit grant.
        for uuid in uuids {
            let container = appContainers + "/" + uuid
            let metaPath = container + "/.com.apple.mobile_container_manager.metadata.plist"
            if let metaData = (try? Hotd0g.readOptional(metaPath)) ?? nil,
               let plist = try? PropertyListSerialization.propertyList(from: metaData, options: [], format: nil) as? [String: Any],
               (plist["MCMMetadataIdentifier"] as? String) == bundleID {
                try? Hotd0g.grant(container)
                let dir = container + "/" + cacheRelative
                if dirExists(dir) {
                    cacheLock.lock()
                    cachedDir = dir
                    cacheLock.unlock()
                    log("found CarPlay cache via container metadata: \(uuid)")
                    return dir
                }
            }
        }
        throw CarPlayError.cacheNotFound
    }

    private static func dirExists(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0 && (st.st_mode & S_IFMT) == S_IFDIR
    }

    static func list(log: (String) -> Void = { _ in }) throws -> [CarPlayWallpaperItem] {
        let dir = try locateCacheDir(log: log)
        guard let regex = try? NSRegularExpression(pattern: filePattern) else { return [] }
        let names = Hotd0g.listDirectory(dir)
        var items: [CarPlayWallpaperItem] = []
        for name in names {
            let range = NSRange(name.startIndex..., in: name)
            guard regex.firstMatch(in: name, range: range) != nil else { continue }
            let path = dir + "/" + name
            var st = stat()
            guard lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { continue }
            let appearance: CarPlayWallpaperItem.Appearance =
                name.contains("-Dark") ? .dark : (name.contains("-Light") ? .light : .unknown)
            items.append(CarPlayWallpaperItem(path: path, fileName: name,
                                              appearance: appearance, bytes: Int(st.st_size)))
        }
        log("CarPlay cache files: \(items.count)")
        return items
    }

    // MARK: - Backups (app Documents)

    private static var backupDir: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Facet/CarPlayWallpaperBackups", isDirectory: true)
    }

    private static func backupURL(_ fileName: String) -> URL {
        backupDir.appendingPathComponent((fileName as NSString).lastPathComponent)
    }

    static func hasBackup(_ fileName: String) -> Bool {
        fm.fileExists(atPath: backupURL(fileName).path)
    }

    static var hasAnyBackup: Bool {
        ((try? fm.contentsOfDirectory(atPath: backupDir.path)) ?? []).contains { $0.hasSuffix(".cpbitmap") }
    }

    static var backedUpCount: Int {
        ((try? fm.contentsOfDirectory(atPath: backupDir.path)) ?? []).filter { $0.hasSuffix(".cpbitmap") }.count
    }

    private static func backUpOnce(original: Data, fileName: String) throws {
        guard !hasBackup(fileName) else { return }
        try fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
        let dest = backupURL(fileName)
        try original.write(to: dest, options: .atomic)
        guard (try? Data(contentsOf: dest)) == original else {
            throw CarPlayError.backupFailed
        }
    }

    // MARK: - Apply

    /// Renders `imageData` into the exact geometry of `item`'s existing `.cpbitmap`
    /// and overwrites it in place (`O_WRONLY | O_TRUNC` + `fsync` + readback verify).
    static func apply(imageData: Data, to item: CarPlayWallpaperItem,
                      order: CPBitmapTemplate.ChannelOrder,
                      log: (String) -> Void = { _ in }) throws {
        let dir = try locateCacheDir(log: log)
        let safeName = (item.fileName as NSString).lastPathComponent
        let path = dir + "/" + safeName
        guard let original = try Hotd0g.readOptional(path), !original.isEmpty else {
            throw CarPlayError.cacheNotFound
        }

        let url = URL(fileURLWithPath: path)
        guard let pixelSize = CPBitmapTemplate.pixelSize(original) ?? pixelSizeViaSystem(url) else {
            throw CarPlayError.renderFailed
        }
        guard let image = decodedImage(imageData, fitting: pixelSize) else {
            throw CarPlayError.renderFailed
        }

        let payload = try encode(image, original: original, pixelSize: pixelSize, order: order, log: log)
        guard CPBitmapTemplate.hasCPBitmapSignature(payload),
              CPBitmapTemplate.pixelSize(payload) == pixelSize else {
            throw CarPlayError.renderFailed
        }
        try backUpOnce(original: original, fileName: safeName)

        try? Hotd0g.grant(dir)
        do {
            try Hotd0g.writeVerified(path, payload, creating: false)
        } catch {
            throw CarPlayError.io(error.localizedDescription)
        }
        log("overwrote + verified \(safeName) (\(payload.count) bytes)")
    }

    private static func encode(_ image: CGImage, original: Data, pixelSize: CGSize,
                               order: CPBitmapTemplate.ChannelOrder, log: (String) -> Void) throws -> Data {
        if CCBitmapWriterIsAvailable() {
            let tmp = fm.temporaryDirectory.appendingPathComponent("cp-\(UUID().uuidString).cpbitmap")
            defer { try? fm.removeItem(at: tmp) }
            var err: NSError?
            if CCWriteCPBitmap(image, tmp, &err),
               let data = try? Data(contentsOf: tmp),
               CPBitmapTemplate.hasCPBitmapSignature(data),
               CPBitmapTemplate.pixelSize(data) == pixelSize {
                return data
            }
            log("system CPBitmap writer unavailable/mismatch; using template renderer")
        }
        let template = try CPBitmapTemplate.parse(original)
        guard pixelSize == CGSize(width: CGFloat(template.width), height: CGFloat(template.height)) else {
            throw CarPlayError.renderFailed
        }
        return try template.render(image: image, order: order)
    }

    // MARK: - Restore

    static func restore(_ item: CarPlayWallpaperItem, log: (String) -> Void = { _ in }) throws {
        let dir = try locateCacheDir(log: log)
        let safeName = (item.fileName as NSString).lastPathComponent
        let path = dir + "/" + safeName
        let bak = backupURL(safeName)
        guard let data = try? Data(contentsOf: bak),
              !data.isEmpty,
              CPBitmapTemplate.hasCPBitmapSignature(data),
              CPBitmapTemplate.pixelSize(data) != nil else {
            throw CarPlayError.backupFailed
        }
        try? Hotd0g.grant(dir)
        do {
            try Hotd0g.writeVerified(path, data, creating: false)
        } catch {
            throw CarPlayError.io(error.localizedDescription)
        }
        try? fm.removeItem(at: bak)
        log("restored \(safeName)")
    }

    static func restoreAll(log: (String) -> Void = { _ in }) throws -> Int {
        let dir = try locateCacheDir(log: log)
        try? Hotd0g.grant(dir)
        let files = ((try? fm.contentsOfDirectory(atPath: backupDir.path)) ?? []).filter { $0.hasSuffix(".cpbitmap") }
        var restored = 0
        for name in files {
            let safeName = (name as NSString).lastPathComponent
            let path = dir + "/" + safeName
            let bak = backupURL(safeName)
            guard Hotd0g.fileExists(path),
                  let data = try? Data(contentsOf: bak),
                  !data.isEmpty,
                  CPBitmapTemplate.hasCPBitmapSignature(data),
                  CPBitmapTemplate.pixelSize(data) != nil else { continue }
            do {
                try Hotd0g.writeVerified(path, data, creating: false)
            } catch {
                throw CarPlayError.io(error.localizedDescription)
            }
            try? fm.removeItem(at: bak)
            restored += 1
            log("restored \(safeName)")
        }
        return restored
    }

    // MARK: - Image helpers

    private static func pixelSizeViaSystem(_ url: URL) -> CGSize? {
        var err: NSError?
        guard let image = CCCopyCPBitmapImage(url, &err) else { return nil }
        return CGSize(width: CGFloat(image.width), height: CGFloat(image.height))
    }

    private static func decodedImage(_ data: Data, fitting size: CGSize) -> CGImage? {
        guard size.width >= 1, size.height >= 1, size.width <= 16_384, size.height <= 16_384,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let photo = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: min(max(Int(size.width), Int(size.height)) * 2, 16_384)
              ] as CFDictionary) else { return nil }
        let w = Int(size.width), h = Int(size.height)
        guard let ctx = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .high
        let rect = CPBitmapTemplate.aspectFillRect(
            imageSize: CGSize(width: CGFloat(photo.width), height: CGFloat(photo.height)),
            targetSize: size, center: CGPoint(x: 0.5, y: 0.5)
        )
        ctx.draw(photo, in: rect)
        return ctx.makeImage()
    }

    static func preview(of item: CarPlayWallpaperItem, order: CPBitmapTemplate.ChannelOrder = .bgra) -> UIImage? {
        let dir = (item.path as NSString).deletingLastPathComponent
        try? Hotd0g.grant(dir)
        let url = URL(fileURLWithPath: item.path)
        var err: NSError?
        if let cg = CCCopyCPBitmapImage(url, &err) {
            return UIImage(cgImage: cg)
        }
        if let data = (try? Hotd0g.readOptional(item.path)) ?? nil,
           let t = try? CPBitmapTemplate.parse(data),
           let cg = t.preview(order: order) {
            return UIImage(cgImage: cg)
        }
        return nil
    }
}
