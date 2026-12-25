# ErosionX Workspace Instructions (`AGENTS.md`)

1. **Connected iPhone / iPad Operations (`联机数据桥`, TCP `:18088`)**:
   - Whenever the user connects an iOS device (or provides a 6-digit PIN) to inspect containers, hunt preferences/caches, or read/write files on their phone, **read [`AGENT.md`](./AGENT.md) first** and use `python3 scripts/erosionx-bridge.py --pin <PIN> ...` (zero external dependencies; connects directly over USB `/var/run/usbmuxd` or Wi-Fi LAN).
2. **Project Build & Architecture**:
   - Target: `Erosion` (`com.altion.ErosionX`, App Group `group.com.altion.ErosionX`, `iOS / iPadOS 26.0 – 27.4 Beta`).
   - `Erosion.xcodeproj` uses `PBXFileSystemSynchronizedRootGroup` on `Erosion/` with `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and `SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY = YES`.
   - Keep UI clean, minimal, Apple-native (`List(.insetGrouped)` + `#CF7D46` accent), and bilingual (`Bi("中文", "English")`).
   - Build & verify Release IPA via `./ipabuild.sh`. For GitHub CLI commands in this repo, pass `-R Su-cyber-art/ErosionX`.
