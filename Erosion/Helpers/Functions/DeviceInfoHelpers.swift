//
//  DeviceInfoHelpers.swift
//  Erosion
//
//  Created by lunginspector on 8/14/26.
//

import Foundation

import UIKit

let vrs = ProcessInfo.processInfo.operatingSystemVersion
// rave is the internal codename for ios 27
func raveSupported() -> Bool {
    return vrs.majorVersion >= 27
}

/// MobileGestalt read/write is now supported across iOS 26.0 – 27.4 Beta via unified legacy + splork routes.
func mgSupported() -> Bool {
    return vrs.majorVersion >= 26 && vrs.majorVersion <= 27
}

func isSupported() -> Bool {
    return vrs.majorVersion >= 26 && vrs.majorVersion <= 27
}

/// Returns `true` if the current iOS version/build patches `worse_query` (26.7.3+, 27.3 beta 2+ / final, 27.4+, or 28+).
/// On these builds ErosionX automatically switches to the Splork (hotd0g) sandbox route.
func isWorseQueryPatchedOS() -> Bool {
    return isPatchedWorseQueryOS(version: vrs, build: buildNumber())
}

/// Returns `true` when the Splork (hotd0g) compatibility route is used instead of the legacy `worse_query` exploit.
func isSplorkRouteActive() -> Bool {
    return isWorseQueryPatchedOS()
}

/// Returns `true` specifically on iOS 27.3 beta 1 (`24C503*`), where `worse_query` remains unpatched.
func isIOS27_3Beta1() -> Bool {
    return vrs.majorVersion == 27 && vrs.minorVersion == 3 && !isWorseQueryPatchedOS()
}

/// Evaluates whether the supplied OS version and build string correspond to a build where `worse_query` is patched.
func isPatchedWorseQueryOS(version: OperatingSystemVersion, build: String) -> Bool {
    if version.majorVersion > 27 {
        return true
    }
    if version.majorVersion == 27 {
        if version.minorVersion > 3 {
            return true
        }
        if version.minorVersion == 3 {
            if version.patchVersion > 0 {
                return true
            }
            let normalizedBuild = build.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if normalizedBuild.hasPrefix("24C503") {
                return false
            }
            if normalizedBuild.hasPrefix("24C") {
                return true
            }
            return false
        }
        return false
    }
    if version.majorVersion == 26 {
        return version.minorVersion > 7 || (version.minorVersion == 7 && version.patchVersion >= 3)
    }
    return false
}

func doubleSysVrs() -> Double {
    let pieces = [String(vrs.majorVersion), String(vrs.minorVersion)]
    let combined = pieces.joined(separator: ".")
    return Double(combined) ?? 0.0
}



// device info getters
func machineName() -> String {
    var systemInfo = utsname()
    uname(&systemInfo)
    let machineMirror = Mirror(reflecting: systemInfo.machine)
    return machineMirror.children.reduce("") { identifier, element in
        guard let value = element.value as? Int8, value != 0 else { return identifier }
        return identifier + String(UnicodeScalar(UInt8(value)))
    }
}

func buildNumber() -> String {
    var versString = [CChar](repeating: 0, count: 16)
    var versStringLen = size_t(versString.count - 1)
    let res = sysctlbyname("kern.osversion", &versString, &versStringLen, nil, 0)
    if res == 0, let buildNum = String(validatingUTF8: versString) {
        return buildNum
    }
    return L("未知")
}

func isPad() -> Bool {
    return UIDevice.current.userInterfaceIdiom == .pad
}

func isRunningInLiveContainer() -> Bool {
    if GXEntitlementsReader.isRunningInLiveContainer() {
        return true
    }
    if let lcHome = ProcessInfo.processInfo.environment["LC_HOME_PATH"], !lcHome.isEmpty {
        return true
    }
    return Bundle.main.bundlePath.contains("LiveContainer")
}
