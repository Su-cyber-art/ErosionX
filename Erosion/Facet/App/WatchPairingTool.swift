// SPDX-License-Identifier: GPL-3.0-only
//
//  WatchPairingTool.swift
//  Unlocks cross-version Apple Watch pairing via com.apple.NanoRegistry.plist
//  (verified in iOS 27 NRPairingCompatibilityVersionInfo: reads from "mobile"
//  CFPreferences with no internal-build gate).
//

import SwiftUI
import Combine

@MainActor
final class WatchPairingModel: ObservableObject {
    nonisolated static let maxVerKey = "maxPairingCompatibilityVersion"
    nonisolated static let minVerKey = "minPairingCompatibilityVersion"
    nonisolated static let minChipVerKey = "minPairingCompatibilityVersionWithChipID"
    nonisolated static let minQuickSwitchKey = "minQuickSwitchCompatibilityVersion"
    nonisolated static let eolChipIDsKey = "IOS_PAIRING_EOL_MIN_PAIRING_COMPATIBILITY_VERSION_CHIPIDS"

    @Published var unlockNewerWatchOS = false
    @Published var maxVersion: Int = 37
    @Published var unlockLegacyWatches = false

    @Published var activeMaxVersion: Int?
    @Published var activeMinVersion: Int?
    @Published var hasBackup = false
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var log: [String] = []
    @Published var alertMessage: String?

    private var baselineNewer = false
    private var baselineMaxVer = 37
    private var baselineLegacy = false

    var isDirty: Bool {
        unlockNewerWatchOS != baselineNewer
            || (unlockNewerWatchOS && maxVersion != baselineMaxVer)
            || unlockLegacyWatches != baselineLegacy
    }

    func load() async {
        let store = PlistStore.shared
        let snap = await Task.detached { () -> (Int?, Int?, String?, Bool) in
            let dict = store.dictionary(for: .nanoRegistry)
            let maxV = (dict[Self.maxVerKey] as? NSNumber)?.intValue
            let minV = (dict[Self.minVerKey] as? NSNumber)?.intValue
            let chips = dict[Self.eolChipIDsKey] as? String
            let bak = store.hasBackup(.nanoRegistry)
            return (maxV, minV, chips, bak)
        }.value

        activeMaxVersion = snap.0
        activeMinVersion = snap.1
        hasBackup = snap.3

        let newerOn = (snap.0 ?? 0) > 27
        let legacyOn = (snap.1 == 1) || (snap.2 == "")
        unlockNewerWatchOS = newerOn
        maxVersion = newerOn ? (snap.0 ?? 37) : 37
        unlockLegacyWatches = legacyOn

        baselineNewer = unlockNewerWatchOS
        baselineMaxVer = maxVersion
        baselineLegacy = unlockLegacyWatches
    }

    func apply() async {
        guard !busy else { return }
        busy = true
        busyTitle = FL("Applying changes…")
        log = []
        let collector = LineCollector(tag: "nanoregistry")
        let wantNewer = unlockNewerWatchOS
        let targetMax = maxVersion
        let wantLegacy = unlockLegacyWatches
        let store = PlistStore.shared

        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do {
                var changes: [String: Any?] = [:]
                if wantNewer {
                    changes.updateValue(targetMax, forKey: Self.maxVerKey)
                } else {
                    changes.updateValue(nil, forKey: Self.maxVerKey)
                }

                if wantLegacy {
                    changes.updateValue(1, forKey: Self.minVerKey)
                    changes.updateValue(1, forKey: Self.minChipVerKey)
                    changes.updateValue(1, forKey: Self.minQuickSwitchKey)
                    changes.updateValue("", forKey: Self.eolChipIDsKey)
                } else {
                    changes.updateValue(nil, forKey: Self.minVerKey)
                    changes.updateValue(nil, forKey: Self.minChipVerKey)
                    changes.updateValue(nil, forKey: Self.minQuickSwitchKey)
                    changes.updateValue(nil, forKey: Self.eolChipIDsKey)
                }
                _ = try store.write(.nanoRegistry, changes: changes, log: { collector.add($0) })
                return .success(())
            } catch {
                collector.add("[Err] \(error.localizedDescription)")
                return .failure(error)
            }
        }.value

        busy = false
        log = collector.snapshot
        await load()
        switch result {
        case .success:
            alertMessage = FL("Watch pairing compatibility updated. Force-quit and reopen the Watch app to pair; if nanoregistryd already cached the old table since boot, restart your iPhone once.")
        case .failure(let error):
            alertMessage = FL("Failed: ") + error.localizedDescription
        }
    }

    func restoreOriginal() async {
        guard !busy else { return }
        busy = true
        busyTitle = FL("Restoring…")
        log = []
        let collector = LineCollector(tag: "nanoregistry")
        let store = PlistStore.shared
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do {
                _ = try store.restore(.nanoRegistry, log: { collector.add($0) })
                return .success(())
            } catch {
                collector.add("[Err] \(error.localizedDescription)")
                return .failure(error)
            }
        }.value
        busy = false
        log = collector.snapshot
        await load()
        switch result {
        case .success:
            alertMessage = FL("Original Watch pairing settings restored. Restart your iPhone if nanoregistryd still holds the previous compatibility table in memory.")
        case .failure(let error):
            alertMessage = FL("Failed: ") + error.localizedDescription
        }
    }
}

struct WatchPairingTool: View {
    @StateObject private var model = WatchPairingModel()
    @State private var confirmRestore = false

    private var isOverrideActive: Bool {
        (model.activeMaxVersion ?? 0) > 27 || model.activeMinVersion == 1
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: isOverrideActive ? "applewatch.checkmark" : "applewatch")
                        .font(.title2)
                        .foregroundStyle(isOverrideActive ? .green : .secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(isOverrideActive
                             ? FL("Cross-Version Pairing Active")
                             : FL("Stock Pairing Limits Active"))
                            .font(.headline)
                        Text(isOverrideActive
                             ? FL("NanoRegistry compatibility overrides are written on disk.")
                             : FL("iOS enforces strict watchOS version matching during Watch pairing."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)

                if let maxV = model.activeMaxVersion {
                    LabeledContent(FL("Max Compatibility Version"), value: "\(maxV)")
                }
                if let minV = model.activeMinVersion {
                    LabeledContent(FL("Min Compatibility Version"), value: "\(minV)")
                }
            } header: {
                Text(FL("Status"))
            }

            Section {
                Toggle(isOn: $model.unlockNewerWatchOS) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(FL("Pair newer watchOS on current iOS"))
                        Text(FL("Raises maxPairingCompatibilityVersion (iOS 27 default is 27) so you can pair an Apple Watch running newer watchOS without updating your iPhone."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if model.unlockNewerWatchOS {
                    Stepper(value: $model.maxVersion, in: 28...99) {
                        HStack {
                            Text(FL("Target Max Compatibility"))
                            Spacer()
                            Text("\(model.maxVersion)")
                                .font(.body.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text(FL("Newer watchOS"))
            }

            Section {
                Toggle(isOn: $model.unlockLegacyWatches) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(FL("Pair retired / older Apple Watch models"))
                        Text(FL("Lowers minPairingCompatibilityVersion, minPairingCompatibilityVersionWithChipID, and minQuickSwitchCompatibilityVersion to 1 and clears the EOL chip-ID blocklist."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text(FL("Legacy Apple Watch"))
            } footer: {
                Text(FL("Existing paired Watch data is preserved. Reopen the Watch app after tapping Apply (restart your iPhone once if nanoregistryd already cached the compatibility table since boot). Note: major protocol mismatches across very distant watchOS generations may still limit some newer watch faces or sync features."))
            }

            if model.hasBackup {
                Section {
                    Button(role: .destructive) {
                        confirmRestore = true
                    } label: {
                        Label(FL("Restore original Watch pairing settings"), systemImage: "arrow.uturn.backward")
                    }
                    .disabled(model.busy)
                    .confirmationDialog(FL("Restore original Watch pairing settings?"),
                                        isPresented: $confirmRestore,
                                        titleVisibility: .visible) {
                        Button(FL("Restore"), role: .destructive) {
                            Task { await model.restoreOriginal() }
                        }
                        Button(FL("Cancel"), role: .cancel) {}
                    }
                }
            }
        }
        .navigationTitle(FL("Watch Pairing"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(FL("Apply")) {
                    Task { await model.apply() }
                }
                .fontWeight(.semibold)
                .disabled(model.busy || !model.isDirty)
            }
        }
        .task { await model.load() }
        .safeAreaInset(edge: .bottom) {
            PendingApplyBar(isVisible: model.isDirty && !model.busy) {
                Task { await model.apply() }
            }
        }
        .overlay { if model.busy { BusyOverlay(title: model.busyTitle, log: model.log) } }
        .animation(.easeInOut(duration: 0.18), value: model.busy)
        .alert(Brand.name, isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil } }
        )) {
            Button(FL("OK")) { model.alertMessage = nil }
        } message: {
            Text(model.alertMessage ?? "")
        }
    }
}
