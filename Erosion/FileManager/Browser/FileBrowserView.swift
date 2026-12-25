//
//  FileBrowserView.swift
//  AccessiblePlus
//
//  Created by lunginspector on 5/12/26.
//

import SwiftUI
import QuickLook
import Combine
import UniformTypeIdentifiers

enum FileSortMode: String, CaseIterable, Codable, Hashable {
    case system, name, date, type, size
    
    var id: String { rawValue }
    
    var label: String {
        switch self {
        case .system: return L("默认")
        case .name: return L("名称")
        case .date: return L("日期")
        case .type: return L("类型")
        case .size: return L("大小")
        }
    }
}

nonisolated private struct ScopedImportItem: @unchecked Sendable {
    let url: URL
    let hasScope: Bool

    func release() {
        if hasScope {
            url.stopAccessingSecurityScopedResource()
        }
    }
}

private struct AnalysisNavigationTarget: Identifiable, Hashable {
    let id = UUID()
    let folderURL: URL
    let highlightURL: URL?
}

private struct BreadcrumbSegment: Identifiable, Hashable {
    let id: String
    let title: String
    let url: URL
    let isCurrent: Bool
    let isContainer: Bool
}

struct FileBrowserView: View {
    private static let displayPageSize = 400

    @EnvironmentObject var mgr: ErosionManager
    var path: URL = URL(fileURLWithPath: "/")
    var isContainer = false
    var shouldGrant = false
    var highlightTargetURL: URL? = nil
    
    @State private var dirFiles: [FileItem] = []
    @State private var unfilteredFiles: [FileItem] = []
    @State private var rawFiles: [FileItem] = []
    @State private var visibleIDSet: Set<String> = []
    @State private var displayLimit: Int = 400
    @State private var loadRevision: Int = 0
    @State private var searchText = ""
    @AppStorage("maxInode") var maxInode = 15000000
    @AppStorage("chosenSort") var chosenSort: FileSortMode = .system
    @AppStorage("filesAscend") var filesAscend = true
    @AppStorage("listStyle") var listStyle = 1
    @AppStorage("hideDates") var hideDates = false
    @AppStorage("showFolderSizes") var showFolderSizes = false
    @AppStorage("textViewerSize") var textViewerSize = 10
    @AppStorage("useMonospaced") var useMonospaced = true
    
    @State private var showFileImporter = false
    @State private var showFolderImporter = false
    @State private var showWiFiShare = false
    @State private var showFolderAnalysis = false
    @State private var pendingAnalysisNavTarget: AnalysisNavigationTarget?
    @State private var analysisNavTarget: AnalysisNavigationTarget?
    @State private var localHighlightURL: URL?
    @State private var pendingLocalHighlightScroll = false
    @State private var localHighlightTrigger: Int = 0
    @State private var breadcrumbTarget: BreadcrumbSegment?
    @State private var copiedPathFeedback = false
    @State private var showFailure = false
    @State private var failMsg = ""
    @State private var isLoading = false
    @State private var hasLoaded = false
    @State private var didAutoScrollToHighlight = false

    // Multi-select & async progress state
    @State private var isSelecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var visibleSelectedCount: Int = 0
    @State private var busyStatusMessage: String? = nil

    // Async cancellable tasks & folder sizing cache
    @State private var loadTask: Task<Void, Never>?
    @State private var sortFilterTask: Task<Void, Never>?
    @State private var folderSizes: [String: Int64] = [:]
    @State private var folderSizeTask: Task<Void, Never>?

    private var normalizedHighlightID: String? {
        guard let activeURL = localHighlightURL ?? highlightTargetURL else { return nil }
        return FMNavigationStore.canonicalPath(activeURL.path)
    }

    private var allVisibleSelected: Bool {
        !dirFiles.isEmpty && visibleSelectedCount >= dirFiles.count
    }

    private func resolveSelectedItemsForBatch() -> [FileItem] {
        let source = rawFiles.isEmpty ? unfilteredFiles : rawFiles
        return source.filter { selectedIDs.contains($0.id) }
    }
    
    var body: some View {
        ScrollViewReader { scrollProxy in
            List {
                Section {
                    breadcrumbPathBar
                        .listRowInsets(EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12))
                }

                if let busyStatusMessage {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                            Text(busyStatusMessage)
                                .font(.subheadline.weight(.medium))
                                .lineLimit(2)
                        }
                    }
                }

                if isLoading {
                    Section {
                        VStack(alignment: .leading) {
                            HStack {
                                ProgressView()
                                    .offset(y: 0.5)
                                Text("正在加载文件...")
                                    .fontWeight(.medium)
                            }
                            if isContainer {
                                Text("由于容器路径扫描耗时较长，首次加载可能需要 30 秒以上，请耐心等待。")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } else if showFailure {
                    CompactAlert(title: "无法加载目录文件！", symbol: "folder.badge.questionmark", text: failMsg)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                } else if dirFiles.isEmpty {
                    emptyStatePlaceholder
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                } else {
                    let highlightID = normalizedHighlightID
                    let visibleSlice = dirFiles.prefix(displayLimit)
                    ForEach(visibleSlice) { file in
                        Group {
                            if file.type == .folder {
                                FolderRow(
                                    file: file,
                                    shouldGrant: isContainer ? true : false,
                                    isContainer: isContainer,
                                    isSelecting: isSelecting,
                                    isSelected: isSelecting && selectedIDs.contains(file.id),
                                    measuredSize: showFolderSizes && !isContainer ? folderSizes[file.id] : nil,
                                    onToggleSelect: { toggleSelection(file.id) },
                                    onBusyChange: { msg in busyStatusMessage = msg }
                                )
                            } else {
                                FileRow(
                                    file: file,
                                    isSelecting: isSelecting,
                                    isSelected: isSelecting && selectedIDs.contains(file.id),
                                    onToggleSelect: { toggleSelection(file.id) },
                                    onBusyChange: { msg in busyStatusMessage = msg }
                                )
                            }
                        }
                        .listRowBackground(rowBackground(for: file, highlightID: highlightID))
                    }

                    if dirFiles.count > displayLimit {
                        Section {
                            Button {
                                displayLimit = min(dirFiles.count, displayLimit + Self.displayPageSize)
                            } label: {
                                HStack(spacing: 10) {
                                    ProgressView()
                                    Text(
                                        LocalizationManager.isEnglish
                                            ? "Showing \(displayLimit) of \(dirFiles.count) items — scroll or tap for more"
                                            : "已显示前 \(displayLimit) / 共 \(dirFiles.count) 项（下滑自动加载更多）"
                                    )
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                if displayLimit < dirFiles.count {
                                    displayLimit = min(dirFiles.count, displayLimit + Self.displayPageSize)
                                }
                            }
                        }
                    }
                }
            }
            .onChange(of: loadRevision) {
                scrollToHighlightedIfNeeded(using: scrollProxy)
            }
            .onChange(of: localHighlightTrigger) {
                scrollToHighlightedIfNeeded(using: scrollProxy)
            }
            .onAppear {
                scrollToHighlightedIfNeeded(using: scrollProxy)
            }
        }
        .navigationTitle(path.lastPathComponent.isEmpty ? path.path : path.lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .customListStyle(listStyle)
        .adaptiveListMargin()
        .searchable(text: $searchText, prompt: "搜索文件或 Bundle ID")
        .safeAreaInset(edge: .bottom) {
            if isSelecting {
                batchActionBar
            }
        }
        .toolbar {
            if isSelecting {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        toggleSelectAllVisible()
                    } label: {
                        Text(
                            allVisibleSelected
                                ? (LocalizationManager.isEnglish ? "Deselect All" : "取消全选")
                                : (LocalizationManager.isEnglish ? "Select All" : "全选")
                        )
                    }
                    .disabled(dirFiles.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        exitSelectionMode()
                    } label: {
                        Text(LocalizationManager.isEnglish ? "Done" : "完成")
                            .fontWeight(.semibold)
                    }
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        ForEach(FileSortMode.allCases, id: \.self) { option in
                            Button {
                                chosenSort = option
                            } label: {
                                if chosenSort == option {
                                    Label(option.label, systemImage: "checkmark")
                                        .tag(option)
                                } else {
                                    Text(option.label)
                                        .tag(option)
                                }
                            }
                        }
                        Divider()
                        Button {
                            filesAscend.toggle()
                        } label: {
                            if filesAscend {
                                Label("升序", systemImage: "chevron.up")
                            } else {
                                Label("降序", systemImage: "chevron.down")
                            }
                        }
                        .disabled(chosenSort == .system)
                    } label: {
                        Label("排序", systemImage: "line.3.horizontal.decrease")
                    }
                    .labelStyle(.iconOnly)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if !isContainer {
                            Button {
                                enterSelectionMode()
                            } label: {
                                Label(
                                    LocalizationManager.isEnglish ? "Select Items..." : "选择文件…",
                                    systemImage: "checkmark.circle"
                                )
                            }
                            .disabled(dirFiles.isEmpty)

                            Divider()

                            Menu {
                                Button {
                                    promptNewFile()
                                } label: {
                                    Label("文件", systemImage: "doc")
                                }
                                
                                Button {
                                    promptNewPlist()
                                } label: {
                                    Label("属性列表 (Plist)", systemImage: "tablecells")
                                }
                                
                                Button {
                                    promptNewFolder()
                                } label: {
                                    Label("文件夹", systemImage: "folder")
                                }
                                
                                Button {
                                    promptNewSymlink()
                                } label: {
                                    Label("符号链接 (Symlink)", systemImage: "arrow.up.right.circle")
                                }
                            } label: {
                                Label("新建...", systemImage: "plus")
                            }
                            
                            Button {
                                showFileImporter = true
                            } label: {
                                Label(
                                    LocalizationManager.isEnglish ? "Import Files" : "导入文件",
                                    systemImage: "arrow.down.doc"
                                )
                            }

                            Button {
                                showFolderImporter = true
                            } label: {
                                Label(
                                    LocalizationManager.isEnglish ? "Import Folder" : "导入文件夹",
                                    systemImage: "folder.badge.plus"
                                )
                            }

                            Divider()

                            Button {
                                showFolderAnalysis = true
                            } label: {
                                Label(
                                    LocalizationManager.isEnglish ? "Deep Search & Large Files" : "深度搜索与大文件",
                                    systemImage: "magnifyingglass.circle"
                                )
                            }

                            Button {
                                showWiFiShare = true
                            } label: {
                                Label(
                                    LocalizationManager.isEnglish ? "Wi-Fi File Sharing" : "Wi-Fi 无线传输",
                                    systemImage: "wifi"
                                )
                            }
                            Divider()
                        }
                        NavigationLink {
                            FileBrowserView(path: URL.documentsDirectory)
                        } label: {
                            Label("打开应用文档目录", systemImage: "folder")
                        }
                        NavigationLink {
                            browserSettingsView
                        } label: {
                            Label("浏览设置", systemImage: "gearshape")
                        }
                    } label: {
                        Label("操作", systemImage: "ellipsis")
                    }
                    .labelStyle(.iconOnly)
                }
            }
        }
        // Attach the two fileImporters on separate background hosts so iOS always presents both reliably
        .background {
            Color.clear
                .fileImporter(
                    isPresented: $showFileImporter,
                    allowedContentTypes: [.item],
                    allowsMultipleSelection: true
                ) { result in
                    handleMultiImport(result)
                }
        }
        .background {
            Color.clear
                .fileImporter(
                    isPresented: $showFolderImporter,
                    allowedContentTypes: [.folder],
                    allowsMultipleSelection: false
                ) { result in
                    handleMultiImport(result)
                }
        }
        .sheet(isPresented: $showWiFiShare) {
            WiFiShareSheet(rootURL: path)
        }
        .sheet(isPresented: $showFolderAnalysis, onDismiss: {
            if let target = pendingAnalysisNavTarget {
                pendingAnalysisNavTarget = nil
                analysisNavTarget = target
            } else if pendingLocalHighlightScroll {
                pendingLocalHighlightScroll = false
                didAutoScrollToHighlight = false
                localHighlightTrigger &+= 1
            }
        }) {
            FolderAnalysisSheet(rootURL: path) { targetFolderURL, itemHighlightURL in
                let targetCanon = FMNavigationStore.canonicalPath(targetFolderURL.path)
                let currentCanon = FMNavigationStore.canonicalPath(path.path)
                if targetCanon != currentCanon {
                    pendingAnalysisNavTarget = AnalysisNavigationTarget(
                        folderURL: targetFolderURL,
                        highlightURL: itemHighlightURL
                    )
                } else if let itemHighlightURL {
                    if !searchText.isEmpty {
                        searchText = ""
                    }
                    localHighlightURL = itemHighlightURL
                    pendingLocalHighlightScroll = true
                }
                showFolderAnalysis = false
            }
        }
        .navigationDestination(item: $analysisNavTarget) { target in
            FileBrowserView(
                path: target.folderURL,
                shouldGrant: true,
                highlightTargetURL: target.highlightURL
            )
        }
        .navigationDestination(item: $breadcrumbTarget) { seg in
            FileBrowserView(
                path: seg.url,
                isContainer: seg.isContainer,
                shouldGrant: !seg.isContainer
            )
        }
        .refreshable {
            mgr.refreshFiles.toggle()
        }
        .onAppear {
            if !mgr.storedFiles.isEmpty && mgr.storedURL == path {
                rawFiles = mgr.storedFiles
                reapplySortAndFilterAsync(resetDisplayLimit: !hasLoaded)
                hasLoaded = true
                if !isContainer {
                    FMNavigationStore.shared.record(url: path)
                    scheduleFolderSizeCalculationIfNeeded()
                }
            } else if isContainer && hasLoaded {
                // Already loaded in memory
            } else {
                loadFilesFromPath()
            }
        }
        .onDisappear {
            loadTask?.cancel()
            loadTask = nil
            sortFilterTask?.cancel()
            sortFilterTask = nil
            folderSizeTask?.cancel()
            folderSizeTask = nil
            if isLoading && !hasLoaded {
                isLoading = false
            }
        }
        .onChange(of: searchText) { _, newSearch in
            applyFilterOnlyAsync(query: newSearch)
        }
        .onChange(of: chosenSort) {
            reapplySortAndFilterAsync(resetDisplayLimit: true)
        }
        .onChange(of: filesAscend) {
            reapplySortAndFilterAsync(resetDisplayLimit: true)
        }
        .onChange(of: showFolderSizes) { _, enabled in
            if enabled {
                scheduleFolderSizeCalculationIfNeeded()
            } else {
                folderSizeTask?.cancel()
                folderSizeTask = nil
                folderSizes = [:]
                if chosenSort == .size {
                    reapplySortAndFilterAsync(resetDisplayLimit: false)
                }
            }
        }
        .onChange(of: mgr.refreshFiles) {
            loadFilesFromPath()
        }
    }

    // MARK: - Subviews

    private var breadcrumbSegments: [BreadcrumbSegment] {
        let canonical = FMNavigationStore.canonicalPath(path.path)
        let parts = canonical.split(separator: "/").map(String.init)
        var result: [BreadcrumbSegment] = [
            BreadcrumbSegment(
                id: "/",
                title: "/",
                url: URL(fileURLWithPath: "/"),
                isCurrent: parts.isEmpty,
                isContainer: false
            )
        ]
        var running = ""
        for (idx, part) in parts.enumerated() {
            running += "/" + part
            let isLast = (idx == parts.count - 1)
            result.append(BreadcrumbSegment(
                id: running,
                title: part,
                url: URL(fileURLWithPath: running),
                isCurrent: isLast,
                isContainer: FMPathResolver.isContainerRoot(running)
            ))
        }
        return result
    }

    private var breadcrumbPathBar: some View {
        let segments = breadcrumbSegments
        return HStack(spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(segments.enumerated()), id: \.element.id) { idx, seg in
                            if idx > 0 {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            if seg.isCurrent {
                                HStack(spacing: 4) {
                                    Image(systemName: "folder.fill")
                                        .font(.caption2)
                                        .foregroundStyle(Color.accentColor)
                                    Text(seg.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.primary)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 4)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                                .id(seg.id)
                            } else {
                                Button {
                                    Haptic.shared.play(.soft)
                                    breadcrumbTarget = seg
                                } label: {
                                    Text(seg.title)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 4)
                                        .background(Color(.tertiarySystemFill), in: Capsule())
                                }
                                .buttonStyle(.plain)
                                .id(seg.id)
                            }
                        }
                    }
                    .padding(.vertical, 1)
                }
                .onAppear {
                    if let lastID = segments.last?.id {
                        proxy.scrollTo(lastID, anchor: .trailing)
                    }
                }
            }

            Button {
                UIPasteboard.general.string = FMNavigationStore.canonicalPath(path.path)
                Haptic.shared.play(.soft)
                withAnimation(.easeInOut(duration: 0.18)) {
                    copiedPathFeedback = true
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        copiedPathFeedback = false
                    }
                }
            } label: {
                Image(systemName: copiedPathFeedback ? "checkmark.circle.fill" : "doc.on.doc")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(copiedPathFeedback ? Color.green : Color.accentColor)
                    .frame(width: 28, height: 28)
                    .background(Color(.tertiarySystemFill), in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Bi("复制当前路径", "Copy Current Path"))
        }
    }

    @ViewBuilder
    private var emptyStatePlaceholder: some View {
        let trimmedQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedQuery.isEmpty {
            ContentUnavailableView.search(text: trimmedQuery)
                .frame(maxWidth: .infinity, minHeight: 240)
        } else {
            ContentUnavailableView {
                Label(
                    LocalizationManager.isEnglish ? "Empty Folder" : "空文件夹",
                    systemImage: "folder"
                )
            } description: {
                Text(
                    isContainer
                        ? (LocalizationManager.isEnglish
                            ? "No accessible containers were found in this directory."
                            : "当前目录下未扫描到可访问的容器。")
                        : (LocalizationManager.isEnglish
                            ? "Use the top-right menu to create or import files and folders."
                            : "可通过右上角操作菜单新建或导入文件与文件夹。")
                )
            }
            .frame(maxWidth: .infinity, minHeight: 240)
        }
    }

    private var batchActionBar: some View {
        let count = selectedIDs.count
        let hasSelection = count > 0
        let isBusy = busyStatusMessage != nil

        return VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                Text(
                    LocalizationManager.isEnglish
                        ? "\(count) selected"
                        : "已选 \(count) 项"
                )
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)

                Spacer()

                Button {
                    runBatchShare()
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.body.weight(.medium))
                        Text(LocalizationManager.isEnglish ? "Share" : "分享")
                            .font(.caption2)
                    }
                    .frame(minWidth: 48)
                }
                .disabled(!hasSelection || isBusy)

                Button {
                    runBatchZip()
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "archivebox")
                            .font(.body.weight(.medium))
                        Text(LocalizationManager.isEnglish ? "Zip" : "打包")
                            .font(.caption2)
                    }
                    .frame(minWidth: 48)
                }
                .disabled(!hasSelection || isBusy)

                Button(role: .destructive) {
                    promptBatchDelete()
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: "trash")
                            .font(.body.weight(.medium))
                        Text(LocalizationManager.isEnglish ? "Delete" : "删除")
                            .font(.caption2)
                    }
                    .frame(minWidth: 48)
                }
                .tint(.red)
                .disabled(!hasSelection || isBusy)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.ultraThinMaterial)
        }
    }

    private var browserSettingsView: some View {
        List {
            Section {
                HStack {
                    Text("最大 Inode 扫描上限")
                    TextField("15000000", value: $maxInode, format: .number)
                        .multilineTextAlignment(.trailing)
                }
            } header: {
                HeaderLabel("容器路径扫描", symbol: "externaldrive")
            } footer: {
                Text("控制扫描容器目录时的最大 Inode 范围。数值越小扫描越快，但可能遗漏高 Inode 容器（建议设为 15000000）。")
            }
            
            Section {
                Picker("列表样式", selection: $listStyle) {
                    Text("默认").tag(1)
                    Text("平铺").tag(2)
                    Text("分组").tag(3)
                }
                Toggle("隐藏修改日期", isOn: $hideDates)
                Toggle(
                    LocalizationManager.isEnglish ? "Show Folder Sizes" : "显示文件夹大小",
                    isOn: $showFolderSizes
                )
            } header: {
                HeaderLabel("显示选项", symbol: "eye")
            } footer: {
                Text(
                    LocalizationManager.isEnglish
                        ? "When enabled, folder sizes inside non-root directories are calculated asynchronously in the background."
                        : "开启后将在后台异步统计普通子目录中的文件夹体积，并参与「按大小排序」。"
                )
            }
            
            Section {
                Stepper(value: $textViewerSize) {
                    HStack {
                        Text("字号大小")
                        Spacer()
                        Text(textViewerSize.description)
                    }
                }
                Toggle("等宽字体", isOn: $useMonospaced)
            } header: {
                HeaderLabel("文本查看器", symbol: "doc.plaintext")
            }
        }
        .navigationTitle("文件浏览设置")
    }

    // MARK: - Selection Helpers

    private func rowBackground(for file: FileItem, highlightID: String?) -> Color? {
        if isSelecting && selectedIDs.contains(file.id) {
            return Color.accentColor.opacity(0.14)
        }
        if let highlightID, file.id == highlightID {
            return Color.orange.opacity(0.16)
        }
        return nil
    }

    private func enterSelectionMode() {
        let applyState = {
            isSelecting = true
            selectedIDs.removeAll()
            visibleSelectedCount = 0
        }
        if dirFiles.count <= 150 {
            withAnimation(.snappy(duration: 0.2)) { applyState() }
        } else {
            applyState()
        }
    }

    private func exitSelectionMode() {
        let applyState = {
            isSelecting = false
            selectedIDs.removeAll()
            visibleSelectedCount = 0
        }
        if dirFiles.count <= 150 {
            withAnimation(.snappy(duration: 0.2)) { applyState() }
        } else {
            applyState()
        }
    }

    private func toggleSelection(_ id: String) {
        Haptic.shared.play(.soft)
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
            if visibleIDSet.contains(id) {
                visibleSelectedCount = max(0, visibleSelectedCount - 1)
            }
        } else {
            selectedIDs.insert(id)
            if visibleIDSet.contains(id) {
                visibleSelectedCount += 1
            }
        }
    }

    private func toggleSelectAllVisible() {
        Haptic.shared.play(.soft)
        let isUnfiltered = searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if allVisibleSelected {
            if isUnfiltered {
                selectedIDs.removeAll()
            } else {
                selectedIDs.subtract(visibleIDSet)
            }
            visibleSelectedCount = 0
        } else {
            if isUnfiltered {
                selectedIDs = visibleIDSet
            } else {
                selectedIDs.formUnion(visibleIDSet)
            }
            visibleSelectedCount = dirFiles.count
        }
    }

    // MARK: - Batch Operations

    private func runBatchShare() {
        let targets = resolveSelectedItemsForBatch().map(\.fileURL)
        guard !targets.isEmpty else { return }
        busyStatusMessage = LocalizationManager.isEnglish
            ? "Preparing \(targets.count) item(s) to share..."
            : "正在准备分享 \(targets.count) 个项目…"

        Task.detached(priority: .userInitiated) {
            let res = makeTempItems(targets)
            await MainActor.run {
                busyStatusMessage = nil
                switch res {
                case .success(let stagedURLs):
                    presentShareSheet(with: stagedURLs)
                case .failure(let error):
                    Haptic.shared.notify(.error)
                    Alertinator.shared.alert(
                        title: LocalizationManager.isEnglish ? "Batch Share Failed" : "批量分享失败",
                        body: error.localizedDescription
                    )
                }
            }
        }
    }

    private func runBatchZip() {
        let targets = resolveSelectedItemsForBatch().map(\.fileURL)
        guard !targets.isEmpty else { return }
        let destDir = path
        busyStatusMessage = LocalizationManager.isEnglish
            ? "Compressing \(targets.count) item(s) into ZIP..."
            : "正在将 \(targets.count) 个项目打包为 ZIP…"

        Task.detached(priority: .userInitiated) {
            let res = await zipItemsDetailed(targets, in: destDir)
            await MainActor.run {
                busyStatusMessage = nil
                switch res {
                case .success(let zipURL):
                    Haptic.shared.notify(.success)
                    exitSelectionMode()
                    mgr.refreshFiles.toggle()
                    Alertinator.shared.alert(
                        title: LocalizationManager.isEnglish ? "Archive Created" : "打包完成",
                        body: LocalizationManager.isEnglish
                            ? "Saved as \"\(zipURL.lastPathComponent)\"."
                            : "已生成压缩包「\(zipURL.lastPathComponent)」。"
                    )
                case .failure(let error):
                    Haptic.shared.notify(.error)
                    Alertinator.shared.alert(
                        title: LocalizationManager.isEnglish ? "Batch Compress Failed" : "批量打包失败",
                        body: error.localizedDescription
                    )
                }
            }
        }
    }

    private func promptBatchDelete() {
        let items = resolveSelectedItemsForBatch()
        guard !items.isEmpty else { return }

        let previewNames = items.prefix(3).map(\.name).joined(separator: "、")
        let moreSuffix = items.count > 3
            ? (LocalizationManager.isEnglish ? " and \(items.count - 3) more" : " 等共 \(items.count) 项")
            : ""

        let hasFolder = items.contains { $0.type == .folder }
        let folderNote = hasFolder
            ? (LocalizationManager.isEnglish
                ? "\n\nSelected folders and all contents inside them will also be permanently deleted."
                : "\n\n所选文件夹及其内部全部内容也将一并永久删除。")
            : ""

        let title = LocalizationManager.isEnglish
            ? "Delete \(items.count) Item(s)?"
            : "确认批量删除 \(items.count) 个项目？"

        let body = (LocalizationManager.isEnglish
            ? "Permanently delete \(previewNames)\(moreSuffix)? This action cannot be undone."
            : "确定要永久删除「\(previewNames)」\(moreSuffix)吗？此操作无法撤销。") + folderNote

        let targetURLs = items.map(\.fileURL)
        Alertinator.shared.confirmDestructive(
            title: title,
            body: body,
            destructiveLabel: LocalizationManager.isEnglish ? "Delete (\(items.count))" : "删除（\(items.count)）"
        ) {
            busyStatusMessage = LocalizationManager.isEnglish
                ? "Deleting \(targetURLs.count) item(s)..."
                : "正在删除 \(targetURLs.count) 个项目…"
            Task.detached(priority: .userInitiated) {
                let report = await deleteItemsDetailed(targetURLs)
                await MainActor.run {
                    busyStatusMessage = nil
                    mgr.refreshFiles.toggle()
                    if report.hasFailures {
                        Haptic.shared.notify(.error)
                        let header = LocalizationManager.isEnglish
                            ? "Deleted \(report.succeededCount) item(s), \(report.failures.count) failed:\n\n"
                            : "已删除 \(report.succeededCount) 项，以下 \(report.failures.count) 项删除失败：\n\n"
                        Alertinator.shared.alert(
                            title: LocalizationManager.isEnglish ? "Partial Delete Failure" : "部分项目删除失败",
                            body: header + report.formattedFailureSummary()
                        )
                        // Keep only still-existing failed items selected
                        let failedNames = Set(report.failures.map(\.name))
                        selectedIDs = Set(items.filter { failedNames.contains($0.name) }.map(\.id))
                        visibleSelectedCount = selectedIDs.intersection(visibleIDSet).count
                    } else {
                        Haptic.shared.notify(.success)
                        exitSelectionMode()
                    }
                }
            }
        }
    }

    // MARK: - Create New Items (With Write Access & Detailed Errors)

    private func promptNewFile() {
        let destDir = path
        Alertinator.shared.prompt(title: L("请输入新文件名称（请附带文件扩展名）："), placeholder: "new.txt") { raw in
            guard let name = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return }
            let outcome: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    guard !name.contains("/"), name != ".", name != ".." else {
                        throw FileManagerOpError.invalidName(
                            LocalizationManager.isEnglish ? "Filename cannot contain '/' or be '.' / '..'." : "文件名不能包含 '/'，也不能为 '.' 或 '..'。"
                        )
                    }
                    if let reason = FileSafetyGuard.protectedFilenameReason(name) {
                        throw FileManagerOpError.protectedPath(reason)
                    }
                    try await FileSafetyGuard.withWriteAccess(for: destDir) {
                        let fileURL = destDir.appendingPathComponent(name)
                        guard !FileManager.default.fileExists(atPath: fileURL.path) else {
                            throw FileManagerOpError.targetAlreadyExists(
                                LocalizationManager.isEnglish
                                    ? "An item named \"\(name)\" already exists."
                                    : "当前目录已存在名为「\(name)」的项目。"
                            )
                        }
                        try Data().write(to: fileURL)
                    }
                    return .success(())
                } catch {
                    return .failure(FileManagerOpError.operationFailed(FileSafetyGuard.friendlyErrorDescription(error)))
                }
            }.value

            await MainActor.run {
                switch outcome {
                case .success:
                    Haptic.shared.notify(.success)
                    mgr.refreshFiles.toggle()
                case .failure(let error):
                    Haptic.shared.notify(.error)
                    Alertinator.shared.alert(title: L("新建文件失败！"), body: error.localizedDescription)
                }
            }
        }
    }

    private func promptNewPlist() {
        let destDir = path
        Alertinator.shared.prompt(title: L("请输入新建 Plist 属性列表名称："), placeholder: L("配置名称")) { raw in
            guard let rawName = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !rawName.isEmpty else { return }
            let finalName = rawName.lowercased().hasSuffix(".plist") ? rawName : (rawName + ".plist")
            let outcome: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    guard !finalName.contains("/") else {
                        throw FileManagerOpError.invalidName(
                            LocalizationManager.isEnglish ? "Filename cannot contain '/'." : "文件名不能包含 '/'。"
                        )
                    }
                    if let reason = FileSafetyGuard.protectedFilenameReason(finalName) {
                        throw FileManagerOpError.protectedPath(reason)
                    }
                    try await FileSafetyGuard.withWriteAccess(for: destDir) {
                        let fileURL = destDir.appendingPathComponent(finalName)
                        guard !FileManager.default.fileExists(atPath: fileURL.path) else {
                            throw FileManagerOpError.targetAlreadyExists(
                                LocalizationManager.isEnglish
                                    ? "An item named \"\(finalName)\" already exists."
                                    : "当前目录已存在名为「\(finalName)」的项目。"
                            )
                        }
                        let data = try PropertyListSerialization.data(fromPropertyList: NSMutableDictionary(), format: .xml, options: 0)
                        try data.write(to: fileURL)
                    }
                    return .success(())
                } catch {
                    return .failure(FileManagerOpError.operationFailed(FileSafetyGuard.friendlyErrorDescription(error)))
                }
            }.value

            await MainActor.run {
                switch outcome {
                case .success:
                    Haptic.shared.notify(.success)
                    mgr.refreshFiles.toggle()
                case .failure(let error):
                    Haptic.shared.notify(.error)
                    Alertinator.shared.alert(title: L("新建 Plist 失败！"), body: error.localizedDescription)
                }
            }
        }
    }

    private func promptNewFolder() {
        let destDir = path
        Alertinator.shared.prompt(title: L("请输入新建文件夹名称："), placeholder: L("新建文件夹")) { raw in
            guard let name = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return }
            let outcome: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    guard !name.contains("/"), name != ".", name != ".." else {
                        throw FileManagerOpError.invalidName(
                            LocalizationManager.isEnglish ? "Folder name cannot contain '/' or be '.' / '..'." : "文件夹名称不能包含 '/'，也不能为 '.' 或 '..'。"
                        )
                    }
                    try await FileSafetyGuard.withWriteAccess(for: destDir) {
                        let folderURL = destDir.appendingPathComponent(name)
                        guard !FileManager.default.fileExists(atPath: folderURL.path) else {
                            throw FileManagerOpError.targetAlreadyExists(
                                LocalizationManager.isEnglish
                                    ? "An item named \"\(name)\" already exists."
                                    : "当前目录已存在名为「\(name)」的项目。"
                            )
                        }
                        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
                    }
                    return .success(())
                } catch {
                    return .failure(FileManagerOpError.operationFailed(FileSafetyGuard.friendlyErrorDescription(error)))
                }
            }.value

            await MainActor.run {
                switch outcome {
                case .success:
                    Haptic.shared.notify(.success)
                    mgr.refreshFiles.toggle()
                case .failure(let error):
                    Haptic.shared.notify(.error)
                    Alertinator.shared.alert(title: L("新建文件夹失败！"), body: error.localizedDescription)
                }
            }
        }
    }

    private func promptNewSymlink() {
        let destDir = path
        Alertinator.shared.prompt(title: L("请输入符号链接指向的目标路径："), placeholder: "/path/to/dir") { raw in
            guard let symPath = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !symPath.isEmpty else { return }
            let outcome: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    let linkName = URL(fileURLWithPath: symPath).lastPathComponent
                    guard !linkName.isEmpty, linkName != "/" else {
                        throw FileManagerOpError.invalidName(
                            LocalizationManager.isEnglish ? "Invalid target path for symlink." : "符号链接目标路径无效。"
                        )
                    }
                    try await FileSafetyGuard.withWriteAccess(for: destDir) {
                        try FileManager.default.createSymbolicLink(
                            atPath: destDir.appendingPathComponent(linkName).path,
                            withDestinationPath: symPath
                        )
                    }
                    return .success(())
                } catch {
                    return .failure(FileManagerOpError.operationFailed(FileSafetyGuard.friendlyErrorDescription(error)))
                }
            }.value

            await MainActor.run {
                switch outcome {
                case .success:
                    Haptic.shared.notify(.success)
                    mgr.refreshFiles.toggle()
                case .failure(let error):
                    Haptic.shared.notify(.error)
                    Alertinator.shared.alert(title: L("创建符号链接失败！"), body: error.localizedDescription)
                }
            }
        }
    }

    // MARK: - Highlight & Search

    private func scrollToHighlightedIfNeeded(using proxy: ScrollViewProxy) {
        guard !didAutoScrollToHighlight,
              let targetID = normalizedHighlightID,
              let matchedIdx = dirFiles.firstIndex(where: { $0.id == targetID }) else {
            return
        }
        didAutoScrollToHighlight = true
        if matchedIdx >= displayLimit {
            displayLimit = min(dirFiles.count, matchedIdx + 100)
        }
        let scrollID = dirFiles[matchedIdx].id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(scrollID, anchor: .center)
            }
        }
    }

    nonisolated private static func filterFilesStatic(_ files: [FileItem], query: String) -> [FileItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return files }
        return files.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed) ||
            $0.fileURL.lastPathComponent.localizedCaseInsensitiveContains(trimmed)
        }
    }

    nonisolated private static func sortFilesStatic(
        files: [FileItem],
        mode: FileSortMode,
        ascend: Bool,
        folderSizes: [String: Int64]
    ) -> [FileItem] {
        guard files.count > 1 else { return files }

        var ordered: [FileItem]
        switch mode {
        case .system:
            ordered = files
        case .name:
            if files.count > 2_500 {
                ordered = files.sorted {
                    $0.name.caseInsensitiveCompare($1.name) == .orderedAscending
                }
            } else {
                ordered = files.sorted {
                    $0.name.localizedStandardCompare($1.name) == .orderedAscending
                }
            }
        case .date:
            ordered = files.sorted { $0.modifiedDate > $1.modifiedDate }
        case .type:
            ordered = files.sorted { $0.type.sortOrder < $1.type.sortOrder }
        case .size:
            ordered = files.sorted { lhs, rhs in
                let lSize = lhs.type == .folder ? (folderSizes[lhs.id] ?? Int64(lhs.size)) : Int64(lhs.size)
                let rSize = rhs.type == .folder ? (folderSizes[rhs.id] ?? Int64(rhs.size)) : Int64(rhs.size)
                return lSize < rSize
            }
        }

        if !ascend {
            ordered.reverse()
        }

        // Single linear O(N) partition placing hidden items first while preserving relative sort order
        var hiddenItems: [FileItem] = []
        var normalItems: [FileItem] = []
        normalItems.reserveCapacity(ordered.count)
        for item in ordered {
            if item.hidden {
                hiddenItems.append(item)
            } else {
                normalItems.append(item)
            }
        }
        hiddenItems.append(contentsOf: normalItems)
        return hiddenItems
    }

    private func applyFilterOnlyAsync(query: String) {
        sortFilterTask?.cancel()
        let snapshotUnfiltered = unfilteredFiles
        sortFilterTask = Task.detached(priority: .userInitiated) {
            if Task.isCancelled { return }
            let filtered = Self.filterFilesStatic(snapshotUnfiltered, query: query)
            if Task.isCancelled { return }
            let idSet = Set(filtered.map(\.id))
            await MainActor.run {
                guard !Task.isCancelled else { return }
                displayLimit = Self.displayPageSize
                dirFiles = filtered
                visibleIDSet = idSet
                if isSelecting {
                    visibleSelectedCount = selectedIDs.isEmpty ? 0 : selectedIDs.intersection(idSet).count
                }
            }
        }
    }

    private func reapplySortAndFilterAsync(resetDisplayLimit: Bool) {
        sortFilterTask?.cancel()
        let source = rawFiles.isEmpty ? unfilteredFiles : rawFiles
        let mode = chosenSort
        let ascend = filesAscend
        let sizesSnap = folderSizes
        let query = searchText

        sortFilterTask = Task.detached(priority: .userInitiated) {
            if Task.isCancelled { return }
            let sorted = Self.sortFilesStatic(files: source, mode: mode, ascend: ascend, folderSizes: sizesSnap)
            if Task.isCancelled { return }
            let filtered = Self.filterFilesStatic(sorted, query: query)
            if Task.isCancelled { return }
            let idSet = Set(filtered.map(\.id))
            await MainActor.run {
                guard !Task.isCancelled else { return }
                if resetDisplayLimit {
                    displayLimit = Self.displayPageSize
                }
                unfilteredFiles = sorted
                dirFiles = filtered
                visibleIDSet = idSet
                if isSelecting {
                    visibleSelectedCount = selectedIDs.isEmpty ? 0 : selectedIDs.intersection(idSet).count
                }
                loadRevision &+= 1
            }
        }
    }
    
    // MARK: - Load & Async Folder Sizing

    private func loadFilesFromPath() {
        loadTask?.cancel()
        sortFilterTask?.cancel()
        folderSizeTask?.cancel()
        folderSizeTask = nil
        folderSizes = [:]
        isLoading = true

        let currentMaxInode = Int64(maxInode)
        let currentPath = path
        let containerMode = isContainer
        let treatChildrenAsContainers = (currentPath == FSURL.appGroup || currentPath == FSURL.systemData)
        let needsGrant = shouldGrant
        let mode = chosenSort
        let ascend = filesAscend
        let query = searchText

        loadTask = Task.detached(priority: .userInitiated) {
            if needsGrant {
                let granted = await MainActor.run {
                    wq.grantAccess(path: currentPath.path, requireWrite: false).0
                }
                guard !Task.isCancelled else { return }
                if !granted {
                    await MainActor.run {
                        guard !Task.isCancelled else { return }
                        showFailure = true
                        failMsg = L("无权访问该目录。")
                        isLoading = false
                    }
                    return
                }
            }

            if !containerMode {
                await MainActor.run {
                    guard !Task.isCancelled else { return }
                    FMNavigationStore.shared.record(url: currentPath)
                }
            }

            do {
                let loadedFiles: [FileItem]
                if containerMode {
                    let paths: [String] = await withCheckedContinuation { continuation in
                        DispatchQueue.global(qos: .userInitiated).async {
                            let resolved = fsHandlers.getDirPaths(currentPath.path, maxInode: currentMaxInode)
                            continuation.resume(returning: resolved)
                        }
                    }
                    guard !Task.isCancelled else { return }
                    var containerItems: [FileItem] = []
                    containerItems.reserveCapacity(paths.count)
                    for p in paths {
                        if Task.isCancelled { return }
                        let item = await MainActor.run {
                            getFileItem(at: URL(fileURLWithPath: p), isContainer: true)
                        }
                        containerItems.append(item)
                    }
                    loadedFiles = containerItems
                } else if treatChildrenAsContainers {
                    guard let rawScanned = try enumerateDirectoryItemsFast(
                        at: currentPath,
                        isCancelled: { Task.isCancelled }
                    ) else {
                        return
                    }
                    var labeledItems: [FileItem] = []
                    labeledItems.reserveCapacity(rawScanned.count)
                    for base in rawScanned {
                        if Task.isCancelled { return }
                        let item = await MainActor.run {
                            getFileItem(at: base.fileURL, isContainer: true)
                        }
                        labeledItems.append(item)
                    }
                    loadedFiles = labeledItems
                } else {
                    guard let scanned = try enumerateDirectoryItemsFast(
                        at: currentPath,
                        isCancelled: { Task.isCancelled }
                    ) else {
                        return
                    }
                    loadedFiles = scanned
                }

                guard !Task.isCancelled else { return }
                let sorted = Self.sortFilesStatic(files: loadedFiles, mode: mode, ascend: ascend, folderSizes: [:])
                guard !Task.isCancelled else { return }
                let filtered = Self.filterFilesStatic(sorted, query: query)
                guard !Task.isCancelled else { return }
                let idSet = Set(filtered.map(\.id))

                await MainActor.run {
                    guard !Task.isCancelled else { return }
                    showFailure = false
                    displayLimit = Self.displayPageSize
                    rawFiles = loadedFiles
                    unfilteredFiles = sorted
                    dirFiles = filtered
                    visibleIDSet = idSet
                    if isSelecting {
                        let allRawIDs = Set(loadedFiles.map(\.id))
                        selectedIDs = selectedIDs.intersection(allRawIDs)
                        visibleSelectedCount = selectedIDs.intersection(idSet).count
                    } else {
                        visibleSelectedCount = 0
                    }
                    if containerMode {
                        mgr.storedFiles = loadedFiles
                        mgr.storedURL = currentPath
                    }
                    hasLoaded = true
                    isLoading = false
                    loadRevision &+= 1
                    scheduleFolderSizeCalculationIfNeeded()
                }
            } catch {
                guard !Task.isCancelled else { return }
                print("(fm) failed to load files from \(currentPath): \(error.localizedDescription)")
                await MainActor.run {
                    guard !Task.isCancelled else { return }
                    showFailure = true
                    failMsg = FileSafetyGuard.friendlyErrorDescription(error)
                    isLoading = false
                }
            }
        }
    }

    private func scheduleFolderSizeCalculationIfNeeded() {
        folderSizeTask?.cancel()
        folderSizeTask = nil
        // Skip recursive background subtree sizing when a single folder has > 400 immediate subdirectories
        guard showFolderSizes, !isContainer else { return }

        let folders: [(id: String, url: URL)] = rawFiles
            .filter { $0.type == .folder }
            .map { ($0.id, $0.fileURL) }
        guard !folders.isEmpty, folders.count <= 400 else { return }

        folderSizeTask = Task.detached(priority: .utility) {
            var pendingBatch: [String: Int64] = [:]
            var lastFlush = ContinuousClock.now

            for folder in folders {
                if Task.isCancelled { return }
                if let size = FolderSizeCalculator.computeSize(of: folder.url) {
                    pendingBatch[folder.id] = size
                    let now = ContinuousClock.now
                    if pendingBatch.count >= 16 || (now - lastFlush) >= .milliseconds(160) {
                        let batchToCommit = pendingBatch
                        pendingBatch.removeAll(keepingCapacity: true)
                        lastFlush = now
                        await MainActor.run {
                            guard !Task.isCancelled else { return }
                            for (k, v) in batchToCommit {
                                folderSizes[k] = v
                            }
                            if chosenSort == .size {
                                reapplySortAndFilterAsync(resetDisplayLimit: false)
                            }
                        }
                    }
                }
            }

            if !pendingBatch.isEmpty && !Task.isCancelled {
                let finalBatch = pendingBatch
                await MainActor.run {
                    guard !Task.isCancelled else { return }
                    for (k, v) in finalBatch {
                        folderSizes[k] = v
                    }
                    if chosenSort == .size {
                        reapplySortAndFilterAsync(resetDisplayLimit: false)
                    }
                }
            }
        }
    }
    
    // MARK: - Import Files & Folders

    private func handleMultiImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard !urls.isEmpty else { return }
            // Acquire security-scoped access synchronously inside callback so iOS File Providers keep access valid across alerts
            let scopedItems = urls.map { ScopedImportItem(url: $0, hasScope: $0.startAccessingSecurityScopedResource()) }
            let collisionInfo = detectImportCollisionsInfo(sourceURLs: urls, destDir: path)
            let collisions = collisionInfo.names

            if collisions.isEmpty {
                executeImport(scopedItems: scopedItems, policy: .keepBoth)
            } else if collisionInfo.hasFolderCollision {
                let preview = collisions.prefix(3).joined(separator: "、")
                let more = collisions.count > 3 ? "…" : ""
                let title = LocalizationManager.isEnglish ? "Folder Already Exists" : "检测到同名文件夹"
                let body = LocalizationManager.isEnglish
                    ? "Destination already contains \"\(preview)\"\(more). Merge (replace matching files while keeping other local files), keep both, or replace the entire folder?"
                    : "当前目录已存在「\(preview)」\(more)。可选择「合并」（覆盖同名文件并保留目录内其余本地文件）、「保留两者」或「整夹覆盖替换」。"

                Alertinator.shared.choose(
                    title: title,
                    body: body,
                    actions: [
                        (LocalizationManager.isEnglish ? "Merge (Replace Matching Files)" : "合并（覆盖同名文件，保留其余）", .default, {
                            executeImport(scopedItems: scopedItems, policy: .mergeReplace)
                        }),
                        (LocalizationManager.isEnglish ? "Keep Both" : "保留两者", .default, {
                            executeImport(scopedItems: scopedItems, policy: .keepBoth)
                        }),
                        (LocalizationManager.isEnglish ? "Replace Entire Folder" : "整夹覆盖替换", .destructive, {
                            executeImport(scopedItems: scopedItems, policy: .replace)
                        })
                    ],
                    onCancel: {
                        for item in scopedItems { item.release() }
                    }
                )
            } else {
                let preview = collisions.prefix(3).joined(separator: "、")
                let more = collisions.count > 3 ? "…" : ""
                let title = LocalizationManager.isEnglish ? "Item Already Exists" : "检测到同名项目"
                let body = LocalizationManager.isEnglish
                    ? "Destination already contains \"\(preview)\"\(more). Keep both (auto-rename) or replace existing item(s)?"
                    : "当前目录已存在同名项目「\(preview)」\(more)。要保留两者（自动编号重命名）还是覆盖替换？"

                Alertinator.shared.choose(
                    title: title,
                    body: body,
                    actions: [
                        (LocalizationManager.isEnglish ? "Keep Both" : "保留两者", .default, {
                            executeImport(scopedItems: scopedItems, policy: .keepBoth)
                        }),
                        (LocalizationManager.isEnglish ? "Replace" : "覆盖替换", .destructive, {
                            executeImport(scopedItems: scopedItems, policy: .replace)
                        })
                    ],
                    onCancel: {
                        for item in scopedItems { item.release() }
                    }
                )
            }

        case .failure(let error):
            print("(fm) failed to import item(s): \(error.localizedDescription)")
            Alertinator.shared.alert(
                title: L("导入文件失败！"),
                body: FileSafetyGuard.friendlyErrorDescription(error)
            )
        }
    }

    private func executeImport(scopedItems: [ScopedImportItem], policy: ImportCollisionPolicy) {
        let destDir = path
        let total = scopedItems.count
        busyStatusMessage = LocalizationManager.isEnglish
            ? "Importing \(total) item(s)..."
            : "正在导入 \(total) 个项目…"

        Task.detached(priority: .userInitiated) {
            defer {
                for item in scopedItems { item.release() }
            }
            let report = await importItemsDetailed(
                from: scopedItems.map(\.url),
                to: destDir,
                collisionPolicy: policy
            )
            await MainActor.run {
                busyStatusMessage = nil
                mgr.refreshFiles.toggle()
                if report.hasFailures {
                    Haptic.shared.notify(.error)
                    let header = report.succeededCount > 0
                        ? (LocalizationManager.isEnglish
                            ? "Imported \(report.succeededCount) item(s), \(report.failures.count) failed:\n\n"
                            : "已成功导入 \(report.succeededCount) 项，以下 \(report.failures.count) 项失败：\n\n")
                        : ""
                    Alertinator.shared.alert(
                        title: LocalizationManager.isEnglish ? "Import Failed" : "导入失败",
                        body: header + report.formattedFailureSummary()
                    )
                } else {
                    Haptic.shared.notify(.success)
                }
            }
        }
    }
}

// MARK: user interface
extension View {
    @ViewBuilder
    func customListStyle(_ selection: Int) -> some View {
        switch selection {
        case 2: self.listStyle(.inset)
        case 3: self.listStyle(.grouped)
        default: self.listStyle(.insetGrouped)
        }
    }
    
    @ViewBuilder
    func adaptiveListMargin() -> some View {
        if #available(iOS 26.0, *) {
            self.contentMargins(.top, 1)
        }
    }
}

struct KeyboardDismissObserver: ViewModifier {
    var action: () -> Void
    
    func body(content: Content) -> some View {
        content
            .onReceive(Publishers.keyboardDismissed) { _ in
                action()
            }
    }
}

extension Publishers {
    static var keyboardDismissed: AnyPublisher<Void, Never> {
        NotificationCenter.default
            .publisher(for: UIResponder.keyboardDidHideNotification)
            .map { _ in () }
            .eraseToAnyPublisher()
    }
}
