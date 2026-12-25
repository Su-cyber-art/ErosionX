// SPDX-License-Identifier: GPL-3.0-only
//
//  AgentBridgeServer.swift
//  ErosionX
//
//  Full Read-Write USB (usbmuxd :18088) & LAN HTTP/JSON Agent Bridge with dynamic 6-digit PIN,
//  constant-time auth + brute-force lockout, ~3-minute background keep-alive for cross-app
//  snapshot diffing, on-demand R/O & R/W sandbox grants, anti-brick guardrails, and audit log.
//

import Foundation
import Combine
import Network
import UIKit
import Security
import Darwin

struct AgentBridgeEvent: Identifiable, Sendable {
    let id = UUID()
    let timestamp = Date()
    let method: String
    let message: String
    let isError: Bool
}

enum AgentBridgeState: Equatable, Sendable {
    case stopped
    case starting
    case running(port: UInt16)
    case failed(String)
}

@MainActor
final class AgentBridgeServer: ObservableObject {
    static let shared = AgentBridgeServer()
    nonisolated static let defaultPort: UInt16 = 18088

    @Published private(set) var state: AgentBridgeState = .stopped
    @Published private(set) var wifiIP: String?
    @Published private(set) var pin: String = ""
    @Published private(set) var activeConnectionsCount: Int = 0
    @Published private(set) var totalRequestsServed: Int = 0
    @Published private(set) var events: [AgentBridgeEvent] = []

    @Published var allowWriteAccess: Bool = true {
        didSet {
            engine?.setWritePolicy(allowWrite: allowWriteAccess, autoBackup: autoBackupOnWrite)
        }
    }

    @Published var autoBackupOnWrite: Bool = true {
        didSet {
            engine?.setWritePolicy(allowWrite: allowWriteAccess, autoBackup: autoBackupOnWrite)
        }
    }

    @Published var keepAliveInBackground: Bool = true

    private var engine: AgentBridgeHTTPEngine?
    private var bgEnterObserver: NSObjectProtocol?
    private var fgEnterObserver: NSObjectProtocol?
    private var bgTaskID: UIBackgroundTaskIdentifier = .invalid
    private var grantedPaths: Set<String> = []

    private init() {}

    var lanURLString: String? {
        guard case .running(let port) = state, let wifiIP, !wifiIP.isEmpty else {
            return nil
        }
        return "http://\(wifiIP):\(port)"
    }

    var boundPort: UInt16 {
        if case .running(let port) = state {
            return port
        }
        return Self.defaultPort
    }

    var networkByteOrderPort: Int {
        let p = Int(boundPort)
        return ((p & 0xFF) << 8) | ((p >> 8) & 0xFF)
    }

    /// Builds a self-contained, zero-script prompt that any Mac AI coding agent (Antigravity, Claude Code,
    /// Cursor, Codex, Windsurf, etc.) can read to immediately connect over USB (/var/run/usbmuxd) or LAN
    /// and perform read, A/B snapshot diffing, and guarded read-write operations.
    func buildAgentPrompt() -> String {
        let activePIN = pin.isEmpty ? "000000" : pin
        let port = boundPort
        let portBE = networkByteOrderPort
        let lanInfo = lanURLString ?? "未连接同一 Wi-Fi（请直接使用下方 USB usbmuxd 方式）"
        let modeDesc = allowWriteAccess
            ? "读写全开 (READ-WRITE)" + (autoBackupOnWrite ? " · 首次修改自动留存 .erosionx.bak" : "")
            : "仅只读 (READ-ONLY)"
        let devModel = machineName()
        let osVer = ProcessInfo.processInfo.operatingSystemVersionString
        let osBld = buildNumber()
        let route = wq.effectiveRouteSummary()

        if LocalizationManager.isEnglish {
            return """
            # ErosionX iPhone Live Read-Write & Diff Bridge (For AI Agent)

            My iPhone is connected to this Mac (via USB cable or Wi-Fi LAN) with the ErosionX Agent Bridge running. Use the built-in HTTP/JSON API below to inspect containers, run A/B snapshot diffs, or modify Plists/files directly (**no external scripts, brew, or pip packages required**).

            ## 1. Live Session Credentials
            - Device: `\(devModel)` · `\(osVer) (\(osBld))` · Route: `\(route)`
            - Access Policy: `\(allowWriteAccess ? "READ-WRITE" : "READ-ONLY")`\(autoBackupOnWrite ? " (auto-creates `<file>.erosionx.bak` before first edit)" : "")
            - USB TCP Port: `\(port)` (`usbmuxd` big-endian `PortNumber = \(portBE)`)
            - LAN URL: `\(lanURLString ?? "USB-only (not on Wi-Fi)")`
            - Dynamic 6-Digit PIN: `\(activePIN)` (pass header `X-ErosionX-PIN: \(activePIN)`)

            ## 2. Zero-Dependency Mac USB Transport (Built-in `/var/run/usbmuxd` + stdlib `python3`)
            Run standard-library `python3` to talk directly over the USB cable without `iproxy`/`libimobiledevice` (or use `curl -H "X-ErosionX-PIN: \(activePIN)" \(lanURLString ?? "http://<LAN-IP>:\(port)")/api/v1/info` if on same Wi-Fi):

            ```python
            import json, plistlib, socket, struct, urllib.parse

            PIN = "\(activePIN)"
            PORT_BE = \(portBE)  # htons(\(port))

            def _mux(msg):
                s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                s.connect("/var/run/usbmuxd")
                b = plistlib.dumps(msg)
                s.sendall(struct.pack("<4I", 16 + len(b), 1, 8, 1) + b)
                hdr = b""
                while len(hdr) < 16: hdr += s.recv(16 - len(hdr))
                n = struct.unpack("<4I", hdr)[0] - 16
                d = b""
                while len(d) < n: d += s.recv(n - len(d))
                return s, plistlib.loads(d)

            def iphone_api(method, path, params=None, json_body=None, raw_body=None):
                if params: path += "?" + urllib.parse.urlencode(params)
                body = json.dumps(json_body).encode() if json_body is not None else (raw_body or b"")
                ct = "application/json" if json_body is not None else "application/octet-stream"
                s, r = _mux({"MessageType": "ListDevices"}); s.close()
                devs = [x for x in r["DeviceList"] if x["Properties"].get("ConnectionType") == "USB"] or r["DeviceList"]
                s, c = _mux({"MessageType": "Connect", "DeviceID": devs[0]["DeviceID"], "PortNumber": PORT_BE})
                assert c.get("Number") == 0, f"usbmuxd connect failed: {c}"
                req = f"{method} {path} HTTP/1.1\\r\\nHost: localhost\\r\\nX-ErosionX-PIN: {PIN}\\r\\nContent-Type: {ct}\\r\\nContent-Length: {len(body)}\\r\\nConnection: close\\r\\n\\r\\n".encode() + body
                s.sendall(req)
                resp = b"".join(iter(lambda: s.recv(65536), b"")); s.close()
                hdr, payload = resp.split(b"\\r\\n\\r\\n", 1)
                return payload if b"application/octet-stream" in hdr.lower() else json.loads(payload)

            print(json.dumps(iphone_api("GET", "/api/v1/info"), indent=2, ensure_ascii=False))
            ```

            ## 3. Path Shorthands (accepted by all `path` / `src` / `dst` parameters)
            - `prefs` -> `/private/var/mobile/Library/Preferences` (e.g. `prefs/com.apple.springboard.plist`)
            - `springboard` -> `/private/var/mobile/Library/SpringBoard`
            - `gestalt` -> MobileGestalt cache directory (read-only inspection)
            - `logs` -> `/private/var/mobile/Library/Logs/CrashReporter`
            - `media` -> `/private/var/mobile/Media`
            - `app:<BundleID>` -> App data container via `CSStore2` (e.g. `app:com.tencent.xin/Documents`)
            - `group:<GroupID>` -> Shared AppGroup container
            - Or any `/var/mobile/...` / `/private/var/...` path (sandbox R/O or R/W access is granted automatically).

            ## 4. HTTP Endpoints
            ### Read, Search & A/B Snapshot Diff
            - `GET /api/v1/info`: Device model, OS build, active exploit route, CSStore2 & write policy
            - `GET /api/v1/containers?kind=all|app|group|plugin|system&q=<kw>`: `<50ms` container list
            - `GET /api/v1/list?path=<expr>`: List directory (`modeOctal`, `size`, `hasBackup`, `isAdLocked`)
            - `GET /api/v1/read?path=<expr>&format=auto|plist_json|text|hex|raw`: Auto-decodes binary `bplist00` to JSON; `raw` downloads bytes
            - `GET /api/v1/search?path=<expr>&q=<kw>&max_depth=5&within_sec=30`: Recursive search / recent-write hunter
            - `GET /api/v1/sqlite?path=<db>&sql=<SELECT...>`: Zero-lock APFS clone read-only SQLite query
            - `POST /api/v1/snapshot?path=<expr>&label=A&max_depth=5`: Capture baseline snapshot A in memory (~3 min background keep-alive while user toggles settings/apps)
            - `GET /api/v1/diff?base=A`: Diff live filesystem + exact `.plist` key-by-key mutations (`oldValue -> newValue`)

            ### Safe Write, Plist Patching (+ `cfprefsd` Sync) & Rollback
            - `POST /api/v1/plist/set`: Lossless binary/XML Plist key patcher; **flushes `cfprefsd` before & after and posts Darwin notifications**. JSON body:
              `{"path": "prefs/com.apple.springboard.plist", "changes": [{"key": "KeyName", "action": "set", "type": "bool|int|float|string|json|data_base64|data_hex|auto", "value": true}]}` (use `"keyPath": ["DictA", "KeyB"]` for nested dicts, `"action": "delete"` to remove)
            - `POST /api/v1/write?path=<expr>&mkdirs=1`: Raw bytes body; in-place `pwrite + F_FULLFSYNC` preserving Inode & ownership
            - `POST /api/v1/chmod?path=<dir>&adlock=lock|unlock` (or `&mode=0755`): `adlock=lock` wipes cached ad files + places `0444` `.erosion_adlock` + sets `0555`; `unlock` restores `0755`
            - `POST /api/v1/mkdir?path=<expr>` / `POST /api/v1/delete?path=<expr>` / `POST /api/v1/move?src=<a>&dst=<b>&op=move|copy|clone&overwrite=1`
            - `POST /api/v1/sqlite/exec`: JSON `{"path": "<db>", "sql": "UPDATE ..."}` (guarded by active WAL lock check + `.erosionx.bak`)
            - `POST /api/v1/restore-backup?path=<expr>`: Roll back `<expr>` from `<expr>.erosionx.bak` in-place
            - `POST /api/v1/notify?name=<DarwinNotif>` / `POST /api/v1/respring`: Post Darwin notification or respring

            > Guardrails: Raw overwrites of `com.apple.MobileGestalt.plist`, factory backup vaults, container roots, and Keychain/private keys are blocked. Use `/api/v1/restore-backup` to revert any test edit. Ready for instructions:
            """
        }

        return """
        # ErosionX iPhone 联机探测与读写桥授权（供 AI Agent 直接调用）

        我的 iPhone 已连接当前 Mac 并在 ErosionX 中启动了联机探测与读写桥。请直接通过下方内置 HTTP/JSON 接口帮我检索容器、前后快照抓包对比或修改配置文件（**无需任何外部脚本，无需安装 `brew` / `iproxy` / `pymobiledevice3`**）。

        ## 1. 当前实时连接参数
        - 设备环境：`\(devModel)` · `\(osVer) (\(osBld))` · 沙盒路由：`\(route)`
        - 权限策略：`\(modeDesc)`
        - USB 监听端口：`\(port)`（`usbmuxd` 网络字节序 `PortNumber = \(portBE)`）
        - 局域网地址：`\(lanInfo)`
        - 动态 6 位 PIN：`\(activePIN)`（所有请求头携带 `X-ErosionX-PIN: \(activePIN)`）

        ## 2. Mac 零依赖 USB 数据线直连代码（macOS 原生 `/var/run/usbmuxd` + 内置 `python3`）
        插着数据线时优先用下方 20 行标准库 Python 直通手机端口（无视路由器/校园网 Wi-Fi 隔离；若在同一局域网也可直接 `curl -H "X-ErosionX-PIN: \(activePIN)" \(lanURLString ?? "http://<手机IP>:\(port)")/api/v1/info`）：

        ```python
        import json, plistlib, socket, struct, urllib.parse

        PIN = "\(activePIN)"
        PORT_BE = \(portBE)  # htons(\(port))

        def _mux(msg):
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            s.connect("/var/run/usbmuxd")
            b = plistlib.dumps(msg)
            s.sendall(struct.pack("<4I", 16 + len(b), 1, 8, 1) + b)
            hdr = b""
            while len(hdr) < 16: hdr += s.recv(16 - len(hdr))
            n = struct.unpack("<4I", hdr)[0] - 16
            d = b""
            while len(d) < n: d += s.recv(n - len(d))
            return s, plistlib.loads(d)

        def iphone_api(method, path, params=None, json_body=None, raw_body=None):
            if params: path += "?" + urllib.parse.urlencode(params)
            body = json.dumps(json_body).encode() if json_body is not None else (raw_body or b"")
            ct = "application/json" if json_body is not None else "application/octet-stream"
            s, r = _mux({"MessageType": "ListDevices"}); s.close()
            devs = [x for x in r["DeviceList"] if x["Properties"].get("ConnectionType") == "USB"] or r["DeviceList"]
            s, c = _mux({"MessageType": "Connect", "DeviceID": devs[0]["DeviceID"], "PortNumber": PORT_BE})
            assert c.get("Number") == 0, f"usbmuxd connect failed: {c}"
            req = f"{method} {path} HTTP/1.1\\r\\nHost: localhost\\r\\nX-ErosionX-PIN: {PIN}\\r\\nContent-Type: {ct}\\r\\nContent-Length: {len(body)}\\r\\nConnection: close\\r\\n\\r\\n".encode() + body
            s.sendall(req)
            resp = b"".join(iter(lambda: s.recv(65536), b"")); s.close()
            hdr, payload = resp.split(b"\\r\\n\\r\\n", 1)
            return payload if b"application/octet-stream" in hdr.lower() else json.loads(payload)

        print(json.dumps(iphone_api("GET", "/api/v1/info"), indent=2, ensure_ascii=False))
        ```

        ## 3. 通用路径快捷表达式（所有 `path` / `src` / `dst` 参数均支持）
        - `prefs` → `/private/var/mobile/Library/Preferences`（例如 `prefs/com.apple.springboard.plist`）
        - `springboard` → `/private/var/mobile/Library/SpringBoard`
        - `gestalt` → `MobileGestalt` 系统缓存目录（仅只读核验）
        - `logs` → `/private/var/mobile/Library/Logs/CrashReporter`
        - `media` → `/private/var/mobile/Media`
        - `app:<BundleID>` → 通过 `CSStore2` 秒级定位应用数据容器（例如 `app:com.tencent.xin/Documents`）
        - `group:<GroupID>` → 共享应用组容器
        - 或任意 `/var/mobile/...`、`/private/var/...` 绝对路径（服务端自动按需申请沙盒读/写令牌）。

        ## 4. 全套 HTTP 接口手册
        ### 读取、检索与前后快照抓包 (Read & A/B Diff)
        - `GET /api/v1/info`：查看机型、系统构建号、活跃漏洞路由、`CSStore2` 与当前读写策略
        - `GET /api/v1/containers?kind=all|app|group|plugin|system&q=<关键词>`：`<50ms` 列出全机应用与共享组真实路径
        - `GET /api/v1/list?path=<路径>`：列出目录条目（含 `modeOctal`、大小、`hasBackup`、`isAdLocked`）
        - `GET /api/v1/read?path=<路径>&format=auto|plist_json|text|hex|raw`：读取文件（二进制 `bplist00` 自动无损转 JSON；`raw` 下载原始二进制）
        - `GET /api/v1/search?path=<路径>&q=<关键词>&max_depth=5&within_sec=30`：递归搜索文件名或抓取最近 N 秒内刚写入的文件
        - `GET /api/v1/sqlite?path=<db路径>&sql=<SELECT语句>`：基于 APFS 零锁快照只读查询运行中数据库的表结构与数据
        - `POST /api/v1/snapshot?path=<路径>&label=A&max_depth=5`：拍摄内存基准快照 A（已开启约 3 分钟后台保活，可让我切去系统设置或目标 App 触发操作）
        - `GET /api/v1/diff?base=A`：对比当前状态与快照 A 的新增/修改/删除文件及精确到 `.plist` 键路径的 `oldValue -> newValue` 变化

        ### 安全写入、Plist 无损改键刷缓存与一键回滚 (Write & Mutate)
        - `POST /api/v1/plist/set`：无损修改/删除二进制或 XML Plist 键值，操作 `Library/Preferences` 前后**自动双向刷写 `cfprefsd` 并发送 Darwin 通知**。JSON Body：
          `{"path": "prefs/com.apple.springboard.plist", "changes": [{"key": "键名", "action": "set", "type": "bool|int|float|string|json|data_base64|data_hex|auto", "value": true}]}`（嵌套路径传 `"keyPath": ["父字典", "子键"]`；删键传 `"action": "delete"`）
        - `POST /api/v1/write?path=<路径>&mkdirs=1`：Body 传原始文件字节，默认无零字节窗口原位覆盖（`pwrite + F_FULLFSYNC`，保留 Inode 与权限）
        - `POST /api/v1/chmod?path=<目录>&adlock=lock|unlock`（或 `&mode=0755`）：`adlock=lock` 自动清空该广告目录并写入 `0444` `.erosion_adlock` + 锁死 `0555`；`unlock` 恢复 `0755`
        - `POST /api/v1/mkdir?path=<路径>` / `POST /api/v1/delete?path=<路径>` / `POST /api/v1/move?src=<源>&dst=<目标>&op=move|copy|clone&overwrite=1`
        - `POST /api/v1/sqlite/exec`：JSON Body `{"path": "<db>", "sql": "UPDATE ..."}`（自动预检活跃 WAL 锁并留存 `.erosionx.bak`）
        - `POST /api/v1/restore-backup?path=<路径>`：从 `<路径>.erosionx.bak` 原位无损回滚并同步 `cfprefsd`
        - `POST /api/v1/notify?name=<Darwin通知名>` / `POST /api/v1/respring`：派发 Darwin 通知或触发 SpringBoard 注销

        > 安全边界：直接覆盖/删除 `com.apple.MobileGestalt.plist`、原厂双金库备份、容器根目录与钥匙串私钥已被硬护栏拦截；实验性修改若需还原可随时调 `/api/v1/restore-backup`。下面请按我的需求开始操作：
        """
    }

    func start() {
        stop()

        let ip = Self.currentWiFiIPv4()
        let freshPIN = Self.generatePIN()
        self.wifiIP = ip
        self.pin = freshPIN
        self.state = .starting
        self.totalRequestsServed = 0
        self.events.removeAll()

        UIApplication.shared.isIdleTimerDisabled = true
        installLifecycleObservers()

        let isEn = LocalizationManager.isEnglish

        let newEngine = AgentBridgeHTTPEngine(
            pin: freshPIN,
            isEnglish: isEn,
            allowWrite: allowWriteAccess,
            autoBackup: autoBackupOnWrite,
            deviceSummaryProvider: { [weak self] in
                await MainActor.run {
                    self?.captureDeviceSummary() ?? Self.fallbackDeviceSummary()
                }
            },
            resolveAndGrantAccess: { [weak self] rawExpr, requireWrite in
                await MainActor.run {
                    guard let self else {
                        return .failure(NSError(domain: "ErosionX.Bridge", code: 503, userInfo: [
                            NSLocalizedDescriptionKey: "Bridge stopped"
                        ]))
                    }
                    return self.resolvePathAndEnsureAccess(rawExpr, requireWrite: requireWrite)
                }
            },
            containersProvider: { [weak self] kindFilter, query, resolveXattr in
                guard let self else { return [] }
                return await self.collectContainers(kindFilter: kindFilter, query: query, resolveXattr: resolveXattr)
            },
            triggerRespring: {
                await MainActor.run {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        ErosionManager.shared.shouldRespring = true
                    }
                }
            },
            onStateChange: { [weak self] nextState in
                Task { @MainActor in
                    guard let self, self.engine != nil else { return }
                    self.state = nextState
                    switch nextState {
                    case .running(let p):
                        let modeStr = self.allowWriteAccess
                            ? Bi("读写模式", "Read-Write")
                            : Bi("只读模式", "Read-Only")
                        self.recordEvent(
                            method: "START",
                            message: Bi(
                                "联机桥已就绪 [\(modeStr)]（USB 端口 \(p) / 局域网 \(self.wifiIP ?? "未连 Wi-Fi")）",
                                "Agent Bridge listening [\(modeStr)] on USB :\(p) / LAN \(self.wifiIP ?? "USB-only")"
                            ),
                            isError: false
                        )
                    case .failed(let err):
                        self.recordEvent(method: "ERR", message: err, isError: true)
                        UIApplication.shared.isIdleTimerDisabled = false
                    default:
                        break
                    }
                }
            },
            onConnectionCount: { [weak self] count in
                Task { @MainActor in
                    self?.activeConnectionsCount = count
                }
            },
            onAudit: { [weak self] method, msg, isErr in
                Task { @MainActor in
                    guard let self else { return }
                    if !isErr {
                        self.totalRequestsServed += 1
                    }
                    self.recordEvent(method: method, message: msg, isError: isErr)
                }
            }
        )
        self.engine = newEngine
        newEngine.start()
    }

    func rotatePIN() {
        let next = Self.generatePIN()
        self.pin = next
        engine?.updatePIN(next)
        recordEvent(
            method: "PIN",
            message: Bi("已轮换新 6 位动态 PIN 码", "Rotated 6-digit dynamic PIN"),
            isError: false
        )
    }

    func stop() {
        endBackgroundKeepAliveTask()
        removeLifecycleObservers()
        UIApplication.shared.isIdleTimerDisabled = false

        if let active = engine {
            engine = nil
            active.stop()
        }

        for p in grantedPaths {
            wq.releaseAccess(path: p)
        }
        grantedPaths.removeAll()
        activeConnectionsCount = 0

        if state != .stopped {
            state = .stopped
            recordEvent(
                method: "STOP",
                message: Bi("联机桥已关闭并释放所有临时沙盒句柄", "Bridge stopped and released temporary sandbox handles"),
                isError: false
            )
        }
    }

    func refreshNetworkAddress() {
        wifiIP = Self.currentWiFiIPv4()
    }

    // MARK: - Lifecycle & ~3-Minute Background Keep-Alive (for A/B Diff across iOS Settings / Apps)

    private func installLifecycleObservers() {
        removeLifecycleObservers()
        bgEnterObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.engine != nil else { return }
                if self.keepAliveInBackground {
                    self.beginBackgroundKeepAliveTask()
                } else {
                    self.stop()
                }
            }
        }
        fgEnterObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.endBackgroundKeepAliveTask()
                self?.refreshNetworkAddress()
            }
        }
    }

    private func removeLifecycleObservers() {
        if let obs = bgEnterObserver {
            NotificationCenter.default.removeObserver(obs)
            bgEnterObserver = nil
        }
        if let obs = fgEnterObserver {
            NotificationCenter.default.removeObserver(obs)
            fgEnterObserver = nil
        }
    }

    private func beginBackgroundKeepAliveTask() {
        endBackgroundKeepAliveTask()
        bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "ErosionX.AgentBridgeKeepAlive") { [weak self] in
            Task { @MainActor in
                self?.recordEvent(
                    method: "BG",
                    message: Bi("后台保活时间到期，已自动关闭联机桥", "Background keep-alive expired; bridge stopped"),
                    isError: false
                )
                self?.stop()
            }
        }
        recordEvent(
            method: "BG",
            message: Bi("已进入后台抓包保活模式（可切去系统设置或其他 App 触发操作对比）", "Background keep-alive active for cross-app snapshot diffing"),
            isError: false
        )
    }

    private func endBackgroundKeepAliveTask() {
        if bgTaskID != .invalid {
            UIApplication.shared.endBackgroundTask(bgTaskID)
            bgTaskID = .invalid
        }
    }

    private func recordEvent(method: String, message: String, isError: Bool) {
        events.insert(AgentBridgeEvent(method: method, message: message, isError: isError), at: 0)
        if events.count > 80 {
            events = Array(events.prefix(80))
        }
    }

    // MARK: - Smart Read / Read-Write Path Resolution & Granting

    func resolvePathAndEnsureAccess(_ rawInput: String, requireWrite: Bool) -> Result<String, Error> {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "Empty path expression"
            ]))
        }

        let resolvedRaw: String
        if trimmed == "prefs" || trimmed.hasPrefix("prefs/") {
            let sub = trimmed == "prefs" ? "" : String(trimmed.dropFirst("prefs".count))
            resolvedRaw = "/private/var/mobile/Library/Preferences" + sub
        } else if trimmed == "springboard" || trimmed.hasPrefix("springboard/") {
            let sub = trimmed == "springboard" ? "" : String(trimmed.dropFirst("springboard".count))
            resolvedRaw = "/private/var/mobile/Library/SpringBoard" + sub
        } else if trimmed == "gestalt" || trimmed.hasPrefix("gestalt/") {
            let sub = trimmed == "gestalt" ? "" : String(trimmed.dropFirst("gestalt".count))
            resolvedRaw = "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches" + sub
        } else if trimmed == "logs" || trimmed.hasPrefix("logs/") {
            let sub = trimmed == "logs" ? "" : String(trimmed.dropFirst("logs".count))
            resolvedRaw = "/private/var/mobile/Library/Logs/CrashReporter" + sub
        } else if trimmed == "media" || trimmed.hasPrefix("media/") {
            let sub = trimmed == "media" ? "" : String(trimmed.dropFirst("media".count))
            resolvedRaw = "/private/var/mobile/Media" + sub
        } else if trimmed.hasPrefix("app:") {
            let rest = String(trimmed.dropFirst(4))
            let slashIdx = rest.firstIndex(of: "/")
            let bid = slashIdx.map { String(rest[..<$0]) } ?? rest
            let sub = slashIdx.map { String(rest[$0...]) } ?? ""
            let containerPath = fsHandlers.getContainerPath(at: FSURL.appContainers, forMatch: bid)
            guard !containerPath.isEmpty else {
                return .failure(NSError(domain: "ErosionX.Bridge", code: 404, userInfo: [
                    NSLocalizedDescriptionKey: "App container not found for Bundle ID '\(bid)'"
                ]))
            }
            resolvedRaw = containerPath + sub
        } else if trimmed.hasPrefix("group:") {
            let rest = String(trimmed.dropFirst(6))
            let slashIdx = rest.firstIndex(of: "/")
            let targetGroup = (slashIdx.map { String(rest[..<$0]) } ?? rest).lowercased()
            let sub = slashIdx.map { String(rest[$0...]) } ?? ""
            var matchedRoot: String?
            for rawGroup in fsHandlers.getDirPaths(FSURL.appGroup.path) {
                let gURL = URL(fileURLWithPath: rawGroup)
                let wasActive = wq.hasActiveAccess(path: rawGroup)
                if !wasActive {
                    if wq.grantAccess(path: rawGroup, requireWrite: false).0 {
                        grantedPaths.insert(rawGroup)
                    }
                }
                if let gid = CSStoreEngine.shared.bundleID(forContainerPath: rawGroup, allowDiscovery: false) ?? getBIDFromXattr(gURL),
                   gid.lowercased() == targetGroup {
                    matchedRoot = rawGroup
                    break
                }
            }
            guard let matchedRoot else {
                return .failure(NSError(domain: "ErosionX.Bridge", code: 404, userInfo: [
                    NSLocalizedDescriptionKey: "AppGroup container not found for '\(targetGroup)'"
                ]))
            }
            resolvedRaw = matchedRoot + sub
        } else {
            resolvedRaw = trimmed.hasPrefix("/") ? trimmed : ("/" + trimmed)
        }

        let canonical = AgentBridgeInspector.canonicalPrivatePath(resolvedRaw)
        if canonical.contains("..") {
            return .failure(NSError(domain: "ErosionX.Bridge", code: 400, userInfo: [
                NSLocalizedDescriptionKey: "Parent traversal '..' is not allowed"
            ]))
        }
        if let blocked = AgentBridgeInspector.sensitiveBlockReason(forPath: canonical) {
            return .failure(NSError(domain: "ErosionX.Bridge", code: 403, userInfo: [
                NSLocalizedDescriptionKey: blocked
            ]))
        }

        ensureAccessGrantForCanonicalPath(canonical, requireWrite: requireWrite)
        return .success(canonical)
    }

    private func hasSufficientAccess(_ canonical: String, requireWrite: Bool) -> Bool {
        if !requireWrite {
            return fm.isReadableFile(atPath: canonical)
        }
        let parent = (canonical as NSString).deletingLastPathComponent
        var st = stat()
        if lstat(canonical, &st) == 0 {
            return fm.isWritableFile(atPath: canonical) && (parent.isEmpty || fm.isWritableFile(atPath: parent))
        }
        var probe = parent
        while !probe.isEmpty && probe != "/" && !fm.fileExists(atPath: probe) {
            probe = (probe as NSString).deletingLastPathComponent
        }
        return !probe.isEmpty && fm.isWritableFile(atPath: probe)
    }

    private func ensureAccessGrantForCanonicalPath(_ canonical: String, requireWrite: Bool) {
        if hasSufficientAccess(canonical, requireWrite: requireWrite) {
            return
        }

        if let containerRoot = FileSafetyGuard.containingContainerRoot(for: URL(fileURLWithPath: canonical)) {
            let rootPriv = AgentBridgeInspector.canonicalPrivatePath(containerRoot.path)
            let had = wq.hasActiveAccess(path: rootPriv)
            if wq.grantAccess(path: rootPriv, requireWrite: requireWrite).0 && !had {
                grantedPaths.insert(rootPriv)
            }
        } else if canonical == "/private/var/mobile/Library" || canonical.hasPrefix("/private/var/mobile/Library/") {
            let libRoot = "/private/var/mobile/Library"
            let had = wq.hasActiveAccess(path: libRoot)
            if wq.grantAccess(path: libRoot, requireWrite: requireWrite).0 && !had {
                grantedPaths.insert(libRoot)
            }
            if !hasSufficientAccess(canonical, requireWrite: requireWrite) {
                _ = try? Hotd0g.grant(libRoot)
            }
        } else if canonical == "/private/var/mobile/Media" || canonical.hasPrefix("/private/var/mobile/Media/") {
            let mediaRoot = "/private/var/mobile/Media"
            let had = wq.hasActiveAccess(path: mediaRoot)
            if wq.grantAccess(path: mediaRoot, requireWrite: requireWrite).0 && !had {
                grantedPaths.insert(mediaRoot)
            }
            if !hasSufficientAccess(canonical, requireWrite: requireWrite) {
                _ = try? Hotd0g.grant(mediaRoot)
            }
        }

        if !hasSufficientAccess(canonical, requireWrite: requireWrite) {
            var ancestor = (canonical as NSString).deletingLastPathComponent
            while !ancestor.isEmpty && ancestor != "/" && !fm.fileExists(atPath: ancestor) {
                ancestor = (ancestor as NSString).deletingLastPathComponent
            }
            if !ancestor.isEmpty && ancestor != "/" {
                let hadParent = wq.hasActiveAccess(path: ancestor)
                if wq.grantAccess(path: ancestor, requireWrite: requireWrite).0 && !hadParent {
                    grantedPaths.insert(ancestor)
                }
            }
        }

        var st = stat()
        if lstat(canonical, &st) == 0 && !hasSufficientAccess(canonical, requireWrite: requireWrite) {
            let hadDirect = wq.hasActiveAccess(path: canonical)
            if wq.grantAccess(path: canonical, requireWrite: requireWrite).0 && !hadDirect {
                grantedPaths.insert(canonical)
            }
        }
    }

    // MARK: - Container Graph Enumeration (@MainActor)

    func collectContainers(kindFilter: String, query: String, resolveXattr: Bool) async -> [BridgeContainerEntry] {
        let kind = kindFilter.lowercased()
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var list: [BridgeContainerEntry] = []

        if kind == "all" || kind == "system" {
            let sysShortcuts: [(id: String, name: String, path: String)] = [
                ("prefs", "System & SpringBoard Preferences", "/private/var/mobile/Library/Preferences"),
                ("springboard", "SpringBoard Home & StatusBar", "/private/var/mobile/Library/SpringBoard"),
                ("gestalt", "MobileGestalt SystemGroup Cache", "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches"),
                ("logs", "Analytics & CrashReporter Logs", "/private/var/mobile/Library/Logs/CrashReporter"),
                ("media", "User Media & Ringtones (iTunes_Control)", "/private/var/mobile/Media")
            ]
            for s in sysShortcuts {
                list.append(BridgeContainerEntry(
                    kind: "system",
                    identifier: s.id,
                    displayName: s.name,
                    uuid: "-",
                    path: s.path
                ))
            }
        }

        let snap = CSStoreEngine.shared.loadSnapshot(allowInodeDiscovery: true)

        if kind == "all" || kind == "app" {
            if let snap, snap.hasBundleIDMap {
                for (rawPath, bid) in snap.appContainers {
                    let priv = AgentBridgeInspector.canonicalPrivatePath(rawPath)
                    let uuid = (priv as NSString).lastPathComponent
                    let disp = CSStoreEngine.shared.localizedName(forBundleID: bid) ?? bid
                    list.append(BridgeContainerEntry(
                        kind: "app",
                        identifier: bid,
                        displayName: disp,
                        uuid: uuid,
                        path: priv
                    ))
                }
            } else {
                for rawPath in fsHandlers.getDirPaths(FSURL.appContainers.path) {
                    let priv = AgentBridgeInspector.canonicalPrivatePath(rawPath)
                    let uuid = (priv as NSString).lastPathComponent
                    let bid = resolveXattr ? (getBIDFromXattr(URL(fileURLWithPath: priv)) ?? "") : ""
                    let disp = bid.isEmpty ? uuid : (CSStoreEngine.shared.localizedName(forBundleID: bid) ?? bid)
                    list.append(BridgeContainerEntry(
                        kind: "app",
                        identifier: bid.isEmpty ? uuid : bid,
                        displayName: disp,
                        uuid: uuid,
                        path: priv
                    ))
                }
            }
        }

        if kind == "all" || kind == "group" {
            let groups = snap?.appGroups ?? fsHandlers.getDirPaths(FSURL.appGroup.path)
            for rawPath in groups {
                let priv = AgentBridgeInspector.canonicalPrivatePath(rawPath)
                let uuid = (priv as NSString).lastPathComponent
                var gid = CSStoreEngine.shared.bundleID(forContainerPath: rawPath, allowDiscovery: false) ?? ""
                if gid.isEmpty && resolveXattr {
                    let wasActive = wq.hasActiveAccess(path: priv)
                    if !wasActive && wq.grantAccess(path: priv, requireWrite: false).0 {
                        grantedPaths.insert(priv)
                    }
                    gid = getBIDFromXattr(URL(fileURLWithPath: priv)) ?? ""
                }
                list.append(BridgeContainerEntry(
                    kind: "group",
                    identifier: gid.isEmpty ? uuid : gid,
                    displayName: gid.isEmpty ? "AppGroup (\(uuid.prefix(8)))" : gid,
                    uuid: uuid,
                    path: priv
                ))
            }
        }

        if kind == "plugin", let snap {
            for (rawPath, bid) in snap.pluginContainers {
                let priv = AgentBridgeInspector.canonicalPrivatePath(rawPath)
                let uuid = (priv as NSString).lastPathComponent
                list.append(BridgeContainerEntry(
                    kind: "plugin",
                    identifier: bid.isEmpty ? uuid : bid,
                    displayName: bid.isEmpty ? "Plugin (\(uuid.prefix(8)))" : bid,
                    uuid: uuid,
                    path: priv
                ))
            }
        }

        let filtered: [BridgeContainerEntry]
        if q.isEmpty {
            filtered = list
        } else {
            filtered = list.filter {
                $0.identifier.localizedCaseInsensitiveContains(q)
                    || $0.displayName.localizedCaseInsensitiveContains(q)
                    || $0.uuid.localizedCaseInsensitiveContains(q)
                    || $0.path.localizedCaseInsensitiveContains(q)
            }
        }

        return filtered.sorted { lhs, rhs in
            if lhs.kind != rhs.kind {
                let order = ["system": 0, "app": 1, "group": 2, "plugin": 3]
                return (order[lhs.kind] ?? 9) < (order[rhs.kind] ?? 9)
            }
            return lhs.displayName.localizedStandardCompare(rhs.displayName) == .orderedAscending
        }
    }

    // MARK: - Device Metadata & Network Helpers

    private func captureDeviceSummary() -> BridgeDeviceInfoResponse {
        let snap = CSStoreEngine.shared.loadSnapshot(allowInodeDiscovery: false)
        return BridgeDeviceInfoResponse(
            ok: true,
            appName: AppInfo.appName,
            bundleIdentifier: Bundle.main.bundleIdentifier ?? "com.altion.ErosionX",
            appVersion: AppInfo.appVersion,
            appBuild: AppInfo.appBuild,
            machine: machineName(),
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            osBuild: buildNumber(),
            exploitRoute: wq.effectiveRouteSummary(),
            readOnly: !allowWriteAccess,
            allowWrite: allowWriteAccess,
            autoBackup: autoBackupOnWrite,
            csstoreLoaded: snap != nil,
            csstoreLayout: snap?.layoutLabel ?? "none",
            csstoreAppCount: snap?.appContainers.count ?? 0,
            snapshotCount: AgentBridgeSnapshotStore.shared.listSnapshots().count
        )
    }

    private static func fallbackDeviceSummary() -> BridgeDeviceInfoResponse {
        BridgeDeviceInfoResponse(
            ok: true,
            appName: "ErosionX",
            bundleIdentifier: "com.altion.ErosionX",
            appVersion: "1.5.0",
            appBuild: "10",
            machine: "iPhone",
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            osBuild: "-",
            exploitRoute: "auto",
            readOnly: false,
            allowWrite: true,
            autoBackup: true,
            csstoreLoaded: false,
            csstoreLayout: "none",
            csstoreAppCount: 0,
            snapshotCount: 0
        )
    }

    nonisolated static func generatePIN() -> String {
        var bytes: UInt32 = 0
        let status = SecRandomCopyBytes(kSecRandomDefault, MemoryLayout<UInt32>.size, &bytes)
        let val = (status == errSecSuccess) ? (100_000 + (bytes % 900_000)) : UInt32.random(in: 100_000...999_999)
        return String(val)
    }

    nonisolated static func currentWiFiIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var en0: String?
        var fallback: String?
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let iface = ptr?.pointee {
            defer { ptr = iface.ifa_next }
            let flags = Int32(iface.ifa_flags)
            guard (flags & IFF_UP) != 0,
                  (flags & IFF_RUNNING) != 0,
                  (flags & IFF_LOOPBACK) == 0,
                  let addr = iface.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: iface.ifa_name)
            var buf = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &buf, socklen_t(buf.count), nil, 0, NI_NUMERICHOST) == 0 else {
                continue
            }
            let ip = String(cString: buf)
            guard !ip.isEmpty, !ip.hasPrefix("169.254.") else { continue }
            if name == "en0" {
                en0 = ip
                break
            } else if fallback == nil && (name.hasPrefix("en") || name.hasPrefix("bridge")) {
                fallback = ip
            }
        }
        return en0 ?? fallback
    }
}

// MARK: - Nonisolated NWListener HTTP/1.1 Engine

private nonisolated final class AgentBridgeHTTPEngine: @unchecked Sendable {
    static let maxHeaderBytes = 32_768
    static let maxBodyBytes = 64 * 1024 * 1024
    static let chunkSize = 65_536

    let isEnglish: Bool
    let deviceSummaryProvider: @Sendable () async -> BridgeDeviceInfoResponse
    let resolveAndGrantAccess: @Sendable (String, Bool) async -> Result<String, Error>
    let containersProvider: @Sendable (String, String, Bool) async -> [BridgeContainerEntry]
    let triggerRespring: @Sendable () async -> Void
    let onStateChange: @Sendable (AgentBridgeState) -> Void
    let onConnectionCount: @Sendable (Int) -> Void
    let onAudit: @Sendable (String, String, Bool) -> Void

    let queue = DispatchQueue(label: "com.altion.ErosionX.agentbridge", qos: .userInitiated)

    private let lock = NSLock()
    private var currentPIN: String
    private var allowWriteFlag: Bool
    private var autoBackupFlag: Bool
    private var failedAttempts: Int = 0
    private var lockoutUntil: TimeInterval = 0
    private var listener: NWListener?
    private var usedFallbackPort = false
    private var stopped = false
    private var sessions: [ObjectIdentifier: BridgeSession] = [:]

    init(
        pin: String,
        isEnglish: Bool,
        allowWrite: Bool,
        autoBackup: Bool,
        deviceSummaryProvider: @escaping @Sendable () async -> BridgeDeviceInfoResponse,
        resolveAndGrantAccess: @escaping @Sendable (String, Bool) async -> Result<String, Error>,
        containersProvider: @escaping @Sendable (String, String, Bool) async -> [BridgeContainerEntry],
        triggerRespring: @escaping @Sendable () async -> Void,
        onStateChange: @escaping @Sendable (AgentBridgeState) -> Void,
        onConnectionCount: @escaping @Sendable (Int) -> Void,
        onAudit: @escaping @Sendable (String, String, Bool) -> Void
    ) {
        self.currentPIN = pin
        self.isEnglish = isEnglish
        self.allowWriteFlag = allowWrite
        self.autoBackupFlag = autoBackup
        self.deviceSummaryProvider = deviceSummaryProvider
        self.resolveAndGrantAccess = resolveAndGrantAccess
        self.containersProvider = containersProvider
        self.triggerRespring = triggerRespring
        self.onStateChange = onStateChange
        self.onConnectionCount = onConnectionCount
        self.onAudit = onAudit
    }

    var isStopped: Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    var writePolicy: (allowWrite: Bool, autoBackup: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (allowWriteFlag, autoBackupFlag)
    }

    func setWritePolicy(allowWrite: Bool, autoBackup: Bool) {
        lock.lock()
        allowWriteFlag = allowWrite
        autoBackupFlag = autoBackup
        lock.unlock()
    }

    func updatePIN(_ nextPIN: String) {
        lock.lock()
        currentPIN = nextPIN
        failedAttempts = 0
        lockoutUntil = 0
        lock.unlock()
    }

    func start() {
        queue.async { [weak self] in
            guard let self, !self.isStopped else { return }
            self.startListener(port: NWEndpoint.Port(rawValue: AgentBridgeServer.defaultPort))
        }
    }

    func stop() {
        lock.lock()
        guard !stopped else {
            lock.unlock()
            return
        }
        stopped = true
        let activeListener = listener
        listener = nil
        let activeSessions = Array(sessions.values)
        sessions.removeAll()
        lock.unlock()

        activeListener?.cancel()
        for s in activeSessions {
            s.forceCancel()
        }
    }

    private func startListener(port: NWEndpoint.Port?) {
        guard !isStopped else { return }
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            let l: NWListener
            if let port {
                l = try NWListener(using: params, on: port)
            } else {
                l = try NWListener(using: params)
            }

            lock.lock()
            listener = l
            lock.unlock()

            l.stateUpdateHandler = { [weak self, weak l] st in
                guard let self, let l, !self.isStopped else {
                    l?.cancel()
                    return
                }
                switch st {
                case .ready:
                    let bound = l.port?.rawValue ?? AgentBridgeServer.defaultPort
                    self.onStateChange(.running(port: bound))
                case .failed(let err):
                    l.cancel()
                    if port != nil && !self.usedFallbackPort {
                        self.usedFallbackPort = true
                        self.startListener(port: nil)
                    } else {
                        self.onStateChange(.failed(err.localizedDescription))
                    }
                default:
                    break
                }
            }

            l.newConnectionHandler = { [weak self] conn in
                guard let self, !self.isStopped else {
                    conn.cancel()
                    return
                }
                let session = BridgeSession(connection: conn, engine: self)
                self.registerSession(session)
                session.start()
            }

            l.start(queue: queue)
        } catch {
            if port != nil && !usedFallbackPort {
                usedFallbackPort = true
                startListener(port: nil)
            } else {
                onStateChange(.failed(error.localizedDescription))
            }
        }
    }

    private func registerSession(_ s: BridgeSession) {
        lock.lock()
        sessions[ObjectIdentifier(s)] = s
        let c = sessions.count
        lock.unlock()
        onConnectionCount(c)
    }

    func unregisterSession(_ s: BridgeSession) {
        lock.lock()
        sessions.removeValue(forKey: ObjectIdentifier(s))
        let c = sessions.count
        lock.unlock()
        onConnectionCount(c)
    }

    enum AuthResult {
        case authorized
        case lockedOut(remainingSec: Int)
        case invalid
    }

    func verifyAuth(headers: [String: String]) -> AuthResult {
        let now = Date().timeIntervalSince1970
        lock.lock()
        if lockoutUntil > now {
            let rem = max(1, Int((lockoutUntil - now).rounded(.up)))
            lock.unlock()
            return .lockedOut(remainingSec: rem)
        }
        let expected = currentPIN
        lock.unlock()

        var suppliedPIN: String?
        if let pinHeader = headers["x-erosionx-pin"]?.trimmingCharacters(in: .whitespacesAndNewlines), !pinHeader.isEmpty {
            suppliedPIN = pinHeader
        } else if let auth = headers["authorization"],
                  auth.lowercased().hasPrefix("basic ") {
            let b64 = String(auth.dropFirst(6)).trimmingCharacters(in: .whitespacesAndNewlines)
            if let decodedData = Data(base64Encoded: b64),
               let decoded = String(data: decodedData, encoding: .utf8),
               let colon = decoded.firstIndex(of: ":") {
                suppliedPIN = String(decoded[decoded.index(after: colon)...])
            }
        }

        if let candidate = suppliedPIN, Self.constantTimeEquals(candidate, expected) {
            lock.lock()
            failedAttempts = 0
            lock.unlock()
            return .authorized
        }

        lock.lock()
        failedAttempts += 1
        if failedAttempts >= 8 {
            lockoutUntil = now + 30.0
            failedAttempts = 0
        }
        lock.unlock()
        return .invalid
    }

    private static func constantTimeEquals(_ a: String, _ b: String) -> Bool {
        let aBytes = Array(a.utf8)
        let bBytes = Array(b.utf8)
        guard aBytes.count == bBytes.count, !aBytes.isEmpty else { return false }
        var diff: UInt8 = 0
        for i in 0..<aBytes.count {
            diff |= (aBytes[i] ^ bBytes[i])
        }
        return diff == 0
    }

    func inspectorWebHTML() -> String {
        let policy = writePolicy
        let title = isEnglish ? "ErosionX Agent Bridge" : "ErosionX Mac 联机探测与读写桥"
        let modeBadge = policy.allowWrite
            ? (isEnglish ? "READ & WRITE" : "读写全开")
            : (isEnglish ? "READ-ONLY" : "仅只读")
        return """
        <!DOCTYPE html>
        <html lang="\(isEnglish ? "en" : "zh-Hans")">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <title>\(title)</title>
        <style>
        :root{color-scheme:dark;--accent:#CF7D46;--bg:#111214;--card:#1b1d21;--border:#2c2f36;--muted:#9aa0a6;}
        body{margin:0;padding:20px;font:14px/1.5 -apple-system,BlinkMacSystemFont,sans-serif;background:var(--bg);color:#ececec;}
        .wrap{max-width:1100px;margin:0 auto;}
        h1{font-size:20px;margin:0 0 6px;display:flex;align-items:center;gap:10px;}
        .badge{font-size:11px;padding:3px 8px;border-radius:99px;background:rgba(207,125,70,.18);color:var(--accent);}
        .bar{display:flex;gap:8px;flex-wrap:wrap;margin:10px 0;}
        input,select,button,textarea{background:var(--card);color:#fff;border:1px solid var(--border);border-radius:8px;padding:8px 11px;font-size:13px;}
        input{flex:1;min-width:200px;font-family:ui-monospace,SFMono-Regular,monospace;}
        textarea{width:100%;box-sizing:border-box;min-height:110px;font:12px/1.45 ui-monospace,SFMono-Regular,monospace;margin-top:6px;}
        button{cursor:pointer;font-weight:600;}
        button.primary{background:var(--accent);border-color:var(--accent);color:#fff;}
        button.danger{color:#ff6b6b;border-color:#5a2b2b;}
        pre{background:var(--card);border:1px solid var(--border);border-radius:10px;padding:14px;overflow:auto;max-height:58vh;font:12px/1.45 ui-monospace,SFMono-Regular,monospace;white-space:pre-wrap;word-break:break-all;}
        .row{padding:7px 10px;border-bottom:1px solid var(--border);display:flex;justify-content:space-between;cursor:pointer;font-family:ui-monospace,SFMono-Regular,monospace;font-size:12.5px;}
        .row:hover{background:#23262c;}
        .box{background:var(--card);border:1px solid var(--border);border-radius:10px;overflow:hidden;margin-bottom:12px;max-height:36vh;overflow-y:auto;}
        .panel{background:var(--card);border:1px solid var(--border);border-radius:10px;padding:12px;margin-bottom:12px;}
        </style>
        </head>
        <body>
        <div class="wrap">
          <h1>\(title) <span class="badge">\(modeBadge)</span></h1>
          <div class="bar">
            <input id="pathInput" value="prefs" placeholder="prefs | springboard | app:com.tencent.xin | /var/mobile/...">
            <button class="primary" onclick="openPath()">Browse / Read</button>
            <button onclick="loadContainers()">Apps & Groups</button>
            <button onclick="takeSnap()">1. Snapshot A</button>
            <button onclick="runDiff()">2. Diff vs A</button>
            <button onclick="restoreBak()">Restore .bak</button>
            <button class="danger" onclick="respringDevice()">Respring</button>
          </div>
          <div class="panel">
            <div style="font-size:12px;color:var(--muted);margin-bottom:6px">Quick Plist Key Edit (auto-flushes cfprefsd & backs up .erosionx.bak)</div>
            <div class="bar" style="margin:0">
              <input id="plistKey" placeholder="Key name (e.g. SBShowRSSI)" style="min-width:160px">
              <select id="plistType"><option value="auto">auto</option><option value="bool">bool</option><option value="int">int</option><option value="float">float</option><option value="string">string</option><option value="json">json</option></select>
              <input id="plistVal" placeholder="Value (true / 1 / text / JSON)" style="min-width:160px">
              <button class="primary" onclick="setPlistKey()">Set Key</button>
              <button class="danger" onclick="delPlistKey()">Delete Key</button>
              <button onclick="adLock('lock')">Ad-Lock 0555</button>
              <button onclick="adLock('unlock')">Unlock 0755</button>
            </div>
          </div>
          <div id="listBox" class="box" style="display:none"></div>
          <pre id="out">Connecting...</pre>
        </div>
        <script>
        async function api(u,m='GET',body=null,ct='application/json'){
          const opt={method:m,credentials:'include',headers:{}};
          if(body!==null){opt.body=body;opt.headers['Content-Type']=ct;}
          const r=await fetch(u,opt);return r.json();
        }
        async function init(){const info=await api('/api/v1/info');document.getElementById('out').textContent=JSON.stringify(info,null,2);}
        async function loadContainers(){
          const d=await api('/api/v1/containers?kind=all');
          const box=document.getElementById('listBox');box.innerHTML='';box.style.display='block';
          (d.containers||[]).slice(0,250).forEach(c=>{
            const div=document.createElement('div');div.className='row';
            div.innerHTML='<span>['+c.kind+'] <b>'+c.displayName+'</b> ('+c.identifier+')</span><span style="color:#9aa0a6">'+c.path+'</span>';
            div.onclick=()=>{document.getElementById('pathInput').value=c.path;openPath();};
            box.appendChild(div);
          });
          document.getElementById('out').textContent='Loaded '+(d.count||0)+' containers.';
        }
        async function openPath(){
          const p=document.getElementById('pathInput').value.trim();
          const list=await api('/api/v1/list?path='+encodeURIComponent(p));
          if(list.ok && Array.isArray(list.items)){
            const box=document.getElementById('listBox');box.innerHTML='';box.style.display='block';
            list.items.forEach(it=>{
              const div=document.createElement('div');div.className='row';
              const badges=(it.isAdLocked?' 🔒':'')+(it.hasBackup?' [bak]':'');
              div.innerHTML='<span>'+(it.kind==='dir'?'📁 ':'📄 ')+it.name+badges+'</span><span style="color:#9aa0a6">'+(it.kind==='file'?it.size+' B':it.kind)+' · '+it.modeOctal+'</span>';
              div.onclick=()=>{document.getElementById('pathInput').value=it.path;if(it.kind==='dir')openPath();else readFile(it.path);};
              box.appendChild(div);
            });
            document.getElementById('out').textContent='Directory '+list.path+' ('+list.items.length+' items)';
          } else {
            readFile(p);
          }
        }
        async function readFile(p){
          const d=await api('/api/v1/read?path='+encodeURIComponent(p)+'&format=auto');
          document.getElementById('out').textContent=JSON.stringify(d,null,2);
        }
        async function setPlistKey(){
          const p=document.getElementById('pathInput').value.trim();
          const k=document.getElementById('plistKey').value.trim();
          const t=document.getElementById('plistType').value;
          let v=document.getElementById('plistVal').value;
          if(t==='auto'||t==='json'){try{v=JSON.parse(v);}catch(_){}}
          const d=await api('/api/v1/plist/set','POST',JSON.stringify({path:p,changes:[{key:k,action:'set',type:t,value:v}]}));
          document.getElementById('out').textContent=JSON.stringify(d,null,2);
        }
        async function delPlistKey(){
          const p=document.getElementById('pathInput').value.trim();
          const k=document.getElementById('plistKey').value.trim();
          const d=await api('/api/v1/plist/set','POST',JSON.stringify({path:p,changes:[{key:k,action:'delete'}]}));
          document.getElementById('out').textContent=JSON.stringify(d,null,2);
        }
        async function adLock(mode){
          const p=document.getElementById('pathInput').value.trim();
          const d=await api('/api/v1/chmod?path='+encodeURIComponent(p)+'&adlock='+mode,'POST');
          document.getElementById('out').textContent=JSON.stringify(d,null,2);
        }
        async function restoreBak(){
          const p=document.getElementById('pathInput').value.trim();
          const d=await api('/api/v1/restore-backup?path='+encodeURIComponent(p),'POST');
          document.getElementById('out').textContent=JSON.stringify(d,null,2);
        }
        async function respringDevice(){
          if(!confirm('Trigger SpringBoard Respring on device now?'))return;
          const d=await api('/api/v1/respring','POST');
          document.getElementById('out').textContent=JSON.stringify(d,null,2);
        }
        async function takeSnap(){
          const p=document.getElementById('pathInput').value.trim();
          const d=await api('/api/v1/snapshot?path='+encodeURIComponent(p)+'&label=A','POST');
          document.getElementById('out').textContent=JSON.stringify(d,null,2);
        }
        async function runDiff(){
          const d=await api('/api/v1/diff?base=A');
          document.getElementById('out').textContent=JSON.stringify(d,null,2);
        }
        init();
        </script>
        </body>
        </html>
        """
    }
}

private nonisolated final class BridgeSession: @unchecked Sendable {
    private let connection: NWConnection
    private let engine: AgentBridgeHTTPEngine
    private var headerBuffer = Data()
    private var bodyBuffer = Data()
    private var closed = false

    init(connection: NWConnection, engine: AgentBridgeHTTPEngine) {
        self.connection = connection
        self.engine = engine
    }

    func start() {
        connection.stateUpdateHandler = { [weak self] st in
            guard let self else { return }
            switch st {
            case .ready:
                self.receiveHeader()
            case .failed, .cancelled:
                self.cleanup()
            default:
                break
            }
        }
        connection.start(queue: engine.queue)
    }

    func forceCancel() {
        guard !closed else { return }
        closed = true
        connection.cancel()
    }

    private func cleanup() {
        guard !closed else { return }
        closed = true
        connection.cancel()
        engine.unregisterSession(self)
    }

    private func receiveHeader() {
        guard !closed, !engine.isStopped else {
            cleanup()
            return
        }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 32_768) { [weak self] data, _, isComplete, error in
            guard let self, !self.closed, !self.engine.isStopped else { return }
            if error != nil {
                self.cleanup()
                return
            }
            if let data, !data.isEmpty {
                self.headerBuffer.append(data)
            }
            let sep = Data([0x0D, 0x0A, 0x0D, 0x0A])
            if let range = self.headerBuffer.range(of: sep) {
                let hdr = self.headerBuffer.subdata(in: 0..<range.lowerBound)
                let bodyPrefix = self.headerBuffer.subdata(in: range.upperBound..<self.headerBuffer.count)
                self.headerBuffer.removeAll(keepingCapacity: false)
                self.handleRequestHeader(hdr, initialBody: bodyPrefix, streamEnded: isComplete)
                return
            }
            if self.headerBuffer.count > AgentBridgeHTTPEngine.maxHeaderBytes || isComplete {
                self.cleanup()
                return
            }
            self.receiveHeader()
        }
    }

    private func handleRequestHeader(_ headerData: Data, initialBody: Data, streamEnded: Bool) {
        guard let text = String(data: headerData, encoding: .utf8) ?? String(data: headerData, encoding: .isoLatin1),
              let firstLine = text.components(separatedBy: "\r\n").first else {
            sendJSON(status: 400, reason: "Bad Request", payload: ["ok": false, "error": "Malformed HTTP header"])
            return
        }

        let parts = firstLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else {
            sendJSON(status: 400, reason: "Bad Request", payload: ["ok": false, "error": "Invalid request line"])
            return
        }
        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])

        var headers: [String: String] = [:]
        for line in text.components(separatedBy: "\r\n").dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[k] = v
            }
        }

        switch engine.verifyAuth(headers: headers) {
        case .authorized:
            break
        case .lockedOut(let sec):
            engine.onAudit("AUTH", "PIN locked out (\(sec)s remaining)", true)
            sendJSON(status: 429, reason: "Too Many Requests", payload: [
                "ok": false,
                "error": "Too many invalid PIN attempts. Wait \(sec)s or rotate PIN on device."
            ])
            return
        case .invalid:
            engine.onAudit("AUTH", "Rejected unauthorized request (\(rawTarget))", true)
            sendUnauthorized()
            return
        }

        guard let comps = URLComponents(string: "http://localhost" + (rawTarget.hasPrefix("/") ? rawTarget : "/" + rawTarget)) else {
            sendJSON(status: 400, reason: "Bad Request", payload: ["ok": false, "error": "Invalid URL"])
            return
        }

        let route = comps.path
        let q: [String: String] = (comps.queryItems ?? []).reduce(into: [:]) { acc, item in
            acc[item.name] = item.value ?? ""
        }

        if let te = headers["transfer-encoding"]?.lowercased(), te.contains("chunked") {
            sendJSON(status: 411, reason: "Length Required", payload: [
                "ok": false,
                "error": "Chunked request transfer-encoding is unsupported; send explicit Content-Length."
            ])
            return
        }

        let contentLength = Int(headers["content-length"] ?? "0") ?? 0
        if contentLength < 0 || contentLength > AgentBridgeHTTPEngine.maxBodyBytes {
            sendJSON(status: 413, reason: "Payload Too Large", payload: [
                "ok": false,
                "error": "Payload exceeds 64 MB single-request limit."
            ])
            return
        }

        if contentLength == 0 {
            Task {
                await self.dispatchRoute(method: method, route: route, query: q, body: Data())
            }
            return
        }

        self.bodyBuffer = initialBody
        if self.bodyBuffer.count >= contentLength {
            let exact = self.bodyBuffer.prefix(contentLength)
            self.bodyBuffer.removeAll(keepingCapacity: false)
            Task {
                await self.dispatchRoute(method: method, route: route, query: q, body: Data(exact))
            }
            return
        }

        if streamEnded {
            sendJSON(status: 400, reason: "Bad Request", payload: [
                "ok": false,
                "error": "Truncated request body (\(self.bodyBuffer.count)/\(contentLength) bytes)."
            ])
            return
        }

        if let expect = headers["expect"]?.lowercased(), expect.contains("100-continue") {
            let cont = Data("HTTP/1.1 100 Continue\r\n\r\n".utf8)
            connection.send(content: cont, completion: .contentProcessed { [weak self] err in
                guard let self, err == nil else {
                    self?.cleanup()
                    return
                }
                self.receiveBody(expectedLength: contentLength, method: method, route: route, query: q)
            })
        } else {
            receiveBody(expectedLength: contentLength, method: method, route: route, query: q)
        }
    }

    private func receiveBody(expectedLength: Int, method: String, route: String, query: [String: String]) {
        guard !closed, !engine.isStopped else {
            cleanup()
            return
        }
        let remaining = expectedLength - bodyBuffer.count
        let toRead = min(max(1, remaining), AgentBridgeHTTPEngine.chunkSize)
        connection.receive(minimumIncompleteLength: 1, maximumLength: toRead) { [weak self] data, _, isComplete, error in
            guard let self, !self.closed, !self.engine.isStopped else { return }
            if error != nil {
                self.cleanup()
                return
            }
            if let data, !data.isEmpty {
                self.bodyBuffer.append(data)
            }
            if self.bodyBuffer.count >= expectedLength {
                let exact = Data(self.bodyBuffer.prefix(expectedLength))
                self.bodyBuffer.removeAll(keepingCapacity: false)
                Task {
                    await self.dispatchRoute(method: method, route: route, query: query, body: exact)
                }
                return
            }
            if isComplete {
                self.sendJSON(status: 400, reason: "Bad Request", payload: [
                    "ok": false,
                    "error": "Incomplete HTTP body (\(self.bodyBuffer.count)/\(expectedLength) bytes)"
                ])
                return
            }
            self.receiveBody(expectedLength: expectedLength, method: method, route: route, query: query)
        }
    }

    private static let writeRoutes: Set<String> = [
        "/api/v1/write",
        "/api/v1/plist/set",
        "/api/v1/mkdir",
        "/api/v1/delete",
        "/api/v1/move",
        "/api/v1/chmod",
        "/api/v1/restore-backup",
        "/api/v1/sqlite/exec",
        "/api/v1/notify",
        "/api/v1/respring"
    ]

    private func parseJSONBody(_ body: Data) -> [String: Any]? {
        guard !body.isEmpty,
              let obj = try? JSONSerialization.jsonObject(with: body, options: []),
              let dict = obj as? [String: Any] else {
            return nil
        }
        return dict
    }

    private func dispatchRoute(method: String, route: String, query: [String: String], body: Data) async {
        let policy = engine.writePolicy
        if Self.writeRoutes.contains(route) && !policy.allowWrite {
            engine.onAudit(method, "Blocked write to \(route) (Write toggle is OFF)", true)
            sendJSON(status: 403, reason: "Forbidden", payload: [
                "ok": false,
                "error": "Remote write access is currently turned OFF on device. Enable 'Allow Remote Writes & Edits' in ErosionX -> Mac Agent Bridge."
            ])
            return
        }

        switch route {
        case "/":
            engine.onAudit("WEB", "Opened Agent Bridge Web Workbench", false)
            sendHTML(engine.inspectorWebHTML())

        case "/api/v1/info", "/api/v1/ping":
            let info = await engine.deviceSummaryProvider()
            engine.onAudit("INFO", "/api/v1/info", false)
            sendCodableJSON(status: 200, reason: "OK", wrapper: info)

        case "/api/v1/containers":
            let kind = query["kind"] ?? "all"
            let kw = query["q"] ?? ""
            let resolveXattr = (query["resolve_xattr"] == "1" || query["resolve_xattr"] == "true")
            let list = await engine.containersProvider(kind, kw, resolveXattr)
            engine.onAudit("APPS", "Listed \(list.count) container(s) [kind=\(kind)]", false)
            sendCodableJSON(status: 200, reason: "OK", wrapper: ContainersResponse(ok: true, count: list.count, containers: list))

        case "/api/v1/list":
            let rawPath = query["path"] ?? "prefs"
            switch await engine.resolveAndGrantAccess(rawPath, false) {
            case .failure(let err):
                let code = (err as NSError).code
                engine.onAudit("LIST", "\(rawPath) -> \(err.localizedDescription)", true)
                sendJSON(status: (400...499).contains(code) ? code : 500, reason: "Error", payload: ["ok": false, "error": err.localizedDescription])
            case .success(let canonical):
                do {
                    let items = try AgentBridgeInspector.listDirectory(at: canonical)
                    engine.onAudit("LIST", "\(canonical) (\(items.count) items)", false)
                    sendCodableJSON(status: 200, reason: "OK", wrapper: DirectoryListResponse(ok: true, path: canonical, count: items.count, items: items))
                } catch {
                    let code = (error as NSError).code
                    engine.onAudit("LIST", "\(canonical) -> \(error.localizedDescription)", true)
                    sendJSON(status: code == 403 ? 403 : 404, reason: "Error", payload: ["ok": false, "path": canonical, "error": error.localizedDescription])
                }
            }

        case "/api/v1/read":
            let rawPath = query["path"] ?? ""
            let format = (query["format"] ?? "auto").lowercased()
            let maxBytes = max(1024, min(Int(query["max_bytes"] ?? "") ?? (8 * 1024 * 1024), 64 * 1024 * 1024))
            switch await engine.resolveAndGrantAccess(rawPath, false) {
            case .failure(let err):
                let code = (err as NSError).code
                engine.onAudit("READ", "\(rawPath) -> \(err.localizedDescription)", true)
                sendJSON(status: (400...499).contains(code) ? code : 500, reason: "Error", payload: ["ok": false, "error": err.localizedDescription])
            case .success(let canonical):
                handleFileRead(canonicalPath: canonical, format: format, maxBytes: maxBytes)
            }

        case "/api/v1/search":
            let rawPath = query["path"] ?? "prefs"
            let kw = query["q"] ?? ""
            let maxDepth = Int(query["max_depth"] ?? "") ?? 5
            let withinSec = Double(query["within_sec"] ?? "")
            let limit = Int(query["limit"] ?? "") ?? 200
            switch await engine.resolveAndGrantAccess(rawPath, false) {
            case .failure(let err):
                engine.onAudit("FIND", "\(rawPath) -> \(err.localizedDescription)", true)
                sendJSON(status: 404, reason: "Error", payload: ["ok": false, "error": err.localizedDescription])
            case .success(let canonical):
                do {
                    let hits = try AgentBridgeInspector.searchFiles(
                        rootPath: canonical,
                        keyword: kw,
                        maxDepth: maxDepth,
                        modifiedWithinSec: withinSec,
                        limit: limit
                    )
                    engine.onAudit("FIND", "\(canonical) q='\(kw)' -> \(hits.count) hit(s)", false)
                    sendCodableJSON(status: 200, reason: "OK", wrapper: DirectoryListResponse(ok: true, path: canonical, count: hits.count, items: hits))
                } catch {
                    engine.onAudit("FIND", "\(canonical) -> \(error.localizedDescription)", true)
                    sendJSON(status: 500, reason: "Error", payload: ["ok": false, "error": error.localizedDescription])
                }
            }

        case "/api/v1/sqlite":
            let rawPath = query["path"] ?? ""
            let sql = query["sql"]
            let limit = Int(query["limit"] ?? "") ?? 300
            switch await engine.resolveAndGrantAccess(rawPath, false) {
            case .failure(let err):
                engine.onAudit("SQL", "\(rawPath) -> \(err.localizedDescription)", true)
                sendJSON(status: 404, reason: "Error", payload: ["ok": false, "error": err.localizedDescription])
            case .success(let canonical):
                do {
                    var res = try AgentBridgeInspector.querySQLiteReadOnly(at: canonical, sql: sql, maxRows: limit)
                    res["ok"] = true
                    engine.onAudit("SQL", "\((canonical as NSString).lastPathComponent) (\(res["rowCount"] ?? 0) rows)", false)
                    sendJSON(status: 200, reason: "OK", payload: res)
                } catch {
                    let code = (error as NSError).code
                    engine.onAudit("SQL", "\(canonical) -> \(error.localizedDescription)", true)
                    sendJSON(status: (400...499).contains(code) ? code : 500, reason: "Error", payload: ["ok": false, "error": error.localizedDescription])
                }
            }

        case "/api/v1/snapshots":
            let list = AgentBridgeSnapshotStore.shared.listSnapshots()
            sendCodableJSON(status: 200, reason: "OK", wrapper: SnapshotsListResponse(ok: true, snapshots: list))

        case "/api/v1/snapshot", "/api/v1/snapshot/create":
            let rawPath = query["path"] ?? "prefs"
            let label = query["label"]
            let maxDepth = Int(query["max_depth"] ?? "") ?? 5
            let includePlists = (query["plists"] != "0" && query["plists"] != "false")
            switch await engine.resolveAndGrantAccess(rawPath, false) {
            case .failure(let err):
                engine.onAudit("SNAP", "\(rawPath) -> \(err.localizedDescription)", true)
                sendJSON(status: 404, reason: "Error", payload: ["ok": false, "error": err.localizedDescription])
            case .success(let canonical):
                if canonical.hasPrefix("/private/var/mobile/Library/Preferences") {
                    AgentBridgeMutator.flushAllCFPreferences()
                }
                do {
                    let meta = try AgentBridgeSnapshotStore.shared.captureSnapshot(
                        rootPath: canonical,
                        label: label,
                        maxDepth: maxDepth,
                        includePlists: includePlists
                    )
                    engine.onAudit("SNAP", "[\(meta.id)] \(canonical) (\(meta.entryCount) items, \(meta.parsedPlistCount) plists)", false)
                    sendCodableJSON(status: 200, reason: "OK", wrapper: SnapshotCreateResponse(ok: true, snapshot: meta))
                } catch {
                    engine.onAudit("SNAP", "\(canonical) -> \(error.localizedDescription)", true)
                    sendJSON(status: 500, reason: "Error", payload: ["ok": false, "error": error.localizedDescription])
                }
            }

        case "/api/v1/diff":
            let baseID = query["base"]
            let includePlists = (query["plists"] != "0" && query["plists"] != "false")
            if let snap = AgentBridgeSnapshotStore.shared.latestSnapshot() {
                _ = await engine.resolveAndGrantAccess(snap.rootPath, false)
            }
            do {
                let report = try AgentBridgeSnapshotStore.shared.diffAgainstLive(baseID: baseID, includePlists: includePlists)
                engine.onAudit(
                    "DIFF",
                    "vs [\(report.baseSnapshot.id)] +\(report.addedCount) ~\(report.modifiedCount) -\(report.removedCount) keys:\(report.plistKeyDiffCount) (\(report.elapsedMs)ms)",
                    false
                )
                sendCodableJSON(status: 200, reason: "OK", wrapper: SnapshotDiffResponse(ok: true, report: report))
            } catch {
                let code = (error as NSError).code
                engine.onAudit("DIFF", error.localizedDescription, true)
                sendJSON(status: code == 404 ? 404 : 500, reason: "Error", payload: ["ok": false, "error": error.localizedDescription])
            }

        case "/api/v1/snapshots/clear":
            AgentBridgeSnapshotStore.shared.clearAll()
            engine.onAudit("SNAP", "Cleared in-memory snapshots", false)
            sendJSON(status: 200, reason: "OK", payload: ["ok": true])

        // MARK: - Write / Mutate Routes

        case "/api/v1/write":
            guard method == "POST" || method == "PUT" else {
                sendJSON(status: 405, reason: "Method Not Allowed", payload: ["ok": false, "error": "Use POST or PUT for /api/v1/write"])
                return
            }
            let rawPath = query["path"] ?? ""
            let mkdirs = (query["mkdirs"] == "1" || query["mkdirs"] == "true")
            let useBackup: Bool = {
                if let b = query["backup"] { return b != "0" && b != "false" }
                return policy.autoBackup
            }()
            let inPlace = (query["inplace"] != "0" && query["inplace"] != "false")
            let allowEmpty = (query["allow_empty"] == "1" || query["allow_empty"] == "true")
            let flushPrefs = (query["flush_cfprefsd"] != "0" && query["flush_cfprefsd"] != "false")

            switch await engine.resolveAndGrantAccess(rawPath, true) {
            case .failure(let err):
                let code = (err as NSError).code
                engine.onAudit("WRITE", "\(rawPath) -> \(err.localizedDescription)", true)
                sendJSON(status: (400...499).contains(code) ? code : 500, reason: "Error", payload: ["ok": false, "error": err.localizedDescription])
            case .success(let canonical):
                do {
                    let res = try AgentBridgeMutator.writeFile(
                        canonicalPath: canonical,
                        data: body,
                        createDirs: mkdirs,
                        autoBackup: useBackup,
                        inPlace: inPlace,
                        allowEmpty: allowEmpty,
                        flushPrefs: flushPrefs
                    )
                    engine.onAudit("WRITE", "\(canonical) (\(body.count) B)", false)
                    sendJSON(status: 200, reason: "OK", payload: res)
                } catch {
                    let code = (error as NSError).code
                    engine.onAudit("WRITE", "\(canonical) -> \(error.localizedDescription)", true)
                    sendJSON(status: (400...499).contains(code) ? code : 500, reason: "Error", payload: [
                        "ok": false,
                        "path": canonical,
                        "error": FileSafetyGuard.friendlyErrorDescription(error)
                    ])
                }
            }

        case "/api/v1/plist/set":
            guard method == "POST" || method == "PUT" else {
                sendJSON(status: 405, reason: "Method Not Allowed", payload: ["ok": false, "error": "Use POST for /api/v1/plist/set"])
                return
            }
            guard let json = parseJSONBody(body) else {
                sendJSON(status: 400, reason: "Bad Request", payload: ["ok": false, "error": "Invalid JSON request body for /api/v1/plist/set"])
                return
            }
            let rawPath = (json["path"] as? String) ?? query["path"] ?? ""
            switch await engine.resolveAndGrantAccess(rawPath, true) {
            case .failure(let err):
                let code = (err as NSError).code
                engine.onAudit("PLIST-W", "\(rawPath) -> \(err.localizedDescription)", true)
                sendJSON(status: (400...499).contains(code) ? code : 500, reason: "Error", payload: ["ok": false, "error": err.localizedDescription])
            case .success(let canonical):
                do {
                    let res = try AgentBridgeMutator.patchPlist(
                        canonicalPath: canonical,
                        requestJSON: json,
                        defaultAutoBackup: policy.autoBackup
                    )
                    let cnt = (res["appliedChanges"] as? [Any])?.count ?? 0
                    engine.onAudit("PLIST-W", "\(canonical) (\(cnt) key change(s))", false)
                    sendJSON(status: 200, reason: "OK", payload: res)
                } catch {
                    let code = (error as NSError).code
                    engine.onAudit("PLIST-W", "\(canonical) -> \(error.localizedDescription)", true)
                    sendJSON(status: (400...499).contains(code) ? code : 500, reason: "Error", payload: [
                        "ok": false,
                        "path": canonical,
                        "error": FileSafetyGuard.friendlyErrorDescription(error)
                    ])
                }
            }

        case "/api/v1/mkdir":
            let json = parseJSONBody(body)
            let rawPath = (json?["path"] as? String) ?? query["path"] ?? ""
            let parents = (query["parents"] != "0" && query["parents"] != "false")
            switch await engine.resolveAndGrantAccess(rawPath, true) {
            case .failure(let err):
                engine.onAudit("MKDIR", "\(rawPath) -> \(err.localizedDescription)", true)
                sendJSON(status: 400, reason: "Error", payload: ["ok": false, "error": err.localizedDescription])
            case .success(let canonical):
                do {
                    let res = try AgentBridgeMutator.makeDirectory(canonicalPath: canonical, parents: parents)
                    engine.onAudit("MKDIR", canonical, false)
                    sendJSON(status: 200, reason: "OK", payload: res)
                } catch {
                    let code = (error as NSError).code
                    engine.onAudit("MKDIR", "\(canonical) -> \(error.localizedDescription)", true)
                    sendJSON(status: (400...499).contains(code) ? code : 500, reason: "Error", payload: [
                        "ok": false,
                        "error": FileSafetyGuard.friendlyErrorDescription(error)
                    ])
                }
            }

        case "/api/v1/delete":
            guard method == "POST" || method == "DELETE" else {
                sendJSON(status: 405, reason: "Method Not Allowed", payload: ["ok": false, "error": "Use POST or DELETE for /api/v1/delete"])
                return
            }
            let json = parseJSONBody(body)
            let rawPath = (json?["path"] as? String) ?? query["path"] ?? ""
            switch await engine.resolveAndGrantAccess(rawPath, true) {
            case .failure(let err):
                engine.onAudit("DEL", "\(rawPath) -> \(err.localizedDescription)", true)
                sendJSON(status: 404, reason: "Error", payload: ["ok": false, "error": err.localizedDescription])
            case .success(let canonical):
                do {
                    let res = try AgentBridgeMutator.deleteItem(canonicalPath: canonical)
                    engine.onAudit("DEL", canonical, false)
                    sendJSON(status: 200, reason: "OK", payload: res)
                } catch {
                    let code = (error as NSError).code
                    engine.onAudit("DEL", "\(canonical) -> \(error.localizedDescription)", true)
                    sendJSON(status: (400...499).contains(code) ? code : 500, reason: "Error", payload: [
                        "ok": false,
                        "error": FileSafetyGuard.friendlyErrorDescription(error)
                    ])
                }
            }

        case "/api/v1/move":
            let json = parseJSONBody(body)
            let rawSrc = (json?["src"] as? String) ?? query["src"] ?? ""
            let rawDst = (json?["dst"] as? String) ?? query["dst"] ?? ""
            let op = (json?["op"] as? String) ?? query["op"] ?? "move"
            let overwrite = ((json?["overwrite"] as? Bool) == true) || query["overwrite"] == "1" || query["overwrite"] == "true"

            let needSrcWrite = (op.lowercased() == "move" || op.lowercased() == "mv" || op.lowercased() == "rename")
            let srcRes = await engine.resolveAndGrantAccess(rawSrc, needSrcWrite)
            let dstRes = await engine.resolveAndGrantAccess(rawDst, true)
            switch (srcRes, dstRes) {
            case (.failure(let err), _), (_, .failure(let err)):
                engine.onAudit("MOVE", "\(rawSrc) -> \(rawDst): \(err.localizedDescription)", true)
                sendJSON(status: 400, reason: "Error", payload: ["ok": false, "error": err.localizedDescription])
            case (.success(let srcCanon), .success(let dstCanon)):
                do {
                    let res = try AgentBridgeMutator.moveOrCopyItem(
                        srcCanonical: srcCanon,
                        dstCanonical: dstCanon,
                        operation: op,
                        overwrite: overwrite,
                        autoBackup: policy.autoBackup
                    )
                    engine.onAudit(op.uppercased(), "\(srcCanon) -> \(dstCanon)", false)
                    sendJSON(status: 200, reason: "OK", payload: res)
                } catch {
                    let code = (error as NSError).code
                    engine.onAudit("MOVE", "\(srcCanon) -> \(error.localizedDescription)", true)
                    sendJSON(status: (400...499).contains(code) ? code : 500, reason: "Error", payload: [
                        "ok": false,
                        "error": FileSafetyGuard.friendlyErrorDescription(error)
                    ])
                }
            }

        case "/api/v1/chmod":
            let json = parseJSONBody(body)
            let rawPath = (json?["path"] as? String) ?? query["path"] ?? ""
            let modeStr = (json?["mode"] as? String) ?? query["mode"]
            let adlock = (json?["adlock"] as? String) ?? query["adlock"]
            switch await engine.resolveAndGrantAccess(rawPath, true) {
            case .failure(let err):
                engine.onAudit("CHMOD", "\(rawPath) -> \(err.localizedDescription)", true)
                sendJSON(status: 404, reason: "Error", payload: ["ok": false, "error": err.localizedDescription])
            case .success(let canonical):
                do {
                    let res = try AgentBridgeMutator.setPermissionsOrAdLock(
                        canonicalPath: canonical,
                        modeOctalString: modeStr,
                        adlockAction: adlock
                    )
                    let tag = (adlock?.isEmpty == false) ? "adlock=\(adlock!)" : "mode=\(res["modeOctal"] ?? "")"
                    engine.onAudit("CHMOD", "\(canonical) (\(tag))", false)
                    sendJSON(status: 200, reason: "OK", payload: res)
                } catch {
                    let code = (error as NSError).code
                    engine.onAudit("CHMOD", "\(canonical) -> \(error.localizedDescription)", true)
                    sendJSON(status: (400...499).contains(code) ? code : 500, reason: "Error", payload: [
                        "ok": false,
                        "error": FileSafetyGuard.friendlyErrorDescription(error)
                    ])
                }
            }

        case "/api/v1/restore-backup":
            let json = parseJSONBody(body)
            let rawPath = (json?["path"] as? String) ?? query["path"] ?? ""
            let removeBak = ((json?["removeBackup"] as? Bool) == true) || query["remove_bak"] == "1" || query["remove_bak"] == "true"
            switch await engine.resolveAndGrantAccess(rawPath, true) {
            case .failure(let err):
                engine.onAudit("RESTORE", "\(rawPath) -> \(err.localizedDescription)", true)
                sendJSON(status: 404, reason: "Error", payload: ["ok": false, "error": err.localizedDescription])
            case .success(let canonical):
                do {
                    let res = try AgentBridgeMutator.restoreBackup(
                        canonicalPath: canonical,
                        removeBackupAfterRestore: removeBak
                    )
                    engine.onAudit("RESTORE", canonical, false)
                    sendJSON(status: 200, reason: "OK", payload: res)
                } catch {
                    let code = (error as NSError).code
                    engine.onAudit("RESTORE", "\(canonical) -> \(error.localizedDescription)", true)
                    sendJSON(status: (400...499).contains(code) ? code : 500, reason: "Error", payload: [
                        "ok": false,
                        "error": FileSafetyGuard.friendlyErrorDescription(error)
                    ])
                }
            }

        case "/api/v1/sqlite/exec":
            guard method == "POST" else {
                sendJSON(status: 405, reason: "Method Not Allowed", payload: ["ok": false, "error": "Use POST for /api/v1/sqlite/exec"])
                return
            }
            let json = parseJSONBody(body)
            let rawPath = (json?["path"] as? String) ?? query["path"] ?? ""
            let sql = (json?["sql"] as? String) ?? query["sql"] ?? ""
            let useBackup = (json?["backup"] as? Bool) ?? policy.autoBackup
            switch await engine.resolveAndGrantAccess(rawPath, true) {
            case .failure(let err):
                engine.onAudit("SQL-W", "\(rawPath) -> \(err.localizedDescription)", true)
                sendJSON(status: 404, reason: "Error", payload: ["ok": false, "error": err.localizedDescription])
            case .success(let canonical):
                do {
                    let res = try AgentBridgeMutator.executeSQLiteWrite(
                        canonicalPath: canonical,
                        sql: sql,
                        autoBackup: useBackup
                    )
                    engine.onAudit("SQL-W", "\((canonical as NSString).lastPathComponent) (\(res["rowsAffected"] ?? 0) row(s))", false)
                    sendJSON(status: 200, reason: "OK", payload: res)
                } catch {
                    let code = (error as NSError).code
                    engine.onAudit("SQL-W", "\(canonical) -> \(error.localizedDescription)", true)
                    sendJSON(status: (400...499).contains(code) ? code : 500, reason: "Error", payload: [
                        "ok": false,
                        "error": FileSafetyGuard.friendlyErrorDescription(error)
                    ])
                }
            }

        case "/api/v1/notify":
            let json = parseJSONBody(body)
            var names: [String] = []
            if let n = query["name"], !n.isEmpty { names.append(n) }
            if let single = json?["name"] as? String { names.append(single) }
            if let many = json?["names"] as? [String] { names.append(contentsOf: many) }
            let posted = AgentBridgeMutator.postDarwinNotifications(names: names)
            engine.onAudit("NOTIFY", posted.joined(separator: ", "), false)
            sendJSON(status: 200, reason: "OK", payload: ["ok": true, "posted": posted])

        case "/api/v1/respring":
            guard method == "POST" else {
                sendJSON(status: 405, reason: "Method Not Allowed", payload: ["ok": false, "error": "Use POST for /api/v1/respring"])
                return
            }
            engine.onAudit("RESPRING", "Triggered SpringBoard respring", false)
            sendJSON(status: 200, reason: "OK", payload: ["ok": true, "respringScheduled": true])
            await engine.triggerRespring()

        default:
            sendJSON(status: 404, reason: "Not Found", payload: ["ok": false, "error": "Unknown endpoint: \(route)"])
        }
    }

    private func handleFileRead(canonicalPath: String, format: String, maxBytes: Int) {
        if let blocked = AgentBridgeInspector.sensitiveBlockReason(forPath: canonicalPath) {
            engine.onAudit("READ", "Blocked sensitive path: \(canonicalPath)", true)
            sendJSON(status: 403, reason: "Forbidden", payload: ["ok": false, "error": blocked])
            return
        }

        if canonicalPath.hasPrefix("/private/var/mobile/Library/Preferences/") && canonicalPath.hasSuffix(".plist") {
            _ = AgentBridgeMutator.flushCFPreferencesIfApplicable(canonicalPath: canonicalPath)
        }

        var st = stat()
        guard lstat(canonicalPath, &st) == 0 else {
            sendJSON(status: 404, reason: "Not Found", payload: ["ok": false, "error": "File not found: \(canonicalPath)"])
            return
        }
        guard (st.st_mode & S_IFMT) == S_IFREG else {
            sendJSON(status: 400, reason: "Bad Request", payload: ["ok": false, "error": "Target is not a regular file (use /api/v1/list for directories)"])
            return
        }

        let totalSize = Int64(st.st_size)
        if format == "raw" {
            guard totalSize <= 128 * 1024 * 1024,
                  let fh = try? FileHandle(forReadingFrom: URL(fileURLWithPath: canonicalPath)) else {
                sendJSON(status: 413, reason: "Payload Too Large", payload: ["ok": false, "error": "Cannot stream file (>128 MB or unreadable)"])
                return
            }
            engine.onAudit("RAW", "\(canonicalPath) (\(totalSize) B)", false)
            streamRawFile(fh: fh, fileName: (canonicalPath as NSString).lastPathComponent, totalSize: totalSize)
            return
        }

        let readLen = Int(min(totalSize, Int64(maxBytes)))
        let fd = Darwin.open(canonicalPath, O_RDONLY | O_NOFOLLOW)
        guard fd >= 0 else {
            sendJSON(status: 403, reason: "Forbidden", payload: ["ok": false, "error": "open() failed (errno \(errno))"])
            return
        }
        var data = Data(count: max(0, readLen))
        let actualRead: Int = data.withUnsafeMutableBytes { buf in
            guard let base = buf.baseAddress, readLen > 0 else { return 0 }
            return Darwin.read(fd, base, readLen)
        }
        Darwin.close(fd)
        if actualRead >= 0 && actualRead < data.count {
            data = data.prefix(actualRead)
        }
        let truncated = Int64(data.count) < totalSize
        var bakSt = stat()
        let hasBak = (lstat(canonicalPath + ".erosionx.bak", &bakSt) == 0)

        if (format == "auto" || format == "plist_json") && !truncated && AgentBridgeInspector.looksLikePlist(path: canonicalPath, data: data) {
            if let plistObj = try? AgentBridgeInspector.decodePlistToJSONObject(data) {
                engine.onAudit("PLIST", "\(canonicalPath) (\(totalSize) B)", false)
                sendJSON(status: 200, reason: "OK", payload: [
                    "ok": true,
                    "path": canonicalPath,
                    "size": totalSize,
                    "hasBackup": hasBak,
                    "detectedFormat": "plist",
                    "plist": plistObj
                ])
                return
            }
        }

        if format == "hex" {
            let slice = data.prefix(min(data.count, 65_536))
            let hex = slice.map { String(format: "%02x", $0) }.joined(separator: " ")
            engine.onAudit("HEX", "\(canonicalPath) (\(slice.count)/\(totalSize) B)", false)
            sendJSON(status: 200, reason: "OK", payload: [
                "ok": true,
                "path": canonicalPath,
                "size": totalSize,
                "hasBackup": hasBak,
                "shownBytes": slice.count,
                "hex": hex
            ])
            return
        }

        if !data.contains(0x00), let utf8 = String(data: data, encoding: .utf8) {
            engine.onAudit("TEXT", "\(canonicalPath) (\(data.count) B)", false)
            sendJSON(status: 200, reason: "OK", payload: [
                "ok": true,
                "path": canonicalPath,
                "size": totalSize,
                "hasBackup": hasBak,
                "truncated": truncated,
                "detectedFormat": "utf8",
                "text": utf8
            ])
            return
        }

        let preview = data.prefix(min(data.count, 4096)).map { String(format: "%02x", $0) }.joined()
        engine.onAudit("BIN", "\(canonicalPath) (\(totalSize) B binary summary)", false)
        sendJSON(status: 200, reason: "OK", payload: [
            "ok": true,
            "path": canonicalPath,
            "size": totalSize,
            "hasBackup": hasBak,
            "detectedFormat": "binary",
            "note": "Binary file; pass format=raw to download full bytes or /api/v1/sqlite if SQLite.",
            "previewHex": preview
        ])
    }

    // MARK: - HTTP Response Senders

    private struct ContainersResponse: Codable {
        let ok: Bool
        let count: Int
        let containers: [BridgeContainerEntry]
    }

    private struct DirectoryListResponse: Codable {
        let ok: Bool
        let path: String
        let count: Int
        let items: [BridgeFileEntry]
    }

    private struct SnapshotsListResponse: Codable {
        let ok: Bool
        let snapshots: [BridgeSnapshotMeta]
    }

    private struct SnapshotCreateResponse: Codable {
        let ok: Bool
        let snapshot: BridgeSnapshotMeta
    }

    private struct SnapshotDiffResponse: Codable {
        let ok: Bool
        let report: BridgeSnapshotDiffReport
    }

    private func sendUnauthorized() {
        let body = Data("{\"ok\":false,\"error\":\"401 Unauthorized (PIN required via Basic Auth or X-ErosionX-PIN)\"}\n".utf8)
        let hdr = """
        HTTP/1.1 401 Unauthorized\r
        WWW-Authenticate: Basic realm="ErosionX Agent Bridge", charset="UTF-8"\r
        Content-Type: application/json; charset=utf-8\r
        Content-Length: \(body.count)\r
        Cache-Control: no-store\r
        X-Content-Type-Options: nosniff\r
        X-Frame-Options: DENY\r
        Referrer-Policy: no-referrer\r
        Content-Security-Policy: default-src 'none'; frame-ancestors 'none'\r
        Connection: close\r
        \r

        """
        sendRaw(header: hdr, body: body)
    }

    private func sendHTML(_ html: String) {
        let body = Data(html.utf8)
        let hdr = """
        HTTP/1.1 200 OK\r
        Content-Type: text/html; charset=utf-8\r
        Content-Length: \(body.count)\r
        Cache-Control: no-store\r
        X-Content-Type-Options: nosniff\r
        X-Frame-Options: DENY\r
        Referrer-Policy: no-referrer\r
        Content-Security-Policy: default-src 'self'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'\r
        Connection: close\r
        \r

        """
        sendRaw(header: hdr, body: body)
    }

    private func sendCodableJSON<T: Encodable>(status: Int, reason: String, wrapper: T) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let body = (try? enc.encode(wrapper)) ?? Data("{\"ok\":false}".utf8)
        sendJSONData(status: status, reason: reason, body: body)
    }

    private func sendJSON(status: Int, reason: String, payload: [String: Any]) {
        let body = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys, .withoutEscapingSlashes]))
            ?? Data("{\"ok\":false}".utf8)
        sendJSONData(status: status, reason: reason, body: body)
    }

    private func sendJSONData(status: Int, reason: String, body: Data) {
        let hdr = """
        HTTP/1.1 \(status) \(reason)\r
        Content-Type: application/json; charset=utf-8\r
        Content-Length: \(body.count)\r
        Cache-Control: no-store\r
        X-Content-Type-Options: nosniff\r
        X-Frame-Options: DENY\r
        Referrer-Policy: no-referrer\r
        Content-Security-Policy: default-src 'none'; frame-ancestors 'none'\r
        Connection: close\r
        \r

        """
        sendRaw(header: hdr, body: body)
    }

    private func sendRaw(header: String, body: Data) {
        var packet = Data(header.utf8)
        packet.append(body)
        connection.send(content: packet, isComplete: true, completion: .contentProcessed { [weak self] _ in
            self?.cleanup()
        })
    }

    private func streamRawFile(fh: FileHandle, fileName: String, totalSize: Int64) {
        let safe = fileName.replacingOccurrences(of: "\"", with: "_").replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
        let hdr = """
        HTTP/1.1 200 OK\r
        Content-Type: application/octet-stream\r
        Content-Length: \(totalSize)\r
        Content-Disposition: attachment; filename="\(safe)"\r
        Cache-Control: no-store\r
        X-Content-Type-Options: nosniff\r
        X-Frame-Options: DENY\r
        Referrer-Policy: no-referrer\r
        Content-Security-Policy: default-src 'none'; frame-ancestors 'none'\r
        Connection: close\r
        \r

        """
        connection.send(content: Data(hdr.utf8), completion: .contentProcessed { [weak self] err in
            guard let self else {
                try? fh.close()
                return
            }
            if err != nil || self.closed || self.engine.isStopped {
                try? fh.close()
                self.cleanup()
                return
            }
            self.pumpNextChunk(fh: fh)
        })
    }

    private func pumpNextChunk(fh: FileHandle) {
        guard !closed, !engine.isStopped else {
            try? fh.close()
            cleanup()
            return
        }
        let chunk: Data? = autoreleasepool { try? fh.read(upToCount: AgentBridgeHTTPEngine.chunkSize) }
        guard let data = chunk, !data.isEmpty else {
            try? fh.close()
            connection.send(content: nil, isComplete: true, completion: .contentProcessed { [weak self] _ in
                self?.cleanup()
            })
            return
        }
        connection.send(content: data, completion: .contentProcessed { [weak self] err in
            guard let self else {
                try? fh.close()
                return
            }
            if err != nil || self.closed || self.engine.isStopped {
                try? fh.close()
                self.cleanup()
                return
            }
            self.pumpNextChunk(fh: fh)
        })
    }
}
