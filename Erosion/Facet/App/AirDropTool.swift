// SPDX-License-Identifier: GPL-3.0-only
//
//  AirDropTool.swift
//  Removes the 10-minute "Everyone" timeout on AirDrop across all regions
//  (including CN / GreenTea devices) by setting OverrideTimeLimitEveryoneMode
//  in com.apple.sharingd.plist (_SFDeviceTimeLimitEveryoneMode in Sharing).
//

import SwiftUI
import Combine

@MainActor
final class AirDropModel: ObservableObject {
    nonisolated static let overrideKey = "OverrideTimeLimitEveryoneMode"
    nonisolated static let discoverableKey = "DiscoverableMode"

    @Published var unlimitedEveryone = false
    @Published var setEveryoneNow = false
    @Published var currentDiscoverable = ""
    @Published var diskUnlimited = false
    @Published var hasBackup = false
    @Published var busy = false
    @Published var busyTitle = ""
    @Published var log: [String] = []
    @Published var alertMessage: String?

    private var baselineUnlimited = false
    private var baselineSetEveryone = false

    var isDirty: Bool {
        unlimitedEveryone != baselineUnlimited || (unlimitedEveryone && setEveryoneNow != baselineSetEveryone)
    }

    func load() async {
        let store = PlistStore.shared
        let snap = await Task.detached { () -> (Bool, String, Bool) in
            let dict = store.dictionary(for: .sharingd)
            let unlim = (dict[Self.overrideKey] as? NSNumber)?.boolValue == true
            let mode = (dict[Self.discoverableKey] as? String) ?? ""
            let bak = store.hasBackup(.sharingd)
            return (unlim, mode, bak)
        }.value
        diskUnlimited = snap.0
        unlimitedEveryone = snap.0
        baselineUnlimited = snap.0
        currentDiscoverable = snap.1
        setEveryoneNow = (snap.1 == "Everyone")
        baselineSetEveryone = setEveryoneNow
        hasBackup = snap.2
    }

    func apply() async {
        guard !busy else { return }
        busy = true
        busyTitle = FL("Applying changes…")
        log = []
        let collector = LineCollector(tag: "airdrop")
        let wantUnlimited = unlimitedEveryone
        let wantEveryoneMode = unlimitedEveryone && setEveryoneNow
        let prevEveryoneMode = baselineSetEveryone
        let store = PlistStore.shared

        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do {
                var changes: [String: Any?] = [:]
                if wantUnlimited {
                    changes.updateValue(true, forKey: Self.overrideKey)
                    if wantEveryoneMode {
                        changes.updateValue("Everyone", forKey: Self.discoverableKey)
                    }
                } else {
                    changes.updateValue(nil, forKey: Self.overrideKey)
                    if prevEveryoneMode && !wantEveryoneMode {
                        // Leave user's current DiscoverableMode untouched when turning off override
                    }
                }
                _ = try store.write(.sharingd, changes: changes, log: { collector.add($0) })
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
            alertMessage = FL("AirDrop settings applied and active immediately — no reboot or respring is needed.")
        case .failure(let error):
            alertMessage = FL("Failed: ") + error.localizedDescription
        }
    }

    func restoreOriginal() async {
        guard !busy else { return }
        busy = true
        busyTitle = FL("Restoring…")
        log = []
        let collector = LineCollector(tag: "airdrop")
        let store = PlistStore.shared
        let result: Result<Void, Error> = await Task.detached(priority: .userInitiated) {
            do {
                _ = try store.restore(.sharingd, log: { collector.add($0) })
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
            alertMessage = FL("Original AirDrop settings restored and active immediately.")
        case .failure(let error):
            alertMessage = FL("Failed: ") + error.localizedDescription
        }
    }
}

struct AirDropTool: View {
    @StateObject private var model = AirDropModel()
    @State private var confirmRestore = false

    private var localizedDiscoverableMode: String {
        switch model.currentDiscoverable {
        case "Everyone": return FL("Everyone")
        case "Contacts Only": return FL("Contacts Only")
        case "Off": return FL("Receiving Off")
        case "": return FL("System Default")
        default: return model.currentDiscoverable
        }
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: model.diskUnlimited ? "checkmark.seal.fill" : "clock.badge.exclamationmark")
                        .font(.title2)
                        .foregroundStyle(model.diskUnlimited ? .green : .orange)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.diskUnlimited
                             ? FL("Permanent “Everyone” Enabled")
                             : FL("10-Minute Limit Active"))
                            .font(.headline)
                        Text(model.diskUnlimited
                             ? FL("AirDrop will stay on “Everyone” without reverting after 10 minutes.")
                             : FL("iOS automatically reverts “Everyone” back to “Contacts Only” after 10 minutes."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)

                LabeledContent(FL("Current AirDrop Mode"), value: localizedDiscoverableMode)
            } header: {
                Text(FL("Status"))
            }

            Section {
                Toggle(isOn: $model.unlimitedEveryone) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(FL("Keep AirDrop on “Everyone” permanently"))
                        Text(FL("Writes OverrideTimeLimitEveryoneMode = true to com.apple.sharingd.plist. Works on all devices including Mainland China (CN) models."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if model.unlimitedEveryone {
                    Toggle(isOn: $model.setEveryoneNow) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(FL("Also switch receiving mode to “Everyone”"))
                            Text(FL("Sets DiscoverableMode to Everyone immediately so AirDrop stays open without manual toggling."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text(FL("AirDrop Enhancement"))
            } footer: {
                Text(FL("Takes effect immediately upon tapping Apply — sharingd reads this setting live without requiring a reboot or respring."))
            }

            if model.hasBackup {
                Section {
                    Button(role: .destructive) {
                        confirmRestore = true
                    } label: {
                        Label(FL("Restore original AirDrop settings"), systemImage: "arrow.uturn.backward")
                    }
                    .disabled(model.busy)
                    .confirmationDialog(FL("Restore original AirDrop settings?"),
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
        .navigationTitle(FL("AirDrop"))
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
