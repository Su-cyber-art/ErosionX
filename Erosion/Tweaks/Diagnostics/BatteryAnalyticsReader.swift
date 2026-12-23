// SPDX-License-Identifier: GPL-3.0-only
//
//  BatteryAnalyticsReader.swift
//  ErosionX
//
//  Integrates BattLab (huami1314/BattLab, GPL-3.0) zero-copy Analytics-*.ips scanner
//  with ErosionX's 4-layer Region-Immune Physical Battery Calibration Engine.
//

import Foundation

// MARK: - Regional Battery Spec Catalog & Calibration Mode

nonisolated enum BatterySpecOverrideMode: String, CaseIterable, Identifiable {
    case auto = "auto"
    case physicalSIM = "sim_tray"
    case eSIMOnly = "esim_only"
    case custom = "custom"

    var id: String { rawValue }
}

nonisolated struct RegionalBatterySpec: Sendable {
    let marketingName: String
    /// Rated design capacity (mAh) for physical SIM / dual-SIM chassis (Mainland China CH/A, HK, Europe, etc.)
    let simTrayMah: Int
    /// Rated design capacity (mAh) for eSIM-only chassis (US LL/A, etc.). Equals `simTrayMah` when chassis is identical.
    let eSimOnlyMah: Int

    var hasRegionalSplit: Bool {
        simTrayMah != eSimOnlyMah
    }

    var splitDeltaMah: Int {
        abs(eSimOnlyMah - simTrayMah)
    }
}

nonisolated struct BatteryCalibrationResult: Equatable, Sendable {
    let kernelProductType: String
    let marketingName: String?
    let hasRegionalSplit: Bool
    let simTraySpecMah: Int?
    let eSimOnlySpecMah: Int?

    let factoryRegionLabel: String?
    let liveRegionLabel: String?
    let isRegionModified: Bool

    let resolvedDesignMah: Int?
    let resolvedVariantLabel: String
    let calibrationNotice: String?
}

nonisolated enum BatteryCalibrationEngine {
    /// Verified physical battery design capacities (mAh) indexed by kernel `uname()` ProductType.
    static let specsByProductType: [String: RegionalBatterySpec] = [
        // iPhone 18 Series (Physical SIM vs US eSIM-Only split)
        "iPhone19,1": RegionalBatterySpec(marketingName: "iPhone 18", simTrayMah: 3850, eSimOnlyMah: 3850),
        "iPhone19,5": RegionalBatterySpec(marketingName: "iPhone 18 (CN)", simTrayMah: 3850, eSimOnlyMah: 3850),
        "iPhone19,2": RegionalBatterySpec(marketingName: "iPhone 18 Pro", simTrayMah: 4056, eSimOnlyMah: 4288),
        "iPhone19,6": RegionalBatterySpec(marketingName: "iPhone 18 Pro (CN)", simTrayMah: 4056, eSimOnlyMah: 4288),
        "iPhone19,3": RegionalBatterySpec(marketingName: "iPhone 18 Pro Max", simTrayMah: 5391, eSimOnlyMah: 5567),
        "iPhone19,7": RegionalBatterySpec(marketingName: "iPhone 18 Pro Max (CN)", simTrayMah: 5391, eSimOnlyMah: 5567),

        // iPhone 17 / Air Series (Physical SIM vs eSIM-Only split on Pro / Pro Max / Air)
        "iPhone18,1": RegionalBatterySpec(marketingName: "iPhone 17 Pro", simTrayMah: 3988, eSimOnlyMah: 4252),
        "iPhone18,2": RegionalBatterySpec(marketingName: "iPhone 17 Pro Max", simTrayMah: 4823, eSimOnlyMah: 5088),
        "iPhone18,3": RegionalBatterySpec(marketingName: "iPhone 17", simTrayMah: 3692, eSimOnlyMah: 3692),
        "iPhone18,4": RegionalBatterySpec(marketingName: "iPhone Air", simTrayMah: 3036, eSimOnlyMah: 3149),
        "iPhone18,5": RegionalBatterySpec(marketingName: "iPhone 17e", simTrayMah: 4005, eSimOnlyMah: 4005),

        // iPhone 16 Series
        "iPhone17,1": RegionalBatterySpec(marketingName: "iPhone 16 Pro", simTrayMah: 3582, eSimOnlyMah: 3582),
        "iPhone17,2": RegionalBatterySpec(marketingName: "iPhone 16 Pro Max", simTrayMah: 4685, eSimOnlyMah: 4685),
        "iPhone17,3": RegionalBatterySpec(marketingName: "iPhone 16", simTrayMah: 3561, eSimOnlyMah: 3561),
        "iPhone17,4": RegionalBatterySpec(marketingName: "iPhone 16 Plus", simTrayMah: 4674, eSimOnlyMah: 4674),
        "iPhone17,5": RegionalBatterySpec(marketingName: "iPhone 16e", simTrayMah: 4005, eSimOnlyMah: 4005),

        // iPhone 15 Series
        "iPhone15,4": RegionalBatterySpec(marketingName: "iPhone 15", simTrayMah: 3349, eSimOnlyMah: 3349),
        "iPhone15,5": RegionalBatterySpec(marketingName: "iPhone 15 Plus", simTrayMah: 4383, eSimOnlyMah: 4383),
        "iPhone16,1": RegionalBatterySpec(marketingName: "iPhone 15 Pro", simTrayMah: 3274, eSimOnlyMah: 3274),
        "iPhone16,2": RegionalBatterySpec(marketingName: "iPhone 15 Pro Max", simTrayMah: 4422, eSimOnlyMah: 4422),

        // iPhone 14 Series
        "iPhone14,7": RegionalBatterySpec(marketingName: "iPhone 14", simTrayMah: 3279, eSimOnlyMah: 3279),
        "iPhone14,8": RegionalBatterySpec(marketingName: "iPhone 14 Plus", simTrayMah: 4325, eSimOnlyMah: 4325),
        "iPhone15,2": RegionalBatterySpec(marketingName: "iPhone 14 Pro", simTrayMah: 3200, eSimOnlyMah: 3200),
        "iPhone15,3": RegionalBatterySpec(marketingName: "iPhone 14 Pro Max", simTrayMah: 4323, eSimOnlyMah: 4323),

        // iPhone 13 Series
        "iPhone14,2": RegionalBatterySpec(marketingName: "iPhone 13 Pro", simTrayMah: 3095, eSimOnlyMah: 3095),
        "iPhone14,3": RegionalBatterySpec(marketingName: "iPhone 13 Pro Max", simTrayMah: 4352, eSimOnlyMah: 4352),
        "iPhone14,4": RegionalBatterySpec(marketingName: "iPhone 13 mini", simTrayMah: 2406, eSimOnlyMah: 2406),
        "iPhone14,5": RegionalBatterySpec(marketingName: "iPhone 13", simTrayMah: 3227, eSimOnlyMah: 3227),
    ]

    /// Known US / eSIM-only RegulatoryModelNumbers (`Axxxx`) on split-capacity generations.
    private static let eSimOnlyRegulatoryModels: Set<String> = [
        "A3256", "A3257", "A3260", // iPhone 17 Pro / 17 Pro Max / Air eSIM-only
        "A3472", "A3473",          // iPhone 18 Pro / 18 Pro Max eSIM-only
    ]

    /// Known Physical-SIM / Dual-SIM RegulatoryModelNumbers (`Axxxx`) on split-capacity generations.
    private static let simTrayRegulatoryModels: Set<String> = [
        "A3522", "A3523", "A3525", "A3526", "A3517", "A3518", // iPhone 17 Pro / Pro Max / Air SIM-tray (Intl + CN)
        "A3713", "A3714", "A3715", "A3716", "A3717", "A3718", // iPhone 18 Pro / Pro Max SIM-tray (Intl + CN)
    ]

    /// Dedicated China / regional SIM-tray motherboard ProductTypes.
    private static let dedicatedSimTrayBoardIDs: Set<String> = [
        "iPhone19,5", "iPhone19,6", "iPhone19,7", "iPhone19,8"
    ]

    /// Region codes that ship with physical SIM tray on 17 / 18 series.
    private static let simTrayRegionPrefixes: [String] = [
        "CH", "ZA", "ZP", "KH", "TA", "FE", "ZD", "B/", "QN", "PM", "QL", "HX", "TU", "MY", "VN", "TH", "SG"
    ]

    /// Region codes that ship eSIM-only on 17 / 18 series.
    private static let eSimOnlyRegionPrefixes: [String] = [
        "LL", "VC", "J/", "AM"
    ]

    private static func readKernelProductType() -> String {
        var sys = utsname()
        uname(&sys)
        return withUnsafePointer(to: &sys.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
    }

    private static func readPlistDict(at url: URL) -> NSDictionary? {
        guard let data = try? Data(contentsOf: url),
              let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? NSDictionary else {
            return nil
        }
        return dict
    }

    private static func extractRegionTuple(from dict: NSDictionary?) -> (code: String, info: String, regModel: String, hasWapiBit: Bool)? {
        guard let dict, let extra = dict["CacheExtra"] as? NSDictionary else { return nil }
        let code = (extra[MGKey.regionCode] as? String) ?? ""
        let info = (extra[MGKey.regionSysconfig] as? String) ?? (extra[MGKey.regionInfo] as? String) ?? ""
        let reg = (extra[MGKey.regModelNumber] as? String) ?? ""
        var wapiOn = false
        if case .success((let layout, let cacheData)) = MGCacheDataCoordinator.shared.resolveValidated(for: dict, checkWapiSlot: true),
           let wOff = layout.wapiOffset,
           wOff < cacheData.count,
           cacheData[wOff] == 1 {
            wapiOn = true
        }
        return (code, info, reg, wapiOn)
    }

    static func resolve(
        overrideMode: BatterySpecOverrideMode,
        customDesignMah: Int?,
        bmsDesignMah: Int?,
        analyticsDesignMah: Int?,
        lifetimePeakMah: Int?,
        nominalMah: Int?,
        systemHealthPercent: Double?
    ) -> BatteryCalibrationResult {
        let kernelHW = readKernelProductType()
        let spec = specsByProductType[kernelHW]

        // 1. Read verified factory backup (Documents/OriginalGestalt.plist or SystemGroup .erosion_factory_vault.plist)
        let factoryDict = readPlistDict(at: MGURL.savedGestaltURL) ?? readPlistDict(at: MGURL.systemVaultGestaltURL)
        let liveDict = readPlistDict(at: MGURL.fsGestaltURL)

        let factoryTuple = extractRegionTuple(from: factoryDict)
        let liveTuple = extractRegionTuple(from: liveDict)

        let factoryLabel: String? = {
            guard let f = factoryTuple else { return nil }
            let regionPart = !f.info.isEmpty ? f.info : f.code
            if !regionPart.isEmpty && !f.regModel.isEmpty { return "\(regionPart) (\(f.regModel))" }
            return !regionPart.isEmpty ? regionPart : (!f.regModel.isEmpty ? f.regModel : nil)
        }()

        let liveLabel: String? = {
            guard let l = liveTuple else { return nil }
            let regionPart = !l.info.isEmpty ? l.info : l.code
            if !regionPart.isEmpty && !l.regModel.isEmpty { return "\(regionPart) (\(l.regModel))" }
            return !regionPart.isEmpty ? regionPart : (!l.regModel.isEmpty ? l.regModel : nil)
        }()

        let backupLooksPrePolluted: Bool = {
            guard let f = factoryTuple else { return false }
            // If backup says "LL" region yet still carries China WAPI hardware bit or China board ID, it was pre-modified before ErosionX!
            if (f.code == "LL" || f.info.hasPrefix("LL")) && (f.hasWapiBit || dedicatedSimTrayBoardIDs.contains(kernelHW)) {
                return true
            }
            return false
        }()

        let isRegionModified: Bool = {
            if backupLooksPrePolluted { return true }
            if let l = liveTuple, (l.code == "LL" || l.info.hasPrefix("LL")), (l.hasWapiBit || dedicatedSimTrayBoardIDs.contains(kernelHW)) {
                return true
            }
            if let f = factoryTuple, let l = liveTuple {
                if !f.code.isEmpty && !l.code.isEmpty && f.code != l.code { return true }
                if !f.info.isEmpty && !l.info.isEmpty && f.info != l.info { return true }
                if !f.regModel.isEmpty && !l.regModel.isEmpty && f.regModel != l.regModel { return true }
            }
            return false
        }()

        // 2. Handle explicit user manual override modes first
        if overrideMode == .custom, let custom = customDesignMah, custom >= 1000 {
            return BatteryCalibrationResult(
                kernelProductType: kernelHW,
                marketingName: spec?.marketingName,
                hasRegionalSplit: spec?.hasRegionalSplit ?? false,
                simTraySpecMah: spec?.simTrayMah,
                eSimOnlySpecMah: spec?.eSimOnlyMah,
                factoryRegionLabel: factoryLabel,
                liveRegionLabel: liveLabel,
                isRegionModified: isRegionModified,
                resolvedDesignMah: custom,
                resolvedVariantLabel: Bi("手动指定", "Custom mAh"),
                calibrationNotice: nil
            )
        }

        if let spec, spec.hasRegionalSplit {
            if overrideMode == .physicalSIM {
                return BatteryCalibrationResult(
                    kernelProductType: kernelHW,
                    marketingName: spec.marketingName,
                    hasRegionalSplit: true,
                    simTraySpecMah: spec.simTrayMah,
                    eSimOnlySpecMah: spec.eSimOnlyMah,
                    factoryRegionLabel: factoryLabel,
                    liveRegionLabel: liveLabel,
                    isRegionModified: isRegionModified,
                    resolvedDesignMah: spec.simTrayMah,
                    resolvedVariantLabel: Bi("有卡槽版规格", "Physical SIM Spec"),
                    calibrationNotice: nil
                )
            } else if overrideMode == .eSIMOnly {
                return BatteryCalibrationResult(
                    kernelProductType: kernelHW,
                    marketingName: spec.marketingName,
                    hasRegionalSplit: true,
                    simTraySpecMah: spec.simTrayMah,
                    eSimOnlySpecMah: spec.eSimOnlyMah,
                    factoryRegionLabel: factoryLabel,
                    liveRegionLabel: liveLabel,
                    isRegionModified: isRegionModified,
                    resolvedDesignMah: spec.eSimOnlyMah,
                    resolvedVariantLabel: Bi("纯 eSIM 版规格", "eSIM-Only Spec"),
                    calibrationNotice: nil
                )
            }
        }

        // 3. Priority 1: Direct BMS Gas Gauge Hardware DesignCapacity (Powerlog.PLSQL or Analytics direct register)
        if let hwDesign = bmsDesignMah ?? analyticsDesignMah, hwDesign >= 1000 {
            let notice: String?
            if isRegionModified, let spec, spec.hasRegionalSplit {
                notice = Bi(
                    "已检测到系统改区（当前 \(liveLabel ?? "LL/A")），当前采用电量计芯片硬件直读设计容量 \(hwDesign) mAh，不受系统地区伪装影响。",
                    "Region modification detected (\(liveLabel ?? "LL/A")). Using direct BMS hardware DesignCapacity (\(hwDesign) mAh), immune to region spoofing."
                )
            } else {
                notice = nil
            }
            return BatteryCalibrationResult(
                kernelProductType: kernelHW,
                marketingName: spec?.marketingName,
                hasRegionalSplit: spec?.hasRegionalSplit ?? false,
                simTraySpecMah: spec?.simTrayMah,
                eSimOnlySpecMah: spec?.eSimOnlyMah,
                factoryRegionLabel: factoryLabel,
                liveRegionLabel: liveLabel,
                isRegionModified: isRegionModified,
                resolvedDesignMah: hwDesign,
                resolvedVariantLabel: Bi("BMS 硬件直读", "BMS Hardware"),
                calibrationNotice: notice
            )
        }

        // 4. Priority 2 & 3: Spec table + Dual-Vault Factory Identity + Lifetime Peak Clustering
        if let spec {
            if !spec.hasRegionalSplit {
                return BatteryCalibrationResult(
                    kernelProductType: kernelHW,
                    marketingName: spec.marketingName,
                    hasRegionalSplit: false,
                    simTraySpecMah: spec.simTrayMah,
                    eSimOnlySpecMah: spec.eSimOnlyMah,
                    factoryRegionLabel: factoryLabel,
                    liveRegionLabel: liveLabel,
                    isRegionModified: isRegionModified,
                    resolvedDesignMah: spec.simTrayMah,
                    resolvedVariantLabel: Bi("原厂标称", "Factory Spec"),
                    calibrationNotice: nil
                )
            }

            // Dual-variant model (SIM-tray vs eSIM-only)! Determine physical chassis variant:
            enum PhysicalVariant { case simTray, eSimOnly }
            var detected: PhysicalVariant?
            var reasonTag = ""

            if dedicatedSimTrayBoardIDs.contains(kernelHW) || (factoryTuple?.hasWapiBit == true) || (liveTuple?.hasWapiBit == true) {
                detected = .simTray
                reasonTag = Bi("物理主板/WAPI 硬件特征", "Board/WAPI Hardware Fuse")
            } else if !backupLooksPrePolluted, let f = factoryTuple {
                if simTrayRegulatoryModels.contains(f.regModel) {
                    detected = .simTray
                    reasonTag = Bi("原厂双金库 (\(f.regModel))", "Factory Vault (\(f.regModel))")
                } else if eSimOnlyRegulatoryModels.contains(f.regModel) {
                    detected = .eSimOnly
                    reasonTag = Bi("原厂双金库 (\(f.regModel))", "Factory Vault (\(f.regModel))")
                } else {
                    let token = !f.info.isEmpty ? f.info : f.code
                    if simTrayRegionPrefixes.contains(where: { token.hasPrefix($0) }) {
                        detected = .simTray
                        reasonTag = Bi("原厂双金库 (\(token))", "Factory Vault (\(token))")
                    } else if eSimOnlyRegionPrefixes.contains(where: { token.hasPrefix($0) }) {
                        detected = .eSimOnly
                        reasonTag = Bi("原厂双金库 (\(token))", "Factory Vault (\(token))")
                    }
                }
            }

            // Priority 3 fallback (or pre-polluted backup): Lifetime Peak (MaximumQmax / MaximumFCC) physics clustering!
            // Typical new lithium cells peak ~1.5% above rated design capacity; compare lifetime peak against variant expectations.
            if detected == nil, let peak = lifetimePeakMah, peak > 1000 {
                let expectedSimPeak = Double(spec.simTrayMah) * 1.015
                let expectedESimPeak = Double(spec.eSimOnlyMah) * 1.015
                let midpoint = (expectedSimPeak + expectedESimPeak) / 2.0
                if Double(peak) < midpoint {
                    detected = .simTray
                    reasonTag = Bi("电芯历史峰值聚类 (\(peak) mAh)", "Lifetime Peak Match (\(peak) mAh)")
                } else {
                    detected = .eSimOnly
                    reasonTag = Bi("电芯历史峰值聚类 (\(peak) mAh)", "Lifetime Peak Match (\(peak) mAh)")
                }
            }

            let finalVariant = detected ?? .simTray
            let chosenMah = (finalVariant == .simTray) ? spec.simTrayMah : spec.eSimOnlyMah
            let otherMah = (finalVariant == .simTray) ? spec.eSimOnlyMah : spec.simTrayMah
            let variantShort = (finalVariant == .simTray)
                ? Bi("有卡槽原厂规格", "SIM-Tray Spec")
                : Bi("纯 eSIM 原厂规格", "eSIM-Only Spec")

            let notice: String?
            if isRegionModified && finalVariant == .simTray {
                let diffPct = String(format: "%.1f%%", (Double(otherMah - chosenMah) / Double(chosenMah)) * 100.0)
                notice = Bi(
                    "已穿透改区伪装（当前系统 \(liveLabel ?? "LL/A")）：依据\(reasonTag)锁定本机为 \(spec.marketingName) 有实体卡槽版物理电芯（\(chosenMah) mAh，而非美版纯 eSIM 的 \(otherMah) mAh），已自动消除约 \(diffPct) 的容量低估误差。",
                    "Region spoof detected (active \(liveLabel ?? "LL/A")): calibrated via \(reasonTag) to \(spec.marketingName) physical-SIM cell (\(chosenMah) mAh instead of US eSIM-only \(otherMah) mAh), avoiding a ~\(diffPct) underestimate."
                )
            } else {
                notice = Bi(
                    "\(spec.marketingName) 存在跨地区双电芯规格（有卡槽 \(spec.simTrayMah) mAh / 纯 eSIM \(spec.eSimOnlyMah) mAh），当前已按\(reasonTag.isEmpty ? variantShort : reasonTag)匹配为 \(chosenMah) mAh（右上角可手动切换）。",
                    "\(spec.marketingName) ships in two regional cell sizes (SIM-tray \(spec.simTrayMah) mAh / eSIM-only \(spec.eSimOnlyMah) mAh). Matched \(chosenMah) mAh."
                )
            }

            return BatteryCalibrationResult(
                kernelProductType: kernelHW,
                marketingName: spec.marketingName,
                hasRegionalSplit: true,
                simTraySpecMah: spec.simTrayMah,
                eSimOnlySpecMah: spec.eSimOnlyMah,
                factoryRegionLabel: factoryLabel,
                liveRegionLabel: liveLabel,
                isRegionModified: isRegionModified,
                resolvedDesignMah: chosenMah,
                resolvedVariantLabel: variantShort,
                calibrationNotice: notice
            )
        }

        // 5. Unknown future device fallback
        let inferred: Int? = {
            if let nom = nominalMah, let pct = systemHealthPercent, pct > 10 {
                return Int((Double(nom) / (pct / 100.0)).rounded())
            }
            return lifetimePeakMah
        }()

        return BatteryCalibrationResult(
            kernelProductType: kernelHW,
            marketingName: nil,
            hasRegionalSplit: false,
            simTraySpecMah: nil,
            eSimOnlySpecMah: nil,
            factoryRegionLabel: factoryLabel,
            liveRegionLabel: liveLabel,
            isRegionModified: isRegionModified,
            resolvedDesignMah: inferred,
            resolvedVariantLabel: Bi("遥测推算", "Inferred"),
            calibrationNotice: nil
        )
    }
}

// MARK: - BattLab Analytics-*.ips Models & Zero-Copy Scanner

nonisolated struct BattLabDailySample: Identifiable, Equatable, Codable, Sendable {
    var id: Date { date }
    let date: Date
    let nominalMah: Double?
    let rawMaxMah: Double?
    let level: Double?
    let avgTempC: Double?
    let maxTempC: Double?
    let minTempC: Double?
    let cycleCount: Int?
    let dailyMinSoc: Int?
    let dailyMaxSoc: Int?
}

nonisolated struct BattLabRaPoint: Identifiable, Equatable, Codable, Sendable {
    let id: Int      // 1...15
    let resistanceMOhm: Int
}

nonisolated struct BattLabRawTelemetryItem: Identifiable, Equatable, Codable, Sendable {
    var id: String { key }
    let key: String
    let value: String
}

nonisolated struct BattLabAnalyticsReport: Equatable, Sendable {
    let sourceName: String
    let daysCount: Int
    let timestamp: Date

    let cycleCount: Int?
    let analyticsDesignCapacity: Int?
    let nominalCapacity: Int?
    let rawMaxCapacity: Int?
    let systemHealthPercent: Double?
    let maxFCC: Int?
    let minFCC: Int?
    let nccMax: Int?
    let nccMin: Int?
    let qmaxCell0: Int?
    let maxQmax: Int?
    let minQmax: Int?
    let cycleCountLastQmax: Int?
    let chemID: Int?
    let gasGaugeFW: Int?

    // Authenticity & Safety Checkup
    let weekMfd: Int?
    let batterySerialChanged: Int?
    let lifetimeUPOCount: Int?
    let kioskHighSocDays: Int?
    let safetyEventTotal: Int
    let safetyEventCount: Int

    // Internal Resistance (Ra Table)
    let weightedRa: Int?
    let chemicalWeightedRa: Int?
    let raTable: [BattLabRaPoint]

    // Lifetime Extremes
    let maxPackVoltageMV: Int?
    let minPackVoltageMV: Int?
    let maxChargeCurrentMA: Int?
    let maxDischargeCurrentMA: Int?
    let avgTempC: Double?
    let maxTempC: Double?
    let minTempC: Double?
    let totalOperatingHours: Int?
    let dailyMaxSoc: Int?
    let dailyMinSoc: Int?
    let temperatureSamples: Int?

    let samples: [BattLabDailySample]
    let rawTelemetry: [BattLabRawTelemetryItem]

    var lifetimePeakCapacityMah: Int? {
        let candidates = [maxQmax, maxFCC, nccMax].compactMap { $0 }.filter { $0 > 0 }
        return candidates.max()
    }

    /// Region-independent retention relative to this physical cell's own historical peak, always <= 100%.
    func peakRetentionPercent(calibratedDesign: Int?) -> Double? {
        guard let nom = nominalCapacity else { return nil }
        let baseline = max(calibratedDesign ?? 0, maxFCC ?? 0)
        guard baseline > 0 else { return nil }
        return min(100.0, (Double(nom) / Double(baseline)) * 100.0)
    }

    /// True health vs calibrated physical regional factory design capacity (can exceed 100% on over-spec new cells).
    func calibratedDesignHealthPercent(calibratedDesign: Int?) -> Double? {
        guard let nom = nominalCapacity, let des = calibratedDesign, des > 0 else { return nil }
        return (Double(nom) / Double(des)) * 100.0
    }

    var peakChargePowerW: Double? {
        guard let v = maxPackVoltageMV, let a = maxChargeCurrentMA, v > 0, a > 0 else { return nil }
        return (Double(v) * Double(a)) / 1_000_000.0
    }

    var peakDischargePowerW: Double? {
        guard let v = maxPackVoltageMV, let a = maxDischargeCurrentMA, v > 0, a != 0 else { return nil }
        return (Double(v) * Double(abs(a))) / 1_000_000.0
    }
}

nonisolated enum BattLabAnalyticsReader {
    static let crashReporterDir = "/private/var/mobile/Library/Logs/CrashReporter"

    struct LoadOutcome: Sendable {
        let report: BattLabAnalyticsReport?
        let error: String?
        let logs: [String]
    }

    static func loadFromSystem() -> LoadOutcome {
        var logs: [String] = []
        func log(_ s: String) { logs.append(s) }

        let fm = FileManager.default
        if !fm.isReadableFile(atPath: crashReporterDir) {
            do {
                try Hotd0g.grant("/private/var/mobile/Library")
                log("grant ok: /private/var/mobile/Library")
            } catch {
                let fallback = wq.grantAccess(path: crashReporterDir, requireWrite: false)
                if fallback.0 {
                    log("grant ok via wq: \(crashReporterDir)")
                } else {
                    log("grant failed: \(error.localizedDescription)")
                    return LoadOutcome(
                        report: nil,
                        error: Bi(
                            "无法获取系统分析日志读取权限：\(error.localizedDescription)",
                            "Could not obtain read access to CrashReporter Analytics logs: \(error.localizedDescription)"
                        ),
                        logs: logs
                    )
                }
            }
        } else {
            log("direct read available: \(crashReporterDir)")
        }

        if let report = scanCrashReporter(log: log) {
            return LoadOutcome(report: report, error: nil, logs: logs)
        }

        return LoadOutcome(
            report: nil,
            error: Bi(
                "暂未在系统目录中找到 Analytics-20*.ips 电池分析日志。请确认「设置 → 隐私与安全性 → 分析与改进 → 共享 iPhone 分析」已开启满 1 天，或点击右上角菜单手动导入 Analytics 日志文件。",
                "No Analytics-20*.ips battery logs found yet. Enable Settings → Privacy & Security → Analytics & Improvements → Share iPhone Analytics for at least 1 day, or import an Analytics file manually."
            ),
            logs: logs
        )
    }

    static func loadFromImportedFile(_ url: URL) -> LoadOutcome {
        var logs: [String] = ["import: \(url.lastPathComponent)"]
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        guard let m = extractAnalyticsBatteryMetrics(atPath: url.path) else {
            return LoadOutcome(
                report: nil,
                error: Bi("未在导入的文件中解析到电池遥测记录（请选择 Analytics-20*.ips 或 .synced 文件）。", "No battery telemetry records found in the imported file."),
                logs: logs
            )
        }
        let report = buildReport(latest: m, latestDate: Date(), sourceName: url.lastPathComponent, daysCount: 1, samples: [])
        return LoadOutcome(report: report, error: nil, logs: logs)
    }

    private static func scanCrashReporter(log: (String) -> Void) -> BattLabAnalyticsReport? {
        let fm = FileManager.default
        let dirs = [
            crashReporterDir,
            (crashReporterDir as NSString).appendingPathComponent("Retired"),
        ]
        var analyticsFiles: [String] = []

        for dir in dirs {
            if let entries = try? fm.contentsOfDirectory(atPath: dir) {
                let matched = entries.filter {
                    $0.hasPrefix("Analytics-20") && ($0.contains(".ips") || $0.hasSuffix(".synced"))
                }
                log("\(dir): \(matched.count) daily Analytics files")
                for e in matched {
                    analyticsFiles.append((dir as NSString).appendingPathComponent(e))
                }
            }
        }
        guard !analyticsFiles.isEmpty else { return nil }

        analyticsFiles.sort { ($0 as NSString).lastPathComponent < ($1 as NSString).lastPathComponent }
        let recentFiles = Array(analyticsFiles.suffix(45))

        let t0 = CFAbsoluteTimeGetCurrent()
        var results = Array<AnalyticsMetrics?>(repeating: nil, count: recentFiles.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: recentFiles.count) { idx in
            let parsed = extractAnalyticsBatteryMetrics(atPath: recentFiles[idx])
            lock.lock()
            results[idx] = parsed
            lock.unlock()
        }
        let elapsedMs = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)
        log("parsed \(recentFiles.count) files in \(elapsedMs) ms")

        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        df.locale = Locale(identifier: "en_US_POSIX")

        var byDay: [String: (Date, String, AnalyticsMetrics)] = [:]
        for (idx, path) in recentFiles.enumerated() {
            guard let m = results[idx] else { continue }
            let name = (path as NSString).lastPathComponent
            let comps = name.split(separator: "-")
            let dayKey = comps.count >= 4 ? "\(comps[1])-\(comps[2])-\(comps[3])" : name
            let date = (comps.count >= 4 ? df.date(from: dayKey) : nil) ?? Date()
            byDay[dayKey] = (date, name, m)
        }

        let sortedDays = byDay.keys.sorted()
        var samples: [BattLabDailySample] = []
        var latestMetrics: AnalyticsMetrics?
        var latestDate = Date()
        var latestName = ""

        for day in sortedDays {
            guard let (date, name, m) = byDay[day] else { continue }
            latestMetrics = m
            latestDate = date
            latestName = name
            samples.append(BattLabDailySample(
                date: date,
                nominalMah: m.nominalCapacity.map(Double.init),
                rawMaxMah: m.rawMaxCapacity.map(Double.init),
                level: m.maxCapacityPercent,
                avgTempC: m.avgTempC,
                maxTempC: m.maxTempC,
                minTempC: m.minTempC,
                cycleCount: m.cycleCount,
                dailyMinSoc: m.dailyMinSoc,
                dailyMaxSoc: m.dailyMaxSoc
            ))
        }

        guard let latest = latestMetrics else { return nil }
        log("matched \(samples.count) days · cycle=\(latest.cycleCount ?? -1) · Ra=\(latest.weightedRa ?? -1)mΩ")
        return buildReport(latest: latest, latestDate: latestDate, sourceName: latestName, daysCount: samples.count, samples: samples)
    }

    private static func buildReport(
        latest m: AnalyticsMetrics,
        latestDate: Date,
        sourceName: String,
        daysCount: Int,
        samples: [BattLabDailySample]
    ) -> BattLabAnalyticsReport {
        BattLabAnalyticsReport(
            sourceName: sourceName,
            daysCount: daysCount,
            timestamp: latestDate,
            cycleCount: m.cycleCount,
            analyticsDesignCapacity: m.designCapacity,
            nominalCapacity: m.nominalCapacity,
            rawMaxCapacity: m.rawMaxCapacity,
            systemHealthPercent: m.maxCapacityPercent,
            maxFCC: m.maxFCC,
            minFCC: m.minFCC,
            nccMax: m.nccMax,
            nccMin: m.nccMin,
            qmaxCell0: m.qmaxCell0,
            maxQmax: m.maxQmax,
            minQmax: m.minQmax,
            cycleCountLastQmax: m.cycleCountLastQmax,
            chemID: m.chemID,
            gasGaugeFW: m.gasGaugeFW,
            weekMfd: m.weekMfd,
            batterySerialChanged: m.batterySerialChanged,
            lifetimeUPOCount: m.lifetimeUPOCount,
            kioskHighSocDays: m.kioskHighSocDays,
            safetyEventTotal: m.safetyEventTotal,
            safetyEventCount: m.safetyEventCount,
            weightedRa: m.weightedRa,
            chemicalWeightedRa: m.chemicalWeightedRa,
            raTable: m.raTable,
            maxPackVoltageMV: m.maxPackVoltageMV,
            minPackVoltageMV: m.minPackVoltageMV,
            maxChargeCurrentMA: m.maxChargeCurrentMA,
            maxDischargeCurrentMA: m.maxDischargeCurrentMA,
            avgTempC: m.avgTempC,
            maxTempC: m.maxTempC,
            minTempC: m.minTempC,
            totalOperatingHours: m.totalOperatingHours,
            dailyMaxSoc: m.dailyMaxSoc,
            dailyMinSoc: m.dailyMinSoc,
            temperatureSamples: m.temperatureSamples,
            samples: samples,
            rawTelemetry: m.rawItems
        )
    }

    private struct AnalyticsMetrics {
        var cycleCount: Int?
        var designCapacity: Int?
        var nominalCapacity: Int?
        var rawMaxCapacity: Int?
        var maxCapacityPercent: Double?
        var maxFCC: Int?
        var minFCC: Int?
        var nccMax: Int?
        var nccMin: Int?
        var qmaxCell0: Int?
        var maxQmax: Int?
        var minQmax: Int?
        var cycleCountLastQmax: Int?
        var chemID: Int?
        var gasGaugeFW: Int?
        var weekMfd: Int?
        var batterySerialChanged: Int?
        var lifetimeUPOCount: Int?
        var kioskHighSocDays: Int?
        var safetyEventTotal = 0
        var safetyEventCount = 0
        var weightedRa: Int?
        var chemicalWeightedRa: Int?
        var raTable: [BattLabRaPoint] = []
        var maxPackVoltageMV: Int?
        var minPackVoltageMV: Int?
        var maxChargeCurrentMA: Int?
        var maxDischargeCurrentMA: Int?
        var avgTempC: Double?
        var maxTempC: Double?
        var minTempC: Double?
        var totalOperatingHours: Int?
        var dailyMaxSoc: Int?
        var dailyMinSoc: Int?
        var temperatureSamples: Int?
        var rawItems: [BattLabRawTelemetryItem] = []
    }

    private static let needleCycle = Data("last_value_CycleCount".utf8)
    private static let needleNominal = Data("last_value_NominalChargeCapacity".utf8)
    private static let newlineByte: UInt8 = 0x0A

    private static func normTemp(_ raw: Double?) -> Double? {
        guard let t = raw else { return nil }
        if t > 2000 { return t / 100.0 }
        if t > 100 { return t / 10.0 }
        return t
    }

    private static func extractAnalyticsBatteryMetrics(atPath path: String) -> AnalyticsMetrics? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe) else {
            return nil
        }
        var m = AnalyticsMetrics()
        var found = false
        var rawDict: [String: String] = [:]
        var searchStart = data.startIndex

        while searchStart < data.endIndex {
            let range = data.range(of: needleCycle, in: searchStart..<data.endIndex)
                ?? data.range(of: needleNominal, in: searchStart..<data.endIndex)
            guard let hit = range else { break }

            var lineStart = hit.lowerBound
            while lineStart > data.startIndex && data[data.index(before: lineStart)] != newlineByte {
                lineStart = data.index(before: lineStart)
            }
            var lineEnd = hit.upperBound
            while lineEnd < data.endIndex && data[lineEnd] != newlineByte {
                lineEnd = data.index(after: lineEnd)
            }
            searchStart = lineEnd < data.endIndex ? data.index(after: lineEnd) : data.endIndex

            let lineData = data.subdata(in: lineStart..<lineEnd)
            guard let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any] else { continue }
            let payload = (obj["message"] as? [String: Any]) ?? obj

            func intVal(_ keys: [String]) -> Int? {
                for k in keys {
                    if let n = payload[k] as? NSNumber { return n.intValue }
                }
                return nil
            }
            func dblVal(_ keys: [String]) -> Double? {
                for k in keys {
                    if let n = payload[k] as? NSNumber { return n.doubleValue }
                }
                return nil
            }

            if let v = intVal(["last_value_CycleCount"]) { m.cycleCount = v; found = true }
            if let v = intVal(["last_value_DesignCapacity"]) { m.designCapacity = v; found = true }
            if let v = intVal(["last_value_NominalChargeCapacity"]) { m.nominalCapacity = v; found = true }
            if let v = intVal(["last_value_AppleRawMaxCapacity"]) { m.rawMaxCapacity = v; found = true }
            if let v = dblVal(["last_value_MaximumCapacityPercent"]) { m.maxCapacityPercent = v; found = true }
            if let v = intVal(["last_value_MaximumFCC"]) { m.maxFCC = v }
            if let v = intVal(["last_value_MinimumFCC"]) { m.minFCC = v }
            if let v = intVal(["last_value_NCCMax"]) { m.nccMax = v }
            if let v = intVal(["last_value_NCCMin"]) { m.nccMin = v }
            if let v = intVal(["last_value_QmaxCell0"]) { m.qmaxCell0 = v }
            if let v = intVal(["last_value_MaximumQmax"]) { m.maxQmax = v }
            if let v = intVal(["last_value_MinimumQmax"]) { m.minQmax = v }
            if let v = intVal(["last_value_CycleCountLastQmax"]) { m.cycleCountLastQmax = v }
            if let v = intVal(["last_value_ChemID", "ChemID"]) { m.chemID = v }
            if let v = intVal(["last_value_GasGaugeFirmwareVersion"]) { m.gasGaugeFW = v }
            if let v = intVal(["last_value_WeekMfd"]) { m.weekMfd = v }
            if let v = intVal(["last_value_BatterySerialChanged"]) { m.batterySerialChanged = v }
            if let v = intVal(["last_value_LifetimeUPOCount"]) { m.lifetimeUPOCount = v }
            if let v = intVal(["last_value_KioskModeHighSocDays"]) { m.kioskHighSocDays = v }
            if let v = intVal(["last_value_WeightedRa"]) { m.weightedRa = v }
            if let v = intVal(["last_value_ChemicalWeightedRa"]) { m.chemicalWeightedRa = v }
            if let v = intVal(["last_value_MaximumPackVoltage"]) { m.maxPackVoltageMV = v }
            if let v = intVal(["last_value_MinimumPackVoltage"]) { m.minPackVoltageMV = v }
            if let v = intVal(["last_value_MaximumChargeCurrent"]) { m.maxChargeCurrentMA = v }
            if let v = intVal(["last_value_MaximumDischargeCurrent"]) { m.maxDischargeCurrentMA = v }
            if let v = normTemp(dblVal(["last_value_AverageTemperature"])) { m.avgTempC = v }
            if let v = normTemp(dblVal(["last_value_MaximumTemperature", "last_value_MaximumPackTemperature"])) { m.maxTempC = v }
            if let v = normTemp(dblVal(["last_value_MinimumTemperature", "last_value_MinimumPackTemperature"])) { m.minTempC = v }
            if let v = intVal(["last_value_TotalOperatingTime"]) { m.totalOperatingHours = v }
            if let v = intVal(["last_value_DailyMaxSoc"]) { m.dailyMaxSoc = v }
            if let v = intVal(["last_value_DailyMinSoc"]) { m.dailyMinSoc = v }
            if let v = intVal(["last_value_TemperatureSamples"]) { m.temperatureSamples = v }

            var ra: [BattLabRaPoint] = []
            for idx in 1...15 {
                if let v = intVal(["last_value_RaTable_\(idx)"]) {
                    ra.append(BattLabRaPoint(id: idx, resistanceMOhm: v))
                }
            }
            if !ra.isEmpty { m.raTable = ra }

            var seTotal = 0
            var seCount = 0
            for idx in 0...18 {
                if let v = intVal(["last_value_SafetyEvent\(idx)"]) {
                    seTotal += v
                    seCount += 1
                }
            }
            if seCount > 0 {
                m.safetyEventTotal = seTotal
                m.safetyEventCount = seCount
            }

            for (k, val) in payload where !(val is NSNull) {
                let cleanKey = k.hasPrefix("last_value_") ? String(k.dropFirst("last_value_".count)) : k
                rawDict[cleanKey] = "\(val)"
            }
            if m.cycleCount != nil && m.nominalCapacity != nil { break }
        }

        m.rawItems = rawDict.keys.sorted().map { BattLabRawTelemetryItem(key: $0, value: rawDict[$0] ?? "") }
        return found ? m : nil
    }
}
