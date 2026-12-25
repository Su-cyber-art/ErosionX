// SPDX-License-Identifier: GPL-3.0-only
//
//  RingtoneMakerView.swift
//  ErosionX
//
//  PC-free direct custom system ringtone transcoder & writer
//  (/private/var/mobile/Media/iTunes_Control/Ringtones + Ringtones.plist).
//  Deduplicated from upstream MediaAndSpringBoardView (SpringBoard layout snapshots
//  are handled by ErosionX's AI HomeOrganizerTool).
//

import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import Darwin

struct RegisteredRingtoneItem: Identifiable, Hashable {
    var id: String { fileName }
    let fileName: String
    let displayName: String
    let durationMs: Int
    let guid: String
    let pid: Int64
    let fileBytes: Int64
    let fileExists: Bool
}

struct RingtoneMakerView: View {
    @EnvironmentObject private var mgr: ErosionManager

    @State private var isProbingMedia = false
    @State private var mediaWritable = false
    @State private var mediaStatusNote = ""
    @State private var ringtones: [RegisteredRingtoneItem] = []
    @State private var showAudioImporter = false
    @State private var stagedSourceURL: URL?
    @State private var stagedSourceCleanupURL: URL?
    @State private var stagedToneName = ""
    @State private var stagedTotalDuration: Double = 0
    @State private var stagedStartSeconds: Double = 0
    @State private var stagedClipDuration: Double = 30
    @State private var isTranscoding = false
    @State private var playingFileName: String?
    @State private var audioPlayer: AVAudioPlayer?

    private static let mediaRootPath = "/private/var/mobile/Media"
    private static let ringtonesDirPath = "/private/var/mobile/Media/iTunes_Control/Ringtones"
    private static let iTunesDirPath = "/private/var/mobile/Media/iTunes_Control/iTunes"
    private static let ringtonesPlistPath = "/private/var/mobile/Media/iTunes_Control/iTunes/Ringtones.plist"

    private static var originalBackupURL: URL {
        URL.documentsDirectory.appendingPathComponent("OriginalRingtonesBackup.plist")
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    ToolIcon(
                        symbol: "music.quarternote.3",
                        tint: mediaWritable ? .green : Color.accentColor,
                        size: 36
                    )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(mediaWritable
                             ? Bi("原生铃声库可读写", "System Ringtone Library Writable")
                             : Bi("离线转码导出 .m4r 模式", "Offline .m4r Transcode Mode"))
                            .font(.subheadline.weight(.semibold))
                        Text(mediaStatusNote.isEmpty
                             ? Bi("正在检测 /var/mobile/Media 读写权限…", "Checking /var/mobile/Media access...")
                             : mediaStatusNote)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    if isProbingMedia {
                        ProgressView()
                    }
                }
                .padding(.vertical, 3)

                Button {
                    showAudioImporter = true
                } label: {
                    Label(
                        Bi("选择音频或视频文件制作铃声…", "Select Audio or Video File..."),
                        systemImage: "waveform.badge.plus"
                    )
                    .fontWeight(.semibold)
                }
                .disabled(isTranscoding)
            } header: {
                Text(Bi("免电脑制作与直写", "Direct Ringtone Maker"))
            } footer: {
                Text(Bi(
                    "支持导入 MP3 / M4A / WAV / FLAC 音频或 MP4 / MOV 视频伴音，自动裁剪并编码为系统标准 AAC (.m4r ≤ 38 秒)。直写后前往「设置 → 声效与触感 → 电话铃声」即可选用；若列表未即时刷新，点右上角注销一次即可。",
                    "Imports MP3/M4A/WAV/FLAC or video audio, trims to ≤38s Apple AAC (.m4r), and registers directly into iTunes_Control/iTunes/Ringtones.plist. Respring if Settings → Sounds & Haptics does not refresh immediately."
                ))
            }

            if stagedSourceURL != nil {
                Section(Bi("裁剪与编码配置", "Trim & Encode")) {
                    HStack {
                        Text(Bi("铃声名称", "Ringtone Name"))
                        Spacer()
                        TextField(Bi("输入显示名称", "Enter display title"), text: $stagedToneName)
                            .multilineTextAlignment(.trailing)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(Bi("起始位置", "Start Offset"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.1f s / %.1f s", stagedStartSeconds, stagedTotalDuration))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        if stagedTotalDuration > 2 {
                            Slider(
                                value: $stagedStartSeconds,
                                in: 0...max(0.1, stagedTotalDuration - 1.0),
                                step: 0.5
                            )
                            .onChange(of: stagedStartSeconds) {
                                let maxAllowed = min(38.0, max(1.0, stagedTotalDuration - stagedStartSeconds))
                                if stagedClipDuration > maxAllowed {
                                    stagedClipDuration = maxAllowed
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        let maxClip = min(38.0, max(1.0, stagedTotalDuration - stagedStartSeconds))
                        HStack {
                            Text(Bi("截取时长（上限 38 秒）", "Clip Length (max 38s)"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%.1f s", min(stagedClipDuration, maxClip)))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Color.accentColor)
                        }
                        if maxClip > 1.5 {
                            Slider(
                                value: $stagedClipDuration,
                                in: 1.0...maxClip,
                                step: 0.5
                            )
                        }
                    }

                    if mediaWritable {
                        Button {
                            Task { await transcodeAndInstallRingtone(directInstall: true) }
                        } label: {
                            HStack {
                                if isTranscoding {
                                    ProgressView()
                                        .padding(.trailing, 4)
                                }
                                Label(
                                    Bi("一键转码并直写进系统铃声库", "Transcode & Install to System Ringtones"),
                                    systemImage: "arrow.down.doc.fill"
                                )
                                .fontWeight(.semibold)
                            }
                        }
                        .disabled(isTranscoding || stagedToneName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    Button {
                        Task { await transcodeAndInstallRingtone(directInstall: false) }
                    } label: {
                        Label(
                            Bi("仅转码并导出 .m4r 文件", "Transcode & Export .m4r File Only"),
                            systemImage: "square.and.arrow.up"
                        )
                    }
                    .disabled(isTranscoding || stagedToneName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            Section(Bi("已写入自定义铃声 (\(ringtones.count))", "Installed Custom Ringtones (\(ringtones.count))")) {
                if ringtones.isEmpty {
                    Text(Bi("系统自定义铃声库当前为空", "No custom ringtones registered in Ringtones.plist"))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(ringtones) { item in
                        HStack(spacing: 10) {
                            Button {
                                togglePlayback(for: item)
                            } label: {
                                Image(systemName: playingFileName == item.fileName ? "stop.circle.fill" : "play.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(item.fileExists ? Color.accentColor : Color.secondary)
                            }
                            .buttonStyle(.plain)
                            .disabled(!item.fileExists)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.displayName)
                                    .font(.subheadline.weight(.medium))
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    Text(String(format: "%.1f s", Double(item.durationMs) / 1000.0))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(Color.accentColor)
                                    Text("· \(item.fileName)")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                    if item.fileExists {
                                        Text("· \(AppContainerDirectoryHelper.formatBytes(item.fileBytes))")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text(Bi("· 音频缺失", "· Missing file"))
                                            .font(.caption2)
                                            .foregroundStyle(.red)
                                    }
                                }
                            }
                            Spacer()

                            if item.fileExists {
                                Button {
                                    exportExistingRingtone(item)
                                } label: {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.subheadline)
                                }
                                .buttonStyle(.borderless)
                            }

                            if mediaWritable {
                                Button(role: .destructive) {
                                    confirmDeleteRingtone(item)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.subheadline)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(18)
        .navigationTitle(Bi("原生来电铃声直写", "Custom System Ringtones"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if mediaWritable && fm.fileExists(atPath: Self.originalBackupURL.path) {
                    Menu {
                        Button(role: .destructive) {
                            confirmRestoreOriginalRingtonesPlist()
                        } label: {
                            Label(
                                Bi("还原初始 Ringtones.plist 备份", "Restore Original Ringtones.plist"),
                                systemImage: "arrow.counterclockwise"
                            )
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }

                Button {
                    Task { await refreshRingtoneEnvironment() }
                } label: {
                    Label(Bi("刷新", "Refresh"), systemImage: "arrow.clockwise")
                }
                .disabled(isProbingMedia || isTranscoding)

                Button {
                    stopAudioPlayback()
                    mgr.shouldRespring = true
                } label: {
                    Label(Bi("注销", "Respring"), systemImage: "sparkles")
                }
            }
        }
        .fileImporter(
            isPresented: $showAudioImporter,
            allowedContentTypes: [.audio, .mpeg4Audio, .mp3, .wav, .aiff, .movie, .mpeg4Movie, .quickTimeMovie],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let first = urls.first else { return }
                Task { await stageImportedMedia(from: first) }
            case .failure(let err):
                Alertinator.shared.alert(
                    title: Bi("读取音频失败", "Import Failed"),
                    body: err.localizedDescription
                )
            }
        }
        .onAppear {
            if !mediaWritable && ringtones.isEmpty && !isProbingMedia {
                Task { await refreshRingtoneEnvironment() }
            }
        }
        .onDisappear {
            stopAudioPlayback()
            if let oldTemp = stagedSourceCleanupURL {
                try? fm.removeItem(at: oldTemp)
                stagedSourceCleanupURL = nil
            }
        }
    }

    // MARK: - Ringtone Logic

    private static func excludeFromCloudBackup(_ url: URL) {
        var target = url
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? target.setResourceValues(rv)
    }

    private func refreshRingtoneEnvironment() async {
        isProbingMedia = true
        let res = await wq.grantAccessAsync(path: Self.mediaRootPath, requireWrite: true)
        if !fm.isWritableFile(atPath: Self.mediaRootPath) {
            await Task.detached(priority: .userInitiated) {
                _ = try? Hotd0g.grant("/private/var/mobile/Media")
            }.value
        }
        if !fm.isWritableFile(atPath: Self.mediaRootPath) {
            if fm.fileExists(atPath: Self.ringtonesDirPath) {
                _ = await wq.grantAccessAsync(path: Self.ringtonesDirPath, requireWrite: true)
            }
            if fm.fileExists(atPath: Self.iTunesDirPath) {
                _ = await wq.grantAccessAsync(path: Self.iTunesDirPath, requireWrite: true)
            }
        }
        let writable = fm.isWritableFile(atPath: Self.mediaRootPath) || fm.isWritableFile(atPath: Self.ringtonesDirPath)
        mediaWritable = writable
        if writable {
            mediaStatusNote = Bi(
                "路径：/var/mobile/Media/iTunes_Control/Ringtones",
                "Path: /var/mobile/Media/iTunes_Control/Ringtones"
            )
        } else {
            mediaStatusNote = Bi(
                "未能获取 /var/mobile/Media 写入权限（返回码：\(res.1)）",
                "Could not obtain /var/mobile/Media write access (code: \(res.1))"
            )
            if res.1 == -8 {
                Alertinator.shared.alert(
                    title: Bi("证书缺少 Siri 权限或未装「快捷指令」", "Missing Siri Entitlement or Shortcuts App"),
                    body: res.2
                )
            }
        }
        loadInstalledRingtones()
        isProbingMedia = false
    }

    private func loadInstalledRingtones() {
        guard fm.isReadableFile(atPath: Self.ringtonesPlistPath),
              let data = try? Data(contentsOf: URL(fileURLWithPath: Self.ringtonesPlistPath)),
              let root = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
              let tonesMap = root["Ringtones"] as? [String: [String: Any]] else {
            ringtones = []
            return
        }

        var list: [RegisteredRingtoneItem] = []
        for (fileName, info) in tonesMap {
            let name = (info["Name"] as? String) ?? fileName
            let durMs = (info["Total Time"] as? NSNumber)?.intValue ?? 0
            let guid = (info["GUID"] as? String) ?? ""
            let pid = (info["PID"] as? NSNumber)?.int64Value ?? 0
            let filePath = (Self.ringtonesDirPath as NSString).appendingPathComponent(fileName)
            var st = stat()
            let exists = (lstat(filePath, &st) == 0) && ((st.st_mode & S_IFMT) == S_IFREG)
            let bytes = exists ? Int64(st.st_size) : 0
            list.append(RegisteredRingtoneItem(
                fileName: fileName,
                displayName: name,
                durationMs: durMs,
                guid: guid,
                pid: pid,
                fileBytes: bytes,
                fileExists: exists
            ))
        }
        ringtones = list.sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    private func stageImportedMedia(from externalURL: URL) async {
        let scoped = externalURL.startAccessingSecurityScopedResource()
        defer {
            if scoped { externalURL.stopAccessingSecurityScopedResource() }
        }
        if let oldTemp = stagedSourceCleanupURL {
            try? fm.removeItem(at: oldTemp)
            stagedSourceCleanupURL = nil
        }

        let ext = externalURL.pathExtension.isEmpty ? "m4a" : externalURL.pathExtension
        let localCopy = URL.temporaryDirectory.appendingPathComponent("ErosionXToneSrc_\(UUID().uuidString).\(ext)")
        do {
            try fm.copyItem(at: externalURL, to: localCopy)
            let asset = AVURLAsset(url: localCopy)
            let cmDur = try await asset.load(.duration)
            let seconds = CMTimeGetSeconds(cmDur)
            guard seconds.isFinite && seconds >= 0.5 else {
                try? fm.removeItem(at: localCopy)
                Alertinator.shared.alert(
                    title: Bi("无效音频时长", "Invalid Media Duration"),
                    body: Bi("所选文件不包含有效音轨或时长过短。", "Selected file has no valid audio track or is too short.")
                )
                return
            }
            stagedSourceURL = localCopy
            stagedSourceCleanupURL = localCopy
            let rawBase = externalURL.deletingPathExtension().lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            stagedToneName = rawBase.isEmpty ? Bi("自定义铃声", "Custom Ringtone") : rawBase
            stagedTotalDuration = seconds
            stagedStartSeconds = 0
            stagedClipDuration = min(30.0, min(38.0, seconds))
        } catch {
            try? fm.removeItem(at: localCopy)
            Alertinator.shared.alert(
                title: Bi("载入媒体失败", "Failed to Load Media"),
                body: error.localizedDescription
            )
        }
    }

    private func transcodeAndInstallRingtone(directInstall: Bool) async {
        guard let srcURL = stagedSourceURL else { return }
        let title = stagedToneName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }

        let clipLen = min(38.0, max(1.0, min(stagedClipDuration, stagedTotalDuration - stagedStartSeconds)))
        isTranscoding = true
        defer { isTranscoding = false }

        let tempM4A = URL.temporaryDirectory.appendingPathComponent("ErosionXToneOut_\(UUID().uuidString).m4a")
        defer { try? fm.removeItem(at: tempM4A) }

        do {
            let asset = AVURLAsset(url: srcURL)
            guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
                throw NSError(domain: "ErosionX.Tone", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: Bi("无法初始化系统 AAC 音频编码器", "Unable to initialize Apple M4A encoder")
                ])
            }
            let startCM = CMTime(seconds: stagedStartSeconds, preferredTimescale: 600)
            let durCM = CMTime(seconds: clipLen, preferredTimescale: 600)
            session.timeRange = CMTimeRange(start: startCM, duration: durCM)
            try await session.export(to: tempM4A, as: .m4a)

            let m4rData = try Data(contentsOf: tempM4A)
            guard m4rData.count > 256 else {
                throw NSError(domain: "ErosionX.Tone", code: 2, userInfo: [
                    NSLocalizedDescriptionKey: Bi("转码产物为空，请检查源文件是否包含音轨", "Encoded audio output is empty")
                ])
            }

            if !directInstall {
                let safeExportName = title.replacingOccurrences(of: "/", with: "_")
                let shareURL = URL.temporaryDirectory.appendingPathComponent("\(safeExportName).m4r")
                try? fm.removeItem(at: shareURL)
                try m4rData.write(to: shareURL, options: .atomic)
                Haptic.shared.notify(.success)
                presentShareSheet(with: shareURL)
                return
            }

            try fm.createDirectory(atPath: Self.ringtonesDirPath, withIntermediateDirectories: true)
            try fm.createDirectory(atPath: Self.iTunesDirPath, withIntermediateDirectories: true)

            var rootDict: [String: Any] = [:]
            var tonesMap: [String: [String: Any]] = [:]
            let plistURL = URL(fileURLWithPath: Self.ringtonesPlistPath)
            if fm.fileExists(atPath: Self.ringtonesPlistPath),
               let existingData = try? Data(contentsOf: plistURL),
               let parsed = (try? PropertyListSerialization.propertyList(from: existingData, options: [], format: nil)) as? [String: Any] {
                if !fm.fileExists(atPath: Self.originalBackupURL.path) {
                    try? existingData.write(to: Self.originalBackupURL, options: .atomic)
                    Self.excludeFromCloudBackup(Self.originalBackupURL)
                }
                rootDict = parsed
                tonesMap = (parsed["Ringtones"] as? [String: [String: Any]]) ?? [:]
            }

            let fileName = Self.generateUniqueFourLetterM4RName(existingKeys: Set(tonesMap.keys))
            let destAudioURL = URL(fileURLWithPath: Self.ringtonesDirPath).appendingPathComponent(fileName)
            try m4rData.write(to: destAudioURL, options: .atomic)
            _ = chmod(destAudioURL.path, 0o644)

            let guidHex = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16).uppercased()
            let randomPID = Int64(UInt64.random(in: 100_000_000_000_000_000...UInt64(Int64.max)))
            let durationMs = Int((clipLen * 1000.0).rounded())

            tonesMap[fileName] = [
                "GUID": String(guidHex),
                "Name": title,
                "Total Time": durationMs,
                "PID": randomPID,
                "Protected Content": false
            ]
            rootDict["Ringtones"] = tonesMap

            let updatedPlistData = try PropertyListSerialization.data(fromPropertyList: rootDict, format: .binary, options: 0)
            if fm.fileExists(atPath: Self.ringtonesPlistPath) {
                let wRes = writeFileAtomically(updatedPlistData, to: plistURL)
                if !wRes.0 {
                    try updatedPlistData.write(to: plistURL, options: .atomic)
                }
            } else {
                try updatedPlistData.write(to: plistURL, options: .atomic)
                _ = chmod(Self.ringtonesPlistPath, 0o644)
            }

            loadInstalledRingtones()
            Haptic.shared.notify(.success)
            Alertinator.shared.alert(
                title: Bi("铃声已写入系统铃声库！", "Ringtone Installed!"),
                body: Bi(
                    "已将「\(title)」(\(fileName)) 注册至原生铃声列表。\n\n前往「设置 → 声效与触感 → 电话铃声」即可选用；若列表未立即显示，可点击立即注销刷新。",
                    "\"\(title)\" (\(fileName)) has been written to Ringtones.plist.\n\nOpen Settings → Sounds & Haptics → Ringtone to select it, or respring if it does not appear immediately."
                ),
                actionLabel: Bi("立即注销刷新", "Respring Now"),
                action: { mgr.shouldRespring = true }
            )
        } catch {
            Haptic.shared.notify(.error)
            Alertinator.shared.alert(
                title: Bi("制作或写入铃声失败", "Ringtone Install Failed"),
                body: error.localizedDescription
            )
        }
    }

    private static func generateUniqueFourLetterM4RName(existingKeys: Set<String>) -> String {
        let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        for _ in 0..<500 {
            let code = String((0..<4).map { _ in letters.randomElement()! })
            let candidate = "\(code).m4r"
            let path = (ringtonesDirPath as NSString).appendingPathComponent(candidate)
            if !existingKeys.contains(candidate) && !fm.fileExists(atPath: path) {
                return candidate
            }
        }
        return "EX\(Int.random(in: 10...99)).m4r"
    }

    private func togglePlayback(for item: RegisteredRingtoneItem) {
        if playingFileName == item.fileName {
            stopAudioPlayback()
            return
        }
        stopAudioPlayback()
        let audioURL = URL(fileURLWithPath: Self.ringtonesDirPath).appendingPathComponent(item.fileName)
        do {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)
            let player = try AVAudioPlayer(contentsOf: audioURL)
            player.prepareToPlay()
            player.play()
            audioPlayer = player
            playingFileName = item.fileName
        } catch {
            Alertinator.shared.alert(
                title: Bi("试听失败", "Playback Failed"),
                body: error.localizedDescription
            )
        }
    }

    private func stopAudioPlayback() {
        audioPlayer?.stop()
        audioPlayer = nil
        playingFileName = nil
    }

    private func exportExistingRingtone(_ item: RegisteredRingtoneItem) {
        let src = URL(fileURLWithPath: Self.ringtonesDirPath).appendingPathComponent(item.fileName)
        let safeName = item.displayName.replacingOccurrences(of: "/", with: "_")
        let temp = URL.temporaryDirectory.appendingPathComponent("\(safeName).m4r")
        try? fm.removeItem(at: temp)
        if (try? fm.copyItem(at: src, to: temp)) != nil {
            presentShareSheet(with: temp)
        }
    }

    private func confirmDeleteRingtone(_ item: RegisteredRingtoneItem) {
        Alertinator.shared.alert(
            title: Bi("移除自定义铃声？", "Remove Custom Ringtone?"),
            body: Bi("将从系统铃声列表中移除「\(item.displayName)」并删除 \(item.fileName)。", "Removes \"\(item.displayName)\" (\(item.fileName)) from system ringtones."),
            actionLabel: Bi("确认移除", "Remove"),
            action: {
                stopAudioPlayback()
                let plistURL = URL(fileURLWithPath: Self.ringtonesPlistPath)
                if let data = try? Data(contentsOf: plistURL),
                   var root = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
                   var tonesMap = root["Ringtones"] as? [String: [String: Any]] {
                    tonesMap.removeValue(forKey: item.fileName)
                    root["Ringtones"] = tonesMap
                    if let outData = try? PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0) {
                        let wRes = writeFileAtomically(outData, to: plistURL)
                        if !wRes.0 {
                            try? outData.write(to: plistURL, options: .atomic)
                        }
                    }
                }
                let audioURL = URL(fileURLWithPath: Self.ringtonesDirPath).appendingPathComponent(item.fileName)
                try? fm.removeItem(at: audioURL)
                loadInstalledRingtones()
                Haptic.shared.play(.soft)
            }
        )
    }

    private func confirmRestoreOriginalRingtonesPlist() {
        guard let backupData = try? Data(contentsOf: Self.originalBackupURL) else { return }
        Alertinator.shared.alert(
            title: Bi("还原初始铃声注册表？", "Restore Original Ringtones.plist?"),
            body: Bi(
                "将把 Ringtones.plist 恢复至首次使用本功能前的初始备份状态。",
                "Restores Ringtones.plist to the initial backup saved before your first ringtone edit."
            ),
            actionLabel: Bi("确认还原", "Restore"),
            action: {
                stopAudioPlayback()
                let plistURL = URL(fileURLWithPath: Self.ringtonesPlistPath)
                let wRes = writeFileAtomically(backupData, to: plistURL)
                if !wRes.0 {
                    try? backupData.write(to: plistURL, options: .atomic)
                }
                loadInstalledRingtones()
                Haptic.shared.notify(.success)
            }
        )
    }
}
