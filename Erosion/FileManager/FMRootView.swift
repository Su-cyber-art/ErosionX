//
//  FMRootView.swift
//  Erosion
//
//  Created by lunginspector on 8/26/26.
//

import SwiftUI
import Darwin
import UIKit

enum FSPaths {
    static let appContainers = "/var/mobile/Containers/Data/Application"
    static var appBundles = "/var/containers/Bundle/Application"
}

enum FSURL {
    static let containersRoot = URL(fileURLWithPath: "/var/mobile/Containers")
    static let library = URL(fileURLWithPath: "/var/mobile/Library")
    static let media = URL(fileURLWithPath: "/var/mobile/Media")
    static let appContainers = URL(fileURLWithPath: FSPaths.appContainers)
    static var sysGroup = URL(fileURLWithPath: "/var/containers/Shared/SystemGroup")
    static var configProfiles = FSURL.sysGroup.appendingPathComponent("systemgroup.com.apple.configurationprofiles/Library/ConfigurationProfiles")
    static var internalDaemons = URL(fileURLWithPath: "/var/mobile/Containers/Data/InternalDaemon")
    static var appPlugins = URL(fileURLWithPath: "/var/mobile/Containers/Data/PluginKitPlugin")
    static var appGroup = URL(fileURLWithPath: "/var/mobile/Containers/Shared/AppGroup")
    static var systemData = URL(fileURLWithPath: "/var/containers/Data/System")
}

private struct GoToPathTarget: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let isContainer: Bool
    let shouldGrant: Bool
}

enum FMPathResolver {
    static let containerRoots: Set<String> = [
        FMNavigationStore.canonicalPath(FSURL.appContainers.path),
        FMNavigationStore.canonicalPath(FSURL.appPlugins.path),
        FMNavigationStore.canonicalPath(FSURL.appGroup.path),
        FMNavigationStore.canonicalPath(FSURL.internalDaemons.path),
        FMNavigationStore.canonicalPath(FSURL.systemData.path),
        FMNavigationStore.canonicalPath(FSURL.sysGroup.path)
    ]

    static func isContainerRoot(_ path: String) -> Bool {
        containerRoots.contains(FMNavigationStore.canonicalPath(path))
    }

    fileprivate static func resolve(rawInput: String) -> Result<GoToPathTarget, String> {
        let cleaned = rawInput
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))

        guard cleaned.hasPrefix("/") else {
            return .failure(Bi("请输入以 / 开头的绝对路径。", "Please enter an absolute path starting with '/'."))
        }

        let canonical = FMNavigationStore.canonicalPath(cleaned)
        if containerRoots.contains(canonical) {
            return .success(GoToPathTarget(
                url: URL(fileURLWithPath: canonical),
                isContainer: true,
                shouldGrant: false
            ))
        }

        var targetPath = canonical
        var grantedByUs = false
        let wasActive = wq.hasActiveAccess(path: targetPath)
        if !fm.isReadableFile(atPath: targetPath) {
            let grant = wq.grantAccess(path: targetPath, requireWrite: false)
            if grant.0 && !wasActive {
                grantedByUs = true
            }
        }

        var st = stat()
        if stat(targetPath, &st) != 0 {
            if grantedByUs {
                wq.releaseAccess(path: targetPath)
            }
            return .failure(Bi(
                "目标路径不存在或无沙盒访问权限：\(targetPath)",
                "Path does not exist or sandbox access was denied: \(targetPath)"
            ))
        }

        if (st.st_mode & S_IFMT) != S_IFDIR {
            if grantedByUs {
                wq.releaseAccess(path: targetPath)
                grantedByUs = false
            }
            targetPath = URL(fileURLWithPath: targetPath).deletingLastPathComponent().path
            let parentWasActive = wq.hasActiveAccess(path: targetPath)
            if !fm.isReadableFile(atPath: targetPath) {
                let parentGrant = wq.grantAccess(path: targetPath, requireWrite: false)
                if !parentGrant.0 && !fm.isReadableFile(atPath: targetPath) {
                    return .failure(parentGrant.2)
                }
                if parentGrant.0 && !parentWasActive {
                    grantedByUs = true
                }
            }
        } else if !fm.isReadableFile(atPath: targetPath) {
            if grantedByUs {
                wq.releaseAccess(path: targetPath)
            }
            return .failure(Bi(
                "当前沙盒无权读取该目录。",
                "Directory cannot be read inside current sandbox."
            ))
        }

        return .success(GoToPathTarget(
            url: URL(fileURLWithPath: targetPath),
            isContainer: false,
            shouldGrant: true
        ))
    }
}

private enum FMRootSectionID: CaseIterable, Identifiable {
    case quickAccess
    case mobileRoots
    case appContainers
    case systemContainers

    var id: Self { self }

    var title: String {
        switch self {
        case .quickAccess:
            return Bi("快捷访问", "Quick Access")
        case .mobileRoots:
            return Bi("用户主目录", "Mobile Roots")
        case .appContainers:
            return Bi("应用容器", "Application Containers")
        case .systemContainers:
            return Bi("系统容器", "System Containers")
        }
    }
}

private enum FMRootDestination {
    case goToPathSheet
    case agentBridge
    case adCacheBlocker
    case directory(url: URL, isContainer: Bool, shouldGrant: Bool)
}

private struct FMRootEntry: Identifiable {
    let id: String
    let section: FMRootSectionID
    let symbol: String
    let tint: Color
    let title: String
    let subtitle: String
    let keywords: String
    let destination: FMRootDestination

    func matches(_ query: String) -> Bool {
        title.localizedCaseInsensitiveContains(query)
            || subtitle.localizedCaseInsensitiveContains(query)
            || keywords.localizedCaseInsensitiveContains(query)
    }
}

struct FMRootView: View {
    @EnvironmentObject private var mgr: ErosionManager
    @StateObject private var navStore = FMNavigationStore.shared
    @State private var showGoToPath = false
    @State private var goToTarget: GoToPathTarget?
    @State private var searchText = ""

    private var entries: [FMRootEntry] {
        [
            FMRootEntry(
                id: "goto",
                section: .quickAccess,
                symbol: "arrow.forward.circle.fill",
                tint: Color.accentColor,
                title: Bi("路径直达…", "Go to Path..."),
                subtitle: Bi("输入 /var/... 绝对路径或读取剪贴板", "Enter /var/... path or open from clipboard"),
                keywords: "goto path jump var private",
                destination: .goToPathSheet
            ),
            FMRootEntry(
                id: "agent-bridge",
                section: .quickAccess,
                symbol: "cable.connector.horizontal",
                tint: Color.accentColor,
                title: Bi("Mac 联机探测与读写桥", "Mac USB & LAN Agent Bridge"),
                subtitle: Bi("USB / 局域网动态 PIN 联机读写容器、Plist 无损改键与前后快照抓包", "USB/LAN PIN-guarded container R/W, Plist patching & A/B snapshot diff"),
                keywords: "mac usb bridge usbmuxd diff plist write 联机 读写 抓包 快照",
                destination: .agentBridge
            ),
            FMRootEntry(
                id: "adblocker",
                section: .quickAccess,
                symbol: "lock.shield.fill",
                tint: .orange,
                title: Bi("开屏广告缓存精准锁死", "Splash Ad Cache Blocker"),
                subtitle: Bi("定位并冻结主流应用开屏广告缓存目录", "Locate and freeze splash-ad cache directories"),
                keywords: "ad splash cache lock block 广告",
                destination: .adCacheBlocker
            ),
            FMRootEntry(
                id: "gestalt-dir",
                section: .quickAccess,
                symbol: "cpu.fill",
                tint: .indigo,
                title: Bi("MobileGestalt 缓存目录", "MobileGestalt Cache"),
                subtitle: MGURL.fsGestaltURL.deletingLastPathComponent().path,
                keywords: "mobilegestalt systemgroup gestalt plist",
                destination: .directory(url: MGURL.fsGestaltURL.deletingLastPathComponent(), isContainer: false, shouldGrant: true)
            ),
            FMRootEntry(
                id: "profiles-dir",
                section: .quickAccess,
                symbol: "checkmark.shield.fill",
                tint: .teal,
                title: Bi("系统配置描述文件目录", "Configuration Profiles"),
                subtitle: FSURL.configProfiles.path,
                keywords: "configurationprofiles mdm profile ota",
                destination: .directory(url: FSURL.configProfiles, isContainer: false, shouldGrant: true)
            ),
            FMRootEntry(
                id: "app-docs",
                section: .quickAccess,
                symbol: "doc.text.fill",
                tint: .blue,
                title: Bi("本应用文档目录", "App Documents"),
                subtitle: URL.documentsDirectory.path,
                keywords: "documents erosionx local sandbox",
                destination: .directory(url: URL.documentsDirectory, isContainer: false, shouldGrant: false)
            ),
            FMRootEntry(
                id: "mobile-library",
                section: .mobileRoots,
                symbol: "books.vertical.fill",
                tint: .orange,
                title: Bi("用户库目录 (Library)", "Mobile Library"),
                subtitle: FSURL.library.path,
                keywords: "preferences caches springboard sms powerlog",
                destination: .directory(url: FSURL.library, isContainer: false, shouldGrant: true)
            ),
            FMRootEntry(
                id: "mobile-media",
                section: .mobileRoots,
                symbol: "photo.on.rectangle",
                tint: .pink,
                title: Bi("媒体与相册目录 (Media)", "Mobile Media"),
                subtitle: FSURL.media.path,
                keywords: "dcim photos downloads books recordings",
                destination: .directory(url: FSURL.media, isContainer: false, shouldGrant: true)
            ),
            FMRootEntry(
                id: "mobile-containers",
                section: .mobileRoots,
                symbol: "externaldrive.fill",
                tint: .cyan,
                title: Bi("容器总根目录 (Containers)", "Containers Root"),
                subtitle: FSURL.containersRoot.path,
                keywords: "containers data shared bundle",
                destination: .directory(url: FSURL.containersRoot, isContainer: false, shouldGrant: true)
            ),
            FMRootEntry(
                id: "app-data",
                section: .appContainers,
                symbol: "apps.iphone",
                tint: .blue,
                title: Bi("应用数据容器 (Data)", "App Data Containers"),
                subtitle: FSURL.appContainers.path,
                keywords: "application bundleid sandbox app data",
                destination: .directory(url: FSURL.appContainers, isContainer: true, shouldGrant: false)
            ),
            FMRootEntry(
                id: "app-plugins",
                section: .appContainers,
                symbol: "puzzlepiece.extension.fill",
                tint: .purple,
                title: Bi("插件数据容器 (Plugin)", "PluginKit Containers"),
                subtitle: FSURL.appPlugins.path,
                keywords: "pluginkit widget extension",
                destination: .directory(url: FSURL.appPlugins, isContainer: true, shouldGrant: false)
            ),
            FMRootEntry(
                id: "app-group",
                section: .appContainers,
                symbol: "square.stack.3d.up.fill",
                tint: .indigo,
                title: Bi("共享应用组 (App Groups)", "Shared App Groups"),
                subtitle: FSURL.appGroup.path,
                keywords: "appgroup group shared",
                destination: .directory(url: FSURL.appGroup, isContainer: true, shouldGrant: false)
            ),
            FMRootEntry(
                id: "internal-daemons",
                section: .systemContainers,
                symbol: "gearshape.2.fill",
                tint: .gray,
                title: Bi("守护进程容器 (Daemon)", "Internal Daemons"),
                subtitle: FSURL.internalDaemons.path,
                keywords: "internaldaemon daemon background",
                destination: .directory(url: FSURL.internalDaemons, isContainer: true, shouldGrant: false)
            ),
            FMRootEntry(
                id: "system-data",
                section: .systemContainers,
                symbol: "internaldrive.fill",
                tint: .teal,
                title: Bi("系统数据容器 (System)", "System Data"),
                subtitle: FSURL.systemData.path,
                keywords: "system data container",
                destination: .directory(url: FSURL.systemData, isContainer: true, shouldGrant: false)
            ),
            FMRootEntry(
                id: "sys-group",
                section: .systemContainers,
                symbol: "lock.shield.fill",
                tint: .mint,
                title: Bi("系统共享组容器 (SystemGroup)", "System Shared Groups"),
                subtitle: FSURL.sysGroup.path,
                keywords: "systemgroup apple shared",
                destination: .directory(url: FSURL.sysGroup, isContainer: true, shouldGrant: false)
            )
        ]
    }

    private var trimmedQuery: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var unquotedPathQuery: String? {
        let stripped = trimmedQuery.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        return stripped.hasPrefix("/") ? stripped : nil
    }

    var body: some View {
        let query = trimmedQuery
        let matchingRecents = query.isEmpty
            ? navStore.recentFolders
            : navStore.recentFolders.filter {
                $0.title.localizedCaseInsensitiveContains(query)
                    || $0.path.localizedCaseInsensitiveContains(query)
            }
        let matchingEntries = query.isEmpty
            ? entries
            : entries.filter { $0.matches(query) }

        NavigationStack {
            List {
                if let directPath = unquotedPathQuery {
                    Section(Bi("路径直达", "Direct Path Jump")) {
                        Button {
                            jumpDirectly(to: directPath)
                        } label: {
                            entryRowContent(
                                symbol: "arrow.forward.circle.fill",
                                tint: Color.accentColor,
                                title: Bi("打开此绝对路径", "Open Absolute Path"),
                                subtitle: directPath
                            )
                        }
                        .tint(.primary)
                    }
                }

                if query.isEmpty {
                    entrySection(.quickAccess)

                    if !navStore.recentFolders.isEmpty {
                        recentSection(navStore.recentFolders, allowClear: true)
                    }

                    entrySection(.mobileRoots)
                    entrySection(.appContainers)
                    entrySection(.systemContainers)
                } else {
                    if !matchingEntries.isEmpty {
                        Section(Bi("匹配目录（\(matchingEntries.count)）", "Locations (\(matchingEntries.count))")) {
                            ForEach(matchingEntries) { entry in
                                entryRow(entry)
                            }
                        }
                    }

                    if !matchingRecents.isEmpty {
                        recentSection(matchingRecents, allowClear: false)
                    }

                    if unquotedPathQuery == nil && matchingEntries.isEmpty && matchingRecents.isEmpty {
                        ContentUnavailableView.search(text: query)
                            .listRowBackground(Color.clear)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .listSectionSpacing(18)
            .navigationTitle(Bi("文件", "Files"))
            .searchable(
                text: $searchText,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: Bi("搜索目录或输入 /var/... 路径直达", "Search locations or enter /var/... path")
            )
            .onSubmit(of: .search) {
                if let directPath = unquotedPathQuery {
                    jumpDirectly(to: directPath)
                }
            }
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showGoToPath = true
                    } label: {
                        Label(
                            Bi("路径直达…", "Go to Path..."),
                            systemImage: "arrow.forward.circle"
                        )
                    }
                    Button {
                        mgr.showConsole = true
                    } label: {
                        Label(Bi("运行终端", "Console"), systemImage: "apple.terminal")
                    }
                    Button {
                        mgr.showSettings = true
                    } label: {
                        Label(Bi("设置", "Settings"), systemImage: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showGoToPath) {
                GoToPathSheet { target in
                    goToTarget = target
                }
            }
            .navigationDestination(item: $goToTarget) { target in
                FileBrowserView(
                    path: target.url,
                    isContainer: target.isContainer,
                    shouldGrant: target.shouldGrant
                )
            }
        }
    }

    private func entrySection(_ sectionID: FMRootSectionID) -> some View {
        let items = entries.filter { $0.section == sectionID }
        return Section(sectionID.title) {
            ForEach(items) { entry in
                entryRow(entry)
            }
        }
    }

    @ViewBuilder
    private func entryRow(_ entry: FMRootEntry) -> some View {
        switch entry.destination {
        case .goToPathSheet:
            Button {
                showGoToPath = true
            } label: {
                HStack(spacing: 12) {
                    entryRowContent(
                        symbol: entry.symbol,
                        tint: entry.tint,
                        title: entry.title,
                        subtitle: entry.subtitle
                    )
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .tint(.primary)
        case .agentBridge:
            NavigationLink {
                AgentBridgeView()
            } label: {
                entryRowContent(
                    symbol: entry.symbol,
                    tint: entry.tint,
                    title: entry.title,
                    subtitle: entry.subtitle
                )
            }
        case .adCacheBlocker:
            NavigationLink {
                AdCacheBlockerView()
            } label: {
                entryRowContent(
                    symbol: entry.symbol,
                    tint: entry.tint,
                    title: entry.title,
                    subtitle: entry.subtitle
                )
            }
        case let .directory(url, isContainer, shouldGrant):
            NavigationLink {
                FileBrowserView(path: url, isContainer: isContainer, shouldGrant: shouldGrant)
            } label: {
                entryRowContent(
                    symbol: entry.symbol,
                    tint: entry.tint,
                    title: entry.title,
                    subtitle: entry.subtitle
                )
            }
        }
    }

    private func entryRowContent(symbol: String, tint: Color, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            ToolIcon(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.vertical, 3)
    }

    private func recentSection(_ list: [RecentFolderEntry], allowClear: Bool) -> some View {
        Section {
            ForEach(list) { entry in
                NavigationLink {
                    let isContainer = FMPathResolver.isContainerRoot(entry.path)
                    FileBrowserView(
                        path: URL(fileURLWithPath: entry.path),
                        isContainer: isContainer,
                        shouldGrant: !isContainer
                    )
                } label: {
                    entryRowContent(
                        symbol: "clock.fill",
                        tint: Color.accentColor,
                        title: entry.title,
                        subtitle: entry.path
                    )
                }
                .swipeActions {
                    Button(role: .destructive) {
                        if let idx = navStore.recentFolders.firstIndex(where: { $0.id == entry.id }) {
                            navStore.remove(at: IndexSet(integer: idx))
                        }
                    } label: {
                        Label(Bi("移除", "Remove"), systemImage: "trash")
                    }
                }
            }
        } header: {
            HStack {
                Text(Bi("最近访问", "Recent"))
                Spacer()
                if allowClear {
                    Button(Bi("清空", "Clear")) {
                        navStore.clear()
                    }
                    .font(.caption)
                    .textCase(nil)
                }
            }
        }
    }

    private func jumpDirectly(to rawPath: String) {
        switch FMPathResolver.resolve(rawInput: rawPath) {
        case .success(let target):
            Haptic.shared.play(.soft)
            goToTarget = target
        case .failure(let message):
            Haptic.shared.notify(.error)
            Alertinator.shared.alert(
                title: Bi("无法打开该路径", "Cannot Open Path"),
                body: message
            )
        }
    }
}

private struct GoToPathSheet: View {
    var onNavigate: (GoToPathTarget) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pathText = ""
    @State private var clipboardSuggestion: String?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            List {
                if let suggestion = clipboardSuggestion {
                    Section {
                        Button {
                            pathText = suggestion
                            navigate(to: suggestion)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Label(
                                    LocalizationManager.isEnglish ? "Open Clipboard Path" : "使用剪贴板路径直达",
                                    systemImage: "doc.on.clipboard"
                                )
                                .font(.subheadline.weight(.semibold))
                                Text(suggestion)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .truncationMode(.middle)
                            }
                        }
                    } header: {
                        HeaderLabel(
                            LocalizationManager.isEnglish ? "Clipboard Suggestion" : "剪贴板路径建议",
                            symbol: "sparkles"
                        )
                    }
                }

                Section {
                    HStack(spacing: 8) {
                        TextField("/var/mobile/Containers/...", text: $pathText)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.go)
                            .onSubmit {
                                navigate(to: pathText)
                            }

                        if !pathText.isEmpty {
                            Button {
                                pathText = ""
                                errorMessage = nil
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.borderless)
                        }
                    }

                    Button {
                        navigate(to: pathText)
                    } label: {
                        Label(
                            LocalizationManager.isEnglish ? "Open Directory" : "打开目录",
                            systemImage: "arrow.right.circle.fill"
                        )
                        .fontWeight(.semibold)
                    }
                    .disabled(pathText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: {
                    HeaderLabel(
                        LocalizationManager.isEnglish ? "Target Path" : "输入目标路径",
                        symbol: "folder"
                    )
                } footer: {
                    Text(
                        LocalizationManager.isEnglish
                            ? "Enter an absolute folder path (or file path to jump to its parent folder). Automatically requests sandbox access via worse_query."
                            : "输入绝对文件夹路径（若输入文件路径则自动定位到其父目录），将自动通过 worse_query 申请沙盒访问令牌。"
                    )
                }

                if let errorMessage {
                    CompactAlert(
                        title: LocalizationManager.isEnglish ? "Cannot Open Path" : "无法打开该路径",
                        symbol: "exclamationmark.triangle",
                        text: errorMessage,
                        color: .red
                    )
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(LocalizationManager.isEnglish ? "Go to Path" : "路径直达")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        ToolbarLabel("关闭", symbol: "xmark")
                    }
                }
            }
            .onAppear {
                detectClipboardPath()
            }
        }
    }

    private func detectClipboardPath() {
        guard let raw = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            clipboardSuggestion = nil
            return
        }
        let unquoted = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        if unquoted.hasPrefix("/var/") || unquoted.hasPrefix("/private/var/") {
            clipboardSuggestion = unquoted
            if pathText.isEmpty {
                pathText = unquoted
            }
        } else {
            clipboardSuggestion = nil
        }
    }

    private func navigate(to rawInput: String) {
        errorMessage = nil
        switch FMPathResolver.resolve(rawInput: rawInput) {
        case .success(let target):
            dismiss()
            onNavigate(target)
        case .failure(let message):
            errorMessage = message
        }
    }
}
