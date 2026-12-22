// SPDX-License-Identifier: GPL-3.0-only
//
//  ContainerOriginalsHelper.swift
//  ErosionX
//
//  Sibling .bak original file backup with SHA-256 xattr verification (O_NOFOLLOW hardened).
//  Compatible with both ErosionX and GestaltX xattr backup markers across reinstalls.

import Foundation
import CryptoKit
import Darwin

nonisolated struct ErosionCustomizationError: LocalizedError, Sendable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

nonisolated enum ContainerOriginalsHelper {
    private static let primaryAttribute = "com.altion.ErosionX.original"
    private static let legacyAttribute = "com.huami.GestaltX.original"

    private nonisolated struct Metadata: Codable, Sendable {
        let version: Int
        let app: String
        let kind: String
        let path: String
        let hash: String
        var allowed: [String]
        let originallyAbsent: Bool?
    }

    nonisolated struct Backup: Sendable {
        let data: Data
        let mode: mode_t
        let protection: Int32?
        let allowed: [String]
        let originallyAbsent: Bool

        func matches(_ currentData: Data) -> Bool {
            data == currentData || allowed.contains(ContainerOriginalsHelper.sha256Hex(currentData))
        }
    }

    nonisolated static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func read(
        in directory: Int32,
        name: String,
        app: String,
        kind: String,
        path: String,
        limit: Int
    ) throws -> Backup? {
        guard !name.isEmpty, !name.contains("/"), name.utf8.count + 4 <= 255 else {
            throw changedError
        }
        let fd = openat(directory, name + ".bak", O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fd < 0, errno == ENOENT { return nil }
        guard fd >= 0 else { throw posixError() }
        defer { close(fd) }
        return try decode(fd: fd, app: app, kind: kind, path: path, limit: limit).0
    }

    nonisolated private static func decode(
        fd: Int32,
        app: String,
        kind: String,
        path: String,
        limit: Int
    ) throws -> (Backup, Metadata, String) {
        var info = stat(), after = stat()
        guard fstat(fd, &info) == 0,
              (info.st_mode & S_IFMT) == S_IFREG,
              info.st_nlink == 1,
              info.st_size >= 0,
              info.st_size <= limit else {
            throw changedError
        }

        var matchedAttr = primaryAttribute
        var length = fgetxattr(fd, primaryAttribute, nil, 0, 0, 0)
        if length <= 0 {
            length = fgetxattr(fd, legacyAttribute, nil, 0, 0, 0)
            matchedAttr = legacyAttribute
        }
        guard length > 0, length <= 8192 else { throw changedError }

        var bytes = Data(count: length)
        let got = bytes.withUnsafeMutableBytes { fgetxattr(fd, matchedAttr, $0.baseAddress, $0.count, 0, 0) }
        guard got == length,
              let meta = try? PropertyListDecoder().decode(Metadata.self, from: bytes),
              meta.version == 1,
              meta.app == app,
              meta.kind == kind,
              meta.path == path,
              meta.allowed.count <= 4,
              (meta.originallyAbsent == true ? info.st_size == 0 : info.st_size > 0) else {
            throw changedError
        }

        let data = try FileHandle(fileDescriptor: fd, closeOnDealloc: false).read(upToCount: limit + 1) ?? Data()
        guard data.count == info.st_size,
              sha256Hex(data) == meta.hash,
              fstat(fd, &after) == 0,
              after.st_size == info.st_size,
              after.st_mtimespec.tv_sec == info.st_mtimespec.tv_sec,
              after.st_mtimespec.tv_nsec == info.st_mtimespec.tv_nsec else {
            throw changedError
        }

        var protection: Int32?
        #if os(iOS)
        let prot = fcntl(fd, F_GETPROTECTIONCLASS)
        if prot >= 0 { protection = prot }
        #endif

        return (
            Backup(
                data: data,
                mode: info.st_mode & 0o777,
                protection: protection,
                allowed: meta.allowed,
                originallyAbsent: meta.originallyAbsent == true
            ),
            meta,
            matchedAttr
        )
    }

    @discardableResult
    nonisolated static func prepare(
        in directory: Int32,
        name: String,
        app: String,
        kind: String,
        path: String,
        original: Data,
        mode: mode_t,
        protection: Int32?,
        current: Data,
        replacement: Data,
        limit: Int,
        originallyAbsent: Bool = false
    ) throws -> Backup {
        guard (originallyAbsent ? original.isEmpty : !original.isEmpty),
              original.count <= limit,
              name.utf8.count + 4 <= 255,
              !name.contains("/"),
              !name.contains("\0") else {
            throw changedError
        }

        if let existing = try read(in: directory, name: name, app: app, kind: kind, path: path, limit: limit) {
            guard !originallyAbsent || existing.originallyAbsent else { throw changedError }
            guard existing.matches(current) else {
                throw ErosionCustomizationError(
                    LocalizationManager.isEnglish
                        ? "The app updated this file externally; its existing original backup was kept safe."
                        : "目标应用已在外部更新了该文件，现有原厂备份已保留未覆盖。"
                )
            }
            let fd = openat(directory, name + ".bak", O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { throw posixError() }
            defer { close(fd) }
            let (backup, oldMeta, attrName) = try decode(fd: fd, app: app, kind: kind, path: path, limit: limit)
            guard backup.data == existing.data else { throw changedError }
            var meta = oldMeta
            meta.allowed = Array(Set([sha256Hex(current), sha256Hex(replacement)])).sorted()
            try writeMetadata(meta, fd: fd, attribute: attrName)
            guard fsync(fd) == 0 else { throw posixError() }
            guard let verified = try read(in: directory, name: name, app: app, kind: kind, path: path, limit: limit),
                  verified.data == backup.data else {
                throw changedError
            }
            return verified
        }

        let temporary = ".ErosionX-\(UUID().uuidString)"
        let fd = openat(directory, temporary, O_RDWR | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw posixError() }
        defer { close(fd); unlinkat(directory, temporary, 0) }

        try original.withUnsafeBytes { bytes in
            var offset = 0
            while offset < bytes.count {
                let count = Darwin.write(fd, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { throw posixError() }
                offset += count
            }
        }

        let hashes = Array(Set([sha256Hex(current), sha256Hex(replacement)])).sorted()
        let meta = Metadata(
            version: 1,
            app: app,
            kind: kind,
            path: path,
            hash: sha256Hex(original),
            allowed: hashes,
            originallyAbsent: originallyAbsent ? true : nil
        )
        guard fchmod(fd, mode) == 0 else { throw posixError() }
        #if os(iOS)
        if let protection {
            guard fcntl(fd, F_SETPROTECTIONCLASS, protection) == 0 else { throw posixError() }
        }
        #endif
        try writeMetadata(meta, fd: fd, attribute: primaryAttribute)
        guard fsync(fd) == 0 else { throw posixError() }
        guard linkat(directory, temporary, directory, name + ".bak", 0) == 0 else { throw posixError() }
        guard unlinkat(directory, temporary, 0) == 0 else { throw posixError() }
        guard let verified = try read(in: directory, name: name, app: app, kind: kind, path: path, limit: limit),
              verified.data == original else {
            throw changedError
        }
        return verified
    }

    nonisolated private static func writeMetadata(_ meta: Metadata, fd: Int32, attribute: String) throws {
        let bytes = try PropertyListEncoder().encode(meta)
        let rc = bytes.withUnsafeBytes { fsetxattr(fd, attribute, $0.baseAddress, $0.count, 0, 0) }
        guard rc == 0 else { throw posixError() }
    }

    nonisolated private static var changedError: ErosionCustomizationError {
        ErosionCustomizationError(
            LocalizationManager.isEnglish
                ? "The original backup metadata is invalid or belongs to another file."
                : "原厂备份校验未通过或归属不匹配，已拒绝修改备份。"
        )
    }

    nonisolated private static func posixError() -> NSError {
        NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
}
