// SPDX-License-Identifier: GPL-3.0-only
//
//  VideoWallpaperMakerView.swift
//  ErosionX
//
//  On-device Video-to-PosterBoard Dynamic Wallpaper Generator (VideoCAML 30fps keyframe pack),
//  ported from GestaltX & Pocket Poster (GPL-3.0) and integrated directly with ErosionX's PosterBoardView.

import AVFoundation
import CoreImage
import CoreTransferable
import Darwin
import ImageIO
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

nonisolated struct PickedWallpaperMovie: Transferable, Sendable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let folder = VideoWallpaperEngine.pickedFolder
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let copy = folder.appendingPathComponent("\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return Self(url: copy)
        }
    }
}

struct StagedWallpaperVideo: Identifiable, Equatable {
    let id = UUID()
    let url: URL
    let name: String
    let duration: Double
    var autoReverses = false
}

nonisolated enum VideoWallpaperEngine {
    nonisolated static let maximumDuration = 12.0
    nonisolated static let extendedDuration = 60.0
    nonisolated static let maximumVideos = 5
    nonisolated static let maximumFrameRate = 30.0
    nonisolated static let maximumPixelLength: CGFloat = 2796
    nonisolated static let maximumFrameCount = Int(extendedDuration * maximumFrameRate) + 60

    nonisolated static var pickedFolder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("EX-PickedVideos", isDirectory: true)
    }

    nonisolated static func duration(of url: URL) async throws -> Double {
        let asset = AVURLAsset(url: url)
        if let seconds = finitePositiveSeconds(try await asset.load(.duration)) {
            return seconds
        }
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw ErosionCustomizationError(LocalizationManager.isEnglish ? "The video could not be read." : "无法读取该视频文件。")
        }
        if let seconds = finitePositiveSeconds(try await track.load(.timeRange).duration) {
            return seconds
        }
        throw ErosionCustomizationError(LocalizationManager.isEnglish ? "The video could not be read." : "无法读取该视频时长。")
    }

    nonisolated private static func finitePositiveSeconds(_ time: CMTime) -> Double? {
        guard time.isNumeric else { return nil }
        let seconds = time.seconds
        guard seconds.isFinite, seconds > 0 else { return nil }
        return seconds
    }

    nonisolated static func templateURL() throws -> URL {
        if let bundleURL = Bundle.main.url(forResource: "VideoCAML", withExtension: "bundle"),
           (try? bundleURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            return bundleURL
        }
        if let rawURL = Bundle.main.url(forResource: "VideoCAML", withExtension: nil),
           (try? rawURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            return rawURL
        }
        throw ErosionCustomizationError(
            LocalizationManager.isEnglish
                ? "VideoCAML wallpaper template is missing from app bundle."
                : "应用包内缺失 VideoCAML 视频壁纸模板。"
        )
    }

    nonisolated static func makeDescriptor(
        from video: URL,
        autoReverses: Bool,
        in descriptorsDir: URL,
        progress: @escaping @Sendable (Int, Int) -> Void
    ) async throws -> String {
        let fm = FileManager.default
        let descriptorName = UUID().uuidString
        let descriptor = descriptorsDir.appendingPathComponent(descriptorName, isDirectory: true)
        try fm.copyItem(at: try templateURL(), to: descriptor)

        let wallpaperDir = descriptor.appendingPathComponent("versions/1/contents/9183.Custom-810w-1080h@2x~ipad.wallpaper", isDirectory: true)
        let caDir = wallpaperDir.appendingPathComponent("9183.Custom_Background-810w-1080h@2x~ipad.ca", isDirectory: true)
        let assets = caDir.appendingPathComponent("assets", isDirectory: true)
        try fm.createDirectory(at: assets, withIntermediateDirectories: true)

        let asset = AVURLAsset(url: video)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw ErosionCustomizationError(LocalizationManager.isEnglish ? "No video track found." : "未检测到有效视频轨道。")
        }
        let (naturalSize, transform, nominalRate) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
        let duration = try await Self.duration(of: video)
        let orientation = Self.orientation(for: transform)
        var size = naturalSize.applying(transform)
        size = CGSize(width: abs(size.width), height: abs(size.height))
        let scale = min(1, maximumPixelLength / max(size.width, size.height, 1))
        let width = Int((size.width * scale).rounded())
        let height = Int((size.height * scale).rounded())
        let sourceRate = nominalRate > 0 ? Double(nominalRate) : maximumFrameRate
        let frameRate = min(sourceRate, maximumFrameRate)
        let expected = max(1, Int((duration * frameRate).rounded(.towardZero)))
        if expected > maximumFrameCount {
            throw ErosionCustomizationError(
                LocalizationManager.isEnglish
                    ? "The video is too long to convert into a wallpaper."
                    : "视频时长超出帧数上限，请裁剪后再试。"
            )
        }

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else {
            throw reader.error ?? ErosionCustomizationError("AVAssetReader failed")
        }

        let context = CIContext(options: [.cacheIntermediates: false])
        let interval = 1.0 / frameRate
        var nextTime = -Double.infinity
        var values = ""
        var frames = 0
        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let time = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            if time.isFinite, time + 0.001 < nextTime { continue }
            nextTime = (time.isFinite ? time : 0) + interval
            guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
            if frames >= maximumFrameCount { break }
            try autoreleasepool {
                var image = CIImage(cvPixelBuffer: buffer).oriented(orientation)
                if scale < 1 {
                    image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                }
                guard let cgImage = context.createCGImage(image, from: image.extent) else { return }
                let name = "\(frames).jpg"
                try jpeg(cgImage).write(to: assets.appendingPathComponent(name), options: .atomic)
                values += "\t\t\t<CGImage src=\"assets/\(name)\"/>\n"
                frames += 1
            }
            progress(frames, expected)
        }
        if reader.status == .failed {
            throw reader.error ?? ErosionCustomizationError("AVAssetReader failed")
        }
        guard frames > 0 else {
            throw ErosionCustomizationError(LocalizationManager.isEnglish ? "No video frames decoded." : "未能解码出有效视频帧。")
        }

        let animationDuration = Double(frames) / frameRate
        let caml = """
<?xml version="1.0" encoding="UTF-8"?>

<caml xmlns="http://www.apple.com/CoreAnimation/1.0">
<CALayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" bounds="0 0 \(width) \(height)" contentsFormat="RGBA8" cornerCurve="circular" hidden="0" name="_FLOATING" position="\(width / 2) \(height / 2)">
<sublayers>
<CATransformLayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" allowsHitTesting="1" bounds="0 0 \(width) \(height)" contentsFormat="RGBA8" cornerCurve="circular" name="Chip" position="\(width / 2) \(height / 2)">
<sublayers>
<CALayer allowsEdgeAntialiasing="1" allowsGroupOpacity="1" bounds="0 0 \(width) \(height)" contentsFormat="RGBA8" cornerCurve="circular" name="CALayer1" position="\(width / 2) \(height / 2)">
<contents type="CGImage" src="assets/0.jpg"/>
<animations>
<animation type="CAKeyframeAnimation" calculationMode="linear" keyPath="contents" beginTime="1e-100" duration="\(animationDuration)" removedOnCompletion="0" repeatCount="inf" repeatDuration="0" speed="1" timeOffset="0" autoreverses="\(autoReverses ? 1 : 0)">
<values>
\(values)        </values>
        </animation>
      </animations>
    </CALayer>
  </sublayers>
    </CATransformLayer>
  </sublayers>
  <states>
    <LKState name="Locked">
  <elements/>
    </LKState>
    <LKState name="Unlock">
  <elements/>
    </LKState>
    <LKState name="Sleep">
  <elements/>
    </LKState>
  </states>
  <stateTransitions>
    <LKStateTransition fromState="*" toState="Unlock">
  <elements/>
    </LKStateTransition>
    <LKStateTransition fromState="Unlock" toState="*">
  <elements/>
    </LKStateTransition>
    <LKStateTransition fromState="*" toState="Locked">
  <elements/>
    </LKStateTransition>
    <LKStateTransition fromState="Locked" toState="*">
  <elements/>
    </LKStateTransition>
    <LKStateTransition fromState="*" toState="Sleep">
  <elements/>
    </LKStateTransition>
    <LKStateTransition fromState="Sleep" toState="*">
  <elements/>
    </LKStateTransition>
  </stateTransitions>
</CALayer>
</caml>

"""
        try Data(caml.utf8).write(to: caDir.appendingPathComponent("main.caml"), options: .atomic)
        try Data(indexXML(width: width, height: height).utf8).write(to: caDir.appendingPathComponent("index.xml"), options: .atomic)
        randomizePosterIDs(at: descriptor)
        return descriptorName
    }

    nonisolated private static func randomizePosterIDs(at descrURL: URL) {
        let id = Int.random(in: 10000...99999)
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: descrURL, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else {
            return
        }
        for case let fileURL as URL in enumerator {
            guard (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
            switch fileURL.lastPathComponent {
            case "com.apple.posterkit.provider.descriptor.identifier":
                try? String(id).data(using: .utf8)?.write(to: fileURL, options: .atomic)
            case "com.apple.posterkit.provider.contents.userInfo":
                updateBinaryPlist(at: fileURL, key: "wallpaperRepresentingIdentifier", value: id)
            case "Wallpaper.plist":
                updateBinaryPlist(at: fileURL, key: "identifier", value: id)
            default:
                break
            }
        }
    }

    nonisolated private static func updateBinaryPlist(at url: URL, key: String, value: Any) {
        guard let data = try? Data(contentsOf: url),
              var dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any] else {
            return
        }
        dict[key] = value
        if let out = try? PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0) {
            try? out.write(to: url, options: .atomic)
        }
    }

    nonisolated private static func orientation(for transform: CGAffineTransform) -> CGImagePropertyOrientation {
        let degrees = Int((atan2(transform.b, transform.a) * 180 / .pi).rounded())
        switch (degrees + 360) % 360 {
        case 90: return .right
        case 180: return .down
        case 270: return .left
        default: return .up
        }
    }

    nonisolated private static func jpeg(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw ErosionCustomizationError("JPEG encoder unavailable")
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw ErosionCustomizationError("JPEG finalize failed")
        }
        return data as Data
    }

    nonisolated private static func indexXML(width: Int, height: Int) -> String {
        """
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>assetManifest</key>
    <string>assetManifest.caml</string>
    <key>documentHeight</key>
    <real>\(height)</real>
    <key>documentResizesToView</key>
    <true/>
    <key>documentWidth</key>
    <real>\(width)</real>
    <key>dynamicGuidesEnabled</key>
    <true/>
    <key>geometryFlipped</key>
    <false/>
    <key>guidesEnabled</key>
    <true/>
    <key>interactiveMouseEventsEnabled</key>
    <true/>
    <key>interactiveShowsCursor</key>
    <true/>
    <key>interactiveTouchEventsEnabled</key>
    <false/>
    <key>loopEnd</key>
    <real>0.0</real>
    <key>loopStart</key>
    <real>0.0</real>
    <key>loopingEnabled</key>
    <false/>
    <key>multitouchDisablesMouse</key>
    <false/>
    <key>multitouchEnabled</key>
    <false/>
    <key>presentationMouseEventsEnabled</key>
    <true/>
    <key>presentationShowsCursor</key>
    <true/>
    <key>presentationTouchEventsEnabled</key>
    <false/>
    <key>rootDocument</key>
    <string>main.caml</string>
    <key>savesWindowFrame</key>
    <false/>
    <key>scalesToFitInPlayer</key>
    <true/>
    <key>showsTouches</key>
    <true/>
    <key>snappingEnabled</key>
    <true/>
    <key>timelineMarkers</key>
    <string>[(null)]</string>
    <key>touchesColor</key>
    <string>1 1 0 0.8</string>
    <key>unitsInPixelsInPlayer</key>
    <true/>
</dict>
</plist>

"""
    }
}

enum PosterCollectionsHelper {
    static func refreshSystemCollections() -> Bool {
        guard let lang = UserDefaults.standard.stringArray(forKey: "AppleLanguages")?.first ?? Locale.preferredLanguages.first else {
            return false
        }
        if objc_getClass("IPSettingsUtilities") == nil {
            _ = dlopen("/System/Library/PrivateFrameworks/InternationalSupport.framework/InternationalSupport", RTLD_NOW)
        }
        guard let cls = objc_getClass("IPSettingsUtilities") as? NSObject else { return false }
        let selector = NSSelectorFromString("setLanguage:")
        guard cls.responds(to: selector) else { return false }
        _ = cls.perform(selector, with: lang)
        return true
    }
}

final class LoopingPlayerUIView: UIView {
    private let playerLayer = AVPlayerLayer()
    private var looper: AVPlayerLooper?
    private let player = AVQueuePlayer()

    init(videoURL: URL) {
        super.init(frame: .zero)
        player.isMuted = true
        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspectFill
        layer.addSublayer(playerLayer)
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: videoURL))
        player.play()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        playerLayer.frame = bounds
    }

    func stop() {
        player.pause()
        looper?.disableLooping()
        looper = nil
        player.replaceCurrentItem(with: nil)
        player.removeAllItems()
        playerLayer.player = nil
    }
}

struct LoopingVideoPlayer: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> LoopingPlayerUIView { LoopingPlayerUIView(videoURL: url) }
    func updateUIView(_ uiView: LoopingPlayerUIView, context: Context) {}
    static func dismantleUIView(_ uiView: LoopingPlayerUIView, coordinator: ()) { uiView.stop() }
}

struct VideoWallpaperMakerView: View {
    @Environment(\.dismiss) private var dismiss
    var onCreatedPack: (TendiesObject, Bool) -> Void

    @AppStorage("ErosionX.Wallpapers.ignoreVideoDurationLimit") private var ignoreDurationLimit = false
    @State private var videos: [StagedWallpaperVideo] = []
    @State private var packTitle: String = ""
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isImporting = false
    @State private var isConverting = false
    @State private var progressText: String?

    private var remainingSlots: Int {
        max(0, VideoWallpaperEngine.maximumVideos - videos.count)
    }

    private var maxSeconds: Int {
        Int(ignoreDurationLimit ? VideoWallpaperEngine.extendedDuration : VideoWallpaperEngine.maximumDuration)
    }

    var body: some View {
        List {
            Section {
                TextField(
                    Bi("壁纸包名称（选填）", "Wallpaper Pack Name (Optional)"),
                    text: $packTitle
                )
            } header: {
                HeaderLabel(Bi("动态壁纸包信息", "Pack Info"), symbol: "film.stack")
            } footer: {
                Text(Bi(
                    "从相册挑选短视频一键生成最高 30fps 的原生 CAML 动态锁屏壁纸，无需借助外部工具或电脑端转换。",
                    "Pick short videos from Photos to build native 30fps CAML dynamic lock-screen wallpapers directly on device."
                ))
            }

            Section {
                ForEach($videos) { $video in
                    HStack(spacing: 14) {
                        LoopingVideoPlayer(url: video.url)
                            .frame(width: 68, height: 108)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .allowsHitTesting(false)
                        VStack(alignment: .leading, spacing: 8) {
                            Label(String(format: "%.1f s", video.duration), systemImage: "clock")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Toggle(isOn: $video.autoReverses) {
                                Label(Bi("首尾往返循环", "Loop Back & Forth"), systemImage: "arrow.left.arrow.right")
                            }
                            .font(.subheadline)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { offsets in
                    for idx in offsets {
                        try? fm.removeItem(at: videos[idx].url)
                    }
                    videos.remove(atOffsets: offsets)
                }

                if remainingSlots > 0 {
                    PhotosPicker(
                        selection: $pickerItems,
                        maxSelectionCount: remainingSlots,
                        matching: .videos,
                        photoLibrary: .shared()
                    ) {
                        Label(Bi("从相册选择视频", "Choose Videos from Photos"), systemImage: "video.badge.plus")
                    }
                    .disabled(isImporting || isConverting)
                }

                if isImporting {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(Bi("正在读取视频…", "Importing video…"))
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                HeaderLabel(
                    Bi("已选视频 (\(videos.count)/\(VideoWallpaperEngine.maximumVideos))", "Videos (\(videos.count)/\(VideoWallpaperEngine.maximumVideos))"),
                    symbol: "play.rectangle.on.rectangle"
                )
            } footer: {
                Text(Bi(
                    "单包最多 \(VideoWallpaperEngine.maximumVideos) 段视频，每段不超过 \(maxSeconds) 秒；左滑可移除。",
                    "Up to \(VideoWallpaperEngine.maximumVideos) videos, \(maxSeconds)s or less each. Swipe left to remove."
                ))
            }

            Section {
                Toggle(Bi("突破 12 秒时长限制（最高 60 秒）", "Ignore 12-Second Limit (Up to 60s)"), isOn: $ignoreDurationLimit)
            } footer: {
                Text(Bi(
                    "较长视频生成的壁纸帧包体积较大，若锁屏编辑页未加载请保持在 12 秒以内。",
                    "Longer videos produce larger frame packs and may take longer for PosterBoard to load."
                ))
            }

            Section {
                Button {
                    buildPack(applyImmediately: true)
                } label: {
                    Label(Bi("生成并立即应用到锁屏", "Create & Apply to Lock Screen"), systemImage: "checkmark.circle.fill")
                }
                .disabled(videos.isEmpty || isImporting || isConverting)

                Button {
                    buildPack(applyImmediately: false)
                } label: {
                    Label(Bi("生成并加入壁纸包列表", "Create & Save to Wallpaper List"), systemImage: "tray.and.arrow.down")
                }
                .disabled(videos.isEmpty || isImporting || isConverting)
            } footer: {
                if let progressText {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(progressText)
                    }
                }
            }
        }
        .navigationTitle(Bi("视频转动态壁纸", "Video to Live Wallpaper"))
        .navigationBarTitleDisplayMode(.inline)
        .disabled(isConverting)
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            pickerItems = []
            Task { await importPickedVideos(items) }
        }
    }

    private func importPickedVideos(_ items: [PhotosPickerItem]) async {
        isImporting = true
        defer { isImporting = false }
        let cap = ignoreDurationLimit ? VideoWallpaperEngine.extendedDuration : VideoWallpaperEngine.maximumDuration
        var errors: [String] = []
        for item in items {
            do {
                guard let movie = try await item.loadTransferable(type: PickedWallpaperMovie.self) else {
                    errors.append(Bi("无法读取所选视频。", "Could not load selected video."))
                    continue
                }
                let dur = try await VideoWallpaperEngine.duration(of: movie.url)
                if dur > cap + 0.25 {
                    try? fm.removeItem(at: movie.url)
                    errors.append(Bi(
                        "视频时长 \(String(format: "%.1f", dur))s 超过当前 \(Int(cap))s 上限。",
                        "Video duration \(String(format: "%.1f", dur))s exceeds \(Int(cap))s limit."
                    ))
                    continue
                }
                videos.append(StagedWallpaperVideo(url: movie.url, name: movie.url.lastPathComponent, duration: dur))
            } catch {
                errors.append(error.localizedDescription)
            }
        }
        if !errors.isEmpty {
            Alertinator.shared.alert(
                title: Bi("部分视频未能导入", "Video Import Notice"),
                body: Array(Set(errors)).joined(separator: "\n")
            )
        }
    }

    private func buildPack(applyImmediately: Bool) {
        guard !videos.isEmpty, !isConverting else { return }
        isConverting = true
        let snapshot = videos
        let rawTitle = packTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let formatter = DateFormatter()
        formatter.dateFormat = "MMdd_HHmmss"
        let stamp = formatter.string(from: Date())
        let finalName = rawTitle.isEmpty ? Bi("动态视频壁纸_\(stamp)", "VideoPack_\(stamp)") : rawTitle
        let folderName = "VideoWallpaper_\(UUID().uuidString)"
        let targetDir = AppURL.pbFolders.appendingPathComponent(folderName, isDirectory: true)

        Task {
            do {
                try fm.createDirIfNeeded(at: AppURL.pb)
                try fm.createDirIfNeeded(at: AppURL.pbFolders)
                try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)

                var descrNames: [String] = []
                for (idx, item) in snapshot.enumerated() {
                    let clipIndex = idx + 1
                    let totalClips = snapshot.count
                    let dName = try await Task.detached(priority: .userInitiated) {
                        try await VideoWallpaperEngine.makeDescriptor(
                            from: item.url,
                            autoReverses: item.autoReverses,
                            in: targetDir
                        ) { frame, total in
                            if frame == 1 || frame == total || frame % 10 == 0 {
                                Task { @MainActor in
                                    progressText = Bi(
                                        "正在转换第 \(clipIndex)/\(totalClips) 段视频：\(frame)/\(total) 帧…",
                                        "Converting video \(clipIndex)/\(totalClips): \(frame)/\(total) frames…"
                                    )
                                }
                            }
                        }
                    }.value
                    descrNames.append(dName)
                }

                for item in snapshot {
                    try? fm.removeItem(at: item.url)
                }
                videos.removeAll()
                progressText = nil
                isConverting = false

                let pack = TendiesObject(
                    name: finalName,
                    folderName: folderName,
                    descrNames: descrNames,
                    isOn: true,
                    targetDescr: .wpKit
                )
                Haptic.shared.play(.soft)
                onCreatedPack(pack, applyImmediately)
                dismiss()
            } catch {
                try? fm.removeItem(at: targetDir)
                progressText = nil
                isConverting = false
                Alertinator.shared.alert(
                    title: Bi("生成动态壁纸失败", "Failed to Create Video Wallpaper"),
                    body: error.localizedDescription
                )
            }
        }
    }
}
