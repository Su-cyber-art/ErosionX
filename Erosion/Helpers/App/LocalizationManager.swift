//
//  LocalizationManager.swift
//  Erosion
//

import Foundation
import Combine
import SwiftUI

public enum AppLanguageMode: String, CaseIterable, Identifiable, Sendable {
    case system = "system"
    case zhHans = "zh-Hans"
    case en = "en"

    nonisolated public var id: String { rawValue }
}

private final class LocalizationBundleState: @unchecked Sendable {
    nonisolated static let shared = LocalizationBundleState()
    private let lock = NSLock()
    private var cachedCode: String = "zh-Hans"
    private var cachedBundle: Bundle = .main

    nonisolated init() {
        reloadFromDefaults()
    }

    nonisolated static func detectSystemLanguageCode() -> String {
        let globalLangs = UserDefaults.standard.volatileDomain(forName: UserDefaults.globalDomain)["AppleLanguages"] as? [String]
        let candidates = (globalLangs?.isEmpty == false) ? globalLangs! : Locale.preferredLanguages
        if let first = candidates.first?.lowercased() {
            if first.hasPrefix("zh") {
                return "zh-Hans"
            }
            return "en"
        }
        return "zh-Hans"
    }

    nonisolated func reloadFromDefaults() {
        let raw = UserDefaults.standard.string(forKey: "appLanguageMode") ?? "system"
        let resolved: String
        switch raw {
        case "en":
            resolved = "en"
        case "zh-Hans":
            resolved = "zh-Hans"
        default:
            resolved = Self.detectSystemLanguageCode()
        }
        let bundle: Bundle
        if let path = Bundle.main.path(forResource: resolved, ofType: "lproj"),
           let sub = Bundle(path: path) {
            bundle = sub
        } else {
            bundle = .main
        }
        lock.lock()
        cachedCode = resolved
        cachedBundle = bundle
        lock.unlock()
    }

    nonisolated var snapshot: (code: String, bundle: Bundle) {
        lock.lock()
        defer { lock.unlock() }
        return (cachedCode, cachedBundle)
    }
}

public final class LocalizationManager: ObservableObject {
    public static let shared = LocalizationManager()
    nonisolated public static let defaultsKey = "appLanguageMode"

    @Published public var languageModeRaw: String {
        didSet {
            guard oldValue != languageModeRaw else { return }
            UserDefaults.standard.set(languageModeRaw, forKey: Self.defaultsKey)
            switch languageModeRaw {
            case "en":
                UserDefaults.standard.set(["en"], forKey: "AppleLanguages")
            case "zh-Hans":
                UserDefaults.standard.set(["zh-Hans"], forKey: "AppleLanguages")
            default:
                UserDefaults.standard.removeObject(forKey: "AppleLanguages")
            }
            LocalizationBundleState.shared.reloadFromDefaults()
            refreshID = UUID()
        }
    }

    @Published public private(set) var refreshID = UUID()

    private init() {
        self.languageModeRaw = UserDefaults.standard.string(forKey: Self.defaultsKey) ?? "system"
        LocalizationBundleState.shared.reloadFromDefaults()
    }

    nonisolated public static var effectiveLanguageCode: String {
        LocalizationBundleState.shared.snapshot.code
    }

    nonisolated public static var isEnglish: Bool {
        effectiveLanguageCode == "en"
    }

    nonisolated public static var effectiveLocale: Locale {
        Locale(identifier: effectiveLanguageCode)
    }

    nonisolated public static var activeBundle: Bundle {
        LocalizationBundleState.shared.snapshot.bundle
    }

    public var effectiveLocale: Locale {
        Self.effectiveLocale
    }

    public var isEnglish: Bool {
        Self.isEnglish
    }

    nonisolated public static func localizedKey(_ key: String) -> String {
        guard !key.isEmpty else { return key }
        let snap = LocalizationBundleState.shared.snapshot
        guard snap.code != "zh-Hans" else { return key }
        return snap.bundle.localizedString(forKey: key, value: key, table: nil)
    }
}

@inline(__always)
nonisolated public func L(_ value: String.LocalizationValue) -> String {
    let snap = LocalizationBundleState.shared.snapshot
    return String(
        localized: value,
        bundle: snap.bundle,
        locale: Locale(identifier: snap.code)
    )
}

@inline(__always)
nonisolated public func Bi(_ zh: String, _ en: String) -> String {
    LocalizationManager.isEnglish ? en : zh
}

private final class FacetStringsBundleState: @unchecked Sendable {
    nonisolated static let shared = FacetStringsBundleState()
    private let lock = NSLock()
    private var bundles: [String: Bundle] = [:]

    nonisolated private init() {
        guard let rootPath = Bundle.main.path(forResource: "FacetStrings", ofType: "bundle"),
              let rootBundle = Bundle(path: rootPath) else {
            return
        }
        for code in ["en", "zh-Hans", "zh-Hant"] {
            if let lproj = rootBundle.path(forResource: code, ofType: "lproj"),
               let sub = Bundle(path: lproj) {
                bundles[code] = sub
            }
        }
    }

    nonisolated func translate(_ key: String) -> String {
        guard !key.isEmpty else { return key }
        let code = LocalizationManager.effectiveLanguageCode
        lock.lock()
        let bundle = bundles[code] ?? bundles["en"]
        lock.unlock()
        guard let bundle else { return key }
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }
}

@inline(__always)
nonisolated public func FL(_ key: String) -> String {
    FacetStringsBundleState.shared.translate(key)
}

public extension String {
    nonisolated var loc: String {
        LocalizationManager.localizedKey(self)
    }
}
