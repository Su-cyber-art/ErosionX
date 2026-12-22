// SPDX-License-Identifier: GPL-3.0-only
//
//  StatusBarTool.swift
//

import SwiftUI

struct StatusBarTool: View {
    @EnvironmentObject private var model: StatusBarModel
    @EnvironmentObject private var app: AppModel

    var body: some View {
        List {
            StatusPresets()
            Section {
                Toggle(FL("Carrier name"), isOn: $model.config.carrierOn)
                if model.config.carrierOn {
                    TextField(FL("Carrier text"), text: $model.config.carrier)
                        .textInputAutocapitalization(.never)
                }
                Toggle(FL("Cellular label"), isOn: $model.config.carrierBadgeOn)
                if model.config.carrierBadgeOn {
                    TextField(FL("Label text (empty to hide)"), text: $model.config.carrierBadge)
                        .textInputAutocapitalization(.never)
                }
                Toggle(FL("Second SIM name"), isOn: $model.config.secondaryCarrierOn)
                if model.config.secondaryCarrierOn {
                    TextField(FL("Carrier text"), text: $model.config.secondaryCarrier)
                        .textInputAutocapitalization(.never)
                }
                Toggle(FL("Second SIM label"), isOn: $model.config.secondaryCarrierBadgeOn)
                if model.config.secondaryCarrierBadgeOn {
                    TextField(FL("Label text (empty to hide)"), text: $model.config.secondaryCarrierBadge)
                        .textInputAutocapitalization(.never)
                }
                if model.usesArchive {
                    Picker(FL("Network type"), selection: $model.config.cellularType) {
                        Text("5G").tag(10)
                        Text("5GA").tag(15)
                        Text("5G+").tag(11)
                        Text("5G UW").tag(12)
                        Text("5G UC").tag(13)
                        Text("5GE").tag(7)
                        Text("4G").tag(5)
                        Text("LTE").tag(6)
                        Text("LTE-A").tag(8)
                        Text("LTE+").tag(9)
                        Text("3G").tag(4)
                        Text("EDGE").tag(3)
                        Text("GPRS").tag(2)
                        Text("1x").tag(1)
                        Text(FL("Satellite")).tag(14)
                        Text(FL("None")).tag(0)
                    }
                }
            } header: {
                Text(FL("Carrier"))
            } footer: {
                if model.usesArchive {
                    Text(FL("Override the cellular name and SIM label shown in the status bar. Leave the label empty to hide it. On iOS 27+, enabling an override for a SIM replaces its entire cellular entry."))
                } else {
                    Text(FL("Override the cellular name and SIM label shown in the status bar. Leave the label empty to hide it. The second SIM only appears on a dual-SIM device."))
                }
            }

            Section {
                Toggle(FL("Clock text"), isOn: $model.config.timeOn)
                if model.config.timeOn {
                    TextField(FL("Clock text"), text: $model.config.time)
                }
            }

            Section {
                Toggle(FL("Battery percentage"), isOn: $model.config.batteryOn)
                if model.config.batteryOn {
                    Stepper(value: $model.config.battery, in: 0...100) {
                        LabeledContent(FL("Shown value"), value: "\(model.config.battery)%")
                    }
                }
            }

            Section {
                Toggle(FL("Cellular bars"), isOn: $model.config.gsmOn)
                if model.config.gsmOn {
                    Stepper(value: $model.config.gsmBars, in: 0...4) {
                        LabeledContent(FL("Bars"), value: "\(model.config.gsmBars)")
                    }
                }
                Toggle(FL("Second SIM bars"), isOn: $model.config.secondaryGsmOn)
                if model.config.secondaryGsmOn {
                    Stepper(value: $model.config.secondaryGsmBars, in: 0...4) {
                        LabeledContent(FL("Bars"), value: "\(model.config.secondaryGsmBars)")
                    }
                }
                Toggle(FL("Wi-Fi bars"), isOn: $model.config.wifiOn)
                if model.config.wifiOn {
                    Stepper(value: $model.config.wifiBars, in: 0...3) {
                        LabeledContent(FL("Bars"), value: "\(model.config.wifiBars)")
                    }
                }
            }

            if model.usesArchive {
                Section(FL("Hide Icons")) {
                    Toggle(FL("Hide VPN"), isOn: $model.config.hideVPN)
                    Toggle(FL("Hide Location"), isOn: $model.config.hideLocation)
                    Toggle(FL("Hide Rotation Lock"), isOn: $model.config.hideRotationLock)
                    Toggle(FL("Hide Alarm"), isOn: $model.config.hideAlarm)
                    Toggle(FL("Hide Silent Bell"), isOn: $model.config.hideRingerSilence)
                    Toggle(FL("Hide Focus"), isOn: $model.config.hideQuietMode)
                    Toggle(FL("Hide Bluetooth"), isOn: $model.config.hideBluetooth)
                }
            }

            Section {
                Button(role: .destructive) {
                    Task { await model.restoreOriginal() }
                } label: {
                    Label(FL("Restore original status bar"), systemImage: "arrow.uturn.backward")
                }
                .disabled(model.busy)
            }
        }
        .navigationTitle(FL("Status Bar"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(FL("Apply")) { Task { await model.apply() } }
                    .fontWeight(.semibold)
                    .disabled(model.busy || !model.canApply)
            }
        }
        .overlay { if model.busy { BusyOverlay(title: model.busyTitle, log: model.log) } }
        .animation(.easeInOut(duration: 0.18), value: model.busy)
        .alert(Brand.name, isPresented: Binding(
            get: { model.alertMessage != nil },
            set: { if !$0 { model.alertMessage = nil } }
        )) {
            if model.offerRespring {
                Button(FL("Refresh SpringBoard")) { model.alertMessage = nil; model.offerRespring = false; app.respring() }
                Button(FL("Later"), role: .cancel) { model.alertMessage = nil; model.offerRespring = false }
            } else {
                Button(FL("OK")) { model.alertMessage = nil }
            }
        } message: {
            Text(model.alertMessage ?? "")
        }
    }
}
