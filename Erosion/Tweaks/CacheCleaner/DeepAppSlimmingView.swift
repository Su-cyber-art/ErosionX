//
//  DeepAppSlimmingView.swift
//  ErosionX
//
//  Targeted deep-space slimming for heavy apps (WeChat Channels & WeApp packages,
//  Telegram cached stream media, Douyin/Xiaohongshu/Bilibili/QQ offline packages & video streams)
//  with strict SQLite / chat database / user draft exclusion guardrails.
//

import SwiftUI
import Darwin

nonisolated struct DeepSlimTargetItem: Identifiable, Hashable, Sendable {
    var id: String { fullPath }
    let bundleOrGroupID: String
    let appDisplayName: String
    let categoryZH: String
    let categoryEN: String
    let safetyNoteZH: String
    let safetyNoteEN: String
    let containerURL: URL
    let fullPath: String
    let relativePath: String
    var sizeBytes: Int64
    var isSelected: Bool
}

struct DeepAppSlimmingSectionView: View {
    @Binding var totalFreedBytesHistory: Int

    @State private var isScanning = false
    @State private var isCleaning = false
    @State private var items: [DeepSlimTargetItem] = []
    @State private var inspectTarget: DeepSlimTargetItem?

    private static var isEn: Bool { LocalizationManager.isEnglish }

    /// Hardcoded database, chat-history, auth, and user-draft filenames/extensions that must NEVER be deleted.
    nonisolated private static let protectedExtensions: Set<String> = [
        "sqlite", "sqlite3", "db", "wcdb", "realm", "keystore", "key", "p12", "pem", "mobileprovision"
    ]

    nonisolated private static let protectedNames: Set<String> = [
        "db", "wcdb", "database", "databases", "mm.sqlite", "chat", "message", "messages",
        "draft", "drafts", "aweme_draft", "account", "accounts", "auth", "login", "session",
        "keychain", "downloads", "bili_download", ".erosion_adlock"
    ]

    private var selectedItems: [DeepSlimTargetItem] {
        items.filter(\.isSelected)
    }

    private var selectedBytes: Int64 {
        selectedItems.reduce(0) { $0 + $1.sizeBytes }
    }

    private var totalDetectedBytes: Int64 {
        items.reduce(0) { $0 + $1.sizeBytes }
    }

    var body: some View {
        Group {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(Bi("深水区专项可释放空间", "Deep App Bloat Detected"))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Text(AppContainerDirectoryHelper.formatBytes(totalDetectedBytes))
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                                .foregroundStyle(totalDetectedBytes > 0 ? Color.accentColor : Color.secondary)
                        }
                        Spacer()
                        if isScanning || isCleaning {
                            ProgressView()
                        }
                    }

                    Divider()

                    HStack(spacing: 12) {
                        Button {
                            scanDeepTargets()
                        } label: {
                            Label(Bi("重新扫描专项", "Rescan Deep Bloat"), systemImage: "arrow.clockwise")
                                .font(.subheadline)
                        }
                        .buttonStyle(.borderless)
                        .disabled(isScanning || isCleaning)

                        Spacer()

                        Text(Bi("已选 \(selectedItems.count) 项", "\(selectedItems.count) selected"))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Button(role: .destructive) {
                        confirmDeepClean()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "flame.fill")
                            Text(Bi(
                                "清理已选专项 (\(AppContainerDirectoryHelper.formatBytes(selectedBytes)))",
                                "Clean Selected (\(AppContainerDirectoryHelper.formatBytes(selectedBytes)))"
                            ))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .tint(.red)
                    .disabled(isScanning || isCleaning || selectedItems.isEmpty || selectedBytes <= 0)
                }
                .padding(.vertical, 4)
            } header: {
                Text(Bi("微信 / Telegram / 短视频深水区瘦身", "Targeted Deep App Slimming"))
            } footer: {
                Text(Bi(
                    "专清藏在 Documents 与 AppGroup 内的微信小程序旧包、视频号流缓存、Telegram 群组媒体缓存与 H5 离线热更包。内置硬编码护栏强制跳过一切 SQLite/WCDB 聊天数据库、登录态与本地草稿箱。",
                    "Targets mini-program packages, short-video stream caches, Telegram media caches, and H5 offline bundles while strictly skipping all SQLite/WCDB chat databases, auth tokens, and local user drafts."
                ))
            }

            Section(Bi("已识别专项列表 (\(items.count))", "Detected Deep Targets (\(items.count))")) {
                if items.isEmpty {
                    if !isScanning {
                        Text(Bi("未检出超过 1 MB 的深水区膨胀目录", "No deep-bloat targets (>1 MB) found on this device"))
                            .foregroundStyle(.secondary)
                    } else {
                        Text(Bi("正在定向扫描微信、Telegram、抖音、小红书、B 站与 QQ 容器…", "Scanning WeChat, Telegram, Douyin, Xiaohongshu, Bilibili & QQ..."))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(items) { item in
                        HStack(alignment: .top, spacing: 10) {
                            Button {
                                toggleItem(item.id)
                            } label: {
                                Image(systemName: item.isSelected ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(item.isSelected ? Color.accentColor : Color.secondary)
                                    .imageScale(.large)
                                    .padding(.top, 2)
                            }
                            .buttonStyle(.plain)
                            .disabled(isScanning || isCleaning)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text("\(item.appDisplayName) · \(Self.isEn ? item.categoryEN : item.categoryZH)")
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(AppContainerDirectoryHelper.formatBytes(item.sizeBytes))
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(item.sizeBytes > 200 * 1024 * 1024 ? Color.accentColor : .primary)
                                }
                                Text(item.relativePath)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text(Self.isEn ? item.safetyNoteEN : item.safetyNoteZH)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)

                                HStack {
                                    Spacer()
                                    Button {
                                        inspectTarget = item
                                    } label: {
                                        Label(Bi("查看目录", "Inspect"), systemImage: "folder")
                                            .font(.caption2)
                                    }
                                    .buttonStyle(.borderless)
                                }
                            }
                        }
                        .padding(.vertical, 3)
                    }
                }
            }
        }
        .navigationDestination(item: $inspectTarget) { item in
            ContainerSubdirBrowserView(containerURL: item.containerURL, relativeSubpath: item.relativePath)
        }
        .onAppear {
            if items.isEmpty && !isScanning {
                scanDeepTargets()
            }
        }
    }

    private func toggleItem(_ id: String) {
        if let idx = items.firstIndex(where: { $0.id == id }) {
            items[idx].isSelected.toggle()
        }
    }

    private func confirmDeepClean() {
        let targets = selectedItems
        guard !targets.isEmpty else { return }
        let bytes = selectedBytes
        Alertinator.shared.alert(
            title: Bi("确认清理所选深水区缓存？", "Clean Selected Deep Caches?"),
            body: Bi(
                "将清理 \(targets.count) 项专项缓存（预计释放 \(AppContainerDirectoryHelper.formatBytes(bytes))）。\n\n所有 .sqlite / .db / WCDB 聊天数据库、账号登录态与本地未发布草稿均受白名单强制保护不会触碰。建议清理前先在后台上滑关闭对应应用。",
                "Will clean \(targets.count) deep cache target(s) (est. \(AppContainerDirectoryHelper.formatBytes(bytes))).\n\nAll SQLite/WCDB chat databases, auth sessions, and local drafts are strictly skipped. Swipe up to close the target apps before cleaning."
            ),
            actionLabel: Bi("确认安全清理", "Clean Safely"),
            action: {
                executeDeepClean(targets)
            }
        )
    }

    private func executeDeepClean(_ targets: [DeepSlimTargetItem]) {
        guard !isScanning && !isCleaning else { return }
        isCleaning = true
        DispatchQueue.global(qos: .userInitiated).async {
            var freedTotal: Int64 = 0
            for t in targets {
                freedTotal += Self.cleanSingleDeepTarget(t)
            }
            DispatchQueue.main.async {
                totalFreedBytesHistory += Int(max(0, freedTotal))
                isCleaning = false
                Haptic.shared.notify(.success)
                ErosionManager.shared.refreshFiles.toggle()
                scanDeepTargets()
                Alertinator.shared.alert(
                    title: Bi("深水区清理完成！", "Deep Slimming Complete!"),
                    body: Bi(
                        "已安全释放 \(AppContainerDirectoryHelper.formatBytes(freedTotal)) 存储空间。",
                        "Safely reclaimed \(AppContainerDirectoryHelper.formatBytes(freedTotal))."
                    )
                )
            }
        }
    }

    // MARK: - Deep Target Discovery

    private struct StaticAppDeepSpec {
        let bundleID: String
        let fallbackNameZH: String
        let fallbackNameEN: String
        let relativePaths: [(rel: String, zh: String, en: String, noteZH: String, noteEN: String, autoSelect: Bool)]
    }

    private static let staticAppSpecs: [StaticAppDeepSpec] = [
        StaticAppDeepSpec(
            bundleID: "com.tencent.xin",
            fallbackNameZH: "微信",
            fallbackNameEN: "WeChat",
            relativePaths: [
                ("Library/WeApp", "小程序离线包缓存", "Mini-Program Packages", "仅清理小程序代码包缓存，打开时自动重拉，不伤聊天记录", "Clears cached WeApp bundles only; chats untouched", true),
                ("Library/WechatPrivate/weapp", "小程序私有运行缓存", "WeApp Runtime Cache", "小程序运行时缓存，不影响账号与聊天", "Mini-program runtime cache", true),
                ("Library/WechatPrivate/finder", "视频号流媒体预加载", "Channels Video Stream Cache", "纯视频号刷流缓存，不影响聊天收发的视频", "WeChat Channels feed cache; chat videos untouched", true),
                ("Library/WechatPrivate/ting_cache", "微信听一听音频缓存", "WeChat Audio Stream Cache", "在线音频流缓存", "Streaming audio cache", true),
                ("Documents/MMResourceMgr", "动态表情与节日活动资源包", "Dynamic Resource Bundles", "后台下发的活动资源，自动按需恢复", "Downloaded promo/effect bundles", true),
                ("Documents/CrashReport", "历史崩溃转储日志", "Crash Dump Logs", "历史崩溃上报残留文件", "Crash dump residue", true)
            ]
        ),
        StaticAppDeepSpec(
            bundleID: "com.ss.iphone.ugc.Aweme",
            fallbackNameZH: "抖音",
            fallbackNameEN: "Douyin",
            relativePaths: [
                ("Documents/IESVideoCache", "短视频预加载流缓存", "Short-Video Stream Cache", "刷视频落盘缓冲，不触碰本地未发布草稿箱", "Feed video cache; local drafts untouched", true),
                ("Library/Caches/TTVideoEngineCache", "TTVideo 播放引擎缓冲", "TTVideo Engine Cache", "视频播放分片缓存", "Video engine segment cache", true),
                ("Documents/Gecko", "商城与活动 H5 离线热更包", "Gecko H5 Offline Bundles", "内置网页活动热更包，不影响草稿与登录", "Embedded web activity bundles", true),
                ("Library/Application Support/GeckoOffline", "Gecko 离线资源仓库", "Gecko Offline Store", "内置活动离线包，按需自动重拉", "Embedded H5 offline assets", true)
            ]
        ),
        StaticAppDeepSpec(
            bundleID: "com.zhiliaoapp.musically",
            fallbackNameZH: "TikTok",
            fallbackNameEN: "TikTok",
            relativePaths: [
                ("Documents/IESVideoCache", "短视频预加载流缓存", "Video Feed Cache", "不触碰本地草稿箱", "Feed cache; local drafts untouched", true),
                ("Library/Application Support/GeckoOffline", "Gecko H5 离线热更包", "Gecko Offline Bundles", "内置活动网页离线资源", "Embedded web assets", true)
            ]
        ),
        StaticAppDeepSpec(
            bundleID: "com.xingin.discover",
            fallbackNameZH: "小红书",
            fallbackNameEN: "Xiaohongshu",
            relativePaths: [
                ("Library/Caches/XYVideoCache", "笔记视频播放流缓存", "Note Video Stream Cache", "不触碰本地笔记草稿", "Feed video cache; local drafts untouched", true),
                ("Documents/Gecko", "活动页面 H5 离线包", "Gecko H5 Offline Bundles", "商城与活动热更资源包", "Promo H5 offline packages", true)
            ]
        ),
        StaticAppDeepSpec(
            bundleID: "tv.danmaku.bilianime",
            fallbackNameZH: "哔哩哔哩",
            fallbackNameEN: "Bilibili",
            relativePaths: [
                ("Library/Caches/BiliVideoCache", "在线播放流缓冲", "Online Stream Buffer", "仅清在线观看缓冲，不删离线缓存番剧/视频", "Online playback buffer; downloaded episodes kept", true),
                ("Library/Caches/ijkmedia", "ijkmedia 播放器分片缓存", "Player Segment Cache", "播放器临时流分片", "Player stream segments", true),
                ("Library/Application Support/ModResource", "动态模块热更资源包", "Dynamic Module Bundles", "内置活动与组件热更缓存", "Dynamic module resource cache", true)
            ]
        ),
        StaticAppDeepSpec(
            bundleID: "com.tencent.mqq",
            fallbackNameZH: "QQ",
            fallbackNameEN: "QQ",
            relativePaths: [
                ("Documents/contents/miniapp", "QQ 小程序离线包缓存", "QQ Mini-App Packages", "不触碰聊天记录数据库", "Mini-app bundles; chat DB untouched", true),
                ("Library/Caches/ShortVideo", "小世界短视频预加载", "Short-Video Feed Cache", "短视频刷流缓冲", "Short-video feed cache", true)
            ]
        )
    ]

    private func scanDeepTargets() {
        guard !isScanning && !isCleaning else { return }
        isScanning = true
        items = []

        DispatchQueue.global(qos: .userInitiated).async {
            var discovered: [DeepSlimTargetItem] = []

            for spec in Self.staticAppSpecs {
                let cPath = fsHandlers.getContainerPath(at: FSURL.appContainers, forMatch: spec.bundleID)
                guard !cPath.isEmpty else { continue }
                let cURL = URL(fileURLWithPath: cPath)
                let wasActive = wq.hasActiveAccess(path: cPath)
                let grantRes = wq.grantAccess(path: cPath, requireWrite: false)
                guard grantRes.0 else {
                    if grantRes.1 == -8 {
                        let body = grantRes.2
                        DispatchQueue.main.async {
                            Alertinator.shared.alert(
                                title: Bi("证书缺少 Siri 权限或未装「快捷指令」", "Missing Siri Entitlement or Shortcuts App"),
                                body: body
                            )
                        }
                        break
                    }
                    continue
                }
                defer { if !wasActive { wq.releaseAccess(path: cPath) } }

                let rawTitle = AppContainerDirectoryHelper.displayName(for: spec.bundleID)
                let shortTitle = (rawTitle == spec.bundleID)
                    ? (Self.isEn ? spec.fallbackNameEN : spec.fallbackNameZH)
                    : (rawTitle.components(separatedBy: " (").first ?? rawTitle)

                for rule in spec.relativePaths {
                    let targetURL = cURL.appendingPathComponent(rule.rel)
                    let bytes = Self.safeCleanableSize(atPath: targetURL.path, maxDepth: 6)
                    if bytes >= 1024 * 1024 {
                        discovered.append(DeepSlimTargetItem(
                            bundleOrGroupID: spec.bundleID,
                            appDisplayName: shortTitle,
                            categoryZH: rule.zh,
                            categoryEN: rule.en,
                            safetyNoteZH: rule.noteZH,
                            safetyNoteEN: rule.noteEN,
                            containerURL: cURL,
                            fullPath: targetURL.path,
                            relativePath: rule.rel,
                            sizeBytes: bytes,
                            isSelected: rule.autoSelect
                        ))
                    }
                }

                if spec.bundleID == "com.tencent.xin" {
                    let docsURL = cURL.appendingPathComponent("Documents")
                    if let children = try? fm.contentsOfDirectory(atPath: docsURL.path) {
                        for child in children where child.count == 32 && child.allSatisfy({ $0.isHexDigit }) {
                            for (sub, zh, en) in [
                                ("finder", "账号视频号缓存", "Account Channels Cache"),
                                ("WeApp", "账号小程序包缓存", "Account Mini-Programs")
                            ] {
                                let rel = "Documents/\(child)/\(sub)"
                                let full = cURL.appendingPathComponent(rel)
                                let bytes = Self.safeCleanableSize(atPath: full.path, maxDepth: 5)
                                if bytes >= 1024 * 1024 {
                                    discovered.append(DeepSlimTargetItem(
                                        bundleOrGroupID: spec.bundleID,
                                        appDisplayName: shortTitle,
                                        categoryZH: zh,
                                        categoryEN: en,
                                        safetyNoteZH: "已精准跳过同级 DB / Img / Audio / Video 聊天目录",
                                        safetyNoteEN: "Strictly isolated from sibling DB/Img/Audio/Video chat folders",
                                        containerURL: cURL,
                                        fullPath: full.path,
                                        relativePath: rel,
                                        sizeBytes: bytes,
                                        isSelected: true
                                    ))
                                }
                            }
                        }
                    }
                }
            }

            for rawGroupPath in fsHandlers.getDirPaths(FSURL.appGroup.path) {
                let gURL = URL(fileURLWithPath: rawGroupPath)
                let wasActive = wq.hasActiveAccess(path: rawGroupPath)
                let grantRes = wq.grantAccess(path: rawGroupPath, requireWrite: false)
                guard grantRes.0 else {
                    if grantRes.1 == -8 { break }
                    continue
                }
                defer { if !wasActive { wq.releaseAccess(path: rawGroupPath) } }

                let gid = (CSStoreEngine.shared.bundleID(forContainerPath: rawGroupPath, allowDiscovery: false)
                    ?? getBIDFromXattr(gURL) ?? "").lowercased()
                guard gid.contains("telegra.telegraph") || gid.contains("telegram") else { continue }

                let tgRoot = gURL.appendingPathComponent("telegram-data")
                guard let accDirs = try? fm.contentsOfDirectory(atPath: tgRoot.path) else { continue }
                for acc in accDirs where acc.hasPrefix("account-") {
                    let rel = "telegram-data/\(acc)/postbox/media"
                    let mediaURL = gURL.appendingPathComponent(rel)
                    let bytes = Self.safeCleanableSize(atPath: mediaURL.path, maxDepth: 5)
                    if bytes >= 2 * 1024 * 1024 {
                        discovered.append(DeepSlimTargetItem(
                            bundleOrGroupID: gid,
                            appDisplayName: "Telegram",
                            categoryZH: "群组与频道已缓存媒体 (\(acc))",
                            categoryEN: "Cached Cloud Media (\(acc))",
                            safetyNoteZH: "不勾选默认保护：清理后会话文字与登录完好，点开历史图影自动从云端重新加载（不碰 postbox/db）",
                            safetyNoteEN: "Opt-in: keeps chats & login intact (postbox/db untouched); media re-streams from cloud on tap",
                            containerURL: gURL,
                            fullPath: mediaURL.path,
                            relativePath: rel,
                            sizeBytes: bytes,
                            isSelected: false
                        ))
                    }
                }
            }

            discovered.sort { $0.sizeBytes > $1.sizeBytes }
            DispatchQueue.main.async {
                self.items = discovered
                self.isScanning = false
            }
        }
    }

    // MARK: - Ironclad Safe Recursive Sizing & Deletion

    nonisolated private static func isProtectedName(_ name: String) -> Bool {
        let lower = name.lowercased()
        if protectedNames.contains(lower) { return true }
        for suffix in ["-wal", "-shm", "-journal"] where lower.hasSuffix(suffix) {
            return true
        }
        let ext = (lower as NSString).pathExtension
        if !ext.isEmpty && protectedExtensions.contains(ext) {
            return true
        }
        return false
    }

    nonisolated private static func safeCleanableSize(atPath path: String, maxDepth: Int, depth: Int = 0) -> Int64 {
        guard depth <= maxDepth else { return 0 }
        var rootSt = stat()
        guard lstat(path, &rootSt) == 0, (rootSt.st_mode & S_IFMT) == S_IFDIR else { return 0 }
        guard let dir = opendir(path) else { return 0 }
        defer { closedir(dir) }

        var total: Int64 = 0
        while let ent = readdir(dir) {
            guard let nameOff = MemoryLayout<dirent>.offset(of: \dirent.d_name) else { continue }
            let namePtr = UnsafeRawPointer(ent).advanced(by: nameOff).assumingMemoryBound(to: CChar.self)
            if namePtr[0] == 0x2E {
                let n = String(cString: namePtr)
                if n == "." || n == ".." || n == ".erosion_adlock" { continue }
            }
            let childName = String(cString: namePtr)
            if isProtectedName(childName) { continue }

            let childPath = (path as NSString).appendingPathComponent(childName)
            var st = stat()
            guard lstat(childPath, &st) == 0 else { continue }
            let mode = st.st_mode & S_IFMT
            if mode == S_IFREG {
                total += max(0, Int64(st.st_size))
            } else if mode == S_IFDIR && depth < maxDepth {
                total += safeCleanableSize(atPath: childPath, maxDepth: maxDepth, depth: depth + 1)
            }
        }
        return total
    }

    private static func cleanSingleDeepTarget(_ item: DeepSlimTargetItem) -> Int64 {
        let wasContainerActive = wq.hasActiveAccess(path: item.containerURL.path)
        let cGrant = wq.grantAccess(path: item.containerURL.path, requireWrite: true)
        defer {
            if !wasContainerActive && cGrant.1 >= 0 {
                wq.releaseAccess(path: item.containerURL.path)
            }
        }

        let wasTargetActive = wq.hasActiveAccess(path: item.fullPath)
        let tGrant = wq.grantAccess(path: item.fullPath, requireWrite: true)
        defer {
            if !wasTargetActive && tGrant.1 >= 0 {
                wq.releaseAccess(path: item.fullPath)
            }
        }

        guard cGrant.0 || cGrant.1 >= 0 || tGrant.0 || tGrant.1 >= 0 else { return 0 }
        let before = safeCleanableSize(atPath: item.fullPath, maxDepth: 6)
        purgeProtectedAwareRecursive(atPath: item.fullPath, depth: 0, maxDepth: 6)
        let after = safeCleanableSize(atPath: item.fullPath, maxDepth: 6)
        return max(0, before - after)
    }

    nonisolated private static func purgeProtectedAwareRecursive(atPath path: String, depth: Int, maxDepth: Int) {
        guard depth <= maxDepth, let dir = opendir(path) else { return }
        defer { closedir(dir) }

        while let ent = readdir(dir) {
            guard let nameOff = MemoryLayout<dirent>.offset(of: \dirent.d_name) else { continue }
            let namePtr = UnsafeRawPointer(ent).advanced(by: nameOff).assumingMemoryBound(to: CChar.self)
            let name = String(cString: namePtr)
            if name == "." || name == ".." || name == ".erosion_adlock" { continue }
            if isProtectedName(name) { continue }

            let childPath = (path as NSString).appendingPathComponent(name)
            var st = stat()
            guard lstat(childPath, &st) == 0 else { continue }
            let mode = st.st_mode & S_IFMT
            if mode == S_IFREG {
                _ = Darwin.unlink(childPath)
            } else if mode == S_IFDIR {
                let sentinel = (childPath as NSString).appendingPathComponent(".erosion_adlock")
                var sSt = stat()
                if lstat(sentinel, &sSt) == 0 { continue }

                purgeProtectedAwareRecursive(atPath: childPath, depth: 0 + depth + 1, maxDepth: maxDepth)
                _ = Darwin.rmdir(childPath)
            }
        }
    }
}
