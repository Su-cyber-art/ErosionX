// SPDX-License-Identifier: GPL-3.0-only
//
//  AppSoundReplacerView.swift
//  ErosionX
//
//  App Notification Sound Replacer & Audio Transcoder:
//  - Scans app containers (Library/Sounds, Sounds) for replaceable notification audio
//  - Scans read-only .app bundle containers on-device to discover bundled sound filenames (zero PC/VPN pairing needed!)
//  - Built-in presets for popular apps (WeChat, QQ, Alipay, Telegram, Lark, DingTalk, etc.)
//  - Automatic AVAudioConverter resampling/transcoding (<30s) + O_NOFOLLOW sibling .bak backup & 1-tap restore.

import AVFAudio
import Darwin
import Foundation
import SwiftUI
import UniformTypeIdentifiers

nonisolated struct AppSoundFileEntry: Identifiable, Hashable, Sendable {
    let relativePath: String
    let bytes: Int64
    let device: UInt64
    let inode: UInt64
    var id: String { relativePath }
}

nonisolated enum AppSoundTranscoder {
    nonisolated static let maximumDuration = 29.99

    nonisolated struct AudioMeta: Sendable {
        let duration: Double
        let sampleRate: Double
        let channels: UInt32
        let formatID: UInt32
    }

    nonisolated static func inspect(_ data: Data, ext suffix: String) throws -> AudioMeta {
        guard !data.isEmpty, data.count <= PinnedAppSoundDir.maximumFile else {
            throw durationOrSizeError
        }
        return try withTempDir { folder in
            let url = folder.appendingPathComponent("inspect").appendingPathExtension(suffix)
            try data.write(to: url)
            let file = try AVAudioFile(forReading: url)
            let dur = Double(file.length) / file.processingFormat.sampleRate
            guard file.length > 0, dur.isFinite, dur > 0, dur <= maximumDuration else {
                throw durationOrSizeError
            }
            return AudioMeta(
                duration: dur,
                sampleRate: file.processingFormat.sampleRate,
                channels: file.processingFormat.channelCount,
                formatID: file.fileFormat.streamDescription.pointee.mFormatID
            )
        }
    }

    nonisolated static func encodeNamedOverride(imported: Data, sourceExt: String, targetExt: String) throws -> Data {
        _ = try inspect(imported, ext: sourceExt)
        let lowerTarget = targetExt.lowercased()
        guard PinnedAppSoundDir.supportedExtensions.contains(lowerTarget) else {
            throw unsupportedFormatError
        }
        if ["mp3", "flac", "aac"].contains(lowerTarget) {
            guard sourceExt.lowercased() == lowerTarget else {
                throw sameFormatRequiredError
            }
            return imported
        }
        return try withTempDir { folder in
            let refURL = folder.appendingPathComponent("ref").appendingPathExtension(lowerTarget)
            var settings: [String: Any] = [
                AVSampleRateKey: 44100.0,
                AVNumberOfChannelsKey: 1
            ]
            if lowerTarget == "m4a" {
                settings[AVFormatIDKey] = kAudioFormatMPEG4AAC
                settings[AVEncoderBitRateKey] = 128000
            } else {
                settings[AVFormatIDKey] = kAudioFormatLinearPCM
                settings[AVLinearPCMBitDepthKey] = 16
                settings[AVLinearPCMIsFloatKey] = false
                settings[AVLinearPCMIsBigEndianKey] = ["aif", "aiff"].contains(lowerTarget)
            }
            try autoreleasepool {
                let writer = try AVAudioFile(forWriting: refURL, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
                guard let silence = AVAudioPCMBuffer(pcmFormat: writer.processingFormat, frameCapacity: 4410) else {
                    throw unsupportedFormatError
                }
                silence.frameLength = 4410
                if let ch = silence.floatChannelData {
                    memset(ch[0], 0, Int(silence.frameLength) * MemoryLayout<Float>.size)
                }
                try writer.write(from: silence)
            }
            let referenceData = try Data(contentsOf: refURL)
            return try encodeReplacement(imported: imported, sourceExt: sourceExt, original: referenceData, targetExt: lowerTarget)
        }
    }

    nonisolated static func encodeReplacement(imported: Data, sourceExt: String, original: Data, targetExt: String) throws -> Data {
        _ = try inspect(imported, ext: sourceExt)
        _ = try inspect(original, ext: targetExt)
        let lowerTarget = targetExt.lowercased()
        return try withTempDir { folder in
            let srcURL = folder.appendingPathComponent("src").appendingPathExtension(sourceExt.lowercased())
            let refURL = folder.appendingPathComponent("ref").appendingPathExtension(lowerTarget)
            let outURL = folder.appendingPathComponent("out").appendingPathExtension(lowerTarget)
            try imported.write(to: srcURL)
            try original.write(to: refURL)
            let source = try AVAudioFile(forReading: srcURL)
            let reference = try AVAudioFile(forReading: refURL)
            let refDesc = reference.fileFormat.streamDescription.pointee

            if ["mp3", "flac", "aac"].contains(lowerTarget) {
                let inDesc = source.fileFormat.streamDescription.pointee
                guard inDesc.mFormatID == refDesc.mFormatID,
                      inDesc.mSampleRate == refDesc.mSampleRate,
                      inDesc.mChannelsPerFrame == refDesc.mChannelsPerFrame,
                      sourceExt.lowercased() == lowerTarget else {
                    throw sameFormatRequiredError
                }
                return imported
            }

            guard let pcmFormat = AVAudioFormat(
                      commonFormat: .pcmFormatFloat32,
                      sampleRate: reference.processingFormat.sampleRate,
                      channels: reference.processingFormat.channelCount,
                      interleaved: false
                  ),
                  let converter = AVAudioConverter(from: source.processingFormat, to: pcmFormat),
                  let inBuf = AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: 8192),
                  let outBuf = AVAudioPCMBuffer(pcmFormat: pcmFormat, frameCapacity: 8192) else {
                throw unsupportedFormatError
            }

            try autoreleasepool {
                let writer = try AVAudioFile(
                    forWriting: outURL,
                    settings: reference.fileFormat.settings,
                    commonFormat: .pcmFormatFloat32,
                    interleaved: false
                )
                var readErr: Error?
                var totalFrames: AVAudioFramePosition = 0
                while true {
                    try Task.checkCancellation()
                    var convErr: NSError?
                    let status = converter.convert(to: outBuf, error: &convErr) { requested, outStatus in
                        do {
                            let rem = source.length - source.framePosition
                            guard rem > 0 else {
                                outStatus.pointee = .endOfStream
                                return nil
                            }
                            let count = AVAudioFrameCount(min(AVAudioFramePosition(min(requested, inBuf.frameCapacity)), rem))
                            try source.read(into: inBuf, frameCount: count)
                            outStatus.pointee = inBuf.frameLength == 0 ? .endOfStream : .haveData
                            return inBuf.frameLength == 0 ? nil : inBuf
                        } catch {
                            readErr = error
                            outStatus.pointee = .endOfStream
                            return nil
                        }
                    }
                    if let readErr { throw readErr }
                    if let convErr { throw convErr }
                    if outBuf.frameLength > 0 {
                        try writer.write(from: outBuf)
                        totalFrames += AVAudioFramePosition(outBuf.frameLength)
                    }
                    guard Double(totalFrames) / pcmFormat.sampleRate <= maximumDuration + 0.1 else {
                        throw durationOrSizeError
                    }
                    if status == .endOfStream { break }
                    guard status != .error, outBuf.frameLength > 0 else {
                        throw unsupportedFormatError
                    }
                }
            }
            let outData = try Data(contentsOf: outURL)
            guard outData.count <= PinnedAppSoundDir.maximumFile else { throw durationOrSizeError }
            _ = try inspect(outData, ext: lowerTarget)
            return outData
        }
    }

    nonisolated private static func withTempDir<T>(_ body: (URL) throws -> T) throws -> T {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("EX-Audio-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        return try body(folder)
    }

    nonisolated private static var durationOrSizeError: ErosionCustomizationError {
        ErosionCustomizationError(
            LocalizationManager.isEnglish
                ? "Please choose an audio clip shorter than 30 seconds and smaller than 32 MB."
                : "请选择时长不超过 30 秒且大小不超过 32 MB 的通知音频文件。"
        )
    }

    nonisolated private static var unsupportedFormatError: ErosionCustomizationError {
        ErosionCustomizationError(
            LocalizationManager.isEnglish
                ? "This audio format is not supported."
                : "暂不支持该音频编码格式，请使用 caf / wav / m4a / aiff / mp3。"
        )
    }

    nonisolated private static var sameFormatRequiredError: ErosionCustomizationError {
        ErosionCustomizationError(
            LocalizationManager.isEnglish
                ? "Target MP3/AAC/FLAC requires importing an audio file with the same format."
                : "目标格式为 MP3/AAC/FLAC 时需导入相同扩展名的音频文件（caf/wav/m4a 支持任意格式自动转码）。"
        )
    }
}

nonisolated final class PinnedAppSoundDir {
    nonisolated static let maximumFile = 32 * 1024 * 1024
    nonisolated static let supportedExtensions: Set<String> = ["wav", "caf", "aif", "aiff", "m4a", "mp3", "aac", "flac"]

    nonisolated struct SoundRawFile: Sendable {
        let data: Data
        let device: UInt64
        let inode: UInt64
        let mode: mode_t
        let protection: Int32?
    }

    private let rootFD: Int32
    private let containerURL: URL

    nonisolated init(containerURL: URL) throws {
        self.containerURL = containerURL
        let fd = open(containerURL.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw Self.posixError() }
        self.rootFD = fd
    }

    deinit {
        close(rootFD)
    }

    nonisolated static func validSoundRelPath(_ relPath: String) -> Bool {
        let parts = relPath.split(separator: "/", omittingEmptySubsequences: false)
        let okLayout = (parts.count == 3 && parts[0] == "Library" && ["Sound", "Sounds"].contains(String(parts[1])))
            || (parts.count == 2 && ["Sound", "Sounds"].contains(String(parts[0])))
        return okLayout
            && relPath.utf8.count < 512
            && !relPath.contains("\\") && !relPath.contains("\0")
            && parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." && !$0.hasPrefix(".ErosionX-") && !$0.hasPrefix(".GestaltX-") }
            && supportedExtensions.contains((relPath as NSString).pathExtension.lowercased())
    }

    nonisolated func scanEntries() -> [AppSoundFileEntry] {
        var entries: [AppSoundFileEntry] = []
        for parts in [["Library", "Sounds"], ["Library", "Sound"], ["Sounds"], ["Sound"]] {
            var fd = dup(rootFD)
            guard fd >= 0 else { continue }
            var opened = true
            for part in parts {
                let child = openat(fd, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                close(fd)
                if child < 0 {
                    opened = false
                    break
                }
                fd = child
            }
            guard opened, let stream = fdopendir(fd) else {
                if opened { close(fd) }
                continue
            }
            defer { closedir(stream) }
            var count = 0
            while let ent = readdir(stream) {
                count += 1
                if count > 512 || entries.count >= 256 { break }
                let cap = MemoryLayout.size(ofValue: ent.pointee.d_name)
                let name = withUnsafePointer(to: &ent.pointee.d_name) { ptr in
                    ptr.withMemoryRebound(to: CChar.self, capacity: cap) { String(cString: $0) }
                }
                if name.hasPrefix(".") { continue }
                let rel = (parts + [name]).joined(separator: "/")
                guard Self.validSoundRelPath(rel) else { continue }
                var st = stat()
                guard fstatat(fd, name, &st, AT_SYMLINK_NOFOLLOW) == 0,
                      (st.st_mode & S_IFMT) == S_IFREG,
                      st.st_size > 0,
                      st.st_size <= Self.maximumFile else { continue }
                entries.append(AppSoundFileEntry(
                    relativePath: rel,
                    bytes: Int64(st.st_size),
                    device: UInt64(UInt32(bitPattern: st.st_dev)),
                    inode: UInt64(st.st_ino)
                ))
            }
        }
        return entries.sorted { $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending }
    }

    nonisolated private func withParent<T>(
        _ relPath: String,
        createDirs: Bool = false,
        body: (Int32, String, () throws -> Void) throws -> T
    ) throws -> T {
        guard Self.validSoundRelPath(relPath) else { throw Self.changedError }
        let comps = relPath.split(separator: "/").map(String.init)
        var handles = [rootFD]
        defer { handles.dropFirst().forEach { close($0) } }
        for part in comps.dropLast() {
            if createDirs, mkdirat(handles.last!, part, 0o755) != 0, errno != EEXIST {
                throw Self.posixError()
            }
            let fd = openat(handles.last!, part, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard fd >= 0 else { throw Self.posixError() }
            handles.append(fd)
        }
        func validate() throws {
            var cur = stat(), pin = stat()
            guard lstat(containerURL.path, &cur) == 0,
                  fstat(rootFD, &pin) == 0,
                  (cur.st_mode & S_IFMT) == S_IFDIR,
                  cur.st_dev == pin.st_dev,
                  cur.st_ino == pin.st_ino else {
                throw Self.changedError
            }
            for (i, part) in comps.dropLast().enumerated() {
                guard fstatat(handles[i], part, &cur, AT_SYMLINK_NOFOLLOW) == 0,
                      fstat(handles[i + 1], &pin) == 0,
                      (cur.st_mode & S_IFMT) == S_IFDIR,
                      cur.st_dev == pin.st_dev,
                      cur.st_ino == pin.st_ino else {
                    throw Self.changedError
                }
            }
        }
        try validate()
        return try body(handles.last!, comps.last!, validate)
    }

    nonisolated private func readLeaf(_ leaf: String, in dirFD: Int32) throws -> SoundRawFile {
        let fd = openat(dirFD, leaf, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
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
        return SoundRawFile(
            data: data,
            device: UInt64(UInt32(bitPattern: info.st_dev)),
            inode: UInt64(info.st_ino),
            mode: info.st_mode & 0o777,
            protection: protection
        )
    }

    nonisolated func readSound(_ relPath: String) throws -> SoundRawFile {
        try withParent(relPath) { dirFD, leaf, _ in try readLeaf(leaf, in: dirFD) }
    }

    nonisolated func readBackup(_ relPath: String, app: String) throws -> ContainerOriginalsHelper.Backup? {
        try withParent(relPath) { dirFD, leaf, _ in
            try ContainerOriginalsHelper.read(in: dirFD, name: leaf, app: app, kind: "audio", path: relPath, limit: Self.maximumFile)
        }
    }

    nonisolated func replaceExistingSound(
        _ relPath: String,
        app: String,
        expected: SoundRawFile,
        replacement: Data
    ) throws {
        try withParent(relPath) { dirFD, leaf, validate in
            try validate()
            let cur = try readLeaf(leaf, in: dirFD)
            guard cur.device == expected.device, cur.inode == expected.inode, cur.data == expected.data else {
                throw Self.changedError
            }
            _ = try ContainerOriginalsHelper.prepare(
                in: dirFD,
                name: leaf,
                app: app,
                kind: "audio",
                path: relPath,
                original: cur.data,
                mode: cur.mode,
                protection: cur.protection,
                current: cur.data,
                replacement: replacement,
                limit: Self.maximumFile
            )
            try writeAtomically(in: dirFD, leaf: leaf, data: replacement, mode: cur.mode, protection: cur.protection, validate: validate)
        }
    }

    nonisolated func createNamedOverride(filename: String, app: String, data: Data) throws {
        let relPath = "Library/Sounds/" + filename
        guard !filename.hasPrefix("."), Self.validSoundRelPath(relPath), !data.isEmpty, data.count <= Self.maximumFile else {
            throw Self.changedError
        }
        try withParent(relPath, createDirs: true) { dirFD, leaf, validate in
            try validate()
            var st = stat()
            if fstatat(dirFD, leaf, &st, AT_SYMLINK_NOFOLLOW) == 0 {
                let existing = try readLeaf(leaf, in: dirFD)
                _ = try ContainerOriginalsHelper.prepare(
                    in: dirFD,
                    name: leaf,
                    app: app,
                    kind: "audio",
                    path: relPath,
                    original: existing.data,
                    mode: existing.mode,
                    protection: existing.protection,
                    current: existing.data,
                    replacement: data,
                    limit: Self.maximumFile
                )
                try writeAtomically(in: dirFD, leaf: leaf, data: data, mode: existing.mode, protection: existing.protection, validate: validate)
                return
            }
            _ = try ContainerOriginalsHelper.prepare(
                in: dirFD,
                name: leaf,
                app: app,
                kind: "audio",
                path: relPath,
                original: Data(),
                mode: 0o644,
                protection: nil,
                current: Data(),
                replacement: data,
                limit: Self.maximumFile,
                originallyAbsent: true
            )
            let tmp = ".ErosionX-\(UUID().uuidString)"
            let fd = openat(dirFD, tmp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
            guard fd >= 0 else { throw Self.posixError() }
            defer { close(fd); unlinkat(dirFD, tmp, 0) }
            try data.withUnsafeBytes { bytes in
                var offset = 0
                while offset < bytes.count {
                    let c = Darwin.write(fd, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                    if c < 0, errno == EINTR { continue }
                    guard c > 0 else { throw Self.posixError() }
                    offset += c
                }
            }
            guard fsync(fd) == 0 else { throw Self.posixError() }
            try validate()
            guard linkat(dirFD, tmp, dirFD, leaf, 0) == 0 else { throw Self.posixError() }
        }
    }

    nonisolated func restoreSound(_ relPath: String, app: String) throws {
        try withParent(relPath) { dirFD, leaf, validate in
            try validate()
            let cur = try readLeaf(leaf, in: dirFD)
            guard let saved = try ContainerOriginalsHelper.read(
                in: dirFD,
                name: leaf,
                app: app,
                kind: "audio",
                path: relPath,
                limit: Self.maximumFile
            ) else {
                throw ErosionCustomizationError(
                    LocalizationManager.isEnglish
                        ? "No saved original backup was found for this sound file."
                        : "未找到该铃声的原厂备份记录。"
                )
            }
            if saved.originallyAbsent {
                guard unlinkat(dirFD, leaf, 0) == 0 else { throw Self.posixError() }
                _ = unlinkat(dirFD, leaf + ".bak", 0)
            } else if cur.data != saved.data {
                try writeAtomically(in: dirFD, leaf: leaf, data: saved.data, mode: saved.mode, protection: saved.protection, validate: validate)
            }
        }
    }

    nonisolated private func writeAtomically(
        in dirFD: Int32,
        leaf: String,
        data: Data,
        mode: mode_t,
        protection: Int32?,
        validate: () throws -> Void
    ) throws {
        let tmp = ".ErosionX-\(UUID().uuidString)"
        let fd = openat(dirFD, tmp, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Self.posixError() }
        defer { close(fd); unlinkat(dirFD, tmp, 0) }
        try data.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let c = Darwin.write(fd, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                if c < 0, errno == EINTR { continue }
                guard c > 0 else { throw Self.posixError() }
                offset += c
            }
        }
        guard fchmod(fd, mode) == 0 else { throw Self.posixError() }
        #if os(iOS)
        if let protection {
            guard fcntl(fd, F_SETPROTECTIONCLASS, protection) == 0 else { throw Self.posixError() }
        }
        #endif
        guard fsync(fd) == 0 else { throw Self.posixError() }
        try validate()
        guard renameat(dirFD, tmp, dirFD, leaf) == 0 else { throw Self.posixError() }
        guard try readLeaf(leaf, in: dirFD).data == data else { throw Self.changedError }
    }

    nonisolated private static var changedError: ErosionCustomizationError {
        ErosionCustomizationError(
            LocalizationManager.isEnglish
                ? "The sound directory changed concurrently. Refresh and try again."
                : "音频目录在操作期间发生变化，请刷新后重试。"
        )
    }

    nonisolated private static func posixError() -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
}

struct AppSoundAppItem: Identifiable, Hashable {
    let id: String
    let bundleID: String
    let displayName: String
    let containerPath: String
    let existingSoundCount: Int
    let presetNames: [String]
}

enum BuiltInAppSoundPresets {
    static let map: [String: [String]] = [
        "com.tencent.xin": ["in.caf", "voip.caf"],
        "com.tencent.mqq": ["classic.caf", "msg.caf", "call.caf"],
        "com.alipay.iphoneclient": ["alipay_push.caf", "push_default.caf"],
        "org.telegram.Telegram-iOS": ["sound_in.caf", "notification.caf"],
        "com.laiwang.DingTalk": ["ding.caf", "notification.caf"],
        "com.bytedance.ee.lark": ["lark_default.caf", "notification.caf"],
        "com.ss.iphone.ugc.Aweme": ["push.caf"],
        "tv.danmaku.bilianime": ["bilibili.caf"],
        "com.xingin.discover": ["notification.caf"],
        "com.taobao.taobao4iphone": ["tb_msg.caf"],
        "com.360buy.jdmobile": ["jd_push.caf"],
        "com.meituan.imeituan": ["mt_push.caf"]
    ]
}

struct AppSoundReplacerView: View {
    @State private var apps: [AppSoundAppItem] = []
    @State private var isScanning = false
    @State private var showAllApps = false
    @State private var searchText = ""

    private var visibleApps: [AppSoundAppItem] {
        apps.filter { item in
            let matchesMode = showAllApps || item.existingSoundCount > 0 || !item.presetNames.isEmpty
            guard matchesMode else { return false }
            guard !searchText.isEmpty else { return true }
            return item.displayName.localizedCaseInsensitiveContains(searchText) ||
                   item.bundleID.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        List {
            Section {
                Toggle(
                    Bi("显示全部已安装应用（创建同名覆盖）", "Show All Installed Apps (Create Named Overrides)"),
                    isOn: $showAllApps
                )
            } footer: {
                Text(Bi(
                    "iOS 通知系统会优先加载应用数据容器 Library/Sounds 下的同名音频文件。除直接替换已有音频外，进入任意应用均可一键扫描其 .app 安装包内置铃声文件名并创建同名自定义铃声（无需电脑配对）。",
                    "iOS loads notification sounds from Library/Sounds before the .app bundle. Open any app to replace existing sounds or scan its .app bundle for sound filenames on-device."
                ))
            }

            Section {
                if isScanning {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(Bi("正在扫描应用音频目录…", "Scanning app sound directories…"))
                            .foregroundStyle(.secondary)
                    }
                } else if visibleApps.isEmpty {
                    ContentUnavailableView(
                        Bi("未找到匹配应用", "No Matching Apps"),
                        systemImage: "bell.badge",
                        description: Text(Bi("可开启上方“显示全部已安装应用”为任意应用创建自定义通知铃声。", "Turn on 'Show All Installed Apps' above to customize any app."))
                    )
                } else {
                    ForEach(visibleApps) { item in
                        NavigationLink {
                            AppSoundDetailView(app: item)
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
                                if item.existingSoundCount > 0 {
                                    Text(Bi("\(item.existingSoundCount) 个音频", "\(item.existingSoundCount) file(s)"))
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                                        .foregroundStyle(Color.accentColor)
                                } else if !item.presetNames.isEmpty {
                                    Text(Bi("内置预设", "Preset"))
                                        .font(.caption2)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Color.green.opacity(0.14), in: Capsule())
                                        .foregroundStyle(Color.green)
                                }
                            }
                        }
                    }
                }
            } header: {
                HeaderLabel(
                    Bi("应用音频库 (\(visibleApps.count))", "App Audio Library (\(visibleApps.count))"),
                    symbol: "bell.badge"
                )
            }
        }
        .navigationTitle(Bi("应用通知铃声替换", "App Notification Sounds"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: Bi("搜索应用名称或 Bundle ID", "Search app name or Bundle ID"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    scanApps(forceRefresh: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isScanning)
            }
        }
        .onAppear {
            if apps.isEmpty && !isScanning {
                scanApps(forceRefresh: false)
            }
        }
    }

    private func scanApps(forceRefresh: Bool) {
        guard !isScanning else { return }
        let ownBID = Bundle.main.bundleIdentifier ?? "com.altion.ErosionX"
        isScanning = true

        Task {
            let discovered: [AppSoundAppItem] = await Task.detached(priority: .userInitiated) {
                if forceRefresh {
                    CSStoreEngine.shared.invalidate()
                }
                let rawPaths = fsHandlers.getDirPaths(FSURL.appContainers.path, forceRefresh: forceRefresh)
                var list: [AppSoundAppItem] = []
                for rawPath in rawPaths {
                    let url = URL(fileURLWithPath: rawPath)
                    if let fastBID = CSStoreEngine.shared.bundleID(forContainerPath: url.path, allowDiscovery: false) {
                        if fastBID == ownBID || fastBID.hasPrefix("com.apple.") { continue }
                    }
                    guard let bid = getBIDFromXattr(url), !bid.isEmpty, bid != ownBID, !bid.hasPrefix("com.apple.") else {
                        continue
                    }

                    var soundCount = 0
                    let wasActive = wq.hasActiveAccess(path: url.path)
                    if wq.grantAccess(path: url.path, requireWrite: false).0 {
                        if let dir = try? PinnedAppSoundDir(containerURL: url) {
                            soundCount = dir.scanEntries().count
                        }
                        if !wasActive {
                            wq.releaseAccess(path: url.path)
                        }
                    }

                    let shortName: String
                    if let known = AppContainerDirectoryHelper.knownAppNames[bid]?.loc {
                        shortName = known
                    } else if let csName = CSStoreEngine.shared.localizedName(forBundleID: bid), !csName.isEmpty {
                        shortName = csName
                    } else {
                        shortName = bid
                    }

                    list.append(AppSoundAppItem(
                        id: bid,
                        bundleID: bid,
                        displayName: shortName,
                        containerPath: url.path,
                        existingSoundCount: soundCount,
                        presetNames: BuiltInAppSoundPresets.map[bid] ?? []
                    ))
                }
                list.sort { a, b in
                    if (a.existingSoundCount > 0) != (b.existingSoundCount > 0) {
                        return a.existingSoundCount > 0
                    }
                    if (!a.presetNames.isEmpty) != (!b.presetNames.isEmpty) {
                        return !a.presetNames.isEmpty
                    }
                    return a.displayName.localizedStandardCompare(b.displayName) == .orderedAscending
                }
                return list
            }.value

            apps = discovered
            isScanning = false
        }
    }
}

struct AppSoundDetailView: View {
    let app: AppSoundAppItem

    @State private var entries: [AppSoundFileEntry] = []
    @State private var restorablePaths: Set<String> = []
    @State private var bundledSoundNames: [String] = []
    @State private var isScanningBundle = false
    @State private var isBusy = false

    @State private var targetOverrideFilename = ""
    @State private var pendingReplaceEntry: AppSoundFileEntry?
    @State private var showAudioImporter = false
    @State private var importerIsForNamedOverride = false
    @State private var player: AVAudioPlayer?

    private static var allowedAudioTypes: [UTType] {
        var types: [UTType] = [.audio, .mp3, .wav, .aiff, .mpeg4Audio]
        if let caf = UTType(filenameExtension: "caf") { types.append(caf) }
        return types
    }

    private var candidateQuickNames: [String] {
        Array(Set(app.presetNames + bundledSoundNames)).sorted()
    }

    var body: some View {
        List {
            Section {
                if entries.isEmpty {
                    Text(Bi(
                        "当前数据容器 Library/Sounds 下暂无独立音频文件。可在下方直接选择或扫描内置铃声文件名创建自定义覆盖。",
                        "No audio files in Library/Sounds yet. Create a same-name override below."
                    ))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                } else {
                    ForEach(entries) { entry in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text((entry.relativePath as NSString).lastPathComponent)
                                        .font(.subheadline.weight(.semibold))
                                    Text("\(entry.relativePath) · \(AppContainerDirectoryHelper.formatBytes(entry.bytes))")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if restorablePaths.contains(entry.relativePath) {
                                    Text(Bi("已修改", "Modified"))
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Color.orange.opacity(0.16), in: Capsule())
                                        .foregroundStyle(Color.orange)
                                }
                            }

                            HStack(spacing: 10) {
                                Button {
                                    previewEntry(entry)
                                } label: {
                                    Label(Bi("试听", "Play"), systemImage: "play.fill")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)

                                Button {
                                    pendingReplaceEntry = entry
                                    importerIsForNamedOverride = false
                                    showAudioImporter = true
                                } label: {
                                    Label(Bi("替换音频", "Replace"), systemImage: "waveform.badge.plus")
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)

                                if restorablePaths.contains(entry.relativePath) {
                                    Button(role: .destructive) {
                                        restoreEntry(entry)
                                    } label: {
                                        Label(Bi("还原", "Restore"), systemImage: "arrow.uturn.backward")
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            } header: {
                HeaderLabel(Bi("容器内现有铃声 (\(entries.count))", "Container Audio Files (\(entries.count))"), symbol: "speaker.wave.2.fill")
            }

            Section {
                TextField(
                    Bi("输入目标通知铃声文件名（如 in.caf）", "Target sound filename (e.g. in.caf)"),
                    text: $targetOverrideFilename
                )
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                if !candidateQuickNames.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(candidateQuickNames, id: \.self) { name in
                                Button {
                                    targetOverrideFilename = name
                                } label: {
                                    Text(name)
                                        .font(.caption.monospaced())
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(
                                            targetOverrideFilename == name ? Color.accentColor : Color(.secondarySystemFill),
                                            in: Capsule()
                                        )
                                        .foregroundStyle(targetOverrideFilename == name ? Color.white : Color.primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                Button {
                    scanAppBundleSounds()
                } label: {
                    HStack(spacing: 8) {
                        if isScanningBundle {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "magnifyingglass.circle")
                        }
                        Text(isScanningBundle
                             ? Bi("正在扫描 .app 安装包内置音频…", "Scanning .app bundle sounds…")
                             : Bi("免配对扫描该应用 .app 内置铃声文件名", "Scan .app Bundle for Sound Filenames"))
                    }
                }
                .disabled(isScanningBundle || isBusy)

                Button {
                    let trimmed = targetOverrideFilename.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard PinnedAppSoundDir.validSoundRelPath("Library/Sounds/" + trimmed) else {
                        Alertinator.shared.alert(
                            title: Bi("文件名格式无效", "Invalid Filename"),
                            body: Bi("请输入包含合法音频扩展名（如 .caf / .wav / .m4a / .mp3）的文件名，例如 in.caf。", "Enter an exact filename including extension, e.g. in.caf.")
                        )
                        return
                    }
                    importerIsForNamedOverride = true
                    showAudioImporter = true
                } label: {
                    Label(Bi("选择自定义音频写入 Library/Sounds", "Import Audio & Create Override"), systemImage: "plus.circle.fill")
                }
                .disabled(targetOverrideFilename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isBusy)
            } header: {
                HeaderLabel(Bi("创建 / 覆盖同名通知铃声", "Create Named Notification Override"), symbol: "music.note.list")
            } footer: {
                Text(Bi(
                    "支持导入 30 秒以内的 mp3 / m4a / wav / caf / aiff / flac 音频，ErosionX 会自动按目标后缀重采样转码为 iOS 推送兼容格式，并支持随时一键移除还原。",
                    "Import any audio clip (<30s); ErosionX automatically transcodes it to match the target notification format and supports 1-tap restore."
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
                        Task { await reloadSounds() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                }
            }
        }
        .task {
            if targetOverrideFilename.isEmpty, let firstPreset = app.presetNames.first {
                targetOverrideFilename = firstPreset
            }
            await reloadSounds()
        }
        .onDisappear {
            player?.stop()
            player = nil
        }
        .fileImporter(
            isPresented: $showAudioImporter,
            allowedContentTypes: Self.allowedAudioTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                if importerIsForNamedOverride {
                    applyNamedOverride(from: url)
                } else if let entry = pendingReplaceEntry {
                    applyReplaceExisting(entry: entry, from: url)
                }
            case .failure(let err):
                Alertinator.shared.alert(title: Bi("选择音频失败", "Import Cancelled"), body: err.localizedDescription)
            }
        }
    }

    private func reloadSounds() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        let cPath = app.containerPath
        let bid = app.bundleID
        let (list, restorable): ([AppSoundFileEntry], Set<String>) = await Task.detached(priority: .userInitiated) {
            let grant = wq.grantAccess(path: cPath, requireWrite: false)
            guard grant.0, let dir = try? PinnedAppSoundDir(containerURL: URL(fileURLWithPath: cPath)) else {
                return ([], [])
            }
            let scanned = dir.scanEntries()
            var rest = Set<String>()
            for item in scanned {
                if (try? dir.readBackup(item.relativePath, app: bid)) != nil {
                    rest.insert(item.relativePath)
                }
            }
            return (scanned, rest)
        }.value
        entries = list
        restorablePaths = restorable
    }

    private func previewEntry(_ entry: AppSoundFileEntry) {
        let cPath = app.containerPath
        Task {
            do {
                let raw: Data = try await Task.detached(priority: .userInitiated) {
                    let grant = wq.grantAccess(path: cPath, requireWrite: false)
                    guard grant.0 else { throw ErosionCustomizationError(grant.2) }
                    let dir = try PinnedAppSoundDir(containerURL: URL(fileURLWithPath: cPath))
                    return try dir.readSound(entry.relativePath).data
                }.value
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
                try? AVAudioSession.sharedInstance().setActive(true)
                player?.stop()
                player = try AVAudioPlayer(data: raw)
                player?.play()
            } catch {
                Alertinator.shared.alert(title: Bi("试听失败", "Playback Failed"), body: error.localizedDescription)
            }
        }
    }

    private func applyReplaceExisting(entry: AppSoundFileEntry, from pickedURL: URL) {
        guard !isBusy else { return }
        isBusy = true
        let cPath = app.containerPath
        let bid = app.bundleID
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    let scoped = pickedURL.startAccessingSecurityScopedResource()
                    defer { if scoped { pickedURL.stopAccessingSecurityScopedResource() } }
                    let importedData = try Data(contentsOf: pickedURL)
                    let srcExt = pickedURL.pathExtension.lowercased()
                    let dstExt = (entry.relativePath as NSString).pathExtension.lowercased()

                    let grant = wq.grantAccess(path: cPath, requireWrite: true)
                    guard grant.0 else { throw ErosionCustomizationError(grant.2) }
                    let dir = try PinnedAppSoundDir(containerURL: URL(fileURLWithPath: cPath))
                    let current = try dir.readSound(entry.relativePath)
                    let transcoded = try AppSoundTranscoder.encodeReplacement(
                        imported: importedData,
                        sourceExt: srcExt,
                        original: current.data,
                        targetExt: dstExt
                    )
                    try dir.replaceExistingSound(entry.relativePath, app: bid, expected: current, replacement: transcoded)
                }.value

                isBusy = false
                Haptic.shared.play(.soft)
                await reloadSounds()
                Alertinator.shared.alert(
                    title: Bi("铃声替换成功", "Notification Sound Replaced"),
                    body: Bi("已完成格式转码并安全写入 \(entry.relativePath)，原厂文件已自动备份。", "Transcoded and replaced \(entry.relativePath).")
                )
            } catch {
                isBusy = false
                Alertinator.shared.alert(title: Bi("替换铃声失败", "Replace Failed"), body: error.localizedDescription)
            }
        }
    }

    private func applyNamedOverride(from pickedURL: URL) {
        let filename = targetOverrideFilename.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !filename.isEmpty, !isBusy else { return }
        isBusy = true
        let cPath = app.containerPath
        let bid = app.bundleID
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    let scoped = pickedURL.startAccessingSecurityScopedResource()
                    defer { if scoped { pickedURL.stopAccessingSecurityScopedResource() } }
                    let importedData = try Data(contentsOf: pickedURL)
                    let srcExt = pickedURL.pathExtension.lowercased()
                    let dstExt = (filename as NSString).pathExtension.lowercased()

                    let transcoded = try AppSoundTranscoder.encodeNamedOverride(
                        imported: importedData,
                        sourceExt: srcExt,
                        targetExt: dstExt
                    )
                    let grant = wq.grantAccess(path: cPath, requireWrite: true)
                    guard grant.0 else { throw ErosionCustomizationError(grant.2) }
                    let dir = try PinnedAppSoundDir(containerURL: URL(fileURLWithPath: cPath))
                    try dir.createNamedOverride(filename: filename, app: bid, data: transcoded)
                }.value

                isBusy = false
                Haptic.shared.play(.soft)
                await reloadSounds()
                Alertinator.shared.alert(
                    title: Bi("同名铃声已写入", "Named Override Created"),
                    body: Bi("已生成并写入 Library/Sounds/\(filename)。请彻底重启一次目标应用（或设备）使推送音效生效。", "Saved Library/Sounds/\(filename). Restart the target app to take effect.")
                )
            } catch {
                isBusy = false
                Alertinator.shared.alert(title: Bi("创建覆盖铃声失败", "Override Failed"), body: error.localizedDescription)
            }
        }
    }

    private func restoreEntry(_ entry: AppSoundFileEntry) {
        guard !isBusy else { return }
        isBusy = true
        let cPath = app.containerPath
        let bid = app.bundleID
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    let grant = wq.grantAccess(path: cPath, requireWrite: true)
                    guard grant.0 else { throw ErosionCustomizationError(grant.2) }
                    let dir = try PinnedAppSoundDir(containerURL: URL(fileURLWithPath: cPath))
                    try dir.restoreSound(entry.relativePath, app: bid)
                }.value
                isBusy = false
                Haptic.shared.play(.soft)
                await reloadSounds()
                Alertinator.shared.alert(
                    title: Bi("已还原原厂铃声", "Original Sound Restored"),
                    body: Bi("已成功还原 \(entry.relativePath)。", "Restored \(entry.relativePath).")
                )
            } catch {
                isBusy = false
                Alertinator.shared.alert(title: Bi("还原失败", "Restore Failed"), body: error.localizedDescription)
            }
        }
    }

    private func scanAppBundleSounds() {
        guard !isScanningBundle else { return }
        isScanningBundle = true
        let bid = app.bundleID
        Task {
            let found: [String] = await Task.detached(priority: .userInitiated) {
                let bundleContainers = fsHandlers.getDirPaths("/var/containers/Bundle/Application")
                for bPath in bundleContainers {
                    let bURL = URL(fileURLWithPath: bPath)
                    let matchedBID = getBIDFromXattr(bURL)
                    if matchedBID != nil && matchedBID?.caseInsensitiveCompare(bid) != .orderedSame {
                        continue
                    }
                    let wasActive = wq.hasActiveAccess(path: bPath)
                    guard wq.grantAccess(path: bPath, requireWrite: false).0 else { continue }
                    defer { if !wasActive { wq.releaseAccess(path: bPath) } }

                    guard let children = try? fm.contentsOfDirectory(atPath: bPath),
                          let appDirName = children.first(where: { $0.hasSuffix(".app") }) else { continue }
                    let appBundleURL = bURL.appendingPathComponent(appDirName)
                    if matchedBID == nil {
                        let infoURL = appBundleURL.appendingPathComponent("Info.plist")
                        guard let dict = NSDictionary(contentsOf: infoURL),
                              let infoBID = dict["CFBundleIdentifier"] as? String,
                              infoBID.caseInsensitiveCompare(bid) == .orderedSame else { continue }
                    }
                    guard let files = try? fm.contentsOfDirectory(atPath: appBundleURL.path) else { return [] }
                    let audioExts: Set<String> = ["caf", "wav", "aif", "aiff", "m4a", "mp3"]
                    let matches = files.filter { audioExts.contains(($0 as NSString).pathExtension.lowercased()) }.sorted()
                    return Array(matches.prefix(40))
                }
                return []
            }.value

            isScanningBundle = false
            bundledSoundNames = found
            if let first = found.first, targetOverrideFilename.isEmpty {
                targetOverrideFilename = first
            }
            if found.isEmpty {
                Alertinator.shared.alert(
                    title: Bi("未扫描到安装包顶层铃声", "No Top-Level Bundle Sounds Found"),
                    body: Bi("该应用可能使用系统默认推送提示音，或将音频封装在子资源包中。你仍可手动输入目标铃声文件名。", "This app may use the default iOS notification tone or store audio inside sub-bundles.")
                )
            } else {
                Haptic.shared.play(.soft)
            }
        }
    }
}
