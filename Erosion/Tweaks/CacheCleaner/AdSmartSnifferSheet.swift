//
//  AdSmartSnifferSheet.swift
//  ErosionX
//
//  Heuristic + magic-byte splash ad SDK sniffer for unrecorded third-party apps,
//  inline sample image preview, one-tap lock, and portable cross-device JSON rule export/import.
//

import SwiftUI
import UniformTypeIdentifiers
import Darwin

nonisolated struct SniffedAdCandidate: Identifiable, Hashable, Sendable {
    var id: String { canonicalPath }
    let bundleOrGroupID: String
    let displayAppTitle: String
    let isAppGroup: Bool
    let containerURL: URL
    let fullPath: String
    let canonicalPath: String
    let relativePath: String
    let reasonZH: String
    let reasonEN: String
    let imageCount: Int
    let videoCount: Int
    let totalBytes: Int64
    let sampleImagePaths: [String]
    var isLockedNow: Bool
}

nonisolated struct PortableAdRuleEntry: Codable, Hashable, Sendable {
    let bundleOrGroupID: String
    let isAppGroup: Bool
    let relativePath: String
    let note: String
}

nonisolated struct PortableAdRuleBundle: Codable, Sendable {
    let format: String
    let version: Int
    let exportedAt: String
    let rules: [PortableAdRuleEntry]
}

private struct SnifferImagePreviewItem: Identifiable {
    var id: String { url.path }
    let url: URL
}

private nonisolated final class SnifferCancelToken: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    init() {}
    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
    var isCancelled: Bool {
        lock.lock()
        let v = cancelled
        lock.unlock()
        return v
    }
}

struct AdSmartSnifferSheet: View {
    var existingCanonicalPaths: Set<String>
    var onRulesMutated: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var isSniffing = false
    @State private var scannedCount = 0
    @State private var totalContainers = 0
    @State private var candidates: [SniffedAdCandidate] = []
    @State private var previewImageItem: SnifferImagePreviewItem?
    @State private var showJSONImporter = false
    @State private var busyID: String?
    @State private var cancelToken: SnifferCancelToken?

    private static var isEn: Bool { LocalizationManager.isEnglish }

    nonisolated private static let forbiddenDirNames: Set<String> = [
        "documents", "library", "caches", "tmp", "preferences", "application support",
        "splashboard", "webkit", "fscacheddata", "com.apple.nsurlsessiond",
        "cookies", "httpstorages", "saved application state", "cloudkit",
        "snapshots", "flutter_assets", "downloads", "download",
        "uploads", "upload", "databases", "database", "db", "wcdb",
        "draft", "drafts", "account", "accounts", "chat", "messages", "avatar", "emoji"
    ]

    nonisolated private static let lexicalFingerprints: [(token: String, zh: String, en: String)] = [
        ("cnsplash", "阿里 CNSplash 开屏框架", "Alibaba CNSplash SDK"),
        ("xhlaunchad", "XHLaunchAd 开屏组件", "XHLaunchAd Splash SDK"),
        ("buad", "穿山甲 BUAd 广告组件", "Pangle BUAd SDK"),
        ("csjad", "穿山甲 CSJ 广告组件", "Pangle CSJ Ad SDK"),
        ("csj_", "穿山甲 CSJ 广告缓存", "Pangle CSJ Cache"),
        ("pangle", "Pangle 广告 SDK", "Pangle Ad SDK"),
        ("gdt", "腾讯优量汇 / 广点通 SDK", "Tencent GDT Ad SDK"),
        ("ylh", "腾讯优量汇广告缓存", "Tencent YLH Ad Cache"),
        ("tadsplash", "腾讯 TAD 开屏缓存", "Tencent TAD Splash"),
        ("ksad", "快手联盟 KSAd 广告组件", "Kuaishou KSAd SDK"),
        ("sigmob", "Sigmob 广告 SDK", "Sigmob Ad SDK"),
        ("mintegral", "Mintegral 广告 SDK", "Mintegral Ad SDK"),
        ("beizi", "倍孜 Beizi 广告 SDK", "Beizi Ad SDK"),
        ("tanx", "阿里妈妈 Tanx 广告 SDK", "Alimama Tanx SDK"),
        ("jadyun", "京东 JADYun 广告 SDK", "JD JADYun Ad SDK"),
        ("anythink", "TopOn AnyThink 聚合广告", "TopOn AnyThink SDK"),
        ("topon", "TopOn 聚合广告 SDK", "TopOn Ad SDK"),
        ("windmill", "WindMill 聚合广告 SDK", "WindMill Ad SDK"),
        ("octopus", "章鱼移动广告 SDK", "Octopus Ad SDK"),
        ("qumeng", "趣盟广告 SDK", "QuMeng Ad SDK"),
        ("mobads", "百度百青藤 MobAds", "Baidu MobAds SDK"),
        ("kaiping", "开屏广告缓存目录 (kaiping)", "Splash Cache (kaiping)"),
        ("openscreen", "开屏素材目录 (OpenScreen)", "OpenScreen Ad Cache"),
        ("launchad", "启动广告目录 (LaunchAd)", "LaunchAd Cache"),
        ("bootad", "冷启动广告目录 (BootAd)", "BootAd Cache"),
        ("welcomead", "欢迎页广告目录 (WelcomeAd)", "WelcomeAd Cache"),
        ("splashvideo", "视频开屏缓存目录", "Splash Video Cache"),
        ("splashimage", "图片开屏缓存目录", "Splash Image Cache"),
        ("splashcache", "开屏磁盘缓存目录", "Splash Disk Cache"),
        ("splash_cache", "开屏磁盘缓存目录", "Splash Disk Cache"),
        ("splash", "疑似开屏缓存目录 (Splash)", "Suspected Splash Folder")
    ]

    var body: some View {
        NavigationStack {
            List {
                Section(Bi("智能嗅探与跨机规则共享", "Smart Sniffer & Portable Rules")) {
                    HStack(spacing: 12) {
                        ToolIcon(symbol: "wand.and.rays", tint: Color.accentColor, size: 34)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(Bi("未知开屏 SDK 与魔数素材嗅探", "Unrecorded Splash SDK & Media Sniffer"))
                                .font(.subheadline.weight(.semibold))
                            Text(Bi(
                                "扫描尚未收录的第三方开屏目录与无扩展名图片/视频广告素材，支持预览样本图后一键加入监控并锁死。",
                                "Scans third-party containers for unrecorded splash SDK folders and extensionless WebP/JPEG/MP4 ad assets."
                            ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        if isSniffing {
                            ProgressView()
                        }
                    }
                    .padding(.vertical, 2)

                    Button {
                        startSmartSniff()
                    } label: {
                        Label(
                            isSniffing
                                ? Bi("正在嗅探 (\(scannedCount)/\(totalContainers))…", "Sniffing (\(scannedCount)/\(totalContainers))...")
                                : Bi("重新嗅探本机未知开屏目录", "Rescan Unrecorded Splash Folders"),
                            systemImage: "sparkle.magnifyingglass"
                        )
                        .fontWeight(.semibold)
                    }
                    .disabled(isSniffing)

                    HStack(spacing: 12) {
                        Button {
                            exportCustomRulesJSON()
                        } label: {
                            Label(
                                Bi("导出自定义规则 JSON", "Export Custom JSON"),
                                systemImage: "square.and.arrow.up"
                            )
                            .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)

                        Button {
                            showJSONImporter = true
                        } label: {
                            Label(
                                Bi("导入规则 JSON", "Import JSON"),
                                systemImage: "square.and.arrow.down"
                            )
                            .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.vertical, 2)
                }

                Section {
                    if candidates.isEmpty {
                        if !isSniffing {
                            Text(Bi(
                                "暂未发现内置目录库以外的新疑似开屏目录（已收录的目录请直接在上一页锁死）",
                                "No additional unrecorded splash directories detected beyond the built-in catalog."
                            ))
                            .foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(candidates) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .top) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.displayAppTitle)
                                            .font(.subheadline.weight(.semibold))
                                            .lineLimit(1)
                                        Text(Self.isEn ? item.reasonEN : item.reasonZH)
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                    Spacer()
                                    Text(AppContainerDirectoryHelper.formatBytes(item.totalBytes))
                                        .font(.caption.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }

                                Text(item.relativePath)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)

                                HStack(spacing: 8) {
                                    if item.imageCount > 0 || item.videoCount > 0 {
                                        Text(Bi(
                                            "检出素材：图片 \(item.imageCount) 张 · 视频 \(item.videoCount) 段",
                                            "Media: \(item.imageCount) image(s) · \(item.videoCount) video(s)"
                                        ))
                                        .font(.caption2)
                                        .foregroundStyle(.blue)
                                    }
                                    Spacer()

                                    if let firstImg = item.sampleImagePaths.first {
                                        Button {
                                            previewSampleImage(path: firstImg, containerURL: item.containerURL)
                                        } label: {
                                            Label(Bi("看样本图", "Preview"), systemImage: "photo")
                                                .font(.caption.weight(.medium))
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.small)
                                    }

                                    Button {
                                        addAndLockCandidate(item)
                                    } label: {
                                        HStack(spacing: 3) {
                                            Image(systemName: item.isLockedNow ? "checkmark.shield.fill" : "lock.fill")
                                            Text(item.isLockedNow
                                                 ? Bi("已加监控并锁死", "Added & Locked")
                                                 : Bi("加入并锁死", "Add & Lock"))
                                        }
                                        .font(.caption.weight(.semibold))
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                    .tint(item.isLockedNow ? .green : Color.accentColor)
                                    .disabled(item.isLockedNow || busyID == item.id)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                } header: {
                    Text(Bi("新嗅探疑似开屏目录 (\(candidates.count))", "Unrecorded Splash Candidates (\(candidates.count))"))
                } footer: {
                    Text(Bi(
                        "建议先点「看样本图」确认目录内确实是开屏广告图，再点「加入并锁死」。加入后会自动持久保存在自定义列表中，随时可在主列表一键恢复读写。",
                        "Tap Preview to visually confirm cached ad artwork before locking. Locked custom targets can be unlocked anytime from the main list."
                    ))
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(18)
            .navigationTitle(Bi("开屏广告自动嗅探", "Splash Ad Sniffer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(Bi("完成", "Done")) {
                        dismiss()
                    }
                }
            }
            .sheet(item: $previewImageItem) { item in
                ImageViewer(item.url)
            }
            .fileImporter(
                isPresented: $showJSONImporter,
                allowedContentTypes: [.json, .plainText],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let first = urls.first else { return }
                    importCustomRulesJSON(from: first)
                case .failure(let err):
                    Alertinator.shared.alert(
                        title: Bi("读取 JSON 失败", "Failed to Read JSON"),
                        body: err.localizedDescription
                    )
                }
            }
            .onAppear {
                if candidates.isEmpty && !isSniffing {
                    startSmartSniff()
                }
            }
            .onDisappear {
                cancelToken?.cancel()
                cancelToken = nil
                isSniffing = false
            }
        }
    }

    // MARK: - Actions

    private func previewSampleImage(path: String, containerURL: URL) {
        _ = wq.grantAccess(path: containerURL.path, requireWrite: false)
        _ = wq.grantAccess(path: (path as NSString).deletingLastPathComponent, requireWrite: false)
        _ = wq.grantAccess(path: path, requireWrite: false)
        previewImageItem = SnifferImagePreviewItem(url: URL(fileURLWithPath: path))
    }

    private func addAndLockCandidate(_ item: SniffedAdCandidate) {
        guard busyID == nil else { return }
        busyID = item.id
        let note = Self.isEn ? item.reasonEN : item.reasonZH
        AdCustomWatchStore.shared.addValidatedRule(canonicalPath: item.canonicalPath, note: note)

        DispatchQueue.global(qos: .userInitiated).async {
            let ok = AdCacheBlockerView.lockCustomPathImmediately(
                fullPath: item.fullPath,
                containerURL: item.containerURL
            )
            DispatchQueue.main.async {
                busyID = nil
                if let idx = candidates.firstIndex(where: { $0.id == item.id }) {
                    candidates[idx].isLockedNow = ok
                }
                Haptic.shared.notify(ok ? .success : .warning)
                onRulesMutated()
            }
        }
    }

    // MARK: - Portable JSON Export / Import

    private func exportCustomRulesJSON() {
        let rules = AdCustomWatchStore.shared.rulesSnapshot()
        guard !rules.isEmpty else {
            Alertinator.shared.alert(
                title: Bi("暂无自定义规则可导出", "No Custom Rules Yet"),
                body: Bi("请先从下方嗅探结果点击「加入并锁死」，或手动添加自定义广告目录后再导出。", "Add or lock at least one custom splash rule before exporting.")
            )
            return
        }

        var portable: [PortableAdRuleEntry] = []
        for rule in rules {
            let canon = AdCustomWatchStore.canonicalVarPath(rule.fullPath)
            guard let root = AdCustomWatchStore.containerRootPath(forCanonicalPath: canon) else { continue }
            let isGroup = root.hasPrefix("/var/mobile/Containers/Shared/AppGroup/")
            let prefix = root + "/"
            guard canon.hasPrefix(prefix) else { continue }
            let rel = String(canon.dropFirst(prefix.count))
            let containerURL = URL(fileURLWithPath: root)
            let wasActive = wq.hasActiveAccess(path: root)
            if !wasActive { _ = wq.grantAccess(path: root, requireWrite: false) }
            let bid = CSStoreEngine.shared.bundleID(forContainerPath: root, allowDiscovery: false)
                ?? getBIDFromXattr(containerURL)
                ?? ""
            if !wasActive { wq.releaseAccess(path: root) }
            guard !bid.isEmpty else { continue }
            portable.append(PortableAdRuleEntry(
                bundleOrGroupID: bid,
                isAppGroup: isGroup,
                relativePath: rel,
                note: rule.note
            ))
        }

        guard !portable.isEmpty else {
            Alertinator.shared.alert(
                title: Bi("无法解析规则所属应用", "Could Not Resolve Bundle IDs"),
                body: Bi("当前自定义路径所属的应用可能已被卸载。", "Target apps for custom paths may have been uninstalled.")
            )
            return
        }

        let iso = ISO8601DateFormatter().string(from: Date())
        let bundle = PortableAdRuleBundle(
            format: "erosion-ad-rules",
            version: 1,
            exportedAt: iso,
            rules: portable
        )
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        if let data = try? enc.encode(bundle) {
            let outURL = URL.temporaryDirectory.appendingPathComponent("ErosionX_SplashAd_Rules.json")
            try? fm.removeItem(at: outURL)
            if (try? data.write(to: outURL, options: .atomic)) != nil {
                presentShareSheet(with: outURL)
            }
        }
    }

    private func importCustomRulesJSON(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let bundle = try JSONDecoder().decode(PortableAdRuleBundle.self, from: data)
            var groupMap: [String: String] = [:]
            for rawGroupPath in fsHandlers.getDirPaths(FSURL.appGroup.path) {
                let gURL = URL(fileURLWithPath: rawGroupPath)
                let wasActive = wq.hasActiveAccess(path: rawGroupPath)
                if !wasActive { _ = wq.grantAccess(path: rawGroupPath, requireWrite: false) }
                if let gid = CSStoreEngine.shared.bundleID(forContainerPath: rawGroupPath, allowDiscovery: false) ?? getBIDFromXattr(gURL) {
                    groupMap[gid.lowercased()] = rawGroupPath
                }
                if !wasActive { wq.releaseAccess(path: rawGroupPath) }
            }

            var importedCount = 0
            for entry in bundle.rules {
                let cleanRel = entry.relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
                guard !cleanRel.isEmpty, !cleanRel.contains("..") else { continue }
                let resolvedRoot: String
                if entry.isAppGroup {
                    resolvedRoot = groupMap[entry.bundleOrGroupID.lowercased()] ?? ""
                } else {
                    resolvedRoot = fsHandlers.getContainerPath(at: FSURL.appContainers, forMatch: entry.bundleOrGroupID)
                }
                guard !resolvedRoot.isEmpty else { continue }
                let fullURL = URL(fileURLWithPath: resolvedRoot).appendingPathComponent(cleanRel)
                let canon = AdCustomWatchStore.canonicalVarPath(fullURL.path)
                AdCustomWatchStore.shared.addValidatedRule(canonicalPath: canon, note: entry.note)
                importedCount += 1
            }

            onRulesMutated()
            Haptic.shared.notify(.success)
            Alertinator.shared.alert(
                title: Bi("导入规则完成", "Rules Imported"),
                body: Bi(
                    "共读取 \(bundle.rules.count) 条规则，已匹配本机已安装应用并导入 \(importedCount) 条。",
                    "Read \(bundle.rules.count) rule(s); matched and imported \(importedCount) for installed apps on this device."
                )
            )
        } catch {
            Alertinator.shared.alert(
                title: Bi("解析规则 JSON 失败", "Invalid Rule JSON"),
                body: error.localizedDescription
            )
        }
    }

    // MARK: - Background Sniffer Engine

    private func startSmartSniff() {
        guard !isSniffing else { return }
        let token = SnifferCancelToken()
        cancelToken?.cancel()
        cancelToken = token
        isSniffing = true
        scannedCount = 0
        candidates = []

        let knownSet = existingCanonicalPaths.union(
            Set(AdCustomWatchStore.shared.rulesSnapshot().map { AdCustomWatchStore.canonicalVarPath($0.fullPath) })
        )
        let selfBID = Bundle.main.bundleIdentifier ?? "com.altion.ErosionX"

        DispatchQueue.global(qos: .userInitiated).async {
            let appPaths = fsHandlers.getDirPaths(FSURL.appContainers.path)
            let groupPaths = fsHandlers.getDirPaths(FSURL.appGroup.path)
            var targets: [(path: String, isGroup: Bool)] = []
            var seen = Set<String>()
            for p in appPaths {
                let n = CSStoreEngine.normalizeVarPath(p)
                if seen.insert(n).inserted { targets.append((p, false)) }
            }
            for p in groupPaths {
                let n = CSStoreEngine.normalizeVarPath(p)
                if seen.insert(n).inserted { targets.append((p, true)) }
            }

            DispatchQueue.main.async {
                guard !token.isCancelled else { return }
                self.totalContainers = targets.count
            }

            var found: [SniffedAdCandidate] = []
            var step = 0
            for t in targets {
                if token.isCancelled { break }
                step += 1
                let hits = Self.sniffSingleContainer(
                    rawPath: t.path,
                    isGroup: t.isGroup,
                    selfBID: selfBID,
                    knownCanonicalPaths: knownSet,
                    token: token
                )
                if !hits.isEmpty {
                    found.append(contentsOf: hits)
                }
                if (step & 7) == 0 || step == targets.count {
                    let prog = step
                    let snap = found.sorted { $0.totalBytes > $1.totalBytes }
                    DispatchQueue.main.async {
                        guard !token.isCancelled else { return }
                        self.scannedCount = prog
                        self.candidates = snap
                    }
                }
            }

            let sortedFinal = found.sorted { $0.totalBytes > $1.totalBytes }
            DispatchQueue.main.async {
                guard !token.isCancelled else { return }
                self.candidates = sortedFinal
                self.isSniffing = false
            }
        }
    }

    private static func sniffSingleContainer(
        rawPath: String,
        isGroup: Bool,
        selfBID: String,
        knownCanonicalPaths: Set<String>,
        token: SnifferCancelToken
    ) -> [SniffedAdCandidate] {
        if token.isCancelled { return [] }
        let url = URL(fileURLWithPath: rawPath)
        let normRoot = CSStoreEngine.normalizeVarPath(url.path)

        let preBID = CSStoreEngine.shared.bundleID(forContainerPath: normRoot, allowDiscovery: false)
        if let preBID, !preBID.isEmpty {
            if preBID == selfBID || AdCacheBlockerView.protectedBundleIDs.contains(preBID) || preBID.lowercased().hasPrefix("com.apple.") || preBID.lowercased().hasPrefix("group.com.apple.") {
                return []
            }
            if AdWhitelistStore.shared.isContainerWhitelisted(id: preBID, isAppGroup: isGroup) {
                return []
            }
        }

        let wasActive = wq.hasActiveAccess(path: url.path)
        let grantRes = wq.grantAccess(path: url.path, requireWrite: false)
        guard grantRes.0 else {
            if grantRes.1 == -8 {
                token.cancel()
            }
            return []
        }
        defer {
            if !wasActive { wq.releaseAccess(path: url.path) }
        }

        guard let bid = preBID ?? getBIDFromXattr(url),
              !bid.isEmpty,
              bid != selfBID,
              !AdCacheBlockerView.protectedBundleIDs.contains(bid),
              !bid.lowercased().hasPrefix("com.apple."),
              !bid.lowercased().hasPrefix("group.com.apple."),
              !AdWhitelistStore.shared.isContainerWhitelisted(id: bid, isAppGroup: isGroup) else {
            return []
        }

        let appTitle = isGroup
            ? "[AppGroup] \(bid)"
            : AppContainerDirectoryHelper.displayName(for: bid)

        var out: [SniffedAdCandidate] = []
        var visited = Set<String>()
        let scanRoots = ["Library/Caches", "tmp", "Documents", "Library/Application Support"]

        for relRoot in scanRoots {
            if token.isCancelled { break }
            let rootURL = url.appendingPathComponent(relRoot)
            var st = stat()
            guard lstat(rootURL.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { continue }
            sniffRecursive(
                dirURL: rootURL,
                containerURL: url,
                containerRootCanon: AdCustomWatchStore.canonicalVarPath(url.path),
                bid: bid,
                appTitle: appTitle,
                isGroup: isGroup,
                depth: 1,
                maxDepth: 3,
                knownCanonicalPaths: knownCanonicalPaths,
                visited: &visited,
                results: &out
            )
        }
        return out
    }

    private static func sniffRecursive(
        dirURL: URL,
        containerURL: URL,
        containerRootCanon: String,
        bid: String,
        appTitle: String,
        isGroup: Bool,
        depth: Int,
        maxDepth: Int,
        knownCanonicalPaths: Set<String>,
        visited: inout Set<String>,
        results: inout [SniffedAdCandidate]
    ) {
        guard depth <= maxDepth, let dir = opendir(dirURL.path) else { return }
        defer { closedir(dir) }

        while let ent = readdir(dir) {
            guard let nameOff = MemoryLayout<dirent>.offset(of: \dirent.d_name) else { continue }
            let namePtr = UnsafeRawPointer(ent).advanced(by: nameOff).assumingMemoryBound(to: CChar.self)
            if namePtr[0] == 0x2E { continue }
            let dType = Int32(ent.pointee.d_type)
            guard dType == DT_DIR || dType == DT_UNKNOWN else { continue }

            let name = String(cString: namePtr)
            let lower = name.lowercased()
            if forbiddenDirNames.contains(lower) { continue }

            let childURL = dirURL.appendingPathComponent(name)
            var st = stat()
            guard lstat(childURL.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { continue }

            let canon = AdCustomWatchStore.canonicalVarPath(childURL.path)
            if !visited.insert(canon).inserted { continue }
            if knownCanonicalPaths.contains(canon) { continue }

            if let lex = matchLexicalSDK(folderNameLower: lower) {
                let media = probeDirectoryMediaSignature(atPath: childURL.path)
                let isGenericSplashOnly = (lex.token == "splash")
                if !isGenericSplashOnly || media.imageCount > 0 || media.videoCount > 0 || media.totalBytes > 4096 {
                    let prefix = containerRootCanon + "/"
                    let rel = canon.hasPrefix(prefix) ? String(canon.dropFirst(prefix.count)) : name
                    let isLocked = (Int(st.st_mode) & 0o222) == 0
                    results.append(SniffedAdCandidate(
                        bundleOrGroupID: bid,
                        displayAppTitle: appTitle,
                        isAppGroup: isGroup,
                        containerURL: containerURL,
                        fullPath: childURL.path,
                        canonicalPath: canon,
                        relativePath: rel,
                        reasonZH: lex.zh,
                        reasonEN: lex.en,
                        imageCount: media.imageCount,
                        videoCount: media.videoCount,
                        totalBytes: media.totalBytes,
                        sampleImagePaths: media.sampleImages,
                        isLockedNow: isLocked
                    ))
                    continue
                }
            }

            if depth < maxDepth {
                sniffRecursive(
                    dirURL: childURL,
                    containerURL: containerURL,
                    containerRootCanon: containerRootCanon,
                    bid: bid,
                    appTitle: appTitle,
                    isGroup: isGroup,
                    depth: depth + 1,
                    maxDepth: maxDepth,
                    knownCanonicalPaths: knownCanonicalPaths,
                    visited: &visited,
                    results: &results
                )
            }
        }
    }

    nonisolated private static func matchLexicalSDK(folderNameLower: String) -> (token: String, zh: String, en: String)? {
        for item in lexicalFingerprints {
            if folderNameLower.contains(item.token) {
                if item.token == "splash" && folderNameLower.contains("splashboard") {
                    continue
                }
                return item
            }
        }
        return nil
    }

    nonisolated private static func probeDirectoryMediaSignature(atPath path: String) -> (imageCount: Int, videoCount: Int, totalBytes: Int64, sampleImages: [String]) {
        guard let dir = opendir(path) else { return (0, 0, 0, []) }
        defer { closedir(dir) }

        var imgCount = 0
        var vidCount = 0
        var bytes: Int64 = 0
        var samples: [String] = []
        var inspectedFiles = 0

        while let ent = readdir(dir) {
            guard let nameOff = MemoryLayout<dirent>.offset(of: \dirent.d_name) else { continue }
            let namePtr = UnsafeRawPointer(ent).advanced(by: nameOff).assumingMemoryBound(to: CChar.self)
            if namePtr[0] == 0x2E { continue }
            let childName = String(cString: namePtr)
            let childPath = (path as NSString).appendingPathComponent(childName)
            var st = stat()
            guard lstat(childPath, &st) == 0 else { continue }
            let mode = st.st_mode & S_IFMT
            if mode == S_IFREG {
                bytes += max(0, Int64(st.st_size))
                if inspectedFiles < 36 && st.st_size >= 512 {
                    inspectedFiles += 1
                    switch classifyMagicHeader(atPath: childPath) {
                    case .image:
                        imgCount += 1
                        if samples.count < 3 { samples.append(childPath) }
                    case .video:
                        vidCount += 1
                    case .other:
                        break
                    }
                }
            } else if mode == S_IFDIR {
                if let sub = opendir(childPath) {
                    defer { closedir(sub) }
                    while let sEnt = readdir(sub) {
                        let sPtr = UnsafeRawPointer(sEnt).advanced(by: nameOff).assumingMemoryBound(to: CChar.self)
                        if sPtr[0] == 0x2E { continue }
                        let sPath = (childPath as NSString).appendingPathComponent(String(cString: sPtr))
                        var sSt = stat()
                        guard lstat(sPath, &sSt) == 0, (sSt.st_mode & S_IFMT) == S_IFREG else { continue }
                        bytes += max(0, Int64(sSt.st_size))
                        if inspectedFiles < 36 && sSt.st_size >= 512 {
                            inspectedFiles += 1
                            switch classifyMagicHeader(atPath: sPath) {
                            case .image:
                                imgCount += 1
                                if samples.count < 3 { samples.append(sPath) }
                            case .video:
                                vidCount += 1
                            case .other:
                                break
                            }
                        }
                    }
                }
            }
        }
        return (imgCount, vidCount, bytes, samples)
    }

    private enum MagicKind { case image, video, other }

    nonisolated private static func classifyMagicHeader(atPath path: String) -> MagicKind {
        let fd = Darwin.open(path, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else { return .other }
        defer { Darwin.close(fd) }
        var hdr = [UInt8](repeating: 0, count: 16)
        let n = hdr.withUnsafeMutableBytes { buf -> Int in
            guard let base = buf.baseAddress else { return 0 }
            return Darwin.read(fd, base, 16)
        }
        guard n >= 12 else { return .other }
        if hdr[0] == 0xFF && hdr[1] == 0xD8 && hdr[2] == 0xFF { return .image }
        if hdr[0] == 0x89 && hdr[1] == 0x50 && hdr[2] == 0x4E && hdr[3] == 0x47 { return .image }
        if hdr[0] == 0x47 && hdr[1] == 0x49 && hdr[2] == 0x46 && hdr[3] == 0x38 { return .image }
        if hdr[0] == 0x52 && hdr[1] == 0x49 && hdr[2] == 0x46 && hdr[3] == 0x46 &&
           hdr[8] == 0x57 && hdr[9] == 0x45 && hdr[10] == 0x42 && hdr[11] == 0x50 {
            return .image
        }
        if hdr[4] == 0x66 && hdr[5] == 0x74 && hdr[6] == 0x79 && hdr[7] == 0x70 {
            let brand = String(bytes: hdr[8..<12], encoding: .ascii)?.lowercased() ?? ""
            if ["heic", "heix", "hevc", "mif1", "avif", "avis"].contains(brand) {
                return .image
            }
            return .video
        }
        return .other
    }
}
