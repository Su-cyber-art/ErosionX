// SPDX-License-Identifier: GPL-3.0-only
//
//  PlistStore.swift
//  Direct preference edits with per-key snapshots. Never replace the entire
//  domain with a backup: other settings may have changed in the meantime.

import Foundation
import Darwin

nonisolated enum PlistActivation: Hashable {
    case immediate
    case relaunchApp(String)
    case respring
    case rebootDaemon
}

nonisolated enum PlistDomain: String, CaseIterable {
    case springboard = "com.apple.springboard"
    case globalPreferences = ".GlobalPreferences"
    case uiKit = "com.apple.UIKit"
    case camera = "com.apple.camera"
    case coreAnimation = "com.apple.coreanimation"
    case pasteboard = "com.apple.Pasteboard"
    case accessibility = "com.apple.Accessibility"
    case safari = "com.apple.mobilesafari"
    case softwareUpdateServices = "com.apple.softwareupdateservicesd"
    case mobileSoftwareUpdate = "com.apple.MobileSoftwareUpdate"
    case sharingd = "com.apple.sharingd"
    case nanoRegistry = "com.apple.NanoRegistry"
    case coreMotion = "com.apple.coremotion"
    case chronod = "com.apple.chronod"

    var fileName: String { rawValue + ".plist" }

    var activation: PlistActivation {
        switch self {
        case .sharingd, .softwareUpdateServices, .mobileSoftwareUpdate, .accessibility:
            return .immediate
        case .camera:
            return .relaunchApp("Camera")
        case .safari:
            return .relaunchApp("Safari")
        case .springboard, .globalPreferences, .uiKit, .coreAnimation, .chronod:
            return .respring
        case .nanoRegistry, .pasteboard, .coreMotion:
            return .rebootDaemon
        }
    }

    var darwinNotifications: [String] {
        switch self {
        case .sharingd:
            return ["com.apple.Sharing.prefsChanged"]
        case .softwareUpdateServices, .mobileSoftwareUpdate:
            return ["SUPreferencesChangedNotification", "SUPreferencesChangedNotificationAutoUpdate"]
        case .accessibility:
            return [
                "com.apple.accessibility.cache.ax",
                "com.apple.accessibility.cache.ast",
                "com.apple.accessibility.cache.back.tap.enabled",
            ]
        default:
            return []
        }
    }
}

nonisolated enum PlistStoreError: LocalizedError {
    case io(String)
    var errorDescription: String? {
        switch self {
        case .io(let s): return FL("Read/write failed: ") + s
        }
    }
}

nonisolated final class PlistStore {
    static let shared = PlistStore()

    let accessMethod = "hotd0g · Library/Preferences"
    private let recordKey = "Facet.prefs.written.v1"
    private let inPlaceBackupDir = "/private/var/mobile/Library/SpringBoard/.facet-prefs"

    private typealias CFPreferencesFlushFn = @convention(c) (CFString, CFString) -> Void

    private static let cfPrefsFlushFn: CFPreferencesFlushFn? = {
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let sym = dlsym(rtldDefault, "_CFPreferencesFlushCachesForIdentifier") else {
            return nil
        }
        return unsafeBitCast(sym, to: CFPreferencesFlushFn.self)
    }()

    /// Forces `cfprefsd` (`handleFlushSourceForDomainMessage:`, XPC op 4 — unguarded
    /// for all sandboxed clients) to synchronously flush any pending dirty changes to
    /// disk, clear its in-memory `_plist` cache and cached fd, and bump the domain's
    /// shared-memory generation counter so running processes reload from disk.
    func flushPreferencesDaemon(for domain: PlistDomain) {
        guard let flush = Self.cfPrefsFlushFn else { return }
        if domain == .globalPreferences {
            flush(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser)
        } else {
            flush(domain.rawValue as CFString, kCFPreferencesCurrentUser)
        }
    }

    // MARK: - Keys Facet has written (for restore)

    private func recordedKeys(_ domain: PlistDomain) -> [String] {
        let map = UserDefaults.standard.dictionary(forKey: recordKey) as? [String: [String]] ?? [:]
        return map[domain.rawValue] ?? []
    }

    private func legacySnapshotURL(_ domain: PlistDomain) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Facet/PreferenceBackups")
            .appendingPathComponent(domain.fileName)
    }

    private func snapshotPath(_ domain: PlistDomain) -> String {
        inPlaceBackupDir + "/" + domain.rawValue + ".snapshot.plist"
    }

    private func migrateLegacyIfNeeded(_ domain: PlistDomain) {
        let legacy = legacySnapshotURL(domain)
        guard FileManager.default.fileExists(atPath: legacy.path),
              let data = try? Data(contentsOf: legacy) else { return }
        let dest = snapshotPath(domain)
        if !Hotd0g.fileExists(dest) {
            try? Hotd0g.ensureDirectory(inPlaceBackupDir)
            try? Hotd0g.writeCreating(dest, data)
        }
        if Hotd0g.fileExists(dest) {
            try? FileManager.default.removeItem(at: legacy)
        }
    }

    /// An empty array records an originally absent key. A single element preserves
    /// its exact plist value, including an explicit false or an empty collection.
    private func originals(_ domain: PlistDomain) throws -> [String: [Any]] {
        migrateLegacyIfNeeded(domain)
        let path = snapshotPath(domain)
        let url = URL(fileURLWithPath: path)
        guard let data = try Hotd0g.readOptional(path) else {
            return [:]
        }
        guard let values = try StoredFile.dictionary(data, at: url) as? [String: [Any]],
              !values.isEmpty, values.values.allSatisfy({ $0.count <= 1 }) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        return values
    }

    private func snapshot(_ domain: PlistDomain, keys: [String], current: [String: Any]) throws {
        var saved = (try? originals(domain)) ?? [:]
        let legacy = Set(recordedKeys(domain))
        for key in legacy where saved[key] == nil {
            saved[key] = []
        }
        for key in keys where saved[key] == nil {
            saved[key] = current[key].map { [$0] } ?? []
        }
        guard !saved.isEmpty else {
            return
        }
        try Hotd0g.ensureDirectory(inPlaceBackupDir)
        let bytes = try PropertyListSerialization.data(fromPropertyList: saved, format: .binary, options: 0)
        try Hotd0g.writeCreating(snapshotPath(domain), bytes)
    }

    func backupDate(_ domain: PlistDomain) -> Date? {
        migrateLegacyIfNeeded(domain)
        return Hotd0g.modificationDate(snapshotPath(domain))
    }

    private func clearRecorded(_ domain: PlistDomain) {
        var map = UserDefaults.standard.dictionary(forKey: recordKey) as? [String: [String]] ?? [:]
        map.removeValue(forKey: domain.rawValue)
        UserDefaults.standard.set(map, forKey: recordKey)
    }

    // MARK: - Direct system plist I/O via hotd0g

    /// Reads the real system preference file under `/private/var/mobile/Library/Preferences/`.
    /// We must NOT use `CFPreferencesCopyAppValue` / `CFPreferencesSetAppValue` for
    /// `com.apple.springboard`, because iOS redirects sandboxed app-domain calls to
    /// the app's own container plist where SpringBoard never reads them.
    func value(forKey key: String, domain: PlistDomain) -> Any? {
        readDiskDictionary(domain)?[key]
    }

    /// Reads the entire preference dictionary once (avoids repeated hotd0g grants during load).
    func dictionary(for domain: PlistDomain) -> [String: Any] {
        readDiskDictionary(domain) ?? [:]
    }

    func allKeys(_ domain: PlistDomain) -> [String] {
        Array(dictionary(for: domain).keys).sorted()
    }

    private func readDiskDictionary(_ domain: PlistDomain) -> [String: Any]? {
        guard (try? Hotd0g.grant("/private/var/mobile/Library")) != nil else { return nil }
        flushPreferencesDaemon(for: domain)
        let path = "/private/var/mobile/Library/Preferences/" + domain.fileName
        guard let data = FileManager.default.contents(atPath: path),
              let obj = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let parsed = obj as? [String: Any] else { return nil }
        return parsed
    }

    func hasBackup(_ domain: PlistDomain) -> Bool {
        migrateLegacyIfNeeded(domain)
        return !recordedKeys(domain).isEmpty || Hotd0g.fileExists(snapshotPath(domain))
    }

    // MARK: - Write

    /// Applies `changes` directly to `/private/var/mobile/Library/Preferences/<domain>.plist`.
    /// `cfprefsd` watches preference vnodes via `respondToFileWrittenToBehindOurBack` and reloads
    /// modified plists automatically; for daemons that also listen to Darwin notifications we post
    /// them right after verification.
    @discardableResult
    func write(_ domain: PlistDomain, changes: [String: Any?], log: (String) -> Void) throws -> Bool {
        guard !changes.isEmpty else { return false }
        for (key, value) in changes {
            FacetLog.shared.append("[prefs] set \(key) = \(value.map { "\($0)" } ?? "<remove>") in \(domain.fileName)")
        }
        try writeFileFallback(domain, changes: changes, captureOriginals: true, log: log)
        return domain.activation == .respring
    }

    private func postDarwinNotifications(for domain: PlistDomain) {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        for name in domain.darwinNotifications {
            CFNotificationCenterPostNotification(center, CFNotificationName(name as CFString), nil, nil, true)
        }
    }

    /// Writes the plist file directly after granting `/private/var/mobile/Library`.
    private func writeFileFallback(_ domain: PlistDomain, changes: [String: Any?],
                                   captureOriginals: Bool, log: (String) -> Void) throws {
        do {
            try Hotd0g.grant("/private/var/mobile/Library")
        } catch let err as Hotd0gError {
            throw err
        } catch {
            throw PlistStoreError.io("Library grant failed: \(error.localizedDescription)")
        }
        let path = "/private/var/mobile/Library/Preferences/" + domain.fileName
        let url = URL(fileURLWithPath: path)
        // Flush cfprefsd before reading so any pending dirty keys in memory are
        // committed to disk first and cfprefsd drops its cached _plist / fd.
        flushPreferencesDaemon(for: domain)
        let existing = try Hotd0g.readOptional(path) ?? (try StoredFile.readIfPresent(url))
        var dict = try existing.map { try StoredFile.dictionary($0, at: url) } ?? [:]
        if captureOriginals {
            try snapshot(domain, keys: Array(changes.keys), current: dict)
        }
        for (key, value) in changes {
            if let value {
                dict[key] = value
            } else {
                dict.removeValue(forKey: key)
            }
        }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0),
              data.starts(with: Data("bplist00".utf8)),
              (try? StoredFile.dictionary(data, at: url)) != nil else {
            throw PlistStoreError.io("could not encode valid binary plist for \(domain.fileName)")
        }
        do {
            try Hotd0g.writeVerified(path, data, creating: true)
        } catch {
            throw PlistStoreError.io("\(domain.fileName) write/verify failed: \(error.localizedDescription)")
        }
        // Flush cfprefsd again after the verified disk write to clear any race-read
        // cache and increment the domain's shmem generation counter.
        flushPreferencesDaemon(for: domain)
        if domain == .globalPreferences, let probeKey = changes.keys.first {
            _ = CFPreferencesCopyValue(
                probeKey as CFString,
                kCFPreferencesAnyApplication,
                kCFPreferencesCurrentUser,
                kCFPreferencesAnyHost
            )
        }
        postDarwinNotifications(for: domain)
        FacetLog.shared.append("[prefs] wrote + verified + synced cfprefsd for \(changes.count) key(s) in \(domain.fileName)")
        log("wrote + verified + synced cfprefsd (\(changes.count) key(s)) in \(domain.fileName)")
    }

    // MARK: - Restore

    /// Legacy installations recorded key names only. Preserve their removal
    /// behavior and restore exact pre-edit values for newly tracked keys.
    @discardableResult
    func restore(_ domain: PlistDomain, log: (String) -> Void) throws -> Bool {
        let saved = try originals(domain)
        var changes: [String: Any?] = [:]
        for key in recordedKeys(domain) {
            changes.updateValue(nil, forKey: key)
        }
        for (key, values) in saved {
            changes.updateValue(values.first, forKey: key)
        }
        guard !changes.isEmpty else {
            return false
        }
        try writeFileFallback(domain, changes: changes, captureOriginals: false, log: log)
        if !saved.isEmpty {
            try? Hotd0g.remove(snapshotPath(domain))
        }
        clearRecorded(domain)
        return domain.activation == .respring
    }

    // MARK: - Diagnostics

    func diagnostics() -> String {
        var lines: [String] = ["access: \(accessMethod)"]
        for domain in PlistDomain.allCases {
            let saved = (try? originals(domain)) ?? [:]
            let recorded = Set(recordedKeys(domain)).union(saved.keys).sorted()
            lines.append("\(domain.rawValue): written=\(recorded.count)")
            var sample: [String] = []
            for key in recorded.prefix(6) {
                if let v = value(forKey: key, domain: domain) { sample.append("\(key)=\(v)") }
            }
            if !sample.isEmpty { lines.append("   " + sample.joined(separator: ", ")) }
        }
        return lines.joined(separator: "\n")
    }
}
