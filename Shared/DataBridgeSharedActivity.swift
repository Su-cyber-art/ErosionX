// SPDX-License-Identifier: GPL-3.0-only
//
//  DataBridgeSharedActivity.swift
//  ErosionX
//
//  Shared ActivityKit attributes & LiveActivityIntents compiled into both Erosion and ErosionBridgeWidget.
//

import ActivityKit
import AppIntents
import CoreFoundation
import Foundation

nonisolated enum DataBridgeDarwinNotification {
    static let rotatePIN = "com.altion.ErosionX.databridge.rotatePIN"
    static let stopBridge = "com.altion.ErosionX.databridge.stop"

    static func post(_ name: String) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(center, CFNotificationName(name as CFString), nil, nil, true)
    }
}

nonisolated struct DataBridgeActivityAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public var pin: String
        public var port: Int
        public var lanIP: String?
        public var allowWrite: Bool
        public var activeConnections: Int
        public var isEnglish: Bool

        public init(
            pin: String,
            port: Int,
            lanIP: String?,
            allowWrite: Bool,
            activeConnections: Int,
            isEnglish: Bool
        ) {
            self.pin = pin
            self.port = port
            self.lanIP = lanIP
            self.allowWrite = allowWrite
            self.activeConnections = activeConnections
            self.isEnglish = isEnglish
        }
    }

    public var startedAt: Date

    public init(startedAt: Date = Date()) {
        self.startedAt = startedAt
    }
}

nonisolated struct RotateDataBridgePINIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Rotate Data Bridge PIN"
    static let openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        DataBridgeDarwinNotification.post(DataBridgeDarwinNotification.rotatePIN)
        return .result()
    }
}

nonisolated struct StopDataBridgeIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop Data Bridge"
    static let openAppWhenRun: Bool = false

    init() {}

    func perform() async throws -> some IntentResult {
        DataBridgeDarwinNotification.post(DataBridgeDarwinNotification.stopBridge)
        return .result()
    }
}
