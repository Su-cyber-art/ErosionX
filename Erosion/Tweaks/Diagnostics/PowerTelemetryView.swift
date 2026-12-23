// SPDX-License-Identifier: GPL-3.0-only
//
//  PowerTelemetryView.swift
//  ErosionX
//
//  Unified Dual-Engine Battery Lab & SoC Thermal Telemetry:
//  1. BattLab (huami1314/BattLab) 45-day CrashReporter Analytics-*.ips engine
//     (Swift Charts capacity & SoC trends, 15-bucket Ra internal resistance,
//      authenticity / replacement / demo-unit / UPO safety checkup, lifetime extremes);
//  2. ErosionX APFS clonefile() CurrentPowerlog.PLSQL live voltage/amperage/wattage & thermal throttling;
//  3. 4-Layer Region-Immune Physical Battery Calibration Engine (penetrating CH/A -> LL/A region spoofing).
//

import Charts
import SQLite3
import SwiftUI
import UniformTypeIdentifiers

nonisolated struct BatteryTelemetrySample: Identifiable, Codable, Sendable {
    let id: UUID
    let timestamp: Date
    let levelPercent: Double?
    let rawMaxCapacitymAh: Int?
    let nominalCapacitymAh: Int?
    let designCapacitymAh: Int?
    let cycleCount: Int?
    let voltagemV: Int?
    let amperagemA: Int?
    let temperatureCelsius: Double?
    let isCharging: Bool?

    var computedPowerWatts: Double? {
        guard let v = voltagemV, let a = amperagemA else { return nil }
        return (Double(v) * Double(a)) / 1_000_000.0
    }
}

nonisolated struct ThermalTelemetryEvent: Identifiable, Codable, Sendable {
    let id: UUID
    let timestamp: Date
    let levelCode: Int
    let summary: String
}

struct PowerTelemetryView: View {
    @AppStorage("ErosionX.battery.specMode.v1") private var specModeRaw: String = BatterySpecOverrideMode.auto.rawValue
    @AppStorage("ErosionX.battery.customMah.v1") private var customDesignMah: Int = 4823

    @State private var isLoading = false
    @State private var analyticsReport: BattLabAnalyticsReport?
    @State private var analyticsError: String?
    @State private var analyticsLogs: [String] = []

    @State private var powerlogAccessible = false
    @State private var powerlogStatus: String = ""
    @State private var latestPowerlog: BatteryTelemetrySample?
    @State private var recentPowerlogSamples: [BatteryTelemetrySample] = []
    @State private var thermalEvents: [ThermalTelemetryEvent] = []
    @State private var liveThermalState: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState

    @State private var showFileImporter = false
    @State private var showCustomMahAlert = false
    @State private var customMahInput = ""
    @State private var showAllRawFields = false
    @State private var showDiagLogs = false
    @State private var copiedRaw = false

    private static let powerlogDir = "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.powerlog/Library/BatteryLife"
    private static let powerlogDBPath = "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.powerlog/Library/BatteryLife/CurrentPowerlog.PLSQL"

    private var specMode: BatterySpecOverrideMode {
        BatterySpecOverrideMode(rawValue: specModeRaw) ?? .auto
    }

    private var calibration: BatteryCalibrationResult {
        BatteryCalibrationEngine.resolve(
            overrideMode: specMode,
            customDesignMah: customDesignMah,
            bmsDesignMah: latestPowerlog?.designCapacitymAh,
            analyticsDesignMah: analyticsReport?.analyticsDesignCapacity,
            lifetimePeakMah: analyticsReport?.lifetimePeakCapacityMah,
            nominalMah: analyticsReport?.nominalCapacity ?? latestPowerlog?.nominalCapacitymAh,
            systemHealthPercent: analyticsReport?.systemHealthPercent
        )
    }

    private var effectiveNominalMah: Int? {
        analyticsReport?.nominalCapacity ?? latestPowerlog?.nominalCapacitymAh
    }

    private var effectiveRawMaxMah: Int? {
        latestPowerlog?.rawMaxCapacitymAh ?? analyticsReport?.rawMaxCapacity
    }

    private var effectiveCycleCount: Int? {
        maxOpt(latestPowerlog?.cycleCount, analyticsReport?.cycleCount)
    }

    private var calibratedDesignHealthPercent: Double? {
        guard let nom = effectiveNominalMah, let des = calibration.resolvedDesignMah, des > 0 else { return nil }
        return (Double(nom) / Double(des)) * 100.0
    }

    private var peakRetentionPercent: Double? {
        if let r = analyticsReport {
            return r.peakRetentionPercent(calibratedDesign: calibration.resolvedDesignMah)
        }
        guard let nom = effectiveNominalMah, let des = calibration.resolvedDesignMah, des > 0 else { return nil }
        return min(100.0, (Double(nom) / Double(des)) * 100.0)
    }

    private let grid3 = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                if isLoading && analyticsReport == nil && latestPowerlog == nil {
                    cardSurface {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(Bi("正在读取电池分析日志与 Powerlog 硬件遥测…", "Reading battery analytics & Powerlog telemetry…"))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                        }
                    }
                }

                calibrationBannerCard

                if effectiveNominalMah != nil || effectiveCycleCount != nil {
                    coreMetricsBentoCard
                }

                if let err = analyticsError, analyticsReport == nil {
                    analyticsMissingCard(err)
                }

                if let r = analyticsReport {
                    authenticityCheckupCard(r)
                    capacityDetailCard(r)
                    trendsChartCard(r)
                    resistanceChartCard(r)
                    lifetimeExtremesCard(r)
                }

                livePowerlogAndThermalCard

                if let r = analyticsReport, !r.rawTelemetry.isEmpty {
                    rawTelemetryCard(r)
                }

                diagnosticsCard
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(Bi("电池实验室与温控", "Battery Lab & Thermals"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                specOverrideMenu
                Button {
                    Task { await refreshAll() }
                } label: {
                    if isLoading {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(isLoading)
            }
        }
        .refreshable {
            await refreshAll()
        }
        .task {
            if analyticsReport == nil && latestPowerlog == nil {
                await refreshAll()
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.data, .item],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                Task { await importAnalyticsFile(url) }
            }
        }
        .alert(Bi("自定义物理设计容量 (mAh)", "Custom Design Capacity (mAh)"), isPresented: $showCustomMahAlert) {
            TextField("4823", text: $customMahInput)
                .keyboardType(.numberPad)
            Button(Bi("保存", "Save")) {
                if let val = Int(customMahInput.trimmingCharacters(in: .whitespacesAndNewlines)), (1000...25000).contains(val) {
                    customDesignMah = val
                    specModeRaw = BatterySpecOverrideMode.custom.rawValue
                    Haptic.shared.play(.soft)
                }
            }
            Button(Bi("取消", "Cancel"), role: .cancel) {}
        } message: {
            Text(Bi("请输入当前物理电芯的标称设计容量（单位 mAh，例如 4823）。", "Enter the rated physical cell design capacity in mAh."))
        }
    }

    // MARK: - Top-Right Spec Calibration & Actions Menu

    private var specOverrideMenu: some View {
        Menu {
            Section(Bi("物理电芯设计容量基准", "Design Capacity Baseline")) {
                Button {
                    specModeRaw = BatterySpecOverrideMode.auto.rawValue
                    Haptic.shared.play(.soft)
                } label: {
                    Label(
                        Bi("自动物理真值校准（推荐）", "Auto Physical Calibration"),
                        systemImage: specMode == .auto ? "checkmark" : "sparkles"
                    )
                }

                if let simMah = calibration.simTraySpecMah,
                   let esimMah = calibration.eSimOnlySpecMah,
                   calibration.hasRegionalSplit {
                    Button {
                        specModeRaw = BatterySpecOverrideMode.physicalSIM.rawValue
                        Haptic.shared.play(.soft)
                    } label: {
                        Label(
                            Bi("有卡槽版规格 (\(simMah) mAh · 国行/国际)", "Physical SIM (\(simMah) mAh)"),
                            systemImage: specMode == .physicalSIM ? "checkmark" : "simcard"
                        )
                    }
                    Button {
                        specModeRaw = BatterySpecOverrideMode.eSIMOnly.rawValue
                        Haptic.shared.play(.soft)
                    } label: {
                        Label(
                            Bi("纯 eSIM 版规格 (\(esimMah) mAh · 美版等)", "eSIM-Only (\(esimMah) mAh)"),
                            systemImage: specMode == .eSIMOnly ? "checkmark" : "esim"
                        )
                    }
                }

                Button {
                    customMahInput = "\(calibration.resolvedDesignMah ?? customDesignMah)"
                    showCustomMahAlert = true
                } label: {
                    Label(
                        specMode == .custom
                            ? Bi("自定义容量 (\(customDesignMah) mAh)", "Custom (\(customDesignMah) mAh)")
                            : Bi("手动输入设计容量…", "Custom Design mAh…"),
                        systemImage: specMode == .custom ? "checkmark" : "pencil"
                    )
                }
            }

            Divider()

            Button {
                showFileImporter = true
            } label: {
                Label(Bi("手动导入 Analytics-*.ips 日志…", "Import Analytics-*.ips File…"), systemImage: "square.and.arrow.down")
            }

            if analyticsReport != nil || latestPowerlog != nil {
                Button {
                    exportJSONReport()
                } label: {
                    Label(Bi("导出完整电池遥测 JSON", "Export Telemetry JSON"), systemImage: "square.and.arrow.up")
                }
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
        }
    }

    // MARK: - 1. Region-Immune Calibration Notice Card

    @ViewBuilder
    private var calibrationBannerCard: some View {
        let cal = calibration
        if let notice = cal.calibrationNotice {
            cardSurface {
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: cal.isRegionModified ? "checkmark.shield.fill" : "cpu.fill")
                        .font(.title3)
                        .foregroundStyle(cal.isRegionModified ? .green : .blue)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(cal.isRegionModified
                                 ? Bi("防改区物理电芯容量校准已生效", "Region-Spoof Battery Calibration Active")
                                 : Bi("跨地区双规格电芯自动匹配", "Dual-Variant Regional Cell Matched"))
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            if let mah = cal.resolvedDesignMah {
                                Text("\(mah) mAh")
                                    .font(.caption.weight(.bold).monospacedDigit())
                                    .foregroundStyle(.blue)
                            }
                        }
                        Text(notice)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        } else if specMode != .auto, let mah = cal.resolvedDesignMah {
            cardSurface {
                HStack(spacing: 10) {
                    Image(systemName: "slider.horizontal.below.rectangle")
                        .foregroundStyle(.orange)
                    Text(Bi("当前使用手动基准：\(cal.resolvedVariantLabel)（\(mah) mAh）", "Active manual baseline: \(cal.resolvedVariantLabel) (\(mah) mAh)"))
                        .font(.caption.weight(.medium))
                    Spacer()
                    Button(Bi("切回自动", "Auto")) {
                        specModeRaw = BatterySpecOverrideMode.auto.rawValue
                    }
                    .font(.caption.weight(.semibold))
                }
            }
        }
    }

    // MARK: - 2. Core 6-Tile Bento Summary

    private var coreMetricsBentoCard: some View {
        let retention = peakRetentionPercent
        let designHealth = calibratedDesignHealthPercent
        let ra = analyticsReport?.weightedRa
        let cal = calibration

        return cardSurface {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle(
                    icon: "battery.100percent.bolt",
                    tint: .green,
                    title: Bi("核心电芯体检", "Core Cell Health"),
                    trailing: cal.marketingName ?? cal.kernelProductType
                )

                LazyVGrid(columns: grid3, spacing: 10) {
                    metricTile(
                        value: retention.map { String(format: "%.1f", $0) } ?? "--",
                        unit: "%",
                        label: Bi("真实峰值保持", "Peak Retention"),
                        note: Bi("相对自身最高满充", "vs Own MaxFCC"),
                        accent: healthColor(retention)
                    )
                    metricTile(
                        value: designHealth.map { String(format: "%.1f", $0) } ?? "--",
                        unit: "%",
                        label: Bi("原厂基准健康", "Factory Health"),
                        note: Bi("防改区校准不封顶", "Uncapped vs Spec"),
                        accent: healthColor(designHealth)
                    )
                    metricTile(
                        value: effectiveCycleCount.map(String.init) ?? "--",
                        unit: Bi("次", "cyc"),
                        label: Bi("循环次数", "Cycle Count"),
                        note: Bi("完整充放累计", "Full Cycles"),
                        accent: .primary
                    )
                    metricTile(
                        value: ra.map(String.init) ?? "--",
                        unit: "mΩ",
                        label: Bi("电芯内阻", "Cell Ra"),
                        note: raVerdict(ra),
                        accent: raColor(ra)
                    )
                    metricTile(
                        value: effectiveNominalMah.map(String.init) ?? "--",
                        unit: "mAh",
                        label: Bi("当前实测满充", "Current NCC"),
                        note: effectiveRawMaxMah.map { "Raw \($0)" } ?? "NominalCharge",
                        accent: .primary
                    )
                    metricTile(
                        value: cal.resolvedDesignMah.map(String.init) ?? "--",
                        unit: "mAh",
                        label: Bi("物理设计容量", "Design Spec"),
                        note: cal.resolvedVariantLabel,
                        accent: .secondary
                    )
                }
            }
        }
    }

    // MARK: - 3. Missing Analytics Helper Card

    private func analyticsMissingCard(_ err: String) -> some View {
        cardSurface {
            VStack(alignment: .leading, spacing: 10) {
                Label(Bi("暂未读取到 Analytics 历史日志", "Analytics Logs Not Available Yet"), systemImage: "doc.badge.clock")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button(Bi("重新扫描", "Rescan")) {
                        Task { await refreshAll() }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button(Bi("手动导入 .ips 日志", "Import .ips File")) {
                        showFileImporter = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
        }
    }

    // MARK: - 4. Authenticity & Safety Checkup Card (BattLab Verification)

    private func authenticityCheckupCard(_ r: BattLabAnalyticsReport) -> some View {
        let serialOK = (r.batterySerialChanged == nil || r.batterySerialChanged == 0)
        let upoOK = (r.lifetimeUPOCount == nil || r.lifetimeUPOCount == 0)
        let kioskOK = (r.kioskHighSocDays == nil || r.kioskHighSocDays == 0)
        let safetyOK = (r.safetyEventTotal == 0)

        return cardSurface {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle(
                    icon: "checkmark.seal.fill",
                    tint: (serialOK && upoOK && kioskOK && safetyOK) ? .green : .orange,
                    title: Bi("原装验机与安全审计", "Authenticity & Safety Audit"),
                    trailing: r.daysCount > 1 ? Bi("覆盖 \(r.daysCount) 天日志", "\(r.daysCount)d history") : r.sourceName
                )

                VStack(spacing: 0) {
                    detailRow(
                        Bi("电芯原装序列号校验", "Battery Serial Integrity"),
                        r.batterySerialChanged == nil
                            ? Bi("未记录", "N/A")
                            : (serialOK ? Bi("原装未更换 (0)", "Original (0)") : Bi("序列号已变更 (\(r.batterySerialChanged!))", "Replaced (\(r.batterySerialChanged!))")),
                        accent: serialOK ? .green : .orange
                    )
                    detailRow(
                        Bi("历史意外关机降频 (UPO)", "Unexpected Shutdowns (UPO)"),
                        r.lifetimeUPOCount.map { $0 == 0 ? Bi("0 次（峰值性能正常）", "0 (Peak Performance)") : Bi("\($0) 次", "\($0) event(s)") } ?? "--",
                        accent: upoOK ? .green : .orange
                    )
                    detailRow(
                        Bi("商场展示机高电驻留", "Retail Demo Kiosk Days"),
                        r.kioskHighSocDays.map { $0 == 0 ? Bi("0 天（非展示机）", "0 days (Retail Normal)") : Bi("\($0) 天", "\($0) days") } ?? "--",
                        accent: kioskOK ? .primary : .orange
                    )
                    detailRow(
                        Bi("电芯安全事件计数", "Cell Safety Events"),
                        r.safetyEventCount > 0
                            ? (safetyOK ? Bi("0 次异常（已检 \(r.safetyEventCount) 项）", "0 events (\(r.safetyEventCount) checks)") : Bi("\(r.safetyEventTotal) 次告警", "\(r.safetyEventTotal) alert(s)"))
                            : "--",
                        accent: safetyOK ? .green : .red,
                        last: true
                    )
                }
            }
        }
    }

    // MARK: - 5. Detailed Capacity Breakdown Card

    private func capacityDetailCard(_ r: BattLabAnalyticsReport) -> some View {
        cardSurface {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle(icon: "battery.100percent", tint: .blue, title: Bi("容量与化学标定明细", "Capacity & Qmax Details"))

                VStack(spacing: 0) {
                    detailRow(
                        Bi("iOS 设置内显示健康度", "iOS Settings Display Health"),
                        r.systemHealthPercent.map { String(format: "%.0f%%", $0) } ?? "--",
                        note: Bi("系统 powerd 平滑且封顶 100%", "Smoothed & capped at 100% by iOS")
                    )
                    detailRow(
                        Bi("当前标称满充容量 (NCC)", "Nominal Charge Capacity"),
                        r.nominalCapacity.map { "\($0) mAh" } ?? "--"
                    )
                    detailRow(
                        Bi("原始物理最大容量 (RawMax)", "AppleRawMaxCapacity"),
                        (r.rawMaxCapacity ?? latestPowerlog?.rawMaxCapacitymAh).map { "\($0) mAh" } ?? "--"
                    )
                    detailRow(
                        Bi("历史满充极值区间 (FCC)", "Historical FCC Range"),
                        rangeText(r.minFCC, r.maxFCC, unit: "mAh")
                    )
                    detailRow(
                        Bi("电芯化学总容量 (Qmax)", "Chemical Qmax (Cell 0)"),
                        r.qmaxCell0.map { "\($0) mAh" } ?? "--",
                        note: (r.minQmax != nil && r.maxQmax != nil) ? Bi("历史区间 \(r.minQmax!) – \(r.maxQmax!) mAh", "Range \(r.minQmax!) – \(r.maxQmax!) mAh") : nil
                    )
                    detailRow(
                        Bi("上次 Qmax 深度校准", "Last Qmax Calibration"),
                        r.cycleCountLastQmax.map { Bi("第 \($0) 次循环", "Cycle \($0)") } ?? "--",
                        note: r.chemID.map { String(format: "ChemID 0x%08X", $0) },
                        last: true
                    )
                }
            }
        }
    }

    // MARK: - 6. Swift Charts Historical Trends (45-Day NCC & Daily SoC)

    @ViewBuilder
    private func trendsChartCard(_ r: BattLabAnalyticsReport) -> some View {
        let capSamples = r.samples.filter { $0.nominalMah != nil }
        let socSamples = r.samples.filter { $0.dailyMinSoc != nil && $0.dailyMaxSoc != nil }

        cardSurface {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle(icon: "chart.xyaxis.line", tint: .indigo, title: Bi("历史衰减与充放电趋势", "Historical Capacity & SoC Trends"))

                if capSamples.count >= 2 {
                    Text(Bi("实测满充容量曲线 (mAh)", "Nominal Full-Charge Capacity (mAh)"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                    Chart(capSamples) { s in
                        LineMark(
                            x: .value(Bi("日期", "Date"), s.date),
                            y: .value("mAh", s.nominalMah ?? 0)
                        )
                        .foregroundStyle(.blue)
                        .interpolationMethod(.monotone)

                        PointMark(
                            x: .value(Bi("日期", "Date"), s.date),
                            y: .value("mAh", s.nominalMah ?? 0)
                        )
                        .foregroundStyle(.blue)
                        .symbolSize(26)
                    }
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 150)
                }

                if socSamples.count >= 2 {
                    Text(Bi("每日电量使用区间 (%)", "Daily Charge / Discharge SoC Range (%)"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)

                    Chart(socSamples) { s in
                        BarMark(
                            x: .value(Bi("日期", "Date"), s.date, unit: .day),
                            yStart: .value(Bi("最低", "Min"), s.dailyMinSoc ?? 0),
                            yEnd: .value(Bi("最高", "Max"), s.dailyMaxSoc ?? 100),
                            width: .fixed(10)
                        )
                        .foregroundStyle(.teal.gradient)
                        .cornerRadius(3)
                    }
                    .chartYScale(domain: 0...100)
                    .frame(height: 130)

                    Text(Bi("每根柱条代表当日最低剩余电量至最高充入电量，日常保持在 20%–80% 有助于减缓电芯正负极应力老化。", "Bars show daily min-to-max battery %; staying within 20%–80% reduces lithium cell aging."))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if capSamples.count < 2 && socSamples.count < 2 {
                    Text(Bi("当前仅解析到 1 天日志，趋势曲线需至少积累 2 天的系统分析记录后自动绘制。", "Only 1 day of Analytics found so far; trend charts appear automatically once 2+ days accumulate."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - 7. Swift Charts Cell Internal Resistance (Ra Table R1-R13)

    @ViewBuilder
    private func resistanceChartCard(_ r: BattLabAnalyticsReport) -> some View {
        let charted = r.raTable.filter { $0.id <= 13 }
        if !charted.isEmpty {
            cardSurface {
                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle(
                        icon: "chart.bar.xaxis",
                        tint: .orange,
                        title: Bi("电芯内阻分布 (Ra Table)", "Internal Resistance (Ra Table)"),
                        trailing: r.weightedRa.map { Bi("加权 \($0) mΩ", "Weighted \($0) mΩ") }
                    )

                    Chart(charted) { p in
                        BarMark(
                            x: .value(Bi("档位", "Grid"), "R\(p.id)"),
                            y: .value("mΩ", p.resistanceMOhm),
                            width: .fixed(13)
                        )
                        .foregroundStyle(.orange.gradient)
                        .cornerRadius(3)
                    }
                    .frame(height: 140)

                    Text(Bi("R1–R13 对应高电量到低电量各放电区间的极化内阻（mΩ），数值越低代表大电流供电越稳、越不易发热掉帧（R14/R15 为空电截止区，默认略过）。", "R1–R13 show cell impedance (mΩ) across state-of-charge buckets; lower values mean healthier peak power delivery."))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - 8. Live Chip Thermal State & CurrentPowerlog.PLSQL Instant Power

    private var livePowerlogAndThermalCard: some View {
        cardSurface {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle(
                    icon: "thermometer.medium",
                    tint: thermalStateColor(liveThermalState),
                    title: Bi("实时芯片温控与瞬时功耗", "Live SoC Thermal & Powerlog"),
                    trailing: powerlogAccessible ? Bi("Powerlog 已连接", "Powerlog Ready") : nil
                )

                VStack(spacing: 0) {
                    detailRow(
                        Bi("当前芯片实时热状态", "Live SoC Thermal State"),
                        thermalStateLabel(liveThermalState),
                        accent: thermalStateColor(liveThermalState),
                        last: latestPowerlog == nil && thermalEvents.isEmpty
                    )

                    if let p = latestPowerlog {
                        if let watts = p.computedPowerWatts {
                            detailRow(
                                Bi("整机瞬时充放电功率", "Instant Charge / Discharge Power"),
                                String(format: "%@%.2f W", watts >= 0 ? "+" : "-", abs(watts)),
                                note: p.timestamp.formatted(date: .omitted, time: .standard),
                                accent: watts >= 0 ? .green : .blue
                            )
                        }
                        if let v = p.voltagemV, let a = p.amperagemA {
                            detailRow(
                                Bi("实时电压与电流", "Live Pack Voltage & Current"),
                                String(format: "%.2f V (%d mV) · %d mA", Double(v) / 1000.0, v, a)
                            )
                        }
                        if let t = p.temperatureCelsius {
                            detailRow(
                                Bi("电芯传感器实时温度", "Live Cell Temperature"),
                                String(format: "%.1f ℃", t),
                                accent: t >= 40 ? .red : (t >= 36 ? .orange : .primary),
                                last: thermalEvents.isEmpty
                            )
                        }
                    }
                }

                if !thermalEvents.isEmpty {
                    Divider()
                    Text(Bi("近期芯片温控介入记录", "Recent SoC Thermal Throttling Events"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(thermalEvents.prefix(5)) { ev in
                        HStack {
                            Text(ev.summary)
                                .font(.caption)
                            Spacer()
                            Text("\(ev.timestamp.formatted(date: .abbreviated, time: .shortened)) · L\(ev.levelCode)")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                } else if !powerlogAccessible && !powerlogStatus.isEmpty {
                    Text(powerlogStatus)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - 9. Lifetime Extremes Card

    private func lifetimeExtremesCard(_ r: BattLabAnalyticsReport) -> some View {
        cardSurface {
            VStack(alignment: .leading, spacing: 12) {
                sectionTitle(icon: "gauge.with.dots.needle.67percent", tint: .pink, title: Bi("电量计一生累计极值", "Lifetime BMS Extremes"))

                VStack(spacing: 0) {
                    detailRow(
                        Bi("历史极限电压区间", "Lifetime Pack Voltage Range"),
                        rangeText(r.minPackVoltageMV, r.maxPackVoltageMV, unit: "mV")
                    )
                    detailRow(
                        Bi("历史峰值充电电流", "Peak Charge Current"),
                        r.maxChargeCurrentMA.map { "\($0) mA" } ?? "--",
                        note: r.peakChargePowerW.map { String(format: Bi("峰值约 %.1f W", "~%.1f W peak"), $0) }
                    )
                    detailRow(
                        Bi("历史峰值放电电流", "Peak Discharge Current"),
                        r.maxDischargeCurrentMA.map { "\($0) mA" } ?? "--",
                        note: r.peakDischargePowerW.map { String(format: Bi("峰值约 %.1f W", "~%.1f W peak"), $0) }
                    )
                    detailRow(
                        Bi("历史极限温度区间", "Lifetime Temperature Range"),
                        (r.minTempC != nil && r.maxTempC != nil) ? String(format: "%.1f – %.1f ℃", r.minTempC!, r.maxTempC!) : "--",
                        note: r.avgTempC.map { String(format: Bi("历史均温 %.1f ℃", "Avg %.1f ℃"), $0) }
                    )
                    detailRow(
                        Bi("累计通电运行时长", "Total Operating Time"),
                        r.totalOperatingHours.map { Bi("\($0) 小时", "\($0) hrs") } ?? "--"
                    )
                    detailRow(
                        Bi("电芯出厂周次代码 (WeekMfd)", "Manufacturing Week Code"),
                        r.weekMfd.map(String.init) ?? "--",
                        last: true
                    )
                }
            }
        }
    }

    // MARK: - 10. All Raw Telemetry Fields & Diagnostics

    private func rawTelemetryCard(_ r: BattLabAnalyticsReport) -> some View {
        cardSurface {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(Bi("全部底层电池遥测字段（\(r.rawTelemetry.count) 项）", "All Raw BMS Telemetry Fields (\(r.rawTelemetry.count))"))
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Button {
                        let text = r.rawTelemetry.map { "\($0.key) = \($0.value)" }.joined(separator: "\n")
                        UIPasteboard.general.string = text
                        copiedRaw = true
                        Haptic.shared.play(.soft)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copiedRaw = false }
                    } label: {
                        Label(
                            copiedRaw ? Bi("已复制", "Copied") : Bi("一键复制", "Copy All"),
                            systemImage: copiedRaw ? "checkmark" : "doc.on.doc"
                        )
                        .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                }

                DisclosureGroup(
                    showAllRawFields ? Bi("收起原始字段", "Hide Raw Fields") : Bi("展开查看全部原始键值对", "Expand Raw Key-Values"),
                    isExpanded: $showAllRawFields
                ) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(r.rawTelemetry) { item in
                            HStack(alignment: .firstTextBaseline) {
                                Text(item.key)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 8)
                                Text(item.value)
                                    .font(.caption.bold().monospacedDigit())
                            }
                            Divider()
                        }
                    }
                    .padding(.top, 8)
                }
                .font(.footnote)
            }
        }
    }

    private var diagnosticsCard: some View {
        cardSurface {
            DisclosureGroup(Bi("读取流水诊断（100% 纯只读 · 零系统写入）", "Read-Only Telemetry Diagnostics"), isExpanded: $showDiagLogs) {
                VStack(alignment: .leading, spacing: 6) {
                    let combined = (analyticsLogs + (powerlogStatus.isEmpty ? [] : ["powerlog: \(powerlogStatus)"])).joined(separator: "\n")
                    Text(combined.isEmpty ? Bi("暂无诊断输出", "No diagnostics yet.") : combined)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 6)
                }
            }
            .font(.footnote.weight(.medium))
        }
    }

    // MARK: - Reusable Native Building Blocks

    private func cardSurface<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
    }

    private func sectionTitle(icon: String, tint: Color, title: String, trailing: String? = nil) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(title)
                .font(.subheadline.weight(.semibold))
            Spacer(minLength: 4)
            if let trailing, !trailing.isEmpty {
                Text(trailing)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func metricTile(value: String, unit: String, label: String, note: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(.title3, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
                Text(unit)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(label)
                .font(.caption.weight(.medium))
                .lineLimit(1)
            Text(note)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 70, alignment: .leading)
        .padding(10)
        .background(
            Color(.tertiarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    private func detailRow(_ label: String, _ value: String, note: String? = nil, accent: Color = .primary, last: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(.subheadline)
                    if let note, !note.isEmpty {
                        Text(note)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 10)
                Text(value)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(accent)
            }
            .padding(.vertical, 8)
            if !last { Divider() }
        }
    }

    // MARK: - Formatting & Grading Helpers

    private func maxOpt(_ a: Int?, _ b: Int?) -> Int? {
        switch (a, b) {
        case let (x?, y?): return max(x, y)
        case let (x?, nil): return x
        case let (nil, y?): return y
        case (nil, nil): return nil
        }
    }

    private func rangeText(_ lo: Int?, _ hi: Int?, unit: String) -> String {
        guard let lo, let hi else { return "--" }
        return "\(lo) – \(hi) \(unit)"
    }

    private func healthColor(_ pct: Double?) -> Color {
        guard let p = pct else { return .primary }
        if p >= 90 { return .green }
        if p >= 80 { return .orange }
        return .red
    }

    private func raColor(_ ra: Int?) -> Color {
        guard let v = ra else { return .primary }
        if v <= 55 { return .green }
        if v <= 90 { return .orange }
        return .red
    }

    private func raVerdict(_ ra: Int?) -> String {
        guard let v = ra else { return "—" }
        if v <= 55 { return Bi("极佳（低阻）", "Excellent") }
        if v <= 90 { return Bi("良好", "Good") }
        if v <= 125 { return Bi("一般", "Fair") }
        return Bi("内阻偏高", "Aged")
    }

    private func thermalStateLabel(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return Bi("正常（无降频）", "Nominal")
        case .fair: return Bi("温热（轻度温控）", "Fair")
        case .serious: return Bi("发热降频（锁帧/限功率）", "Serious")
        case .critical: return Bi("严重过热（强制限频降亮）", "Critical")
        @unknown default: return Bi("未知", "Unknown")
        }
    }

    private func thermalStateColor(_ state: ProcessInfo.ThermalState) -> Color {
        switch state {
        case .nominal: return .green
        case .fair: return .yellow
        case .serious: return .orange
        case .critical: return .red
        @unknown default: return .secondary
        }
    }

    // MARK: - Data Loading (BattLab Analytics + Powerlog Snapshot)

    private func refreshAll() async {
        guard !isLoading else { return }
        isLoading = true
        liveThermalState = ProcessInfo.processInfo.thermalState

        async let analyticsOutcome = Task.detached(priority: .userInitiated) {
            BattLabAnalyticsReader.loadFromSystem()
        }.value

        async let powerlogOutcome = Task.detached(priority: .userInitiated) {
            Self.loadPowerlogSnapshot()
        }.value

        let (aRes, pRes) = await (analyticsOutcome, powerlogOutcome)
        analyticsReport = aRes.report
        analyticsError = aRes.error
        analyticsLogs = aRes.logs

        powerlogAccessible = pRes.accessible
        powerlogStatus = pRes.status
        recentPowerlogSamples = pRes.samples
        latestPowerlog = pRes.samples.first
        thermalEvents = pRes.thermals
        isLoading = false
    }

    private func importAnalyticsFile(_ url: URL) async {
        guard !isLoading else { return }
        isLoading = true
        let aRes = await Task.detached(priority: .userInitiated) {
            BattLabAnalyticsReader.loadFromImportedFile(url)
        }.value
        if let rep = aRes.report {
            analyticsReport = rep
            analyticsError = nil
        } else {
            analyticsError = aRes.error
        }
        analyticsLogs = aRes.logs
        isLoading = false
    }

    nonisolated private static func loadPowerlogSnapshot() -> (accessible: Bool, status: String, samples: [BatteryTelemetrySample], thermals: [ThermalTelemetryEvent]) {
        let wasActive = wq.hasActiveAccess(path: powerlogDir)
        let grant = wq.grantAccess(path: powerlogDir, requireWrite: false)
        defer {
            if !wasActive {
                wq.releaseAccess(path: powerlogDir)
            }
        }

        guard grant.0 && FileManager.default.isReadableFile(atPath: powerlogDBPath) else {
            return (
                false,
                Bi("当前固件未放行实时 Powerlog 扩展令牌（已由上方 Analytics 历史遥测引擎接管核心电芯指标）。", "Live Powerlog SQLite token restricted on this build; using Analytics telemetry engine."),
                [],
                []
            )
        }

        do {
            let parsed = try SQLiteSnapshotHelper.withClonedDatabase(at: powerlogDBPath) { db in
                (queryBatterySamples(db: db), queryThermalEvents(db: db))
            }
            return (
                true,
                Bi("已通过 APFS clonefile 只读解析 \(parsed.0.count) 条实时采样与 \(parsed.1.count) 条温控事件", "Parsed \(parsed.0.count) live Powerlog samples"),
                parsed.0,
                parsed.1
            )
        } catch {
            return (false, error.localizedDescription, [], [])
        }
    }

    nonisolated private static func queryBatterySamples(db: OpaquePointer) -> [BatteryTelemetrySample] {
        let tables = SQLiteSnapshotHelper.allTables(in: db)
        let candidates = [
            "PLBatteryAgent_EventBackward_Battery",
            "PLBatteryAgent_EventForward_Battery",
            "PLBatteryAgent_EventBackward_BatteryUI",
        ]
        guard let tableName = candidates.first(where: { tables.contains($0) })
                ?? tables.first(where: { $0.contains("PLBatteryAgent") && $0.hasSuffix("_Battery") }) else {
            return []
        }

        let cols = SQLiteSnapshotHelper.columnNames(in: tableName, db: db)
        guard cols.contains("timestamp") else { return [] }

        func pick(_ names: [String]) -> String {
            for n in names where cols.contains(n) {
                return "\"\(n)\""
            }
            return "NULL"
        }

        let sql = """
        SELECT timestamp,
               \(pick(["Level", "CurrentCapacity"])),
               \(pick(["AppleRawMaxCapacity", "RawMaxCapacity", "MaxCapacity"])),
               \(pick(["NominalChargeCapacity", "MaxCapacity"])),
               \(pick(["DesignCapacity"])),
               \(pick(["CycleCount"])),
               \(pick(["Voltage"])),
               \(pick(["InstantAmperage", "Amperage"])),
               \(pick(["Temperature"])),
               \(pick(["IsCharging"]))
        FROM "\(tableName)"
        ORDER BY timestamp DESC
        LIMIT 25;
        """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let validStmt = stmt else {
            return []
        }
        defer { sqlite3_finalize(validStmt) }

        var samples: [BatteryTelemetrySample] = []
        while sqlite3_step(validStmt) == SQLITE_ROW {
            guard let ts = SQLiteSnapshotHelper.doubleCol(validStmt, 0) else { continue }
            let rawTemp = SQLiteSnapshotHelper.doubleCol(validStmt, 8)
            let normalizedTemp: Double? = rawTemp.map { abs($0) > 120.0 ? ($0 / 100.0) : $0 }
            let chargingInt = SQLiteSnapshotHelper.intCol(validStmt, 9)

            samples.append(
                BatteryTelemetrySample(
                    id: UUID(),
                    timestamp: Date(timeIntervalSince1970: ts),
                    levelPercent: SQLiteSnapshotHelper.doubleCol(validStmt, 1),
                    rawMaxCapacitymAh: SQLiteSnapshotHelper.intCol(validStmt, 2),
                    nominalCapacitymAh: SQLiteSnapshotHelper.intCol(validStmt, 3),
                    designCapacitymAh: SQLiteSnapshotHelper.intCol(validStmt, 4),
                    cycleCount: SQLiteSnapshotHelper.intCol(validStmt, 5),
                    voltagemV: SQLiteSnapshotHelper.intCol(validStmt, 6),
                    amperagemA: SQLiteSnapshotHelper.intCol(validStmt, 7),
                    temperatureCelsius: normalizedTemp,
                    isCharging: chargingInt.map { $0 != 0 }
                )
            )
        }
        return samples
    }

    nonisolated private static func queryThermalEvents(db: OpaquePointer) -> [ThermalTelemetryEvent] {
        let tables = SQLiteSnapshotHelper.allTables(in: db)
        let candidates = [
            "PLThermalAgent_EventPoint_ThermalStatus",
            "PLXPCAgent_EventPoint_ThermalLevel",
            "PLThermalMonitorAgent_EventPoint_ThermalLevel",
        ]
        guard let tableName = candidates.first(where: { tables.contains($0) })
                ?? tables.first(where: { $0.localizedCaseInsensitiveContains("Thermal") && $0.contains("Event") }) else {
            return []
        }

        let cols = SQLiteSnapshotHelper.columnNames(in: tableName, db: db)
        guard cols.contains("timestamp") else { return [] }
        let levelCol = ["ThermalLevel", "thermalLevel", "Level", "State"].first(where: { cols.contains($0) })
        guard let levelCol else { return [] }

        let sql = "SELECT timestamp, \"\(levelCol)\" FROM \"\(tableName)\" ORDER BY timestamp DESC LIMIT 20;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let validStmt = stmt else {
            return []
        }
        defer { sqlite3_finalize(validStmt) }

        var out: [ThermalTelemetryEvent] = []
        while sqlite3_step(validStmt) == SQLITE_ROW {
            guard let ts = SQLiteSnapshotHelper.doubleCol(validStmt, 0),
                  let lvl = SQLiteSnapshotHelper.intCol(validStmt, 1) else { continue }
            let desc: String
            switch lvl {
            case ..<1: desc = Bi("散热恢复正常 (Nominal)", "Returned to Nominal")
            case 1...10: desc = Bi("轻度温控介入 (Fair)", "Light Thermal Control")
            case 11...20: desc = Bi("中度降频限帧 (Serious)", "Moderate Throttling")
            case 21...30: desc = Bi("重度性能限制与降亮 (Heavy)", "Heavy Throttling")
            default: desc = Bi("过热保护阈值触发 (Critical)", "Critical Thermal Limit")
            }
            out.append(ThermalTelemetryEvent(id: UUID(), timestamp: Date(timeIntervalSince1970: ts), levelCode: lvl, summary: desc))
        }
        return out
    }

    private func exportJSONReport() {
        nonisolated struct ExportPayload: Codable {
            let exportedAt: Date
            let deviceModel: String
            let osBuild: String
            let calibratedDesignMah: Int?
            let calibratedVariant: String
            let isRegionModified: Bool
            let cycleCount: Int?
            let nominalMah: Int?
            let rawMaxMah: Int?
            let weightedRaMOhm: Int?
            let latestPowerlog: BatteryTelemetrySample?
            let dailyAnalyticsSamples: [BattLabDailySample]
            let raTable: [BattLabRaPoint]
            let rawAnalyticsFields: [BattLabRawTelemetryItem]
            let thermalEvents: [ThermalTelemetryEvent]
        }

        let cal = calibration
        let payload = ExportPayload(
            exportedAt: Date(),
            deviceModel: cal.kernelProductType,
            osBuild: buildNumber(),
            calibratedDesignMah: cal.resolvedDesignMah,
            calibratedVariant: cal.resolvedVariantLabel,
            isRegionModified: cal.isRegionModified,
            cycleCount: effectiveCycleCount,
            nominalMah: effectiveNominalMah,
            rawMaxMah: effectiveRawMaxMah,
            weightedRaMOhm: analyticsReport?.weightedRa,
            latestPowerlog: latestPowerlog,
            dailyAnalyticsSamples: analyticsReport?.samples ?? [],
            raTable: analyticsReport?.raTable ?? [],
            rawAnalyticsFields: analyticsReport?.rawTelemetry ?? [],
            thermalEvents: thermalEvents
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(payload) {
            let outURL = FileManager.default.temporaryDirectory.appendingPathComponent("ErosionX_BatteryLab_\(Int(Date().timeIntervalSince1970)).json")
            try? data.write(to: outURL, options: .atomic)
            presentShareSheet(with: outURL)
        }
    }
}
