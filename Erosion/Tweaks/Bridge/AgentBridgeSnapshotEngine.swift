// SPDX-License-Identifier: GPL-3.0-only
//
//  AgentBridgeSnapshotEngine.swift
//  ErosionX
//
//  Container/path resolver, credential redactor, lossless Plist-to-JSON decoder & key-path writer,
//  in-place F_FULLFSYNC file mutator with automatic .erosionx.bak backup/rollback, ad-lock/chmod
//  controller, SQLite snapshot & guarded write engine, and in-memory A/B file + Plist diff engine.
//

import Foundation
import CoreFoundation
import CryptoKit
import SQLite3
import Darwin

// MARK: - Data Models

nonisolated struct BridgeDeviceInfoResponse: Codable, Sendable {
    let ok: Bool
    let appName: String
    let bundleIdentifier: String
    let appVersion: String
    let appBuild: String
    let machine: String
    let osVersion: String
    let osBuild: String
    let exploitRoute: String
    let readOnly: Bool
    let allowWrite: Bool
    let autoBackup: Bool
    let csstoreLoaded: Bool
    let csstoreLayout: String
    let csstoreAppCount: Int
    let snapshotCount: Int
}

nonisolated struct BridgeContainerEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String { path }
    let kind: String          // "app" | "group" | "plugin" | "daemon" | "system"
    let identifier: String    // bundleID / groupID / label
    let displayName: String
    let uuid: String
    let path: String
}

nonisolated struct BridgeFileEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String { path }
    let name: String
    let path: String
    let kind: String          // "dir" | "file" | "symlink" | "other"
    let size: Int64
    let mtime: Double
    let modeOctal: String
    let hasBackup: Bool
    let isAdLocked: Bool
}

nonisolated struct BridgePlistKeyDiff: Codable, Identifiable, Hashable, Sendable {
    var id: String { "\(relativeFile)::\(keyPath)" }
    let relativeFile: String
    let fullPath: String
    let keyPath: String
    let changeKind: String    // "added" | "removed" | "modified"
    let oldValue: String
    let newValue: String
}

nonisolated struct BridgeFileDiffEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String { "\(changeKind)::\(relativePath)" }
    let changeKind: String    // "added" | "removed" | "modified"
    let relativePath: String
    let fullPath: String
    let itemKind: String      // "dir" | "file" | "symlink"
    let oldSize: Int64?
    let newSize: Int64?
    let mtimeDeltaSec: Double?
}

nonisolated struct BridgeSnapshotMeta: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let label: String
    let rootPath: String
    let createdAtISO: String
    let createdAtUnix: Double
    let entryCount: Int
    let parsedPlistCount: Int
    let maxDepth: Int
}

nonisolated struct BridgeSnapshotDiffReport: Codable, Sendable {
    let baseSnapshot: BridgeSnapshotMeta
    let comparedAtISO: String
    let targetPath: String
    let elapsedMs: Int
    let addedCount: Int
    let removedCount: Int
    let modifiedCount: Int
    let plistKeyDiffCount: Int
    let addedFiles: [BridgeFileDiffEntry]
    let removedFiles: [BridgeFileDiffEntry]
    let modifiedFiles: [BridgeFileDiffEntry]
    let plistDiffs: [BridgePlistKeyDiff]
}

// MARK: - Internal Snapshot Storage

nonisolated private struct BridgeRecordedNode: Sendable {
    let relativePath: String
    let fullPath: String
    let kind: String
    let size: Int64
    let mtimeSec: Int
    let mtimeNsec: Int
    let sha256Hex: String?
}

nonisolated private struct BridgeRecordedSnapshot: Sendable {
    let meta: BridgeSnapshotMeta
    let nodes: [String: BridgeRecordedNode]
    let plists: [String: [String: String]]
    let estimatedBytes: Int
}

nonisolated final class AgentBridgeSnapshotStore: @unchecked Sendable {
    static let shared = AgentBridgeSnapshotStore()

    private let lock = NSLock()
    private var orderedIDs: [String] = []
    private var storage: [String: BridgeRecordedSnapshot] = [:]
    private let maxSnapshots = 8
    private let maxTotalEstimatedBytes = 32 * 1024 * 1024

    private init() {}

    func listSnapshots() -> [BridgeSnapshotMeta] {
        lock.lock()
        defer { lock.unlock() }
        return orderedIDs.reversed().compactMap { storage[$0]?.meta }
    }

    func latestSnapshot(forRootPath rootPath: String? = nil) -> BridgeSnapshotMeta? {
        lock.lock()
        defer { lock.unlock() }
        if let rootPath {
            let canon = AgentBridgeInspector.canonicalPrivatePath(rootPath)
            for id in orderedIDs.reversed() {
                if let snap = storage[id], AgentBridgeInspector.canonicalPrivatePath(snap.meta.rootPath) == canon {
                    return snap.meta
                }
            }
        }
        guard let last = orderedIDs.last else { return nil }
        return storage[last]?.meta
    }

    func clearAll() {
        lock.lock()
        orderedIDs.removeAll()
        storage.removeAll()
        lock.unlock()
    }

    func captureSnapshot(
        rootPath: String,
        label: String?,
        maxDepth: Int = 5,
        includePlists: Bool = true
    ) throws -> BridgeSnapshotMeta {
        let canonicalRoot = AgentBridgeInspector.canonicalPrivatePath(rootPath)
        if let blocked = AgentBridgeInspector.sensitiveBlockReason(forPath: canonicalRoot) {
            throw NSError(domain: "ErosionX.Bridge", code: 403, userInfo: [NSLocalizedDescriptionKey: blocked])
        }

        let clampedDepth = max(1, min(maxDepth, 7))
        let captured = try Self.scanTree(
            rootPath: canonicalRoot,
            maxDepth: clampedDepth,
            includePlists: includePlists
        )

        let id = Self.generateShortID(preferredLabel: label)
        let now = Date()
        let iso = ISO8601DateFormatter().string(from: now)
        let meta = BridgeSnapshotMeta(
            id: id,
            label: (label?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? label! : id,
            rootPath: canonicalRoot,
            createdAtISO: iso,
            createdAtUnix: now.timeIntervalSince1970,
            entryCount: captured.nodes.count,
            parsedPlistCount: captured.plists.count,
            maxDepth: clampedDepth
        )
        let record = BridgeRecordedSnapshot(
            meta: meta,
            nodes: captured.nodes,
            plists: captured.plists,
            estimatedBytes: captured.estimatedBytes
        )

        lock.lock()
        storage[id] = record
        orderedIDs.removeAll { $0 == id }
        orderedIDs.append(id)
        while orderedIDs.count > maxSnapshots || currentEstimatedBytesLocked() > maxTotalEstimatedBytes {
            guard orderedIDs.count > 1 else { break }
            let oldest = orderedIDs.removeFirst()
            storage.removeValue(forKey: oldest)
        }
        lock.unlock()
        return meta
    }

    func diffAgainstLive(baseID: String?, includePlists: Bool = true) throws -> BridgeSnapshotDiffReport {
        let t0 = CFAbsoluteTimeGetCurrent()
        let base: BridgeRecordedSnapshot = try {
            lock.lock()
            defer { lock.unlock() }
            if let baseID, !baseID.isEmpty {
                if let exact = storage[baseID] { return exact }
                if let byLabel = orderedIDs.reversed().compactMap({ storage[$0] }).first(where: { $0.meta.label == baseID }) {
                    return byLabel
                }
                throw NSError(domain: "ErosionX.Bridge", code: 404, userInfo: [
                    NSLocalizedDescriptionKey: "Snapshot '\(baseID)' not found"
                ])
            }
            guard let lastID = orderedIDs.last, let latest = storage[lastID] else {
                throw NSError(domain: "ErosionX.Bridge", code: 404, userInfo: [
                    NSLocalizedDescriptionKey: "No baseline snapshot captured yet"
                ])
            }
            return latest
        }()

        if base.meta.rootPath.hasPrefix("/private/var/mobile/Library/Preferences") {
            AgentBridgeMutator.flushAllCFPreferences()
        }

        let live = try Self.scanTree(
            rootPath: base.meta.rootPath,
            maxDepth: base.meta.maxDepth,
            includePlists: includePlists
        )

        var added: [BridgeFileDiffEntry] = []
        var removed: [BridgeFileDiffEntry] = []
        var modified: [BridgeFileDiffEntry] = []
        var plistDiffs: [BridgePlistKeyDiff] = []

        for (rel, newNode) in live.nodes {
            if let oldNode = base.nodes[rel] {
                let changed: Bool
                if let oldSHA = oldNode.sha256Hex, let newSHA = newNode.sha256Hex {
                    changed = (oldSHA != newSHA)
                } else {
                    changed = (oldNode.size != newNode.size)
                        || (oldNode.mtimeSec != newNode.mtimeSec)
                        || (oldNode.mtimeNsec != newNode.mtimeNsec)
                        || (oldNode.kind != newNode.kind)
                }
                if changed {
                    let oldTime = Double(oldNode.mtimeSec) + Double(oldNode.mtimeNsec) / 1_000_000_000.0
                    let newTime = Double(newNode.mtimeSec) + Double(newNode.mtimeNsec) / 1_000_000_000.0
                    modified.append(BridgeFileDiffEntry(
                        changeKind: "modified",
                        relativePath: rel,
                        fullPath: newNode.fullPath,
                        itemKind: newNode.kind,
                        oldSize: oldNode.size,
                        newSize: newNode.size,
                        mtimeDeltaSec: ((newTime - oldTime) * 100).rounded() / 100.0
                    ))
                }
            } else {
                added.append(BridgeFileDiffEntry(
                    changeKind: "added",
                    relativePath: rel,
                    fullPath: newNode.fullPath,
                    itemKind: newNode.kind,
                    oldSize: nil,
                    newSize: newNode.size,
                    mtimeDeltaSec: nil
                ))
            }
        }

        for (rel, oldNode) in base.nodes where live.nodes[rel] == nil {
            removed.append(BridgeFileDiffEntry(
                changeKind: "removed",
                relativePath: rel,
                fullPath: oldNode.fullPath,
                itemKind: oldNode.kind,
                oldSize: oldNode.size,
                newSize: nil,
                mtimeDeltaSec: nil
            ))
        }

        if includePlists {
            let allPlistPaths = Set(base.plists.keys).union(live.plists.keys).sorted()
            for rel in allPlistPaths {
                let oldMap = base.plists[rel] ?? [:]
                let newMap = live.plists[rel] ?? [:]
                if oldMap == newMap { continue }
                let fullPath = live.nodes[rel]?.fullPath ?? base.nodes[rel]?.fullPath ?? "\(base.meta.rootPath)/\(rel)"
                let allKeys = Set(oldMap.keys).union(newMap.keys).sorted()
                for k in allKeys {
                    let ov = oldMap[k]
                    let nv = newMap[k]
                    if ov == nv { continue }
                    if let ov, let nv {
                        plistDiffs.append(BridgePlistKeyDiff(
                            relativeFile: rel,
                            fullPath: fullPath,
                            keyPath: k,
                            changeKind: "modified",
                            oldValue: ov,
                            newValue: nv
                        ))
                    } else if let nv {
                        plistDiffs.append(BridgePlistKeyDiff(
                            relativeFile: rel,
                            fullPath: fullPath,
                            keyPath: k,
                            changeKind: "added",
                            oldValue: "<absent>",
                            newValue: nv
                        ))
                    } else if let ov {
                        plistDiffs.append(BridgePlistKeyDiff(
                            relativeFile: rel,
                            fullPath: fullPath,
                            keyPath: k,
                            changeKind: "removed",
                            oldValue: ov,
                            newValue: "<absent>"
                        ))
                    }
                    if plistDiffs.count >= 500 { break }
                }
                if plistDiffs.count >= 500 { break }
            }
        }

        added.sort { $0.relativePath < $1.relativePath }
        removed.sort { $0.relativePath < $1.relativePath }
        modified.sort { $0.relativePath < $1.relativePath }

        let elapsedMs = Int(((CFAbsoluteTimeGetCurrent() - t0) * 1000).rounded())
        return BridgeSnapshotDiffReport(
            baseSnapshot: base.meta,
            comparedAtISO: ISO8601DateFormatter().string(from: Date()),
            targetPath: base.meta.rootPath,
            elapsedMs: elapsedMs,
            addedCount: added.count,
            removedCount: removed.count,
            modifiedCount: modified.count,
            plistKeyDiffCount: plistDiffs.count,
            addedFiles: Array(added.prefix(300)),
            removedFiles: Array(removed.prefix(300)),
            modifiedFiles: Array(modified.prefix(300)),
            plistDiffs: plistDiffs
        )
    }

    private func currentEstimatedBytesLocked() -> Int {
        storage.values.reduce(0) { $0 + $1.estimatedBytes }
    }

    private static func generateShortID(preferredLabel: String?) -> String {
        if let raw = preferredLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty,
           raw.count <= 24,
           raw.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) {
            return raw
        }
        return "snap-" + UUID().uuidString.prefix(6).lowercased()
    }

    private static func scanTree(
        rootPath: String,
        maxDepth: Int,
        includePlists: Bool,
        maxEntries: Int = 15_000,
        maxPlistBytesBudget: Int = 14 * 1024 * 1024
    ) throws -> (nodes: [String: BridgeRecordedNode], plists: [String: [String: String]], estimatedBytes: Int) {
        var rootSt = stat()
        guard lstat(rootPath, &rootSt) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [
                NSLocalizedDescriptionKey: "Cannot stat \(rootPath) (errno \(errno))"
            ])
        }

        var nodes: [String: BridgeRecordedNode] = [:]
        var plists: [String: [String: String]] = [:]
        var plistBytesUsed = 0

        let rootFmt = rootSt.st_mode & S_IFMT
        if rootFmt == S_IFREG {
            let name = (rootPath as NSString).lastPathComponent
            var shaHex: String?
            if rootSt.st_size > 0 && rootSt.st_size <= 512 * 1024,
               let data = try? Data(contentsOf: URL(fileURLWithPath: rootPath), options: .mappedIfSafe) {
                shaHex = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                if includePlists, AgentBridgeInspector.looksLikePlist(path: rootPath, data: data),
                   let flat = AgentBridgeInspector.flattenPlistData(data) {
                    plists[name] = flat
                    plistBytesUsed += Int(rootSt.st_size)
                }
            }
            nodes[name] = BridgeRecordedNode(
                relativePath: name,
                fullPath: rootPath,
                kind: "file",
                size: Int64(rootSt.st_size),
                mtimeSec: rootSt.st_mtimespec.tv_sec,
                mtimeNsec: rootSt.st_mtimespec.tv_nsec,
                sha256Hex: shaHex
            )
            return (nodes, plists, plistBytesUsed + 256)
        }

        guard rootFmt == S_IFDIR else {
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "Target path is neither a regular file nor a directory"
            ])
        }

        let cleanRoot = rootPath.hasSuffix("/") && rootPath.count > 1 ? String(rootPath.dropLast()) : rootPath
        var stack: [(dir: String, rel: String, depth: Int)] = [(cleanRoot, "", 0)]

        while let cur = stack.popLast() {
            if nodes.count >= maxEntries { break }
            guard let dir = opendir(cur.dir) else { continue }
            defer { closedir(dir) }

            let dfd = dirfd(dir)
            while let ent = readdir(dir) {
                if nodes.count >= maxEntries { break }
                let name: String = withUnsafePointer(to: &ent.pointee.d_name) { ptr in
                    ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) {
                        String(cString: $0)
                    }
                }
                if name == "." || name == ".." || name.hasSuffix(".erosionx.bak") { continue }

                let relPath = cur.rel.isEmpty ? name : "\(cur.rel)/\(name)"
                let fullPath = "\(cur.dir)/\(name)"
                if AgentBridgeInspector.sensitiveBlockReason(forPath: fullPath) != nil {
                    continue
                }

                var st = stat()
                guard fstatat(dfd, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
                let fmt = st.st_mode & S_IFMT
                let kind: String
                switch fmt {
                case S_IFDIR: kind = "dir"
                case S_IFREG: kind = "file"
                case S_IFLNK: kind = "symlink"
                default: continue
                }

                var shaHex: String?
                if fmt == S_IFREG && st.st_size > 0 && st.st_size <= 512 * 1024 {
                    let lower = name.lowercased()
                    let shouldInspectPlist = includePlists
                        && plistBytesUsed < maxPlistBytesBudget
                        && (lower.hasSuffix(".plist") || lower.hasSuffix(".strings") || cur.dir.contains("/Preferences"))
                    if shouldInspectPlist,
                       let data = try? Data(contentsOf: URL(fileURLWithPath: fullPath), options: .mappedIfSafe) {
                        shaHex = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                        if AgentBridgeInspector.looksLikePlist(path: fullPath, data: data),
                           let flat = AgentBridgeInspector.flattenPlistData(data) {
                            plists[relPath] = flat
                            plistBytesUsed += max(256, flat.count * 64)
                        }
                    }
                }

                nodes[relPath] = BridgeRecordedNode(
                    relativePath: relPath,
                    fullPath: fullPath,
                    kind: kind,
                    size: fmt == S_IFREG ? Int64(st.st_size) : 0,
                    mtimeSec: st.st_mtimespec.tv_sec,
                    mtimeNsec: st.st_mtimespec.tv_nsec,
                    sha256Hex: shaHex
                )

                if fmt == S_IFDIR && cur.depth + 1 < maxDepth {
                    stack.append((fullPath, relPath, cur.depth + 1))
                }
            }
        }

        let estimated = nodes.count * 180 + plistBytesUsed
        return (nodes, plists, estimated)
    }
}

// MARK: - Path, Plist & SQLite Read Inspector

nonisolated enum AgentBridgeInspector {
    private static let blockedPathPrefixes: [String] = [
        "/private/var/Keychains",
        "/var/Keychains",
        "/private/var/wireless/Library/Preferences/com.apple.wifi",
        "/private/var/preferences/SystemConfiguration/com.apple.wifi"
    ]

    private static let blockedExtensions: Set<String> = [
        "p12", "pfx", "key", "pem", "binarycookies"
    ]

    private static let redactedKeyTokens: [String] = [
        "password", "passwd", "secret", "lccertificatedata", "lccertificatepassword",
        "privatekey", "identitytoken", "authtoken", "accesstoken", "refreshtoken", "sessiontoken"
    ]

    static func canonicalPrivatePath(_ raw: String) -> String {
        var p = (raw.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).standardizingPath
        while p.count > 1 && p.hasSuffix("/") {
            p.removeLast()
        }
        if p == "/var" {
            return "/private/var"
        }
        if p.hasPrefix("/var/") {
            return "/private" + p
        }
        return p
    }

    static func sensitiveBlockReason(forPath rawPath: String) -> String? {
        let p = canonicalPrivatePath(rawPath)
        for prefix in blockedPathPrefixes {
            let cp = canonicalPrivatePath(prefix)
            if p == cp || p.hasPrefix(cp + "/") {
                return "Blocked by security guardrail: Keychain & system credential stores are excluded from Agent Bridge."
            }
        }
        let lowerName = (p as NSString).lastPathComponent.lowercased()
        let ext = (lowerName as NSString).pathExtension
        if !ext.isEmpty && blockedExtensions.contains(ext) {
            return "Blocked by security guardrail: certificate/private-key/cookie files (.\(ext)) are excluded from Agent Bridge."
        }
        if lowerName.contains("keychain") && (lowerName.hasSuffix(".db") || lowerName.hasSuffix(".sqlite")) {
            return "Blocked by security guardrail: Keychain database is excluded from Agent Bridge."
        }
        return nil
    }

    static func shouldRedactKey(_ key: String) -> Bool {
        let lower = key.lowercased()
        return redactedKeyTokens.contains { lower.contains($0) }
    }

    static func looksLikePlist(path: String, data: Data) -> Bool {
        if data.count >= 6 && data.starts(with: [0x62, 0x70, 0x6C, 0x69, 0x73, 0x74]) {
            return true
        }
        let ext = (path as NSString).pathExtension.lowercased()
        if ["plist", "strings", "entitlements", "xcprivacy"].contains(ext) {
            return true
        }
        if let head = String(data: data.prefix(96), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) {
            return head.hasPrefix("<?xml") || head.hasPrefix("<!DOCTYPE plist") || head.hasPrefix("<plist")
        }
        return false
    }

    static func decodePlistToJSONObject(_ data: Data) throws -> Any {
        let raw = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return sanitizeForJSON(raw, parentKey: nil)
    }

    static func flattenPlistData(_ data: Data, maxKeys: Int = 2500) -> [String: String]? {
        guard let raw = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) else {
            return nil
        }
        var out: [String: String] = [:]
        func walk(_ val: Any, prefix: String) {
            if out.count >= maxKeys { return }
            if let dict = val as? NSDictionary {
                if dict.count == 0 && !prefix.isEmpty {
                    out[prefix] = "{}"
                    return
                }
                for (kAny, vAny) in dict {
                    let k = String(describing: kAny)
                    let next = prefix.isEmpty ? k : "\(prefix).\(k)"
                    if shouldRedactKey(k) {
                        out[next] = "<REDACTED_SECRET>"
                    } else {
                        walk(vAny, prefix: next)
                    }
                    if out.count >= maxKeys { return }
                }
            } else if let arr = val as? NSArray {
                if arr.count == 0 {
                    out[prefix.isEmpty ? "(root)" : prefix] = "[]"
                } else if arr.count <= 32 {
                    for idx in 0..<arr.count {
                        walk(arr[idx], prefix: "\(prefix)[\(idx)]")
                        if out.count >= maxKeys { return }
                    }
                } else {
                    out[prefix.isEmpty ? "(root)" : prefix] = "[Array count=\(arr.count)]"
                }
            } else {
                out[prefix.isEmpty ? "(root)" : prefix] = scalarSummary(val)
            }
        }
        walk(raw, prefix: "")
        return out
    }

    static func scalarSummary(_ value: Any) -> String {
        if let num = value as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return num.boolValue ? "true" : "false"
            }
            return num.stringValue
        }
        if let str = value as? String {
            return str.count > 240 ? String(str.prefix(240)) + "…" : str
        }
        if let data = value as? Data {
            let sha = SHA256.hash(data: data).prefix(6).map { String(format: "%02x", $0) }.joined()
            return "<Data \(data.count)B sha256:\(sha)>"
        }
        if let date = value as? Date {
            return ISO8601DateFormatter().string(from: date)
        }
        return String(describing: value)
    }

    private static func sanitizeForJSON(_ value: Any, parentKey: String?) -> Any {
        if let parentKey, shouldRedactKey(parentKey) {
            return "<REDACTED_SECRET>"
        }
        if let dict = value as? NSDictionary {
            var out: [String: Any] = [:]
            out.reserveCapacity(dict.count)
            for (kAny, vAny) in dict {
                let k = String(describing: kAny)
                out[k] = sanitizeForJSON(vAny, parentKey: k)
            }
            return out
        }
        if let arr = value as? NSArray {
            return arr.map { sanitizeForJSON($0, parentKey: nil) }
        }
        if let num = value as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return num.boolValue
            }
            let objCType = String(cString: num.objCType)
            if objCType == "d" || objCType == "f" {
                let d = num.doubleValue
                return d.isFinite ? d : String(describing: d)
            }
            return num
        }
        if let str = value as? String {
            return str
        }
        if let date = value as? Date {
            return ISO8601DateFormatter().string(from: date)
        }
        if let data = value as? Data {
            let hexPreview = data.prefix(48).map { String(format: "%02x", $0) }.joined()
            var meta: [String: Any] = [
                "__type": "Data",
                "bytes": data.count,
                "previewHex": hexPreview
            ]
            if data.count <= 2048, let utf8 = String(data: data, encoding: .utf8) {
                meta["utf8"] = utf8
            }
            return meta
        }
        return String(describing: value)
    }

    static func listDirectory(at canonicalPath: String, limit: Int = 2000) throws -> [BridgeFileEntry] {
        if let blocked = sensitiveBlockReason(forPath: canonicalPath) {
            throw NSError(domain: "ErosionX.Bridge", code: 403, userInfo: [NSLocalizedDescriptionKey: blocked])
        }
        guard let dir = opendir(canonicalPath) else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [
                NSLocalizedDescriptionKey: "Cannot open directory \(canonicalPath) (errno \(errno): \(String(cString: strerror(errno))))"
            ])
        }
        defer { closedir(dir) }

        var rawNames = Set<String>()
        var rawStats: [(name: String, st: stat)] = []
        let dfd = dirfd(dir)
        let base = canonicalPath == "/" ? "" : canonicalPath

        while let ent = readdir(dir) {
            if rawStats.count >= limit { break }
            let name: String = withUnsafePointer(to: &ent.pointee.d_name) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) {
                    String(cString: $0)
                }
            }
            if name == "." || name == ".." { continue }
            rawNames.insert(name)
            var st = stat()
            guard fstatat(dfd, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
            rawStats.append((name, st))
        }

        var items: [BridgeFileEntry] = []
        items.reserveCapacity(rawStats.count)
        for (name, st) in rawStats {
            let fmt = st.st_mode & S_IFMT
            let kind: String
            switch fmt {
            case S_IFDIR: kind = "dir"
            case S_IFREG: kind = "file"
            case S_IFLNK: kind = "symlink"
            default: kind = "other"
            }
            let fullPath = "\(base)/\(name)"
            let mtime = Double(st.st_mtimespec.tv_sec) + Double(st.st_mtimespec.tv_nsec) / 1_000_000_000.0
            let permBits = Int(st.st_mode) & 0o7777
            let modeOct = String(format: "%04o", permBits)
            let hasBak = rawNames.contains(name + ".erosionx.bak")
            let isAdLocked: Bool = {
                if fmt == S_IFDIR {
                    var lockSt = stat()
                    return lstat("\(fullPath)/.erosion_adlock", &lockSt) == 0 || (permBits & 0o222) == 0
                }
                return name == ".erosion_adlock"
            }()
            items.append(BridgeFileEntry(
                name: name,
                path: fullPath,
                kind: kind,
                size: fmt == S_IFREG ? Int64(st.st_size) : 0,
                mtime: (mtime * 100).rounded() / 100.0,
                modeOctal: modeOct,
                hasBackup: hasBak,
                isAdLocked: isAdLocked
            ))
        }

        items.sort { lhs, rhs in
            if (lhs.kind == "dir") != (rhs.kind == "dir") {
                return lhs.kind == "dir"
            }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        return items
    }

    static func searchFiles(
        rootPath: String,
        keyword: String,
        maxDepth: Int = 5,
        modifiedWithinSec: Double? = nil,
        limit: Int = 250
    ) throws -> [BridgeFileEntry] {
        if let blocked = sensitiveBlockReason(forPath: rootPath) {
            throw NSError(domain: "ErosionX.Bridge", code: 403, userInfo: [NSLocalizedDescriptionKey: blocked])
        }
        let cleanRoot = rootPath.hasSuffix("/") && rootPath.count > 1 ? String(rootPath.dropLast()) : rootPath
        let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date().timeIntervalSince1970
        let clampedDepth = max(1, min(maxDepth, 8))
        let clampedLimit = max(1, min(limit, 500))

        var hits: [BridgeFileEntry] = []
        var visited = 0
        var stack: [(dir: String, depth: Int)] = [(cleanRoot, 0)]

        while let cur = stack.popLast() {
            if hits.count >= clampedLimit || visited >= 30_000 { break }
            guard let dir = opendir(cur.dir) else { continue }
            defer { closedir(dir) }

            let dfd = dirfd(dir)
            while let ent = readdir(dir) {
                if hits.count >= clampedLimit || visited >= 30_000 { break }
                let name: String = withUnsafePointer(to: &ent.pointee.d_name) { ptr in
                    ptr.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) {
                        String(cString: $0)
                    }
                }
                if name == "." || name == ".." { continue }
                visited += 1

                let fullPath = cur.dir == "/" ? "/\(name)" : "\(cur.dir)/\(name)"
                if sensitiveBlockReason(forPath: fullPath) != nil { continue }

                var st = stat()
                guard fstatat(dfd, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
                let fmt = st.st_mode & S_IFMT
                let kind: String
                switch fmt {
                case S_IFDIR: kind = "dir"
                case S_IFREG: kind = "file"
                case S_IFLNK: kind = "symlink"
                default: continue
                }

                let mtime = Double(st.st_mtimespec.tv_sec) + Double(st.st_mtimespec.tv_nsec) / 1_000_000_000.0
                let matchesQuery = q.isEmpty || name.localizedCaseInsensitiveContains(q)
                let matchesTime: Bool = {
                    guard let win = modifiedWithinSec, win > 0 else { return true }
                    return (now - mtime) <= win
                }()

                if matchesQuery && matchesTime {
                    let permBits = Int(st.st_mode) & 0o7777
                    var bakSt = stat()
                    var lockSt = stat()
                    hits.append(BridgeFileEntry(
                        name: name,
                        path: fullPath,
                        kind: kind,
                        size: fmt == S_IFREG ? Int64(st.st_size) : 0,
                        mtime: (mtime * 100).rounded() / 100.0,
                        modeOctal: String(format: "%04o", permBits),
                        hasBackup: lstat(fullPath + ".erosionx.bak", &bakSt) == 0,
                        isAdLocked: fmt == S_IFDIR ? (lstat("\(fullPath)/.erosion_adlock", &lockSt) == 0) : (name == ".erosion_adlock")
                    ))
                }

                if fmt == S_IFDIR && cur.depth + 1 < clampedDepth {
                    stack.append((fullPath, cur.depth + 1))
                }
            }
        }
        return hits
    }

    // MARK: - Zero-Lock APFS Snapshot Read-Only SQLite Query

    static func querySQLiteReadOnly(at canonicalPath: String, sql: String?, maxRows: Int = 300) throws -> [String: Any] {
        if let blocked = sensitiveBlockReason(forPath: canonicalPath) {
            throw NSError(domain: "ErosionX.Bridge", code: 403, userInfo: [NSLocalizedDescriptionKey: blocked])
        }
        var st = stat()
        guard stat(canonicalPath, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else {
            throw NSError(domain: "ErosionX.Bridge", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "SQLite file does not exist: \(canonicalPath)"
            ])
        }
        guard st.st_size <= 256 * 1024 * 1024 else {
            throw NSError(domain: "ErosionX.Bridge", code: 413, userInfo: [
                NSLocalizedDescriptionKey: "SQLite database exceeds 256 MB bridge snapshot cap"
            ])
        }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("ex_bridge_sql_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let baseName = (canonicalPath as NSString).lastPathComponent
        let stagedDB = tempDir.appendingPathComponent(baseName)
        if Darwin.clonefile(canonicalPath, stagedDB.path, 0) != 0 {
            try FileManager.default.copyItem(atPath: canonicalPath, toPath: stagedDB.path)
        }
        for suffix in ["-wal", "-shm"] {
            let compSrc = canonicalPath + suffix
            let compDst = stagedDB.path + suffix
            if FileManager.default.isReadableFile(atPath: compSrc) {
                if Darwin.clonefile(compSrc, compDst, 0) != 0 {
                    try? FileManager.default.copyItem(atPath: compSrc, toPath: compDst)
                }
            }
        }

        var db: OpaquePointer?
        let rc = sqlite3_open_v2(stagedDB.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
        guard rc == SQLITE_OK, let db else {
            let msg = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "sqlite3_open_v2 failed (\(rc))"
            if let db { sqlite3_close(db) }
            throw NSError(domain: "ErosionX.Bridge", code: 500, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        defer { sqlite3_close(db) }
        _ = sqlite3_exec(db, "PRAGMA query_only = ON;", nil, nil, nil)

        let effectiveSQL: String
        let trimmed = sql?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            effectiveSQL = "SELECT type, name, tbl_name, sql FROM sqlite_master WHERE type IN ('table','view','index') ORDER BY type, name;"
        } else {
            effectiveSQL = trimmed
        }

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, effectiveSQL, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            let err = String(cString: sqlite3_errmsg(db))
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [NSLocalizedDescriptionKey: err])
        }
        defer { sqlite3_finalize(stmt) }

        guard sqlite3_stmt_readonly(stmt) != 0 else {
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "GET /api/v1/sqlite is for read queries; use POST /api/v1/sqlite/exec (sql --write) for UPDATE/INSERT/DELETE."
            ])
        }

        let colCount = Int(sqlite3_column_count(stmt))
        let colNames: [String] = (0..<colCount).map { idx in
            sqlite3_column_name(stmt, Int32(idx)).map { String(cString: $0) } ?? "col_\(idx)"
        }

        var rows: [[String: Any]] = []
        let cap = max(1, min(maxRows, 1000))
        while rows.count < cap && sqlite3_step(stmt) == SQLITE_ROW {
            var row: [String: Any] = [:]
            for idx in 0..<colCount {
                let colName = colNames[idx]
                if shouldRedactKey(colName) {
                    row[colName] = "<REDACTED_SECRET>"
                    continue
                }
                let colType = sqlite3_column_type(stmt, Int32(idx))
                switch colType {
                case SQLITE_INTEGER:
                    row[colName] = sqlite3_column_int64(stmt, Int32(idx))
                case SQLITE_FLOAT:
                    let d = sqlite3_column_double(stmt, Int32(idx))
                    row[colName] = d.isFinite ? d : String(describing: d)
                case SQLITE_TEXT:
                    if let cStr = sqlite3_column_text(stmt, Int32(idx)) {
                        row[colName] = String(cString: cStr)
                    } else {
                        row[colName] = ""
                    }
                case SQLITE_BLOB:
                    let len = Int(sqlite3_column_bytes(stmt, Int32(idx)))
                    if len > 0, let ptr = sqlite3_column_blob(stmt, Int32(idx)) {
                        let d = Data(bytes: ptr, count: min(len, 48))
                        row[colName] = [
                            "__type": "Blob",
                            "bytes": len,
                            "previewHex": d.map { String(format: "%02x", $0) }.joined()
                        ]
                    } else {
                        row[colName] = ["__type": "Blob", "bytes": 0]
                    }
                default:
                    row[colName] = NSNull()
                }
            }
            rows.append(row)
        }

        return [
            "database": canonicalPath,
            "sql": effectiveSQL,
            "columns": colNames,
            "rowCount": rows.count,
            "truncated": rows.count >= cap,
            "rows": rows
        ]
    }
}

// MARK: - Guarded Read-Write Mutator (Files, Plists, Directories, Ad-Lock, SQLite)

nonisolated enum AgentBridgeMutator {
    private typealias CFPreferencesFlushFn = @convention(c) (CFString, CFString) -> Void

    private static let cfPrefsFlushFn: CFPreferencesFlushFn? = {
        let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)
        guard let sym = dlsym(rtldDefault, "_CFPreferencesFlushCachesForIdentifier") else {
            return nil
        }
        return unsafeBitCast(sym, to: CFPreferencesFlushFn.self)
    }()

    static func flushAllCFPreferences() {
        cfPrefsFlushFn?(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser)
    }

    /// Detects preference domain if `canonicalPath` is a `.plist` inside a `Library/Preferences` folder and flushes `cfprefsd`.
    @discardableResult
    static func flushCFPreferencesIfApplicable(canonicalPath: String, explicitDomain: String? = nil) -> String? {
        guard let flush = cfPrefsFlushFn else { return nil }
        let domain: String? = {
            if let exp = explicitDomain?.trimmingCharacters(in: .whitespacesAndNewlines), !exp.isEmpty {
                return exp
            }
            let dir = (canonicalPath as NSString).deletingLastPathComponent
            let name = (canonicalPath as NSString).lastPathComponent
            guard dir.hasSuffix("/Library/Preferences"),
                  name.lowercased().hasSuffix(".plist"),
                  !name.lowercased().hasSuffix(".erosionx.bak") else {
                return nil
            }
            return String(name.dropLast(".plist".count))
        }()

        guard let domain, !domain.isEmpty else { return nil }
        if domain == ".GlobalPreferences" || domain == "kCFPreferencesAnyApplication" {
            flush(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser)
        } else {
            flush(domain as CFString, kCFPreferencesCurrentUser)
        }
        return domain
    }

    static func postDarwinNotifications(names: [String], autoDomain: String? = nil) -> [String] {
        var toPost: [String] = []
        if let dom = autoDomain, let known = PlistDomain(rawValue: dom) {
            toPost.append(contentsOf: known.darwinNotifications)
        }
        for n in names {
            let t = n.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty && !toPost.contains(t) {
                toPost.append(t)
            }
        }
        guard !toPost.isEmpty else { return [] }
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        for name in toPost {
            CFNotificationCenterPostNotification(center, CFNotificationName(name as CFString), nil, nil, true)
        }
        return toPost
    }

    // MARK: - Unified Safety Guardrail

    static func guardMutationAllowed(at canonicalPath: String, operation: ProtectedFileOperation) throws {
        if let sensitive = AgentBridgeInspector.sensitiveBlockReason(forPath: canonicalPath) {
            throw NSError(domain: "ErosionX.Bridge", code: 403, userInfo: [NSLocalizedDescriptionKey: sensitive])
        }
        let url = URL(fileURLWithPath: canonicalPath)
        let fileName = url.lastPathComponent
        if let nameBlock = FileSafetyGuard.protectedFilenameReason(fileName) {
            throw NSError(domain: "ErosionX.Bridge", code: 403, userInfo: [NSLocalizedDescriptionKey: nameBlock])
        }
        if let pathBlock = FileSafetyGuard.protectionReason(for: url, operation: operation) {
            throw NSError(domain: "ErosionX.Bridge", code: 403, userInfo: [NSLocalizedDescriptionKey: pathBlock])
        }
        try SQLiteCompanionGuard.guardMutation(on: url, operation: operation)
    }

    static func ensureFirstTouchBackup(canonicalPath: String, enabled: Bool) throws -> (backupPath: String, createdNow: Bool, exists: Bool) {
        let bakPath = canonicalPath + ".erosionx.bak"
        if canonicalPath.hasSuffix(".erosionx.bak") {
            return (canonicalPath, false, true)
        }
        var origSt = stat()
        guard lstat(canonicalPath, &origSt) == 0, (origSt.st_mode & S_IFMT) == S_IFREG else {
            return (bakPath, false, false)
        }
        var bakSt = stat()
        if lstat(bakPath, &bakSt) == 0 {
            return (bakPath, false, true)
        }
        guard enabled else {
            return (bakPath, false, false)
        }
        if Darwin.clonefile(canonicalPath, bakPath, 0) != 0 {
            try FileManager.default.copyItem(atPath: canonicalPath, toPath: bakPath)
        }
        return (bakPath, true, true)
    }

    private static func syncAndWriteNewFile(data: Data, to canonicalPath: String) throws {
        let parent = (canonicalPath as NSString).deletingLastPathComponent
        let baseName = (canonicalPath as NSString).lastPathComponent
        let tempPath = "\(parent)/.\(baseName).\(UUID().uuidString.prefix(8)).tmp"
        let fd = Darwin.open(tempPath, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
        guard fd >= 0 else {
            if let hotErr = try? Hotd0g.writeVerified(canonicalPath, data, creating: true) {
                _ = hotErr
                return
            }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [
                NSLocalizedDescriptionKey: "Cannot create file at \(canonicalPath) (errno \(errno): \(String(cString: strerror(errno))))"
            ])
        }
        do {
            if !data.isEmpty {
                try data.withUnsafeBytes { buf in
                    guard let base = buf.baseAddress else { return }
                    var offset = 0
                    while offset < data.count {
                        let w = Darwin.write(fd, base.advanced(by: offset), data.count - offset)
                        if w > 0 {
                            offset += w
                        } else if w < 0 && errno == EINTR {
                            continue
                        } else {
                            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [
                                NSLocalizedDescriptionKey: "write() failed (errno \(errno))"
                            ])
                        }
                    }
                }
            }
            if Darwin.fcntl(fd, F_FULLFSYNC) != 0 {
                _ = Darwin.fsync(fd)
            }
            Darwin.close(fd)
        } catch {
            Darwin.close(fd)
            _ = Darwin.unlink(tempPath)
            throw error
        }

        if Darwin.rename(tempPath, canonicalPath) != 0 {
            let errCode = errno
            _ = Darwin.unlink(tempPath)
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errCode), userInfo: [
                NSLocalizedDescriptionKey: "rename() failed for \(canonicalPath) (errno \(errCode))"
            ])
        }
    }

    // MARK: - 1. Safe In-Place / Atomic File Write

    static func writeFile(
        canonicalPath: String,
        data: Data,
        createDirs: Bool,
        autoBackup: Bool,
        inPlace: Bool,
        allowEmpty: Bool,
        flushPrefs: Bool
    ) throws -> [String: Any] {
        try guardMutationAllowed(at: canonicalPath, operation: .overwrite)
        if data.isEmpty && !allowEmpty {
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "Refusing to write 0-byte empty file without allow_empty=1."
            ])
        }

        let parent = (canonicalPath as NSString).deletingLastPathComponent
        if createDirs && !FileManager.default.fileExists(atPath: parent) {
            try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
        }

        var st = stat()
        let existed = (lstat(canonicalPath, &st) == 0)
        if existed && (st.st_mode & S_IFMT) == S_IFDIR {
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "Target path is a directory, not a regular file: \(canonicalPath)"
            ])
        }

        var flushedDomain: String?
        if flushPrefs {
            flushedDomain = flushCFPreferencesIfApplicable(canonicalPath: canonicalPath)
        }

        let bakInfo = try ensureFirstTouchBackup(canonicalPath: canonicalPath, enabled: autoBackup)

        var writeStrategy = "create_atomic"
        if existed && inPlace && (st.st_mode & S_IFMT) == S_IFREG {
            let res = writeFileAtomically(data, to: URL(fileURLWithPath: canonicalPath), allowEmpty: allowEmpty)
            if res.0 {
                writeStrategy = "inplace_pwrite_fullfsync"
            } else {
                try Hotd0g.writeVerified(canonicalPath, data, creating: true)
                writeStrategy = "hotd0g_verified"
            }
        } else {
            do {
                try syncAndWriteNewFile(data: data, to: canonicalPath)
            } catch {
                try Hotd0g.writeVerified(canonicalPath, data, creating: true)
                writeStrategy = "hotd0g_verified"
            }
        }

        if flushPrefs {
            let postDom = flushCFPreferencesIfApplicable(canonicalPath: canonicalPath) ?? flushedDomain
            _ = postDarwinNotifications(names: [], autoDomain: postDom)
            flushedDomain = postDom
        }

        let sha = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return [
            "ok": true,
            "path": canonicalPath,
            "bytesWritten": data.count,
            "sha256": sha,
            "existedBefore": existed,
            "strategy": writeStrategy,
            "cfprefsdFlushedDomain": flushedDomain ?? NSNull(),
            "backupPath": bakInfo.exists ? bakInfo.backupPath : NSNull(),
            "backupCreatedNow": bakInfo.createdNow
        ]
    }

    // MARK: - 2. Lossless Binary/XML Plist Key-Path Patcher + cfprefsd Bidirectional Sync

    static func patchPlist(
        canonicalPath: String,
        requestJSON: [String: Any],
        defaultAutoBackup: Bool
    ) throws -> [String: Any] {
        try guardMutationAllowed(at: canonicalPath, operation: .overwrite)

        guard let rawChanges = requestJSON["changes"] as? [[String: Any]], !rawChanges.isEmpty else {
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "Missing non-empty 'changes' array in Plist patch payload."
            ])
        }

        let createIfMissing = (requestJSON["createIfMissing"] as? Bool) ?? true
        let autoBackup = (requestJSON["backup"] as? Bool) ?? defaultAutoBackup
        let shouldFlush = (requestJSON["flushCfprefsd"] as? Bool) ?? true
        let explicitDomain = requestJSON["domain"] as? String

        var st = stat()
        let existed = (lstat(canonicalPath, &st) == 0)
        if !existed && !createIfMissing {
            throw NSError(domain: "ErosionX.Bridge", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Plist does not exist: \(canonicalPath)"
            ])
        }

        var flushedDomain: String?
        if shouldFlush {
            flushedDomain = flushCFPreferencesIfApplicable(canonicalPath: canonicalPath, explicitDomain: explicitDomain)
        }

        var detectedFormat: PropertyListSerialization.PropertyListFormat = .binary
        let rootDict = NSMutableDictionary()
        if existed {
            let existingData = try Data(contentsOf: URL(fileURLWithPath: canonicalPath))
            var fmt: PropertyListSerialization.PropertyListFormat = .binary
            let parsed = try PropertyListSerialization.propertyList(
                from: existingData,
                options: [.mutableContainersAndLeaves],
                format: &fmt
            )
            guard let dict = parsed as? NSMutableDictionary else {
                throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
                    NSLocalizedDescriptionKey: "Root object of \(canonicalPath) is not a dictionary."
                ])
            }
            detectedFormat = fmt
            rootDict.addEntries(from: dict as? [AnyHashable: Any] ?? [:])
        } else {
            let parent = (canonicalPath as NSString).deletingLastPathComponent
            if !FileManager.default.fileExists(atPath: parent) {
                try FileManager.default.createDirectory(atPath: parent, withIntermediateDirectories: true)
            }
        }

        if let requestedFmt = (requestJSON["plistFormat"] as? String)?.lowercased() {
            if requestedFmt == "xml" || requestedFmt == "xml1" {
                detectedFormat = .xml
            } else if requestedFmt == "binary" || requestedFmt == "binary1" {
                detectedFormat = .binary
            }
        }

        var appliedSummaries: [[String: Any]] = []
        for change in rawChanges {
            let action = ((change["action"] as? String) ?? "set").lowercased()
            let segments = try extractKeySegments(from: change)
            let joinedKey = segments.joined(separator: ".")

            if action == "delete" || action == "remove" {
                let oldSummary = removeNestedValue(in: rootDict, segments: segments)
                appliedSummaries.append([
                    "key": joinedKey,
                    "action": "delete",
                    "oldValue": oldSummary ?? "<absent>",
                    "newValue": "<absent>"
                ])
            } else {
                let valType = ((change["type"] as? String) ?? "auto").lowercased()
                let rawValue = change["value"]
                let plistValue = try coerceJSONToPlistValue(rawValue, explicitType: valType)
                let oldSummary = setNestedValue(plistValue, in: rootDict, segments: segments)
                appliedSummaries.append([
                    "key": joinedKey,
                    "action": "set",
                    "type": valType,
                    "oldValue": oldSummary ?? "<absent>",
                    "newValue": AgentBridgeInspector.scalarSummary(plistValue)
                ])
            }
        }

        let outData = try PropertyListSerialization.data(
            fromPropertyList: rootDict,
            format: detectedFormat,
            options: 0
        )
        // Verify round-trip parse before touching disk
        _ = try PropertyListSerialization.propertyList(from: outData, options: [], format: nil)

        let bakInfo = try ensureFirstTouchBackup(canonicalPath: canonicalPath, enabled: autoBackup)

        var strategy = "create_atomic"
        if existed {
            let res = writeFileAtomically(outData, to: URL(fileURLWithPath: canonicalPath), allowEmpty: false)
            if res.0 {
                strategy = "inplace_pwrite_fullfsync"
            } else {
                try Hotd0g.writeVerified(canonicalPath, outData, creating: true)
                strategy = "hotd0g_verified"
            }
        } else {
            do {
                try syncAndWriteNewFile(data: outData, to: canonicalPath)
            } catch {
                try Hotd0g.writeVerified(canonicalPath, outData, creating: true)
                strategy = "hotd0g_verified"
            }
        }

        var extraNotifs: [String] = []
        if let single = requestJSON["darwinNotify"] as? String {
            extraNotifs.append(single)
        } else if let many = requestJSON["darwinNotify"] as? [String] {
            extraNotifs.append(contentsOf: many)
        }

        var postedNotifs: [String] = []
        if shouldFlush {
            let dom = flushCFPreferencesIfApplicable(canonicalPath: canonicalPath, explicitDomain: explicitDomain) ?? flushedDomain
            flushedDomain = dom
            postedNotifs = postDarwinNotifications(names: extraNotifs, autoDomain: dom)
        } else if !extraNotifs.isEmpty {
            postedNotifs = postDarwinNotifications(names: extraNotifs, autoDomain: nil)
        }

        let needsRespring: Bool = {
            guard let dom = flushedDomain, let known = PlistDomain(rawValue: dom) else { return false }
            return known.activation == .respring
        }()

        return [
            "ok": true,
            "path": canonicalPath,
            "format": detectedFormat == .binary ? "binary" : "xml",
            "bytesWritten": outData.count,
            "strategy": strategy,
            "appliedChanges": appliedSummaries,
            "cfprefsdFlushedDomain": flushedDomain ?? NSNull(),
            "postedDarwinNotifications": postedNotifs,
            "needsRespringHint": needsRespring,
            "backupPath": bakInfo.exists ? bakInfo.backupPath : NSNull(),
            "backupCreatedNow": bakInfo.createdNow
        ]
    }

    private static func extractKeySegments(from change: [String: Any]) throws -> [String] {
        if let arr = change["keyPath"] as? [String] {
            let cleaned = arr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if !cleaned.isEmpty { return cleaned }
        }
        if let key = change["key"] as? String, !key.isEmpty {
            let splitDots = (change["splitDots"] as? Bool) ?? false
            if splitDots {
                let parts = key.split(separator: ".").map(String.init)
                if !parts.isEmpty { return parts }
            }
            return [key]
        }
        throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
            NSLocalizedDescriptionKey: "Each change requires a non-empty 'key' string or 'keyPath' string array."
        ])
    }

    private static func setNestedValue(_ value: Any, in root: NSMutableDictionary, segments: [String]) -> String? {
        var current = root
        for seg in segments.dropLast() {
            if let existing = current[seg] as? NSMutableDictionary {
                current = existing
            } else if let immutable = current[seg] as? NSDictionary {
                let copy = NSMutableDictionary(dictionary: immutable)
                current[seg] = copy
                current = copy
            } else {
                let fresh = NSMutableDictionary()
                current[seg] = fresh
                current = fresh
            }
        }
        let leaf = segments.last!
        let prev = current[leaf].map { AgentBridgeInspector.scalarSummary($0) }
        current[leaf] = value
        return prev
    }

    private static func removeNestedValue(in root: NSMutableDictionary, segments: [String]) -> String? {
        var current = root
        for seg in segments.dropLast() {
            if let existing = current[seg] as? NSMutableDictionary {
                current = existing
            } else if let immutable = current[seg] as? NSDictionary {
                let copy = NSMutableDictionary(dictionary: immutable)
                current[seg] = copy
                current = copy
            } else {
                return nil
            }
        }
        let leaf = segments.last!
        let prev = current[leaf].map { AgentBridgeInspector.scalarSummary($0) }
        current.removeObject(forKey: leaf)
        return prev
    }

    private static func coerceJSONToPlistValue(_ raw: Any?, explicitType: String) throws -> Any {
        switch explicitType {
        case "bool", "boolean":
            if let b = raw as? Bool { return b ? kCFBooleanTrue! : kCFBooleanFalse! }
            if let num = raw as? NSNumber { return num.boolValue ? kCFBooleanTrue! : kCFBooleanFalse! }
            if let s = (raw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
                if ["true", "1", "yes", "on"].contains(s) { return kCFBooleanTrue! }
                if ["false", "0", "no", "off"].contains(s) { return kCFBooleanFalse! }
            }
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid boolean value: \(String(describing: raw))"])

        case "int", "integer":
            if let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
                return NSNumber(value: n.int64Value)
            }
            if let s = (raw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), let i = Int64(s) {
                return NSNumber(value: i)
            }
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid integer value: \(String(describing: raw))"])

        case "float", "double", "real":
            if let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
                return NSNumber(value: Double(n.doubleValue))
            }
            if let s = (raw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), let d = Double(s), d.isFinite {
                return NSNumber(value: d)
            }
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid float value: \(String(describing: raw))"])

        case "string", "str":
            if let s = raw as? String { return s }
            if let raw, !(raw is NSNull) { return String(describing: raw) }
            return ""

        case "data_base64", "base64":
            guard let s = raw as? String, let d = Data(base64Encoded: s.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid Base64 data string"])
            }
            return d

        case "data_hex", "hex":
            guard let s = raw as? String, let d = decodeHexString(s) else {
                throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid hex data string"])
            }
            return d

        case "date":
            if let s = raw as? String {
                if let date = ISO8601DateFormatter().date(from: s) { return date }
                if let ts = Double(s) { return Date(timeIntervalSince1970: ts) }
            }
            if let n = raw as? NSNumber {
                return Date(timeIntervalSince1970: n.doubleValue)
            }
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [NSLocalizedDescriptionKey: "Invalid ISO8601/Unix date value"])

        case "json", "auto", "":
            return try convertJSONTreeToPlistObject(raw)

        default:
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "Unsupported value type '\(explicitType)'. Use auto, bool, int, float, string, json, data_base64, data_hex, or date."
            ])
        }
    }

    private static func convertJSONTreeToPlistObject(_ raw: Any?) throws -> Any {
        guard let raw, !(raw is NSNull) else {
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "Plist cannot store null values; use action='delete' to remove a key."
            ])
        }
        if let num = raw as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                return num.boolValue ? kCFBooleanTrue! : kCFBooleanFalse!
            }
            let objCType = String(cString: num.objCType)
            if objCType == "d" || objCType == "f" {
                return NSNumber(value: num.doubleValue)
            }
            return NSNumber(value: num.int64Value)
        }
        if let str = raw as? String {
            return str
        }
        if let arr = raw as? [Any] {
            return try arr.map { try convertJSONTreeToPlistObject($0) }
        }
        if let dict = raw as? [String: Any] {
            let out = NSMutableDictionary()
            for (k, v) in dict {
                out[k] = try convertJSONTreeToPlistObject(v)
            }
            return out
        }
        return String(describing: raw)
    }

    private static func decodeHexString(_ raw: String) -> Data? {
        let clean = raw.replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "0x", with: "")
        guard clean.count % 2 == 0 else { return nil }
        var out = Data(capacity: clean.count / 2)
        var idx = clean.startIndex
        while idx < clean.endIndex {
            let next = clean.index(idx, offsetBy: 2)
            guard let byte = UInt8(clean[idx..<next], radix: 16) else { return nil }
            out.append(byte)
            idx = next
        }
        return out
    }

    // MARK: - 3. Restore .erosionx.bak Backup

    static func restoreBackup(canonicalPath: String, removeBackupAfterRestore: Bool) throws -> [String: Any] {
        try guardMutationAllowed(at: canonicalPath, operation: .overwrite)
        let bakPath = canonicalPath.hasSuffix(".erosionx.bak") ? canonicalPath : (canonicalPath + ".erosionx.bak")
        let targetPath = canonicalPath.hasSuffix(".erosionx.bak")
            ? String(canonicalPath.dropLast(".erosionx.bak".count))
            : canonicalPath

        var st = stat()
        guard lstat(bakPath, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else {
            throw NSError(domain: "ErosionX.Bridge", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Backup file not found: \(bakPath)"
            ])
        }

        let bakData = try Data(contentsOf: URL(fileURLWithPath: bakPath))
        let dom = flushCFPreferencesIfApplicable(canonicalPath: targetPath)

        if FileManager.default.fileExists(atPath: targetPath) {
            let res = writeFileAtomically(bakData, to: URL(fileURLWithPath: targetPath), allowEmpty: true)
            if !res.0 {
                try Hotd0g.writeVerified(targetPath, bakData, creating: true)
            }
        } else {
            try syncAndWriteNewFile(data: bakData, to: targetPath)
        }

        if let postDom = flushCFPreferencesIfApplicable(canonicalPath: targetPath) ?? dom {
            _ = postDarwinNotifications(names: [], autoDomain: postDom)
        }
        if removeBackupAfterRestore {
            try? FileManager.default.removeItem(atPath: bakPath)
        }

        return [
            "ok": true,
            "restoredPath": targetPath,
            "backupPath": bakPath,
            "bytesRestored": bakData.count,
            "backupRemoved": removeBackupAfterRestore
        ]
    }

    // MARK: - 4. Directory Creation, Move/Copy/Clone & Guarded Delete

    static func makeDirectory(canonicalPath: String, parents: Bool) throws -> [String: Any] {
        try guardMutationAllowed(at: canonicalPath, operation: .overwrite)
        try FileManager.default.createDirectory(
            atPath: canonicalPath,
            withIntermediateDirectories: parents
        )
        return ["ok": true, "path": canonicalPath, "created": true]
    }

    static func deleteItem(canonicalPath: String) throws -> [String: Any] {
        try guardMutationAllowed(at: canonicalPath, operation: .delete)
        var st = stat()
        guard lstat(canonicalPath, &st) == 0 else {
            throw NSError(domain: "ErosionX.Bridge", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Item does not exist: \(canonicalPath)"
            ])
        }
        let url = URL(fileURLWithPath: canonicalPath)
        let isDir = (st.st_mode & S_IFMT) == S_IFDIR
        if isDir {
            try SQLiteCompanionGuard.guardFolderNotHoldingActiveSQLite(at: url)
        }
        try FileManager.default.removeItem(at: url)
        return [
            "ok": true,
            "deletedPath": canonicalPath,
            "wasDirectory": isDir
        ]
    }

    static func moveOrCopyItem(
        srcCanonical: String,
        dstCanonical: String,
        operation: String,
        overwrite: Bool,
        autoBackup: Bool
    ) throws -> [String: Any] {
        let op = operation.lowercased()
        if let blocked = AgentBridgeInspector.sensitiveBlockReason(forPath: srcCanonical) {
            throw NSError(domain: "ErosionX.Bridge", code: 403, userInfo: [NSLocalizedDescriptionKey: blocked])
        }
        if op == "move" {
            try guardMutationAllowed(at: srcCanonical, operation: .rename)
        }
        try guardMutationAllowed(at: dstCanonical, operation: .overwrite)

        var srcSt = stat()
        guard lstat(srcCanonical, &srcSt) == 0 else {
            throw NSError(domain: "ErosionX.Bridge", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Source path not found: \(srcCanonical)"
            ])
        }

        var dstSt = stat()
        let dstExists = (lstat(dstCanonical, &dstSt) == 0)
        if dstExists {
            guard overwrite else {
                throw NSError(domain: "ErosionX.Bridge", code: 409, userInfo: [
                    NSLocalizedDescriptionKey: "Destination already exists: \(dstCanonical) (pass overwrite=1 to replace)"
                ])
            }
            if (dstSt.st_mode & S_IFMT) == S_IFREG {
                _ = try ensureFirstTouchBackup(canonicalPath: dstCanonical, enabled: autoBackup)
            }
            try guardMutationAllowed(at: dstCanonical, operation: .delete)
            try FileManager.default.removeItem(atPath: dstCanonical)
        } else {
            let dstParent = (dstCanonical as NSString).deletingLastPathComponent
            if !FileManager.default.fileExists(atPath: dstParent) {
                try FileManager.default.createDirectory(atPath: dstParent, withIntermediateDirectories: true)
            }
        }

        switch op {
        case "move", "mv", "rename":
            try FileManager.default.moveItem(atPath: srcCanonical, toPath: dstCanonical)
        case "clone":
            if Darwin.clonefile(srcCanonical, dstCanonical, 0) != 0 {
                try FileManager.default.copyItem(atPath: srcCanonical, toPath: dstCanonical)
            }
        case "copy", "cp":
            try FileManager.default.copyItem(atPath: srcCanonical, toPath: dstCanonical)
        default:
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "Unknown move operation '\(operation)'; expected move, copy, or clone."
            ])
        }

        return [
            "ok": true,
            "operation": op,
            "src": srcCanonical,
            "dst": dstCanonical,
            "overwroteExisting": dstExists
        ]
    }

    // MARK: - 5. POSIX Permissions (chmod) & Splash-Ad Anti-Recreate Sentinel (adlock)

    static func setPermissionsOrAdLock(
        canonicalPath: String,
        modeOctalString: String?,
        adlockAction: String?
    ) throws -> [String: Any] {
        if let blocked = AgentBridgeInspector.sensitiveBlockReason(forPath: canonicalPath) {
            throw NSError(domain: "ErosionX.Bridge", code: 403, userInfo: [NSLocalizedDescriptionKey: blocked])
        }
        let url = URL(fileURLWithPath: canonicalPath)
        if FileSafetyGuard.isContainerRootOrSystemRoot(url) {
            throw NSError(domain: "ErosionX.Bridge", code: 403, userInfo: [
                NSLocalizedDescriptionKey: "Blocked: Cannot chmod or ad-lock a container root or system root directory."
            ])
        }
        let forbiddenSubtrees = ["/private/var/containers/Shared/SystemGroup/", "/private/var/containers/Bundle/", "/System/", "/usr/"]
        for pre in forbiddenSubtrees where canonicalPath.hasPrefix(pre) {
            throw NSError(domain: "ErosionX.Bridge", code: 403, userInfo: [
                NSLocalizedDescriptionKey: "Blocked: SystemGroup / Bundle / OS paths do not allow chmod or adlock."
            ])
        }

        var st = stat()
        guard lstat(canonicalPath, &st) == 0 else {
            throw NSError(domain: "ErosionX.Bridge", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Target path not found: \(canonicalPath)"
            ])
        }
        guard (st.st_mode & S_IFMT) != S_IFLNK else {
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "Blocked: Refusing to chmod or ad-lock a symbolic link."
            ])
        }
        let isDir = (st.st_mode & S_IFMT) == S_IFDIR

        if let action = adlockAction?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !action.isEmpty, action != "none" {
            let sentinelPath = "\(canonicalPath)/.erosion_adlock"
            if action == "lock" {
                guard isDir else {
                    throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
                        NSLocalizedDescriptionKey: "adlock=lock requires a target cache directory."
                    ])
                }
                // Guard against locking top-level Documents / Library / Preferences / Caches roots directly
                let last = (canonicalPath as NSString).lastPathComponent.lowercased()
                if ["documents", "library", "preferences", "caches", "tmp", "application support", " splashes", "splashboard"].contains(last) {
                    throw NSError(domain: "ErosionX.Bridge", code: 403, userInfo: [
                        NSLocalizedDescriptionKey: "Blocked: Cannot ad-lock top-level '\(last)' directory directly; target the specific ad SDK subfolder."
                    ])
                }
                try SQLiteCompanionGuard.guardFolderNotHoldingActiveSQLite(at: url)

                _ = Darwin.chmod(canonicalPath, 0o755)
                var wipedCount = 0
                if let items = try? FileManager.default.contentsOfDirectory(atPath: canonicalPath) {
                    for item in items where item != ".erosion_adlock" {
                        let child = "\(canonicalPath)/\(item)"
                        _ = Darwin.chmod(child, 0o755)
                        if (try? FileManager.default.removeItem(atPath: child)) != nil {
                            wipedCount += 1
                        }
                    }
                }
                let sfd = Darwin.open(sentinelPath, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0o444)
                if sfd >= 0 {
                    _ = Darwin.fcntl(sfd, F_FULLFSYNC)
                    Darwin.close(sfd)
                }
                _ = Darwin.chmod(sentinelPath, 0o444)
                guard Darwin.chmod(canonicalPath, 0o555) == 0 else {
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [
                        NSLocalizedDescriptionKey: "chmod(0555) failed (errno \(errno))"
                    ])
                }
                return [
                    "ok": true,
                    "path": canonicalPath,
                    "adlock": "locked",
                    "wipedItems": wipedCount,
                    "modeOctal": "0555",
                    "sentinel": sentinelPath
                ]
            } else if action == "unlock" {
                if isDir {
                    guard Darwin.chmod(canonicalPath, 0o755) == 0 else {
                        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [
                            NSLocalizedDescriptionKey: "chmod(0755) failed (errno \(errno))"
                        ])
                    }
                    var lockSt = stat()
                    var removedSentinel = false
                    if lstat(sentinelPath, &lockSt) == 0 {
                        _ = Darwin.chmod(sentinelPath, 0o644)
                        _ = Darwin.unlink(sentinelPath)
                        removedSentinel = true
                    }
                    return [
                        "ok": true,
                        "path": canonicalPath,
                        "adlock": "unlocked",
                        "removedSentinel": removedSentinel,
                        "modeOctal": "0755"
                    ]
                } else {
                    guard Darwin.chmod(canonicalPath, 0o644) == 0 else {
                        throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [
                            NSLocalizedDescriptionKey: "chmod(0644) failed (errno \(errno))"
                        ])
                    }
                    return ["ok": true, "path": canonicalPath, "adlock": "unlocked", "modeOctal": "0644"]
                }
            } else {
                throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
                    NSLocalizedDescriptionKey: "Invalid adlock action '\(action)'; use lock or unlock."
                ])
            }
        }

        guard let rawMode = modeOctalString?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawMode.isEmpty,
              let parsedBits = UInt16(rawMode, radix: 8),
              parsedBits <= 0o777 else {
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "Provide a valid octal mode (e.g. 0755, 0644, 0555, 0444) or adlock=lock|unlock."
            ])
        }

        guard Darwin.chmod(canonicalPath, mode_t(parsedBits)) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [
                NSLocalizedDescriptionKey: "chmod(\(rawMode)) failed (errno \(errno): \(String(cString: strerror(errno))))"
            ])
        }
        var verifySt = stat()
        _ = lstat(canonicalPath, &verifySt)
        let actualOct = String(format: "%04o", Int(verifySt.st_mode) & 0o7777)
        return [
            "ok": true,
            "path": canonicalPath,
            "modeOctal": actualOct
        ]
    }

    // MARK: - 6. Guarded SQLite Write Execution (Active-Lock Checked + Auto-Backup)

    static func executeSQLiteWrite(
        canonicalPath: String,
        sql: String,
        autoBackup: Bool
    ) throws -> [String: Any] {
        try guardMutationAllowed(at: canonicalPath, operation: .overwrite)
        let trimmed = sql.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "SQL statement cannot be empty."
            ])
        }

        let dbURL = URL(fileURLWithPath: canonicalPath)
        if let busy = SQLiteCompanionGuard.activeUseReason(forBaseDB: dbURL) {
            throw NSError(domain: "ErosionX.Bridge", code: 409, userInfo: [NSLocalizedDescriptionKey: busy])
        }

        let bakInfo = try ensureFirstTouchBackup(canonicalPath: canonicalPath, enabled: autoBackup)
        if bakInfo.createdNow {
            for suffix in ["-wal", "-shm"] {
                let comp = canonicalPath + suffix
                if FileManager.default.fileExists(atPath: comp) {
                    let compBak = comp + ".erosionx.bak"
                    if !FileManager.default.fileExists(atPath: compBak) {
                        if Darwin.clonefile(comp, compBak, 0) != 0 {
                            try? FileManager.default.copyItem(atPath: comp, toPath: compBak)
                        }
                    }
                }
            }
        }

        var db: OpaquePointer?
        let rc = sqlite3_open_v2(canonicalPath, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_NOMUTEX, nil)
        guard rc == SQLITE_OK, let db else {
            let msg = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "sqlite3_open_v2(RW) failed (\(rc))"
            if let db { sqlite3_close(db) }
            throw NSError(domain: "ErosionX.Bridge", code: 500, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        defer { sqlite3_close(db) }

        sqlite3_busy_timeout(db, 1500)
        var errMsgPtr: UnsafeMutablePointer<CChar>?
        let execRC = sqlite3_exec(db, trimmed, nil, nil, &errMsgPtr)
        if execRC != SQLITE_OK {
            let errStr = errMsgPtr.map { String(cString: $0) } ?? String(cString: sqlite3_errmsg(db))
            if let errMsgPtr { sqlite3_free(errMsgPtr) }
            throw NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [NSLocalizedDescriptionKey: errStr])
        }
        if let errMsgPtr { sqlite3_free(errMsgPtr) }

        let changedRows = Int(sqlite3_changes(db))
        let lastRowID = sqlite3_last_insert_rowid(db)
        return [
            "ok": true,
            "database": canonicalPath,
            "sql": trimmed,
            "rowsAffected": changedRows,
            "lastInsertRowID": lastRowID,
            "backupPath": bakInfo.exists ? bakInfo.backupPath : NSNull(),
            "backupCreatedNow": bakInfo.createdNow
        ]
    }
}
