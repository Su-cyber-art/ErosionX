# ErosionX — AI Agent & Device Data Bridge Guide (`AGENT.md`)

This document instructs AI coding agents working in the `ErosionX` repository how to build the project and how to interact directly with a user-connected iPhone / iPad over the **ErosionX Data Bridge (`联机数据桥`)**.

---

## 1. Connecting to a Live iPhone / iPad (`联机数据桥`)

On non-jailbroken iOS / iPadOS 26.0 – 27.4 Beta devices, standard macOS tools (`devicectl`, `afc`) cannot read or modify third-party App Store containers or `/var/mobile/Library/Preferences`. Instead, `ErosionX` exposes an authenticated TCP HTTP/JSON **Data Bridge** inside the app (`主页 → 高级工具 → 联机数据桥` or `文件 → 快捷访问 → 联机数据桥`) backed by `splork` / `worse_query` / `Hotd0g` sandbox grants.

When the user connects their iPhone to this Mac (via **USB cable** or **Wi-Fi LAN**), taps **启动 (Start)** in `联机数据桥`, and gives you the **6-digit PIN**:

### Preferred Tool: Built-in Zero-Dependency CLI (`scripts/erosionx-bridge.py`)
`scripts/erosionx-bridge.py` talks directly to `/var/run/usbmuxd` on macOS using only the Python 3 standard library (**no `brew`, `libimobiledevice`, `iproxy`, or `pip` needed**). Omit `--host` to use the physical USB cable, or pass `--host <iPhone-IP>` for Wi-Fi LAN:

```bash
# 0. Check USB-connected iOS devices in /var/run/usbmuxd
python3 scripts/erosionx-bridge.py devices

# 1. Inspect device info, OS build, active exploit route & write policy
python3 scripts/erosionx-bridge.py --pin <PIN> info

# 2. List CSStore2 containers (<50ms): app | group | plugin | system | all
python3 scripts/erosionx-bridge.py --pin <PIN> apps -k app -q <keyword>

# 3. List directories & read files (binary bplist00 auto-decodes to lossless JSON)
python3 scripts/erosionx-bridge.py --pin <PIN> ls prefs
python3 scripts/erosionx-bridge.py --pin <PIN> ls "app:com.tencent.xin/Library/Caches"
python3 scripts/erosionx-bridge.py --pin <PIN> cat prefs/com.apple.springboard.plist
python3 scripts/erosionx-bridge.py --pin <PIN> cat "app:<BundleID>/Documents/foo.bin" -o /tmp/foo.bin

# 4. Recursive search & recent-write hunting (e.g. files modified in last 30s)
python3 scripts/erosionx-bridge.py --pin <PIN> find "app:<BundleID>" -q splash
python3 scripts/erosionx-bridge.py --pin <PIN> find prefs -w 30

# 5. Before / After Snapshot Diff (discovering mutated Plist keys or newly created cache folders)
#    Bridge stays alive permanently in background (with live 6-digit PIN shown on Dynamic Island)
#    until manually stopped or the app is force-killed.
python3 scripts/erosionx-bridge.py --pin <PIN> snap prefs -l A
python3 scripts/erosionx-bridge.py --pin <PIN> diff -b A

# 6. Lossless Plist key editing (preserves CFBoolean/Int/Float & auto-flushes cfprefsd before/after!)
python3 scripts/erosionx-bridge.py --pin <PIN> plist-set prefs/com.apple.springboard.plist SBShowRSSI true -t bool
python3 scripts/erosionx-bridge.py --pin <PIN> plist-del prefs/com.apple.springboard.plist SBShowRSSI

# 7. File upload / in-place write (pwrite + F_FULLFSYNC, auto-creates <file>.erosionx.bak on first write)
python3 scripts/erosionx-bridge.py --pin <PIN> put ./local_file "app:<BundleID>/Documents/target_file" --mkdirs
python3 scripts/erosionx-bridge.py --pin <PIN> restore prefs/com.apple.springboard.plist

# 8. Directory ops, POSIX permissions & splash-ad anti-recreate sentinel (0555 + .erosion_adlock)
python3 scripts/erosionx-bridge.py --pin <PIN> mkdir "app:<BundleID>/Documents/test"
python3 scripts/erosionx-bridge.py --pin <PIN> mv <src> <dst> [--copy | --clone] [--overwrite]
python3 scripts/erosionx-bridge.py --pin <PIN> rm "app:<BundleID>/Library/Caches/temp_file"
python3 scripts/erosionx-bridge.py --pin <PIN> chmod 0755 "app:<BundleID>/Library/Caches/folder"
python3 scripts/erosionx-bridge.py --pin <PIN> adlock lock "app:<BundleID>/Library/Caches/AdFolder"
python3 scripts/erosionx-bridge.py --pin <PIN> adlock unlock "app:<BundleID>/Library/Caches/AdFolder"

# 9. SQLite inspection (zero-lock APFS clone read) & guarded write
python3 scripts/erosionx-bridge.py --pin <PIN> sql "app:<BundleID>/Documents/db.sqlite" "SELECT * FROM tbl LIMIT 20;"
python3 scripts/erosionx-bridge.py --pin <PIN> sql "app:<BundleID>/Documents/db.sqlite" "UPDATE tbl SET flag=1;" --write

# 10. Post Darwin notification or trigger SpringBoard respring
python3 scripts/erosionx-bridge.py --pin <PIN> notify com.apple.Sharing.prefsChanged
python3 scripts/erosionx-bridge.py --pin <PIN> respring
```

---

## 2. Raw HTTP/1.1 Protocol & Path Shorthands (`:18088`)

If you need custom scripting beyond `scripts/erosionx-bridge.py`, connect via `/var/run/usbmuxd` (`MessageType = "Connect"`, `PortNumber = htons(18088) = 43078`) or LAN `http://<iPhone-IP>:18088`, passing header `X-ErosionX-PIN: <6-digit-PIN>` (or HTTP Basic Auth `erosionx:<PIN>`).

### Path Shorthands (`path`, `src`, `dst`)
- `prefs` → `/private/var/mobile/Library/Preferences`
- `springboard` → `/private/var/mobile/Library/SpringBoard`
- `gestalt` → `/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches` (read-only)
- `logs` → `/private/var/mobile/Library/Logs/CrashReporter`
- `media` → `/private/var/mobile/Media`
- `app:<BundleID>[/subpath]` → Resolved via `CSStore2` (`<50ms`) + automatic sandbox read/write grant
- `group:<GroupID>[/subpath]` → Shared AppGroup container
- Any `/var/...` or `/private/var/...` path.

### Endpoints Summary (`Erosion/Tweaks/Bridge/AgentBridgeServer.swift`)
- **Read / Query**:
  - `GET /api/v1/info`
  - `GET /api/v1/containers?kind=all|app|group|plugin|system&q=<kw>&resolve_xattr=0|1`
  - `GET /api/v1/list?path=<expr>`
  - `GET /api/v1/read?path=<expr>&format=auto|plist_json|text|hex|raw&max_bytes=8388608`
  - `GET /api/v1/search?path=<expr>&q=<kw>&max_depth=5&within_sec=<sec>&limit=200`
  - `GET /api/v1/sqlite?path=<expr>&sql=<SELECT...>&limit=300`
  - `POST /api/v1/snapshot?path=<expr>&label=A&max_depth=5&plists=1` & `GET /api/v1/diff?base=A`
- **Write / Mutate** (requires `允许写入与修改` enabled on device, which is ON by default):
  - `POST /api/v1/write?path=<expr>&mkdirs=1&backup=1&inplace=1&allow_empty=0` (raw bytes body; uses `writeFileAtomically` `pwrite + F_FULLFSYNC` on existing files to preserve Inode/owner/mode)
  - `POST /api/v1/plist/set` — JSON body:
    `{"path": "<expr>", "createIfMissing": true, "flushCfprefsd": true, "darwinNotify": [], "changes": [{"key": "ExactKey", "keyPath": ["OptionalNested", "Leaf"], "action": "set|delete", "type": "auto|bool|int|float|string|json|data_base64|data_hex|date", "value": ...}]}`
  - `POST /api/v1/mkdir?path=<expr>&parents=1`
  - `POST /api/v1/delete?path=<expr>`
  - `POST /api/v1/move` — JSON `{"src": "<a>", "dst": "<b>", "op": "move|copy|clone", "overwrite": false}`
  - `POST /api/v1/chmod` — JSON `{"path": "<expr>", "mode": "0755", "adlock": "lock|unlock"}`
  - `POST /api/v1/restore-backup?path=<expr>&remove_bak=0` (rolls back from `<path>.erosionx.bak`)
  - `POST /api/v1/sqlite/exec` — JSON `{"path": "<db>", "sql": "UPDATE ..."}`
  - `POST /api/v1/notify?name=<DarwinNotification>` & `POST /api/v1/respring`

### Mandatory Device Safety Guardrails
1. **Never raw-overwrite `com.apple.MobileGestalt.plist`**: Blocked by `FileSafetyGuard`. All `MobileGestalt` edits must go through `Erosion/Tweaks/MobileGestalt/` (runtime `libMobileGestalt.dylib` descriptor verification + dual-vault backup).
2. **`cfprefsd` Cache Coherence**: Direct file writes to `/private/var/mobile/Library/Preferences/*.plist` without flushing `cfprefsd` will be overwritten or ignored by iOS. Always use `/api/v1/plist/set` (`plist-set` / `plist-del`) or keep `flush_cfprefsd=1` on `/api/v1/write`.
3. **SQLite WAL Safety**: Do not mutate a third-party app's SQLite database while that app is actively open in the foreground (`SQLiteCompanionGuard` checks `fcntl(F_GETLK)` and 10s WAL mtimes).

---

## 3. Repository Build & Coding Conventions

- **Bundle IDs & Entitlements**: Main app `com.altion.ErosionX` + Dynamic Island Live Activity extension `com.altion.ErosionX.BridgeWidget` (`ErosionBridgeWidget/`), sharing App Group `group.com.altion.ErosionX` and `Shared/DataBridgeSharedActivity.swift`.
- **File Synchronization**: `Erosion.xcodeproj` uses `PBXFileSystemSynchronizedRootGroup` on `Erosion/` and `ErosionBridgeWidget/` — new `.swift` / `.m` / `.c` files under either directory compile automatically without editing `project.pbxproj`.
- **Swift Concurrency**: `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and `SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY = YES` are enabled. Mark background models/helpers `nonisolated`, and import `Combine` explicitly in files declaring `ObservableObject` / `@Published`.
- **Bilingual UI**: All user-facing strings must support Simplified Chinese and English via `Bi("中文", "English")` and Apple-native `List(.insetGrouped)` + `#CF7D46` accent styling.
- **Build & Verify Unsigned/Ad-Hoc IPA**: Run `./ipabuild.sh` (outputs `ErosionX_v<MARKETING_VERSION>_Bilingual.ipa` and verifies bundle ID, entitlements, `VideoCAML.bundle`, `FacetStrings.bundle`, and `AirBeepStartSilence.m4a`).
