// SPDX-License-Identifier: GPL-3.0-only
//
//  Brand.swift
//  ErosionX brand metadata for integrated Facet modules.
//

import Foundation

nonisolated enum Brand {
    static let name = "ErosionX"
    static let developer = "Altion"
    static let github = URL(string: "https://github.com/Su-cyber-art/ErosionX")!

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1.0"
    }
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "3"
    }

    static let osRange = "iOS 26.0 – 27.4 Beta"
}
