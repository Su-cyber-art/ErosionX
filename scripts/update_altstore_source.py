#!/usr/bin/env python3
"""Generate or update official AltStore / SideStore / Feather apps.json from GitHub Releases."""

from __future__ import annotations

import hashlib
import io
import json
import os
import plistlib
import urllib.request
import zipfile
from pathlib import Path

REPO = os.environ.get("GITHUB_REPOSITORY", "Su-cyber-art/ErosionX")
MAX_VERSIONS = 8
ROOT = Path(__file__).resolve().parent.parent
OUTPUT_PATH = ROOT / "apps.json"

LOCALIZED_DESC = (
    "ErosionX 是面向 iOS / iPadOS 26.0 – 27.4 Beta 的四合一全功能中英双语系统配置、个性化与 MobileGestalt 超级工具箱（融合 Erosion-CN 防白苹果加固基座 + GestaltX v1.2.4 + Facet v0.2.6 + 原版 Erosion 最新特性）。\n\n"
    "• 双引擎沙盒路由（splork + worse_query + blobswap 沙盒令牌），全面支持 iOS 26.0 – 27.3.1 / 27.4 Beta 与 TrollStore，自动保护 LiveContainer 活动证书容器\n"
    "• 全量合入 Facet 12 大核心模块：钱包卡面美化（50+ 画廊/裁剪）、状态栏深度定制（双卡运营商/5GA/卫星标/隐藏 VPN 等图标，兼容 iOS 27 Archive）、液态玻璃精细调节、通话录音提示音静音、隔空投送永久所有人开放、Apple Watch 跨版本双向配对、锁屏密码按键主题（.passthm）、CarPlay 壁纸、自定义桌面图标、AI 桌面整理、红点角标清空与快捷指令、原生相机隐藏专业开关（实时直方图/长焦 PIP/双摄录像）及 80+ 项 cfprefsd 安全双向刷写系统隐藏偏好\n"
    "• 内置相册视频转 30fps 动态锁屏壁纸（VideoCAML）、应用启动图定制、应用通知铃声替换（免配对扫描 .app 内置铃声文件名与自动转码）\n"
    "• 防白苹果 MobileGestalt 原位写入（pwrite + F_FULLFSYNC）、免改机型 SiriMode=2、仅恢复硬件身份修复 Face ID、国行 Apple 智能与海外 eSIM 解锁、APFS 零空间换签暂存舱与开屏广告缓存锁死\n\n"
    "All-in-one bilingual (ZH/EN) customization & MobileGestalt super-toolkit for iOS/iPadOS 26.0 – 27.4 Beta, combining Erosion-CN safeguards, GestaltX v1.2.4, Facet v0.2.6 (Wallet cards, Status Bar, Liquid Glass, Call Tone silence, AirDrop permanent Everyone, Watch pairing, Passcode themes, CarPlay wallpapers, Custom Icons, AI Home Organizer, Badges, Pro Camera & 80+ system switches), and upstream Erosion updates."
)


def http_get_bytes(url: str) -> bytes:
    headers = {
        "User-Agent": "Erosion-CN-AltStore-Sync/1.0",
        "Accept": "application/vnd.github+json",
    }
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token and ("api.github.com" in url or "github.com" in url):
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(req, timeout=30) as resp:
        return resp.read()


def inspect_ipa_bytes(ipa_bytes: bytes) -> dict:
    meta: dict = {}
    with zipfile.ZipFile(io.BytesIO(ipa_bytes), "r") as zf:
        info_names = [
            n for n in zf.namelist()
            if n.startswith("Payload/") and n.endswith(".app/Info.plist") and n.count("/") == 2
        ]
        if info_names:
            info = plistlib.loads(zf.read(info_names[0]))
            if info.get("CFBundleVersion"):
                meta["buildVersion"] = str(info["CFBundleVersion"])
            if info.get("MinimumOSVersion"):
                meta["minOSVersion"] = str(info["MinimumOSVersion"])
            if info.get("CFBundleIdentifier"):
                meta["bundleIdentifier"] = str(info["CFBundleIdentifier"])
    return meta


def load_existing_versions() -> dict[str, dict]:
    if not OUTPUT_PATH.exists():
        return {}
    try:
        existing = json.loads(OUTPUT_PATH.read_text(encoding="utf-8"))
        versions = existing.get("apps", [{}])[0].get("versions", [])
        return {v["version"]: v for v in versions if isinstance(v, dict) and "version" in v}
    except Exception:
        return {}


def main() -> None:
    existing_by_ver = load_existing_versions()
    api_url = f"https://api.github.com/repos/{REPO}/releases?per_page=20"
    releases = json.loads(http_get_bytes(api_url).decode("utf-8"))

    versions_out: list[dict] = []
    bundle_id = "com.altion.ErosionX"

    for rel in releases:
        if rel.get("draft") or rel.get("prerelease"):
            continue
        assets = [a for a in rel.get("assets", []) if a.get("name", "").endswith(".ipa")]
        if not assets:
            continue
        asset = assets[0]
        tag = str(rel.get("tag_name") or "").strip()
        version = tag.lstrip("vV")
        if not version:
            continue

        prev = existing_by_ver.get(version, {})
        digest_raw = str(asset.get("digest") or "")
        sha256 = digest_raw.split("sha256:", 1)[1].lower() if digest_raw.startswith("sha256:") else prev.get("sha256")
        build_ver = prev.get("buildVersion")
        min_os = prev.get("minOSVersion", "26.0")

        # Always inspect the newest IPA (or if sha256 is missing) to capture exact CFBundleVersion & MinimumOSVersion
        if (len(versions_out) == 0 and not build_ver) or not sha256:
            local_ipa = ROOT / asset["name"]
            if local_ipa.exists() and local_ipa.stat().st_size == asset.get("size"):
                ipa_bytes = local_ipa.read_bytes()
            else:
                dl_headers = {"User-Agent": "Erosion-CN-AltStore-Sync/1.0"}
                req = urllib.request.Request(asset["browser_download_url"], headers=dl_headers)
                with urllib.request.urlopen(req, timeout=60) as resp:
                    ipa_bytes = resp.read()
            if not sha256:
                sha256 = hashlib.sha256(ipa_bytes).hexdigest()
            ipa_meta = inspect_ipa_bytes(ipa_bytes)
            build_ver = ipa_meta.get("buildVersion") or build_ver
            min_os = ipa_meta.get("minOSVersion") or min_os
            bundle_id = ipa_meta.get("bundleIdentifier") or bundle_id

        entry: dict = {
            "version": version,
        }
        if build_ver:
            entry["buildVersion"] = build_ver
        entry.update({
            "date": rel.get("published_at") or rel.get("created_at"),
            "localizedDescription": (rel.get("body") or f"ErosionX v{version}").strip(),
            "downloadURL": asset["browser_download_url"],
            "size": int(asset["size"]),
            "sha256": sha256,
            "minOSVersion": min_os,
        })
        versions_out.append(entry)
        if len(versions_out) >= MAX_VERSIONS:
            break

    if not versions_out:
        raise RuntimeError("No eligible IPA releases found on GitHub.")

    latest = versions_out[0]
    icon_url = f"https://raw.githubusercontent.com/{REPO}/main/PreviewIcon.png"

    app_obj: dict = {
        "name": "ErosionX",
        "bundleIdentifier": bundle_id,
        "developerName": "Altion (Su-cyber-art)",
        "subtitle": "iOS 26.0–27.4 Beta 系统配置与 MobileGestalt 工具箱（中英双语）",
        "localizedDescription": LOCALIZED_DESC,
        "iconURL": icon_url,
        "tintColor": "#CF7D46",
        "category": "utilities",
        "screenshots": [],
        "appPermissions": {
            "entitlements": [
                "com.apple.security.application-groups"
            ],
            "privacy": {},
        },
        "version": latest["version"],
    }
    if "buildVersion" in latest:
        app_obj["buildVersion"] = latest["buildVersion"]
    app_obj.update({
        "versionDate": latest["date"],
        "versionDescription": latest["localizedDescription"],
        "downloadURL": latest["downloadURL"],
        "size": latest["size"],
        "versions": versions_out,
    })

    source_doc = {
        "name": "ErosionX Official",
        "identifier": "com.altion.erosionx.source",
        "subtitle": "ErosionX 官方自动更新源 (SideStore / AltStore / Feather)",
        "description": "Su-cyber-art/ErosionX 官方软件源：融合 Erosion-CN 安全加固与 GestaltX v1.2.4 全量新特性的 iOS / iPadOS 26.0 – 27.4 Beta 工具箱。每次 GitHub Release 发布自动同步。",
        "iconURL": icon_url,
        "website": f"https://github.com/{REPO}",
        "tintColor": "#CF7D46",
        "featuredApps": [bundle_id],
        "apps": [app_obj],
        "news": [],
    }

    OUTPUT_PATH.write_text(
        json.dumps(source_doc, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    print(f"[OK] Wrote {OUTPUT_PATH} with {len(versions_out)} versions (latest: v{latest['version']}, build {latest.get('buildVersion')}).")


if __name__ == "__main__":
    main()
