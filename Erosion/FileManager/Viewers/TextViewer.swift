//
//  TextViewer.swift
//  Filos
//
//  Created by lunginspector on 5/20/26.
//

import SwiftUI
import UIKit
import ImageIO
import UniformTypeIdentifiers
import Darwin

// MARK: - UITextView Wrapper with Native iOS Find Interaction

private struct FindableTextView: UIViewRepresentable {
    @Binding var text: String
    var isEditable: Bool
    var fontSize: CGFloat
    var monospaced: Bool
    @Binding var findTrigger: Int

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: FindableTextView
        var lastHandledFindTrigger: Int = 0
        var isApplyingProgrammaticUpdate = false

        init(_ parent: FindableTextView) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            guard !isApplyingProgrammaticUpdate, parent.isEditable else { return }
            parent.text = textView.text ?? ""
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.delegate = context.coordinator
        tv.backgroundColor = .systemBackground
        tv.textColor = .label
        tv.isSelectable = true
        tv.isEditable = isEditable
        tv.isFindInteractionEnabled = true
        tv.alwaysBounceVertical = true
        tv.keyboardDismissMode = .interactive
        tv.autocorrectionType = .no
        tv.autocapitalizationType = .none
        tv.smartQuotesType = .no
        tv.smartDashesType = .no
        tv.smartInsertDeleteType = .no
        tv.textContainerInset = UIEdgeInsets(top: 10, left: 10, bottom: 32, right: 10)
        tv.font = resolvedFont
        tv.text = text
        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        context.coordinator.parent = self

        let targetFont = resolvedFont
        if uiView.font != targetFont {
            uiView.font = targetFont
        }

        if uiView.isEditable != isEditable {
            uiView.isEditable = isEditable
            if !isEditable && uiView.isFirstResponder {
                uiView.resignFirstResponder()
            }
        }

        if uiView.markedTextRange == nil && uiView.text != text {
            context.coordinator.isApplyingProgrammaticUpdate = true
            uiView.text = text
            context.coordinator.isApplyingProgrammaticUpdate = false
        }

        if findTrigger != context.coordinator.lastHandledFindTrigger {
            context.coordinator.lastHandledFindTrigger = findTrigger
            DispatchQueue.main.async {
                uiView.findInteraction?.presentFindNavigator(showingReplace: false)
            }
        }
    }

    private var resolvedFont: UIFont {
        if monospaced {
            return UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        }
        return UIFont.systemFont(ofSize: fontSize, weight: .regular)
    }
}

struct TextViewer: View {
    @EnvironmentObject var mgr: ErosionManager
    @Environment(\.dismiss) var dismiss
    
    @AppStorage("textViewerSize") var textViewerSize = 11
    @AppStorage("useMonospaced") var useMonospaced = true
    
    var fileURL: URL
    
    @State private var file = clearFileItem
    @State private var fileText = ""
    @State private var editText = ""
    @State private var isEditing = false
    @State private var findTrigger = 0
    @State private var didGrantReadAccess = false
    
    init(_ fileURL: URL) {
        self.fileURL = fileURL
    }
    
    var body: some View {
        NavigationView {
            FindableTextView(
                text: isEditing ? $editText : $fileText,
                isEditable: isEditing,
                fontSize: CGFloat(max(textViewerSize, 8)),
                monospaced: useMonospaced,
                findTrigger: $findTrigger
            )
            .navigationTitle(fileURL.deletingPathExtension().lastPathComponent.isEmpty ? fileURL.lastPathComponent : fileURL.deletingPathExtension().lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                if !file.writable {
                    HStack {
                        Spacer()
                        Button {
                            Alertinator.shared.alert(title: L("只读文件"), body: L("当前没有写入权限，仅支持读取此文件。"))
                        } label: {
                            Image(systemName: "lock")
                                .padding(10)
                        }
                        .foregroundStyle(Color.accentColor)
                        .padding(.trailing)
                        .ignoresSafeArea()
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 12) {
                        if isEditing {
                            Button {
                                isEditing = false
                                editText = fileText
                            } label: {
                                ToolbarLabel("取消", symbol: "xmark")
                            }
                        }
                        
                        Menu {
                            Button {
                                findTrigger &+= 1
                            } label: {
                                Label(
                                    LocalizationManager.isEnglish ? "Find in File" : "页内查找",
                                    systemImage: "magnifyingglass"
                                )
                            }

                            if file.writable && !isEditing {
                                Button {
                                    editText = fileText
                                    isEditing = true
                                } label: {
                                    Label("编辑", systemImage: "pencil")
                                }
                            }
                            
                            Button {
                                Haptic.shared.play(.soft)
                                UIPasteboard.general.string = isEditing ? editText : fileText
                            } label: {
                                Label("复制", systemImage: "doc.on.doc")
                            }
                            
                            Button {
                                if let url = makeTemp(fileURL) {
                                    presentShareSheet(with: url)
                                }
                            } label: {
                                Label("分享", systemImage: "square.and.arrow.up")
                            }
                        } label: {
                            Label("菜单", systemImage: "ellipsis")
                                .labelStyle(.iconOnly)
                        }
                    }
                }
                
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 12) {
                        Button {
                            findTrigger &+= 1
                        } label: {
                            Image(systemName: "magnifyingglass")
                        }
                        .accessibilityLabel(LocalizationManager.isEnglish ? "Find in File" : "页内查找")

                        if isEditing {
                            Button(role: .adaptiveConfirm) {
                                let res = writeTextIntoFile(fileURL, string: editText)
                                if res {
                                    isEditing = false
                                    let refreshed = getFileText(fileURL)
                                    fileText = refreshed
                                    editText = refreshed
                                }
                            } label: {
                                ToolbarLabel("保存", symbol: "checkmark")
                            }
                        } else {
                            Button {
                                dismiss()
                                mgr.refreshFiles.toggle()
                            } label: {
                                ToolbarLabel("关闭", symbol: "xmark")
                            }
                        }
                    }
                }
            }
            .onAppear {
                if !fm.isReadableFile(atPath: fileURL.path) && !wq.hasActiveAccess(path: fileURL.path) {
                    if wq.grantAccess(path: fileURL.path, requireWrite: false).0 {
                        didGrantReadAccess = true
                    }
                }
                file = getFileItem(at: fileURL)
                let text = getFileText(fileURL)
                fileText = text
                editText = text
            }
            .onDisappear {
                if didGrantReadAccess {
                    wq.releaseAccess(path: fileURL.path)
                    didGrantReadAccess = false
                }
            }
        }
        .navigationViewStyle(.stack)
    }
    
    private func writeTextIntoFile(_ url: URL, string: String) -> Bool {
        if url.lastPathComponent == "com.apple.MobileGestalt.plist" {
            Alertinator.shared.alert(title: L("已拦截高危编辑！"), body: L("禁止使用纯文本编辑器直接覆盖二进制 MobileGestalt 系统缓存文件！"))
            return false
        }
        let data = Data(string.utf8)
        let ext = url.pathExtension.lowercased()
        if ext == "plist" {
            guard (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) != nil else {
                Alertinator.shared.alert(title: L("Plist 语法校验未通过！"), body: L("当前编辑的 XML Plist 存在语法错误，安全护栏已拒绝写入以免损坏配置。"))
                return false
            }
        } else if ext == "json" {
            guard (try? JSONSerialization.jsonObject(with: data)) != nil else {
                Alertinator.shared.alert(title: L("JSON 语法校验未通过！"), body: L("当前编辑的 JSON 存在语法错误，安全护栏已拒绝写入。"))
                return false
            }
        }

        if fm.fileExists(atPath: url.path) {
            let atomicRes = writeFileAtomically(data, to: url, allowEmpty: string.isEmpty)
            if !atomicRes.0 {
                Alertinator.shared.alert(title: L("原位安全保存失败！"), body: atomicRes.1)
            }
            return atomicRes.0
        }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            print("(fm) failed to write data: \(error.localizedDescription)")
        }
        return false
    }
}

// MARK: - Built-in Image Viewer (WebP, Animated GIF/WebP/APNG, HEIC, PNG, JPEG, Zoom & Pan)

private nonisolated struct DecodedImagePayload: @unchecked Sendable {
    let image: UIImage
    let pixelWidth: Int
    let pixelHeight: Int
    let frameCount: Int
    let formatLabel: String
    let fileSize: Int64
}

private final class ImageZoomContainerScrollView: UIScrollView {
    let imageView = UIImageView()
    private var lastBoundsSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        minimumZoomScale = 1.0
        maximumZoomScale = 6.0
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        bouncesZoom = true
        backgroundColor = .clear

        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        addSubview(imageView)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        if bounds.size != lastBoundsSize {
            lastBoundsSize = bounds.size
            if zoomScale != 1.0 {
                setZoomScale(1.0, animated: false)
            }
            contentSize = bounds.size
            imageView.frame = bounds
        }
    }

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        if zoomScale > 1.05 {
            setZoomScale(1.0, animated: true)
        } else {
            let point = recognizer.location(in: imageView)
            let targetScale: CGFloat = 2.5
            let w = bounds.width / targetScale
            let h = bounds.height / targetScale
            let rect = CGRect(x: point.x - w / 2, y: point.y - h / 2, width: w, height: h)
            zoom(to: rect, animated: true)
        }
    }
}

private struct ZoomableImageScrollView: UIViewRepresentable {
    let image: UIImage

    final class Coordinator: NSObject, UIScrollViewDelegate {
        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            (scrollView as? ImageZoomContainerScrollView)?.imageView
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> ImageZoomContainerScrollView {
        let sv = ImageZoomContainerScrollView()
        sv.delegate = context.coordinator
        sv.imageView.image = image
        if image.images != nil {
            sv.imageView.startAnimating()
        }
        return sv
    }

    func updateUIView(_ uiView: ImageZoomContainerScrollView, context: Context) {
        if uiView.imageView.image !== image {
            uiView.setZoomScale(1.0, animated: false)
            uiView.imageView.image = image
            if image.images != nil {
                uiView.imageView.startAnimating()
            }
        }
    }
}

struct ImageViewer: View {
    @Environment(\.dismiss) private var dismiss

    let fileURL: URL

    @State private var payload: DecodedImagePayload?
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var useCheckerBackdrop = false
    @State private var didGrantReadAccess = false
    @State private var decodeTask: Task<Void, Never>?

    init(_ fileURL: URL) {
        self.fileURL = fileURL
    }

    var body: some View {
        NavigationView {
            ZStack {
                (useCheckerBackdrop ? Color(.secondarySystemBackground) : Color(.systemBackground))
                    .ignoresSafeArea()

                if isLoading {
                    ProgressView(LocalizationManager.isEnglish ? "Decoding image..." : "正在解析图像…")
                } else if let payload {
                    ZoomableImageScrollView(image: payload.image)
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    ContentUnavailableView {
                        Label(
                            LocalizationManager.isEnglish ? "Cannot Preview Image" : "无法预览此图像",
                            systemImage: "photo.badge.exclamationmark"
                        )
                    } description: {
                        Text(loadError ?? (LocalizationManager.isEnglish ? "Unsupported or corrupted image data." : "图像格式不受支持或文件已损坏。"))
                    }
                }
            }
            .navigationTitle(fileURL.lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                if let payload {
                    Text(metadataSummary(for: payload))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 8)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Button {
                            useCheckerBackdrop.toggle()
                        } label: {
                            Label(
                                LocalizationManager.isEnglish
                                    ? (useCheckerBackdrop ? "Default Background" : "Contrast Background")
                                    : (useCheckerBackdrop ? "恢复默认背景" : "切换对比度背景"),
                                systemImage: "circle.lefthalf.filled"
                            )
                        }

                        Button {
                            if copyFileToClipboard(fileURL) {
                                Haptic.shared.play(.soft)
                            } else if let img = payload?.image {
                                UIPasteboard.general.image = img
                                Haptic.shared.play(.soft)
                            }
                        } label: {
                            Label("复制", systemImage: "doc.on.doc")
                        }

                        Button {
                            if let temp = makeTemp(fileURL) {
                                presentShareSheet(with: temp)
                            }
                        } label: {
                            Label("分享", systemImage: "square.and.arrow.up")
                        }
                    } label: {
                        Label("菜单", systemImage: "ellipsis")
                            .labelStyle(.iconOnly)
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        ToolbarLabel("关闭", symbol: "xmark")
                    }
                }
            }
            .onAppear {
                startDecoding()
            }
            .onDisappear {
                decodeTask?.cancel()
                decodeTask = nil
                if didGrantReadAccess {
                    wq.releaseAccess(path: fileURL.path)
                    didGrantReadAccess = false
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func metadataSummary(for info: DecodedImagePayload) -> String {
        var parts: [String] = [info.formatLabel]
        if info.pixelWidth > 0 && info.pixelHeight > 0 {
            parts.append("\(info.pixelWidth)×\(info.pixelHeight)")
        }
        if info.frameCount > 1 {
            parts.append(
                LocalizationManager.isEnglish
                    ? "\(info.frameCount) frames"
                    : "\(info.frameCount) 帧动图"
            )
        }
        parts.append(ByteCountFormatter.string(fromByteCount: max(info.fileSize, 0), countStyle: .file))
        return parts.joined(separator: " · ")
    }

    private func startDecoding() {
        decodeTask?.cancel()
        isLoading = true
        loadError = nil

        if !fm.isReadableFile(atPath: fileURL.path) && !wq.hasActiveAccess(path: fileURL.path) {
            if wq.grantAccess(path: fileURL.path, requireWrite: false).0 {
                didGrantReadAccess = true
            }
        }

        let targetURL = fileURL
        decodeTask = Task.detached(priority: .userInitiated) {
            let outcome = Self.decodeImage(at: targetURL)
            await MainActor.run {
                guard !Task.isCancelled else { return }
                isLoading = false
                switch outcome {
                case .success(let decoded):
                    payload = decoded
                case .failure(let err):
                    loadError = err.localizedDescription
                }
            }
        }
    }

    private nonisolated static func decodeImage(at url: URL) -> Result<DecodedImagePayload, Error> {
        var st = stat()
        guard stat(url.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG, st.st_size > 0 else {
            return .failure(FileManagerOpError.operationFailed(
                LocalizationManager.isEnglish ? "File is empty or unreadable." : "文件为空或无法读取。"
            ))
        }
        let byteSize = Int64(st.st_size)

        let srcOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, srcOpts as CFDictionary) else {
            return .failure(FileManagerOpError.operationFailed(
                LocalizationManager.isEnglish ? "Could not open image source." : "无法创建图像解码源。"
            ))
        }

        let totalFrames = CGImageSourceGetCount(source)
        guard totalFrames > 0 else {
            return .failure(FileManagerOpError.operationFailed(
                LocalizationManager.isEnglish ? "No decodable image frames found." : "文件中未包含可解码的图像帧。"
            ))
        }

        let formatLabel = friendlyFormatName(utTypeString: CGImageSourceGetType(source) as String?, fallbackExt: url.pathExtension)
        let firstProps = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let rawWidth = (firstProps?[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let rawHeight = (firstProps?[kCGImagePropertyPixelHeight] as? Int) ?? 0

        if totalFrames == 1 {
            let thumbOpts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: 4096
            ]
            if let cgImg = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary) {
                let uiImg = UIImage(cgImage: cgImg)
                let w = rawWidth > 0 ? rawWidth : cgImg.width
                let h = rawHeight > 0 ? rawHeight : cgImg.height
                return .success(DecodedImagePayload(image: uiImg, pixelWidth: w, pixelHeight: h, frameCount: 1, formatLabel: formatLabel, fileSize: byteSize))
            }
            if let fallback = UIImage(contentsOfFile: url.path) {
                let w = rawWidth > 0 ? rawWidth : Int(fallback.size.width * fallback.scale)
                let h = rawHeight > 0 ? rawHeight : Int(fallback.size.height * fallback.scale)
                return .success(DecodedImagePayload(image: fallback, pixelWidth: w, pixelHeight: h, frameCount: 1, formatLabel: formatLabel, fileSize: byteSize))
            }
            return .failure(FileManagerOpError.operationFailed(
                LocalizationManager.isEnglish ? "Failed to decode image pixels." : "图像像素解码失败。"
            ))
        }

        let maxSampledFrames = 180
        let step = max(1, Int(ceil(Double(totalFrames) / Double(maxSampledFrames))))
        let sampledEstimate = (totalFrames + step - 1) / step
        let maxFramePixelSize = sampledEstimate > 60 ? 960 : 1280

        let frameOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxFramePixelSize
        ]

        var frames: [UIImage] = []
        frames.reserveCapacity(min(totalFrames, maxSampledFrames))
        var totalDuration: TimeInterval = 0

        var idx = 0
        while idx < totalFrames {
            if Task.isCancelled {
                return .failure(CancellationError())
            }
            if let cgFrame = CGImageSourceCreateThumbnailAtIndex(source, idx, frameOpts as CFDictionary) {
                frames.append(UIImage(cgImage: cgFrame))
                var sliceDelay: TimeInterval = 0
                let endSlice = min(totalFrames, idx + step)
                for subIdx in idx..<endSlice {
                    sliceDelay += frameDuration(at: subIdx, source: source)
                }
                totalDuration += sliceDelay
            }
            idx += step
        }

        guard !frames.isEmpty else {
            return .failure(FileManagerOpError.operationFailed(
                LocalizationManager.isEnglish ? "Failed to decode animated frames." : "动图帧序列解码失败。"
            ))
        }

        let finalImage: UIImage
        if frames.count == 1 {
            finalImage = frames[0]
        } else {
            finalImage = UIImage.animatedImage(with: frames, duration: max(totalDuration, 0.05)) ?? frames[0]
        }

        let w = rawWidth > 0 ? rawWidth : Int(frames[0].size.width)
        let h = rawHeight > 0 ? rawHeight : Int(frames[0].size.height)
        return .success(DecodedImagePayload(
            image: finalImage,
            pixelWidth: w,
            pixelHeight: h,
            frameCount: totalFrames,
            formatLabel: formatLabel,
            fileSize: byteSize
        ))
    }

    private nonisolated static func frameDuration(at index: Int, source: CGImageSource) -> TimeInterval {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any] else {
            return 0.1
        }
        var delay: Double?
        if let gif = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
            delay = (gif[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
                ?? (gif[kCGImagePropertyGIFDelayTime] as? Double)
        } else if let webp = props[kCGImagePropertyWebPDictionary] as? [CFString: Any] {
            delay = (webp[kCGImagePropertyWebPUnclampedDelayTime] as? Double)
                ?? (webp[kCGImagePropertyWebPDelayTime] as? Double)
        } else if let png = props[kCGImagePropertyPNGDictionary] as? [CFString: Any] {
            delay = (png[kCGImagePropertyAPNGUnclampedDelayTime] as? Double)
                ?? (png[kCGImagePropertyAPNGDelayTime] as? Double)
        }
        if let d = delay, d >= 0.011 {
            return d
        }
        return 0.1
    }

    private nonisolated static func friendlyFormatName(utTypeString: String?, fallbackExt: String) -> String {
        if let raw = utTypeString?.lowercased() {
            if raw.contains("webp") { return "WebP" }
            if raw.contains("gif") { return "GIF" }
            if raw.contains("png") { return "PNG" }
            if raw.contains("jpeg") || raw.contains("jpg") { return "JPEG" }
            if raw.contains("heic") { return "HEIC" }
            if raw.contains("heif") { return "HEIF" }
            if raw.contains("avif") { return "AVIF" }
            if raw.contains("bmp") { return "BMP" }
            if raw.contains("tiff") { return "TIFF" }
            if raw.contains("ico") { return "ICO" }
            if let ut = UTType(raw), let ext = ut.preferredFilenameExtension {
                return ext.uppercased()
            }
        }
        let cleanExt = fallbackExt.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleanExt.isEmpty ? "IMAGE" : cleanExt.uppercased()
    }
}
