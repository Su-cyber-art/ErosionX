// SPDX-License-Identifier: GPL-3.0-only
//
//  AgentBridgeKeepAlive.swift
//  ErosionX
//
//  Permanent silent-audio (.mixWithOthers, 0-volume) background keep-alive engine +
//  ActivityKit Dynamic Island / Lock Screen PIN controller + Darwin IPC listener.
//

import ActivityKit
import AVFoundation
import CoreFoundation
import Foundation
import UIKit

extension Notification.Name {
    static let openDataBridgeFromIsland = Notification.Name("ErosionX.openDataBridgeFromIsland")
}

@MainActor
final class AgentBridgeKeepAliveManager {
    static let shared = AgentBridgeKeepAliveManager()

    private var silentPlayer: AVAudioPlayer?
    private var keepAliveActive = false
    private var interruptionObserver: NSObjectProtocol?
    private var mediaResetObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?
    private var darwinObserversInstalled = false

    private var currentActivity: Activity<DataBridgeActivityAttributes>?
    private var lastPublishedState: DataBridgeActivityAttributes.ContentState?

    private init() {
        installDarwinIntentObserversIfNeeded()
        installTerminateObserver()
    }

    // MARK: - 1. Permanent Non-Intrusive Silent Audio Keep-Alive

    func setPermanentKeepAlive(enabled: Bool) {
        if enabled {
            startSilentAudioIfNeeded()
        } else {
            stopSilentAudio()
        }
    }

    private func startSilentAudioIfNeeded() {
        installAudioObserversIfNeeded()
        if keepAliveActive, let player = silentPlayer, player.isPlaying {
            return
        }
        keepAliveActive = true

        do {
            let session = AVAudioSession.sharedInstance()
            // .mixWithOthers guarantees zero interruption or volume ducking of Music, video apps, or voice chats,
            // and never registers in Control Center / Lock Screen Now Playing.
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            if silentPlayer == nil {
                let wav = Self.makeOneSecondSilentWAV()
                let player = try AVAudioPlayer(data: wav, fileTypeHint: AVFileType.wav.rawValue)
                player.numberOfLoops = -1
                player.volume = 0.0
                player.prepareToPlay()
                silentPlayer = player
            }
            silentPlayer?.volume = 0.0
            _ = silentPlayer?.play()
        } catch {
            // Best-effort; transient failures will retry on next foreground/background transition or interruption end
        }
    }

    func ensurePlayingIfActive() {
        guard keepAliveActive else { return }
        if silentPlayer?.isPlaying != true {
            startSilentAudioIfNeeded()
        }
    }

    private func stopSilentAudio() {
        keepAliveActive = false
        removeAudioObservers()
        if let player = silentPlayer {
            player.stop()
            silentPlayer = nil
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func installAudioObserversIfNeeded() {
        if interruptionObserver == nil {
            interruptionObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: AVAudioSession.sharedInstance(),
                queue: .main
            ) { [weak self] note in
                let rawType = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                Task { @MainActor in
                    guard let self, self.keepAliveActive else { return }
                    if rawType == AVAudioSession.InterruptionType.ended.rawValue {
                        self.startSilentAudioIfNeeded()
                    }
                }
            }
        }
        if mediaResetObserver == nil {
            mediaResetObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.mediaServicesWereResetNotification,
                object: AVAudioSession.sharedInstance(),
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.keepAliveActive else { return }
                    self.silentPlayer = nil
                    self.startSilentAudioIfNeeded()
                }
            }
        }
    }

    private func removeAudioObservers() {
        if let obs = interruptionObserver {
            NotificationCenter.default.removeObserver(obs)
            interruptionObserver = nil
        }
        if let obs = mediaResetObserver {
            NotificationCenter.default.removeObserver(obs)
            mediaResetObserver = nil
        }
    }

    /// Generates a valid 44-byte RIFF/WAVE header + 1s of 8000 Hz mono 16-bit PCM silence (16,044 bytes total).
    private nonisolated static func makeOneSecondSilentWAV() -> Data {
        let sampleRate: UInt32 = 8_000
        let channels: UInt16 = 1
        let bitsPerSample: UInt16 = 16
        let byteRate: UInt32 = sampleRate * UInt32(channels) * UInt32(bitsPerSample / 8)
        let blockAlign: UInt16 = channels * (bitsPerSample / 8)
        let pcmByteCount: UInt32 = byteRate * 1
        let riffChunkSize: UInt32 = 36 + pcmByteCount

        var data = Data(capacity: Int(44 + pcmByteCount))
        func appendASCII(_ s: String) { data.append(contentsOf: s.utf8) }
        func appendU32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        func appendU16(_ v: UInt16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }

        appendASCII("RIFF")
        appendU32(riffChunkSize)
        appendASCII("WAVE")
        appendASCII("fmt ")
        appendU32(16)            // PCM fmt chunk size
        appendU16(1)             // AudioFormat = 1 (PCM)
        appendU16(channels)
        appendU32(sampleRate)
        appendU32(byteRate)
        appendU16(blockAlign)
        appendU16(bitsPerSample)
        appendASCII("data")
        appendU32(pcmByteCount)
        data.append(Data(count: Int(pcmByteCount)))
        return data
    }

    // MARK: - 2. Dynamic Island & Lock Screen Live Activity (ActivityKit)

    func syncLiveActivity(
        isRunning: Bool,
        pin: String,
        port: UInt16,
        lanIP: String?,
        allowWrite: Bool,
        showOnIsland: Bool
    ) {
        guard isRunning && showOnIsland && !pin.isEmpty else {
            endAllLiveActivitiesImmediately()
            return
        }

        let desiredState = DataBridgeActivityAttributes.ContentState(
            pin: pin,
            port: Int(port),
            lanIP: lanIP,
            allowWrite: allowWrite,
            activeConnections: 0,
            isEnglish: LocalizationManager.isEnglish
        )

        if let existing = currentActivity ?? Activity<DataBridgeActivityAttributes>.activities.first,
           existing.activityState == .active {
            currentActivity = existing
            guard lastPublishedState != desiredState else { return }
            lastPublishedState = desiredState
            let content = ActivityContent(state: desiredState, staleDate: nil)
            Task {
                await existing.update(content)
            }
            return
        }

        // Request a new Live Activity (must be initiated while app is not yet background-suspended).
        // SpringBoard automatically hides the host app's own compact Dynamic Island while the app is
        // frontmost, and animates the PIN onto the Dynamic Island the instant the user switches away!
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
              UIApplication.shared.applicationState != .background else {
            return
        }

        do {
            let attrs = DataBridgeActivityAttributes(startedAt: Date())
            let content = ActivityContent(state: desiredState, staleDate: nil)
            let created = try Activity.request(
                attributes: attrs,
                content: content,
                pushType: nil
            )
            currentActivity = created
            lastPublishedState = desiredState
        } catch {
            // Gracefully ignore if PlugIns/*.appex was stripped during third-party resigning (e.g. LiveContainer)
        }
    }

    func endAllLiveActivitiesImmediately() {
        currentActivity = nil
        lastPublishedState = nil
        let activeList = Activity<DataBridgeActivityAttributes>.activities
        guard !activeList.isEmpty else { return }
        for act in activeList {
            Task {
                await act.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    func cleanupOrphanedActivitiesOnLaunch(isServerRunning: Bool) {
        guard !isServerRunning else { return }
        endAllLiveActivitiesImmediately()
    }

    // MARK: - 3. App Termination & Darwin Notification IPC (from Expanded Dynamic Island Buttons)

    private func installTerminateObserver() {
        guard terminateObserver == nil else { return }
        terminateObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            let acts = Activity<DataBridgeActivityAttributes>.activities
            if !acts.isEmpty {
                let sem = DispatchSemaphore(value: 0)
                Task.detached(priority: .userInitiated) {
                    for a in acts {
                        await a.end(nil, dismissalPolicy: .immediate)
                    }
                    sem.signal()
                }
                _ = sem.wait(timeout: .now() + 0.2)
            }
            MainActor.assumeIsolated {
                self?.stopSilentAudio()
            }
        }
    }

    private func installDarwinIntentObserversIfNeeded() {
        guard !darwinObserversInstalled else { return }
        darwinObserversInstalled = true

        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(
            center,
            nil,
            { _, _, _, _, _ in
                Task { @MainActor in
                    guard case .running = AgentBridgeServer.shared.state else { return }
                    AgentBridgeServer.shared.rotatePIN()
                }
            },
            DataBridgeDarwinNotification.rotatePIN as CFString,
            nil,
            .deliverImmediately
        )

        CFNotificationCenterAddObserver(
            center,
            nil,
            { _, _, _, _, _ in
                Task { @MainActor in
                    AgentBridgeServer.shared.stop()
                }
            },
            DataBridgeDarwinNotification.stopBridge as CFString,
            nil,
            .deliverImmediately
        )
    }
}
