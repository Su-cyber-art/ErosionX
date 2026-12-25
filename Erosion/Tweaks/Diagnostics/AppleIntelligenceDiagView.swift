// SPDX-License-Identifier: GPL-3.0-only
//
//  AppleIntelligenceDiagView.swift
//  ErosionX
//
//  On-device Apple Intelligence 3-way verifier:
//  1. Live MobileGestalt hardware & region baseline check.
//  2. On-demand Apple gspe1-ssl country-code verdict, Global-Proxy leak check, ChatGPT exit & PCC handshake probe.
//  3. Offline Apple_Intelligence_Report.json reader (On-Device vs Apple PCC telemetry breakdown).
//

import SwiftUI
import UniformTypeIdentifiers

private enum DiagPaneMode: String, CaseIterable, Identifiable {
    case liveCheck
    case reportLens

    var id: String { rawValue }
    var title: String {
        switch self {
        case .liveCheck:
            return Bi("准入与分流联检", "Live Tri-Check")
        case .reportLens:
            return Bi("AI 报告离线解读", "Report Decoder")
        }
    }
}

enum ProbeLevel {
    case idle
    case running
    case pass
    case warn
    case fail

    var color: Color {
        switch self {
        case .idle, .running: return .secondary
        case .pass: return .green
        case .warn: return .orange
        case .fail: return .red
        }
    }

    var icon: String {
        switch self {
        case .idle: return "circle.dotted"
        case .running: return "hourglass"
        case .pass: return "checkmark.circle.fill"
        case .warn: return "exclamationmark.triangle.fill"
        case .fail: return "xmark.octagon.fill"
        }
    }
}

struct EndpointProbeResult: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    var badgeText: String
    var detailText: String
    var level: ProbeLevel
}

struct DecodedAIReportRequest: Identifiable, Hashable {
    let id: String
    let timestamp: Date?
    let useCase: String
    let isPCC: Bool
    let modelID: String
    let clientID: String
    let pipelineKind: String
    let promptPreview: String
    let responsePreview: String
}

struct DecodedAIReportSummary {
    let fileName: String
    let totalCount: Int
    let pccCount: Int
    let onDeviceCount: Int
    let assetCount: Int
    let requests: [DecodedAIReportRequest]
}

struct AppleIntelligenceDiagView: View {
    @State private var mode: DiagPaneMode = .liveCheck
    @State private var isProbing = false
    @State private var gccCountryCode: String = "—"
    @State private var gccLatencyMs: Int?
    @State private var gccVerdictLevel: ProbeLevel = .idle
    @State private var gccVerdictDetail: String = Bi("点击下方按钮发起检测（零后台静默联网）", "Tap below to probe Apple's geo-eligibility gateway")
    @State private var laneResults: [EndpointProbeResult] = Self.defaultLanePlaceholders()

    @State private var showReportImporter = false
    @State private var decodedReport: DecodedAIReportSummary?
    @State private var selectedRequest: DecodedAIReportRequest?

    var body: some View {
        List {
            Section {
                Picker(Bi("模式", "Mode"), selection: $mode) {
                    ForEach(DiagPaneMode.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                .listRowBackground(Color.clear)
            }

            switch mode {
            case .liveCheck:
                liveTriCheckSections
            case .reportLens:
                reportLensSections
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(18)
        .navigationTitle(Bi("Apple 智能准入联检", "AI Tri-Check & Report"))
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(
            isPresented: $showReportImporter,
            allowedContentTypes: [.json, .plainText, .data],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let first = urls.first else { return }
                importAndDecodeReport(from: first)
            case .failure(let err):
                Alertinator.shared.alert(
                    title: Bi("读取报告失败", "Failed to Open Report"),
                    body: err.localizedDescription
                )
            }
        }
        .sheet(item: $selectedRequest) { req in
            NavigationStack {
                List {
                    Section(Bi("调用元数据", "Request Metadata")) {
                        LabeledContent(Bi("执行通道", "Execution Target"), value: req.isPCC ? "Apple PCC (Cloud)" : Bi("端侧本地 (On-Device)", "On-Device"))
                        LabeledContent(Bi("功能场景", "Use Case"), value: req.useCase)
                        if !req.clientID.isEmpty {
                            LabeledContent(Bi("调用方", "Client"), value: req.clientID)
                        }
                        if !req.modelID.isEmpty {
                            LabeledContent(Bi("模型标识", "Model ID"), value: req.modelID)
                        }
                        if !req.pipelineKind.isEmpty {
                            LabeledContent("Pipeline", value: req.pipelineKind)
                        }
                        if let ts = req.timestamp {
                            LabeledContent(Bi("调用时间", "Timestamp"), value: Self.fullDateFormatter.string(from: ts))
                        }
                    }

                    if !req.promptPreview.isEmpty {
                        Section(Bi("输入指令载荷摘要", "Prompt Payload")) {
                            Text(req.promptPreview)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }

                    if !req.responsePreview.isEmpty {
                        Section(Bi("模型生成文本", "Generated Response")) {
                            Text(req.responsePreview)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .listSectionSpacing(18)
                .navigationTitle(req.useCase)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(Bi("关闭", "Close")) {
                            selectedRequest = nil
                        }
                    }
                }
            }
        }
    }

    // MARK: - Live Tri-Check Sections

    @ViewBuilder
    private var liveTriCheckSections: some View {
        Section(Bi("1. 本机硬件与地区实时基线", "1. Live Device & Gestalt Baseline")) {
            let aiReady = mgQueryLiveBool(forKey: MGKey.appIntell) ?? false
            let greenTeaOff = !(mgQueryLiveBool(forKey: MGCacheDataLayout.greenTeaKey) ?? false)
            let siriHubConflict = mgQueryLiveBool(forKey: MGKey.siriHub) ?? false
            let liveRegCode = mgQueryLiveString(forKey: MGKey.regionCode) ?? "—"
            let liveSysReg = mgQueryLiveString(forKey: MGKey.regionSysconfig) ?? "—"
            let liveRegModel = mgQueryLiveString(forKey: MGKey.regModelNumber) ?? "—"
            let localeRegion = Locale.current.region?.identifier ?? "—"

            baselineRow(
                title: Bi("Apple 智能总开关生效态", "Apple Intelligence Gate"),
                value: aiReady ? Bi("已就绪", "Enabled") : Bi("未生效", "Inactive"),
                level: aiReady ? .pass : .fail
            )
            baselineRow(
                title: Bi("生效地区码 / 销售后缀", "Active RegionCode / SKU"),
                value: "\(liveRegCode) · \(liveSysReg) (\(liveRegModel))",
                level: (liveRegCode != "CH" && liveRegCode != "—") ? .pass : .warn
            )
            baselineRow(
                title: Bi("国行 green-tea 底层门禁", "Mainland green-tea Lock"),
                value: greenTeaOff ? Bi("已解除", "Unlocked") : Bi("原厂受限", "Active (CH/A)"),
                level: greenTeaOff ? .pass : .warn
            )
            baselineRow(
                title: Bi("系统「语言与地区」设置", "System Locale Region"),
                value: localeRegion,
                level: localeRegion == "TW" ? .pass : (localeRegion == "CN" ? .fail : .warn),
                footnote: localeRegion == "CN"
                    ? Bi("系统地区为中国大陆会阻断视觉智能与翻译，建议改为「台湾」", "Region 'CN' blocks Visual Intelligence; switch Settings Region to Taiwan")
                    : (localeRegion == "US"
                        ? Bi("地区设为美国会隐藏中文普通话「询问来电原因」，建议设为「台湾」", "Region 'US' hides Mandarin Call Screening; 'TW' keeps both")
                        : nil)
            )
            if siriHubConflict {
                baselineRow(
                    title: Bi("Siri 家居中枢冲突检测", "Siri Home Hub Conflict"),
                    value: Bi("误开启（会导致 Siri 卡死）", "Enabled (Freezes Siri)"),
                    level: .fail,
                    footnote: Bi("请回 MobileGestalt 页面关闭「Siri 家居中枢路由」并重启", "Disable Siri Home Hub Routing in MobileGestalt and reboot")
                )
            }
        }

        Section {
            HStack(spacing: 12) {
                ToolIcon(
                    symbol: gccVerdictLevel == .idle ? "globe.americas.fill" : gccVerdictLevel.icon,
                    tint: gccVerdictLevel == .idle ? Color.accentColor : gccVerdictLevel.color,
                    size: 34
                )
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(Bi("苹果准入网关判定：", "Apple gspe1-ssl Verdict:"))
                            .font(.subheadline.weight(.medium))
                        Text(gccCountryCode)
                            .font(.subheadline.weight(.bold).monospaced())
                            .foregroundStyle(gccVerdictLevel.color)
                        if let ms = gccLatencyMs {
                            Text("(\(ms) ms)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(gccVerdictDetail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isProbing {
                    ProgressView()
                }
            }
            .padding(.vertical, 3)

            Button {
                Task { await runFullNetworkTriCheck() }
            } label: {
                Label(
                    isProbing
                        ? Bi("正在实测 5 路准入与分流出口…", "Probing 5 Split-Routing Lanes...")
                        : Bi("开始实测苹果准入国家码与分流连通性", "Run Live Apple Geo & PCC Split-Routing Check"),
                    systemImage: "bolt.shield.fill"
                )
                .fontWeight(.semibold)
            }
            .disabled(isProbing)
        } header: {
            Text(Bi("2. 苹果准入网关 (gspe1-ssl/pep/gcc)", "2. Apple Geo-Eligibility Verdict"))
        } footer: {
            Text(Bi(
                "直接向苹果准入接口读取当前网络被判定的两字母国家码（返回 US 代表美区准入分流已生效；返回 CN/HK 说明规则被 Apple_All 抢行或节点落错地区）。",
                "Queries https://gspe1-ssl.ls.apple.com/pep/gcc directly on device. Output 'US' confirms geo-eligibility routing is active; 'CN'/'HK' indicates rule shadowing."
            ))
        }

        Section(Bi("3. 分流出口与 PCC 握手状态", "3. Split-Routing & PCC Handshake Checks")) {
            ForEach(laneResults) { item in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: item.level.icon)
                        .foregroundStyle(item.level.color)
                        .padding(.top, 2)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(item.title)
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Text(item.badgeText)
                                .font(.caption.weight(.semibold).monospaced())
                                .foregroundStyle(item.level.color)
                        }
                        Text(item.subtitle)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.tertiary)
                        if !item.detailText.isEmpty {
                            Text(item.detailText)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - Offline Report Lens Sections

    @ViewBuilder
    private var reportLensSections: some View {
        Section {
            Button {
                showReportImporter = true
            } label: {
                Label(
                    Bi("导入 Apple_Intelligence_Report.json…", "Import Apple_Intelligence_Report.json..."),
                    systemImage: "doc.text.magnifyingglass"
                )
                .fontWeight(.semibold)
            }
        } header: {
            Text(Bi("纯离线报告解析（零上传）", "Offline Report Decoder"))
        } footer: {
            Text(Bi(
                "导出方式：进入系统「设置 → 隐私与安全性 → Apple 智能报告 → 导出数据」，存储到「文件」App 后在此导入，即可直观确认本机调用的是海外 Apple PCC 云端推理还是端侧模型。",
                "Export from iOS Settings → Privacy & Security → Apple Intelligence Report → Export Data, then import here to verify On-Device vs Apple Private Cloud Compute invocations offline."
            ))
        }

        if let rep = decodedReport {
            Section(rep.fileName) {
                HStack {
                    statTile(
                        title: Bi("总调用", "Total"),
                        count: rep.totalCount,
                        color: .primary
                    )
                    Divider()
                    statTile(
                        title: "Apple PCC",
                        count: rep.pccCount,
                        color: Color.accentColor
                    )
                    Divider()
                    statTile(
                        title: Bi("端侧本地", "On-Device"),
                        count: rep.onDeviceCount,
                        color: .green
                    )
                }
                .padding(.vertical, 4)
            }

            Section(Bi("调用流水明细（点击查看详情）", "Invocation Timeline (Tap to Inspect)")) {
                if rep.requests.isEmpty {
                    Text(Bi("该报告内暂无模型请求记录（请先使用一次书写工具或 Siri 问答后再导出）", "No model requests recorded in this report yet."))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(rep.requests) { req in
                        Button {
                            selectedRequest = req
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(req.useCase)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(req.isPCC ? "Apple PCC" : Bi("端侧", "On-Device"))
                                        .font(.caption2.weight(.semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background((req.isPCC ? Color.accentColor : Color.green).opacity(0.15), in: Capsule())
                                        .foregroundStyle(req.isPCC ? Color.accentColor : .green)
                                }
                                HStack(spacing: 6) {
                                    if !req.clientID.isEmpty {
                                        Text(req.clientID)
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    if let ts = req.timestamp {
                                        Text("· \(Self.shortDateFormatter.string(from: ts))")
                                            .font(.caption2)
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                if !req.responsePreview.isEmpty {
                                    Text(req.responsePreview)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                } else if !req.promptPreview.isEmpty {
                                    Text(req.promptPreview)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func baselineRow(title: String, value: String, level: ProbeLevel, footnote: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: level.icon)
                        .font(.caption)
                    Text(value)
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(level.color)
            }
            if let footnote, !footnote.isEmpty {
                Text(footnote)
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 1)
    }

    @ViewBuilder
    private func statTile(title: String, count: Int, color: Color) -> some View {
        VStack(spacing: 4) {
            Text("\(count)")
                .font(.title2.weight(.bold).monospacedDigit())
                .foregroundStyle(color)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Live Network Probe Logic

    private static func defaultLanePlaceholders() -> [EndpointProbeResult] {
        [
            EndpointProbeResult(
                id: "direct",
                title: Bi("国内直连基准 (防误开全局代理)", "Domestic Direct Baseline"),
                subtitle: "www.visa.cn/cdn-cgi/trace",
                badgeText: "—",
                detailText: Bi("期望：CN 国内直连（保障简体普通话 Siri 不报错）", "Expect: CN Direct (keeps Mandarin Siri healthy)"),
                level: .idle
            ),
            EndpointProbeResult(
                id: "chatgpt",
                title: Bi("Siri ChatGPT 实际出口落点", "Siri ChatGPT Actual Exit"),
                subtitle: "chatgpt.com/cdn-cgi/trace",
                badgeText: "—",
                detailText: Bi("期望：US 美国低延迟节点", "Expect: US exit node"),
                level: .idle
            ),
            EndpointProbeResult(
                id: "guzzoni",
                title: Bi("Siri 语音与来电筛选核心网关", "Siri & Call Screening Core"),
                subtitle: "guzzoni.apple.com",
                badgeText: "—",
                detailText: Bi("TLS 握手连通性探测", "TLS handshake reachability"),
                level: .idle
            ),
            EndpointProbeResult(
                id: "pcc-mask",
                title: Bi("PCC 匿名盲签名令牌网关", "PCC Blind Token Mask"),
                subtitle: "mask-api.icloud.com",
                badgeText: "—",
                detailText: Bi("防 Apple_All / icloud.com 抢行直连", "Must route via US proxy above Apple_All"),
                level: .idle
            ),
            EndpointProbeResult(
                id: "pcc-relay",
                title: Bi("Apple PCC 隐私云计算边缘中继", "Apple PCC OHTTP Relay"),
                subtitle: "apple-relay.cloudflare.com",
                badgeText: "—",
                detailText: Bi("需美区节点放行 UDP 443 / QUIC", "Requires UDP 443 / QUIC on US proxy"),
                level: .idle
            )
        ]
    }

    private func runFullNetworkTriCheck() async {
        isProbing = true
        gccVerdictLevel = .running
        gccCountryCode = "…"
        gccLatencyMs = nil
        gccVerdictDetail = Bi("正在向苹果准入服务器握手…", "Querying gspe1-ssl.ls.apple.com/pep/gcc...")
        for idx in laneResults.indices {
            laneResults[idx].level = .running
            laneResults[idx].badgeText = "…"
        }

        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6.0
        cfg.timeoutIntervalForResource = 7.0
        cfg.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let session = URLSession(configuration: cfg)

        async let gccTask = Self.probeAppleGCC(session: session)
        async let directTask = Self.probeCFTrace(
            session: session,
            urls: ["https://www.visa.cn/cdn-cgi/trace", "https://www.cloudflare-cn.com/cdn-cgi/trace"]
        )
        async let chatgptTask = Self.probeCFTrace(
            session: session,
            urls: ["https://chatgpt.com/cdn-cgi/trace"]
        )
        async let guzzoniTask = Self.probeTLSReachability(session: session, urlString: "https://guzzoni.apple.com")
        async let maskTask = Self.probeTLSReachability(session: session, urlString: "https://mask-api.icloud.com")
        async let relayTask = Self.probeTLSReachability(session: session, urlString: "https://apple-relay.cloudflare.com")

        let (gccOut, directOut, chatgptOut, guzzoniOut, maskOut, relayOut) = await (
            gccTask, directTask, chatgptTask, guzzoniTask, maskTask, relayTask
        )

        gccCountryCode = gccOut.code
        gccLatencyMs = gccOut.ms
        gccVerdictLevel = gccOut.level
        gccVerdictDetail = gccOut.detail

        updateLane(id: "direct") { row in
            if let d = directOut {
                row.badgeText = "\(d.loc) (\(d.ms) ms)"
                if d.loc == "CN" {
                    row.level = .pass
                    row.detailText = Bi("国内直连正常（机房 \(d.colo)，未误开全局代理）", "Healthy CN direct exit (\(d.colo), Global Proxy OFF)")
                } else {
                    row.level = .warn
                    row.detailText = Bi(
                        "国内流量跑到了 \(d.loc) (\(d.colo))！若使用大陆简体中文 Siri，开启全局代理会导致 Siri 报错。",
                        "Domestic baseline exited via \(d.loc) (\(d.colo))! Global Proxy breaks Mainland Mandarin Siri."
                    )
                }
            } else {
                row.badgeText = Bi("超时", "Timeout")
                row.level = .warn
                row.detailText = Bi("国内基准探测超时，请检查当前网络连接", "Domestic trace timed out")
            }
        }

        updateLane(id: "chatgpt") { row in
            if let c = chatgptOut {
                row.badgeText = "\(c.loc) · \(c.colo) (\(c.ms) ms)"
                if c.loc == "US" {
                    row.level = .pass
                    row.detailText = Bi("已精准分流至美国节点（机房 \(c.colo)）", "Routed cleanly to US (\(c.colo))")
                } else if ["CN", "HK", "MO", "RU", "BY", "IR", "KP"].contains(c.loc) {
                    row.level = .fail
                    row.detailText = Bi("落在受限地区 (\(c.loc))，Siri 调用 ChatGPT 会被拒，请指向美区节点", "Restricted exit (\(c.loc)); Siri ChatGPT will fail")
                } else {
                    row.level = .warn
                    row.detailText = Bi("当前出口为 \(c.loc) (\(c.colo))，建议与 Apple PCC 统一指向美区", "Connected via \(c.loc) (\(c.colo)); US recommended")
                }
            } else {
                row.badgeText = Bi("不可达", "Unreachable")
                row.level = .fail
                row.detailText = Bi("无法连接 chatgpt.com，请检查代理节点或分流规则", "Cannot reach chatgpt.com")
            }
        }

        applyTLSOutcome(id: "guzzoni", out: guzzoniOut, okHint: Bi("Siri 核心语音网关 TLS 握手正常", "Siri core TLS handshake OK"))
        applyTLSOutcome(id: "pcc-mask", out: maskOut, okHint: Bi("PCC 盲签名网关握手正常", "PCC mask-api TLS handshake OK"))
        applyTLSOutcome(id: "pcc-relay", out: relayOut, okHint: Bi("PCC Cloudflare 中继握手正常", "PCC OHTTP relay handshake OK"))

        session.invalidateAndCancel()
        isProbing = false
    }

    private func updateLane(id: String, mutate: (inout EndpointProbeResult) -> Void) {
        if let idx = laneResults.firstIndex(where: { $0.id == id }) {
            mutate(&laneResults[idx])
        }
    }

    private func applyTLSOutcome(id: String, out: (ok: Bool, ms: Int, errText: String?), okHint: String) {
        updateLane(id: id) { row in
            if out.ok {
                row.badgeText = "\(out.ms) ms"
                row.level = out.ms < 900 ? .pass : .warn
                row.detailText = okHint
            } else {
                row.badgeText = Bi("失败", "Failed")
                row.level = .fail
                row.detailText = out.errText ?? Bi("握手超时或被阻断", "Handshake timed out or blocked")
            }
        }
    }

    private static func probeAppleGCC(session: URLSession) async -> (code: String, ms: Int?, level: ProbeLevel, detail: String) {
        guard let url = URL(string: "https://gspe1-ssl.ls.apple.com/pep/gcc?_af=\(Int(Date().timeIntervalSince1970))") else {
            return ("ERR", nil, .fail, "")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        let t0 = CFAbsoluteTimeGetCurrent()
        do {
            let (data, _) = try await session.data(for: req)
            let ms = Int(((CFAbsoluteTimeGetCurrent() - t0) * 1000).rounded())
            let raw = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let code = raw.isEmpty ? "EMPTY" : String(raw.prefix(8))
            if code == "US" {
                return (
                    code,
                    ms,
                    .pass,
                    Bi("苹果准入网关已判定出口为美国 (US)，准入分流配置正常。", "Apple geo-eligibility sees US exit; routing order is healthy.")
                )
            } else if ["CN", "HK", "MO"].contains(code) {
                return (
                    code,
                    ms,
                    .fail,
                    Bi(
                        "被苹果判定为 \(code)！说明 gspe1-ssl.ls.apple.com 落入了 Apple_All 直连或香港节点，请把 AppleFlow 移至 Apple 兜底规则上方并指向美国节点。",
                        "Apple returned '\(code)'! gspe1-ssl is leaking to CN direct or HK; place AppleFlow above Apple_All and route to US."
                    )
                )
            } else {
                return (
                    code,
                    ms,
                    .warn,
                    Bi("当前被判定为 \(code)，建议将 gspe1-ssl.ls.apple.com 指向低延迟美国 (US) 节点。", "Apple returned '\(code)'; routing gspe1-ssl to US is recommended.")
                )
            }
        } catch let nsErr as NSError {
            let pinningCodes: Set<Int> = [
                NSURLErrorServerCertificateUntrusted,
                NSURLErrorServerCertificateHasBadDate,
                NSURLErrorServerCertificateHasUnknownRoot,
                NSURLErrorServerCertificateNotYetValid,
                NSURLErrorSecureConnectionFailed
            ]
            if nsErr.domain == NSURLErrorDomain && pinningCodes.contains(nsErr.code) {
                return (
                    "MITM",
                    nil,
                    .fail,
                    Bi(
                        "TLS 证书校验失败（\(nsErr.code)）：疑似开启了针对 gspe1-ssl.ls.apple.com 的旧版定位 MitM 解密模块，iOS 27.2+ 强证书固定下必须关闭该域名解密！",
                        "TLS certificate pinning failure (\(nsErr.code)): disable any MitM decryption module targeting gspe1-ssl.ls.apple.com."
                    )
                )
            }
            return (
                "ERR",
                nil,
                .fail,
                Bi("请求失败：\(nsErr.localizedDescription)", "Request failed: \(nsErr.localizedDescription)")
            )
        }
    }

    private static func probeCFTrace(session: URLSession, urls: [String]) async -> (loc: String, colo: String, ms: Int)? {
        for raw in urls {
            guard let url = URL(string: "\(raw)?_af=\(Int(Date().timeIntervalSince1970))") else { continue }
            let t0 = CFAbsoluteTimeGetCurrent()
            do {
                let (data, resp) = try await session.data(from: url)
                guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                      let text = String(data: data, encoding: .utf8) else { continue }
                var loc = ""
                var colo = ""
                for line in text.split(separator: "\n") {
                    if line.hasPrefix("loc=") {
                        loc = String(line.dropFirst(4)).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    } else if line.hasPrefix("colo=") {
                        colo = String(line.dropFirst(5)).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    }
                }
                if !loc.isEmpty {
                    let ms = Int(((CFAbsoluteTimeGetCurrent() - t0) * 1000).rounded())
                    return (loc, colo.isEmpty ? "—" : colo, ms)
                }
            } catch {
                continue
            }
        }
        return nil
    }

    private static func probeTLSReachability(session: URLSession, urlString: String) async -> (ok: Bool, ms: Int, errText: String?) {
        guard let url = URL(string: urlString) else { return (false, 0, nil) }
        var req = URLRequest(url: url)
        req.httpMethod = "HEAD"
        let t0 = CFAbsoluteTimeGetCurrent()
        do {
            _ = try await session.data(for: req)
            let ms = Int(((CFAbsoluteTimeGetCurrent() - t0) * 1000).rounded())
            return (true, ms, nil)
        } catch let nsErr as NSError {
            return (false, 0, nsErr.localizedDescription)
        }
    }

    // MARK: - Offline Apple_Intelligence_Report.json Decoder

    private static let shortDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "MM-dd HH:mm:ss"
        return df
    }()

    private static let fullDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return df
    }()

    private func importAndDecodeReport(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let summary = try Self.decodeAppleIntelligenceReport(data: data, fileName: url.lastPathComponent)
            decodedReport = summary
            Haptic.shared.notify(.success)
        } catch {
            Haptic.shared.notify(.error)
            Alertinator.shared.alert(
                title: Bi("解析 Apple 智能报告失败", "Failed to Parse Report"),
                body: error.localizedDescription
            )
        }
    }

    private static func decodeAppleIntelligenceReport(data: Data, fileName: String) throws -> DecodedAIReportSummary {
        let rawObj = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        var rawRequests: [[String: Any]] = []
        var topPCC: [[String: Any]] = []
        var assetCount = 0

        if let dict = rawObj as? [String: Any] {
            if let arr = dict["modelRequests"] as? [[String: Any]] { rawRequests.append(contentsOf: arr) }
            if let arr = dict["requests"] as? [[String: Any]] { rawRequests.append(contentsOf: arr) }
            if let arr = dict["events"] as? [[String: Any]] { rawRequests.append(contentsOf: arr) }
            if let arr = dict["privateCloudComputeRequests"] as? [[String: Any]] { topPCC.append(contentsOf: arr) }
            if let arr = dict["assets"] as? [[String: Any]] { assetCount = arr.count }
        } else if let arr = rawObj as? [[String: Any]] {
            rawRequests = arr
        } else {
            throw NSError(domain: "ErosionX.AIReport", code: 1, userInfo: [
                NSLocalizedDescriptionKey: Bi("所选文件不是有效的 Apple_Intelligence_Report.json 结构", "Invalid Apple_Intelligence_Report.json structure")
            ])
        }

        var pccIDs = Set<String>()
        for p in topPCC {
            for k in ["requestId", "modelRequestIdentifier", "parentRequestId", "identifier"] {
                if let s = (p[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                    pccIDs.insert(s)
                }
            }
        }

        var parsed: [DecodedAIReportRequest] = []
        var matchedTopPCCCount = 0

        for (idx, item) in rawRequests.enumerated() {
            let id = (item["identifier"] as? String)
                ?? (item["id"] as? String)
                ?? (item["requestId"] as? String)
                ?? "req-\(idx + 1)"
            let ts = parseAppleOrUnixTimestamp(item["timestamp"] ?? item["date"] ?? item["createdAt"] ?? item["startTime"])
            let useCase = (item["useCase"] as? String)
                ?? (item["useCaseIdentifier"] as? String)
                ?? (item["feature"] as? String)
                ?? "Apple Intelligence"
            let modelID = (item["modelIdentifier"] as? String) ?? (item["model"] as? String) ?? ""
            let clientID = (item["clientIdentifier"] as? String)
                ?? (item["bundleIdentifier"] as? String)
                ?? (item["sourceApp"] as? String)
                ?? ""
            let pipelineKind = (item["pipelineKind"] as? String) ?? ""

            let hasEmbeddedPCC = (item["privateCloudComputeRequests"] as? [Any])?.isEmpty == false
                || item["privateCloudComputeRequest"] != nil
                || item["attestationBundle"] != nil
            let targetRaw = ((item["executionTarget"] as? String) ?? (item["location"] as? String) ?? "").lowercased()
            let linkedToTopPCC = pccIDs.contains(id)
            if linkedToTopPCC { matchedTopPCCCount += 1 }
            let isPCC = hasEmbeddedPCC
                || linkedToTopPCC
                || targetRaw.contains("cloud")
                || targetRaw.contains("pcc")
                || modelID.lowercased().contains("server")
                || pipelineKind.lowercased().contains("cloud")

            let promptStr: String
            if let p = item["prompt"] as? String {
                promptStr = String(p.prefix(1200))
            } else if let inp = item["input"] as? String {
                promptStr = String(inp.prefix(1200))
            } else if let msgs = item["messages"] as? [[String: Any]] {
                promptStr = msgs.compactMap { m -> String? in
                    guard let c = m["content"] as? String else { return nil }
                    let r = (m["role"] as? String) ?? "msg"
                    return "[\(r)] \(c)"
                }.joined(separator: "\n").prefix(1200).description
            } else {
                promptStr = ""
            }

            let respStr = ((item["response"] as? String)
                ?? (item["output"] as? String)
                ?? (item["generatedText"] as? String)
                ?? "").prefix(1200).description

            parsed.append(DecodedAIReportRequest(
                id: "\(idx)-\(id)",
                timestamp: ts,
                useCase: useCase,
                isPCC: isPCC,
                modelID: modelID,
                clientID: clientID,
                pipelineKind: pipelineKind,
                promptPreview: promptStr,
                responsePreview: respStr
            ))
        }

        if matchedTopPCCCount == 0 && !topPCC.isEmpty {
            for (pIdx, p) in topPCC.enumerated() {
                let id = (p["requestId"] as? String) ?? (p["identifier"] as? String) ?? "pcc-\(pIdx + 1)"
                let ts = parseAppleOrUnixTimestamp(p["timestamp"] ?? p["date"] ?? p["startTime"])
                let pKind = (p["pipelineKind"] as? String) ?? ""
                let useCase = (p["useCase"] as? String) ?? (pKind.isEmpty ? "PrivateCloudCompute" : pKind)
                parsed.append(DecodedAIReportRequest(
                    id: "top-\(pIdx)-\(id)",
                    timestamp: ts,
                    useCase: useCase,
                    isPCC: true,
                    modelID: (p["modelIdentifier"] as? String) ?? "",
                    clientID: (p["clientIdentifier"] as? String) ?? "",
                    pipelineKind: pKind,
                    promptPreview: "",
                    responsePreview: ""
                ))
            }
        }

        parsed.sort { ($0.timestamp ?? .distantPast) > ($1.timestamp ?? .distantPast) }
        let pccCount = parsed.filter(\.isPCC).count
        return DecodedAIReportSummary(
            fileName: fileName,
            totalCount: parsed.count,
            pccCount: pccCount,
            onDeviceCount: max(0, parsed.count - pccCount),
            assetCount: assetCount,
            requests: parsed
        )
    }

    private static func parseAppleOrUnixTimestamp(_ raw: Any?) -> Date? {
        if let d = raw as? Double {
            if d > 1_500_000_000 { return Date(timeIntervalSince1970: d) }
            if d > 400_000_000 { return Date(timeIntervalSinceReferenceDate: d) }
            return nil
        }
        if let i = raw as? Int {
            return parseAppleOrUnixTimestamp(Double(i))
        }
        if let n = raw as? NSNumber {
            return parseAppleOrUnixTimestamp(n.doubleValue)
        }
        if let s = raw as? String {
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let dt = isoFrac.date(from: s) { return dt }
            let iso = ISO8601DateFormatter()
            if let dt = iso.date(from: s) { return dt }
        }
        return nil
    }
}
