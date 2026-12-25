# ErosionX 改进详情与版本历史 / Changelog & Technical Improvements

> **[简体中文](#简体中文) · [English](#english)**  
> 各版本安装包与发布说明另见 [Releases](https://github.com/Su-cyber-art/ErosionX/releases)。

## ErosionX v1.5.3 (Build 13) — 2026-12-26

为「联机数据桥 (`AgentBridgeServer` / `AgentBridgeKeepAliveManager` / `ErosionBridgeWidget`)」新增 **后台永久常驻保活** 与 **灵动岛（Dynamic Island）动态 6 位 PIN 实时悬浮展示**：

1. **灵动岛与锁屏实时活动动态 PIN 展示 (`ErosionBridgeWidget` · `ActivityKit` + `LiveActivityIntent`)**：
   - 当「联机数据桥」处于运行状态并切至后台或桌面时，自动将当前 **6 位动态 PIN** 悬浮固定在灵动岛右侧（左侧显示在线绿点与铜橙数据桥图标，前台浏览本应用时系统自动收起不遮挡界面）；
   - 长按展开灵动岛（或锁屏实时活动卡片）可查看完整 6 位 PIN、当前「读写 / 只读」模式与 USB / 局域网端口地址，并内置免打开主应用的 **「换码 (PIN)」** 与 **「停止 (Stop)」** 实时按钮（通过 `CFNotificationCenterGetDarwinNotifyCenter` 秒级联动主进程轮换 PIN 并刷新灵动岛，或一键关闭数据桥立即收起灵动岛）；点击灵动岛可直接通过 `erosionx://databridge` 深链跳回「联机数据桥」面板；
2. **零打扰静音音频后台永久常驻保活 (`AgentBridgeKeepAliveManager`)**：
   - 移除旧版 `beginBackgroundTask` 约 3 分钟到期自动断开的限制，改用内存合成 1 秒 `8kHz` 单声道静音 PCM WAV 配合 `AVAudioSession` `.playback` + `[.mixWithOthers]` 零音量循环保活（**不打断、不压低任何音乐/视频/通话音量，也不占用控制中心与锁屏媒体播放卡片**），同时自动监听来电/语音中断结束与媒体服务重置并无缝续播；
   - 只要数据桥保持开启，切入后台或锁屏后 **TCP `:18088` 连接与当前 PIN 永久保持在线**，直至用户在应用内/灵动岛手动点击「停止」或上划杀死 App（`willTerminate` 与下次冷启动自动清理残留灵动岛活动）；修复端口号本地化千分位逗号显示问题（`18,088` → `18088`）。

---

## ErosionX v1.5.2 (Build 12) — 2026-12-25

精简端侧「联机数据桥 (`AgentBridgeView` / `AgentBridgeServer`)」为纯粹、无冗余业务预设的跨容器数据通路，并将完整操作规范收敛至仓库根目录 **[`AGENT.md`](./AGENT.md)**（及 [`AGENTS.md`](./AGENTS.md)）：

1. **端侧界面极简纯粹化**：移除页面内的 AI 提示词生成/预览、本机快照抓包对比面板及所有预设业务文案，仅保留干净的原生 **「数据通路开关 + USB 端口 (`18088`) / 局域网地址 + 动态 6 位 PIN + 读写/备份/后台保活开关 + 请求记录」**；
2. **仓库级智能体规范 ([`AGENT.md`](./AGENT.md) / [`AGENTS.md`](./AGENTS.md))**：将 `usbmuxd` 零依赖直连工具 [`scripts/erosionx-bridge.py`](./scripts/erosionx-bridge.py) 与底层 `:18088` HTTP/JSON 文件读写协议完整写入仓库 `AGENT.md`，智能体在仓库内工作时可自动读取规范并按用户指令自由使用数据通路。

---

## ErosionX v1.5.1 (Build 11) — 2026-12-25

升级「Mac 联机探测与读写桥 (`AgentBridgeView` / `AgentBridgeServer`)」为 **100% 免外部脚本的「一键复制 AI Agent 联机提示词」交互体验**：

1. **应用内一键生成并复制自包含 AI Agent 联机提示词（零脚本依赖）**：
   - 普通用户通过 IPA / 软件源安装本应用时无需克隆仓库或寻找任何 `.py` 脚本——在「Mac 联机探测与读写桥」页点击 **「一键复制 AI 联机提示词」**（未启动时点击将自动启动服务生成动态 6 位 PIN 并同步写入剪贴板，支持弹窗预览全文），通过苹果通用剪贴板（Handoff）直接粘贴给 Mac 上的任意 AI 助手（Antigravity / Claude Code / Cursor / Codex / Windsurf 等）即可开箱联机；
   - 生成的提示词动态内嵌当前设备环境、实时 6 位 PIN、读写/备份策略、**20 行基于 macOS 原生 `/var/run/usbmuxd` + 标准库 `python3` 的零依赖 USB 直通函数**（及局域网 `curl` 备用命令）、容器快捷路径语法与全套读取 / 前后快照 Diff / Plist 无损改键同步 `cfprefsd` / 去广告锁 / `.erosionx.bak` 一键回滚接口规范。

---

## ErosionX v1.5.0 (Build 10) — 2026-12-25

新增 **「Mac 联机探测与读写桥 (`AgentBridgeView` / `AgentBridgeServer` / `AgentBridgeSnapshotEngine`)」** 与零依赖 macOS USB 数据线直连命令行工具 **[`scripts/erosionx-bridge.py`](./scripts/erosionx-bridge.py)**（支持端侧与电脑端联合挖掘系统隐藏开关、去广告规则并实时读写验证）：

1. **免装依赖的 macOS `usbmuxd` USB 数据线直通 + 局域网 Web 读写双模引擎**：
   - 端侧监听 TCP `18088` 端口，配套 [`scripts/erosionx-bridge.py`](./scripts/erosionx-bridge.py) 直接调用 macOS 原生 `/var/run/usbmuxd` 套接字实现物理数据线毫秒级直连（**无需安装 `brew` / `libimobiledevice` / `iproxy` / `pymobiledevice3`**，彻底无视路由器 AP 隔离或无 Wi-Fi 环境），同时附带局域网暗黑 Web 读写工作台与 `forward` 本地端口转发器；
   - 每次启动通过 `SecRandomCopyBytes` 动态生成 6 位授权 PIN（支持一键轮换、常量时间比对与连续 8 次错误锁定 30 秒防爆破），支持随时在端侧动态切换「读写全开 / 仅只读」策略，并内置 **约 3 分钟后台抓包保活**（切去系统「设置」或第三方 App 拨动开关时保持 USB 连接不断开）；
2. **全机 `CSStore2` 容器读写、Plist 无损改键同步 `cfprefsd` 与 `.erosionx.bak` 一键回滚**：
   - **容器与目录秒级解析**：支持 `<50ms` 枚举全机 `App`、`AppGroup`、`Plugin` 与系统目录，支持 `prefs`、`springboard`、`gestalt`、`logs`、`media`、`app:<BundleID>`、`group:<GroupID>` 快捷路径表达式并按需自动申请沙盒读写句柄；
   - **二进制/XML Plist 无损读取与逐键写入 (`/api/v1/plist/set` · `plist-set` / `plist-del`)**：基于 `CFBooleanGetTypeID()` 精确保留布尔/整型/浮点/二进制/嵌套字典类型，修改 `Library/Preferences` 下偏好文件前后自动调用 `_CFPreferencesFlushCachesForIdentifier` **双向刷写 `cfprefsd` 内存缓存并派发 Darwin 通知**，改完即刻生效不回弹；
   - **无零字节窗口原位写入与零空间首次备份 (`/api/v1/write` · `/api/v1/restore-backup`)**：覆盖已有文件默认走 `writeFileAtomically`（`pwrite + F_FULLFSYNC` + 读回校验，完整保留 Inode 与属主权限），首次修改前自动通过 APFS `clonefile()` 零空间留存 `<file>.erosionx.bak`，随时一条 `restore` 命令毫秒级无损回滚；
   - **开屏广告防重建锁、目录管理与 SQLite 读写**：支持远程一键清空并施加/解除 `0555 + .erosion_adlock` 去广告锁（`adlock lock/unlock`）、`chmod`、`mkdir`、`mv / --copy / --clone`、`rm`、零锁快照 `SQLite` 查询与活跃锁预检 `sql --write`、Darwin 通知发送及远程触发注销（`respring`）；
   - **防白苹果与隐私硬护栏常驻**：即使在读写全开模式下，仍强制拦截直接覆盖/删除 `com.apple.MobileGestalt.plist`（须走专用槽位校验模块）、原厂双金库备份、容器根目录与容器元数据文件、系统只读分区、活跃写入中的 SQLite WAL 数据库以及钥匙串/私钥/证书文件（自动脱敏密码与 Token 字段）；
3. **前后快照（Before / After）内存级 Plist 键值与文件抓包对比工作台**：
   - 支持在手机端「Mac 联机探测与读写桥」页面两步点击（或通过 Mac 端 `snap` + `diff` 命令）对系统 `Preferences`、`SpringBoard` 或任意第三方 App 容器拍摄基准快照 A，触发操作后秒级对比出新增/修改的缓存目录以及精确到具体 `.plist` 键路径的 `oldValue → newValue` 变化，让挖掘未知隐藏开关与新 App 开屏广告目录变成自动化流水线。

---

## ErosionX v1.4.0 (Build 9) — 2026-12-25

智能合入 **[Kianuni / Erosion-CN v1.0.12 → v1.0.19 (`a6921d6`)](https://github.com/Kianuni/Erosion-CN)** 全部独特新增模块与底层防闪退/防卡死补丁（自动去重桌面布局快照等 `ErosionX` 已有超集模块，并统一适配 `ErosionX v1.3` 原生分组列表与铜橙品牌视觉）：

1. **免电脑原生来电铃声制作与直写 (`RingtoneMakerView`)**：
   - 支持直接导入 `MP3 / M4A / WAV / FLAC` 音频或 `MP4 / MOV` 视频伴音，端侧自动截取 `≤ 38 秒` 并编码为苹果标准 AAC `.m4r`，直接注册写入 `/private/var/mobile/Media/iTunes_Control/iTunes/Ringtones.plist` 与 `Ringtones/`（首次写入自动保存 `OriginalRingtonesBackup.plist` 初始备份，支持应用内试听、导出分享、删除与一键还原）；
2. **Apple 智能准入国家码实测与离线报告解读三联检 (`AppleIntelligenceDiagView`)**：
   - **本机硬件与地区实时基线**：同屏核验 `Apple Intelligence` 总开关、生效地区码/监管型号、`green-tea` 国行门禁、系统 `Locale` 地区（提示 `TW` vs `CN/US` 差异）与 `SiriHub` 冲突；
   - **苹果准入网关与 5 路分流连通性实测**：按需请求 `gspe1-ssl.ls.apple.com/pep/gcc` 实时读取苹果服务端判定的两字母国家码（含 `iOS 27.2+` 证书固定 MitM 排障提醒），并行探测国内直连防全局代理泄漏、`ChatGPT` 实际出口机房、`guzzoni` 语音核心及 `Apple PCC` 盲签名/边缘中继 TLS 握手；
   - **纯离线 `Apple_Intelligence_Report.json` 解读器**：零上传解析系统导出的隐私报告，直观统计端侧本地模型（`On-Device`）与 `Apple PCC` 云端推理调用次数及每次调用的完整元数据与载荷摘要；
3. **开屏广告未知 SDK 魔数嗅探器、跨机 JSON 规则共享与 `O(1)` 增量同步 (`AdSmartSnifferSheet` / `AdCacheBlockerView`)**：
   - 新增启发式词法 + 文件头魔数嗅探器，自动揪出尚未收录的第三方开屏 SDK 目录与无后缀 `WebP / JPEG / GIF / MP4` 广告素材，支持直接在应用内预览广告样本图后一键加入监控并施加 `0555 + .erosion_adlock` 防重建锁；
   - 支持将自定义去广告规则导出为跨设备通用的 `JSON`（自动按本机 `Bundle ID / AppGroup` 重新映射容器 UUID），补充菜鸟视频开屏缓存规则，并将自定义规则增删升级为 `O(1)` 增量同步而无需重扫全机容器；
4. **微信 / Telegram / 短视频「深水区」专项安全瘦身 (`DeepAppSlimmingView` / `CacheCleanerView`)**：
   - 在「容器缓存清理」新增分段模式切换，定向扫描藏在 `Documents` 与 `AppGroup` 中的微信小程序离线包、视频号流缓存（含各 32 位账号目录）、Telegram `postbox/media` 群组媒体缓存以及抖音/TikTok/小红书/B 站/QQ 视频流与 `Gecko` H5 离线热更包；内置硬编码护栏强制跳过一切 `.sqlite / .db / WCDB` 聊天数据库、登录态与本地未发布草稿；
5. **文件管理器文件夹「合并导入」、页内查找与动图/无后缀缓存图查看器 (`FileHelpers` / `TextViewer` / `ImageViewer` / `FolderAnalysisSheet`)**：
   - 导入同名文件夹新增 **「合并（覆盖同名文件，保留其余）」** 策略，支持递归预检、SQLite `-wal/-shm/-journal` 伴随集防拆散保护与异常全量回滚；
   - 内置全新 **`ImageViewer`**（支持动态 `GIF / WebP / APNG`、`HEIC / AVIF / PNG / JPEG`、无后缀魔数缓存图识别、双击/双指缩放与对比度背景切换），为 `TextViewer` 接入 iOS 原生 **`UITextView` 页内查找导航栏**，并支持在「目录深度分析」中一键跳转并高亮定位目标文件；
6. **底层沙盒、`iOS 27.3` `CSStore2` 布局与防闪退/防卡死加固**：
   - `CSStoreResolver.m` 新增 `iOS 27.3` 全部 6 组 `0x25c / 0x260` `CSStore2` 二进制记录布局（`27.3b..27.3t`）；
   - `GXHotd0gAccess.m` 与 `Hotd0gShim.m` 新增本地 `Documents/.CarrierMarker_DoNotDelete` 载体 + `stat()` 秒取 `/private/var/mobile/Library` Inode 授权通道，并对 `VoiceShortcuts.xpc` `NSCocoaErrorDomain 4097`（证书缺 Siri 权限或通配符描述文件、卸载系统「快捷指令」）实现毫秒级唤醒熔断（返回 `-8` 并给出全能签/轻松签勾选「使用证书 Bundle ID」精准排障指引）；
   - `GestaltView` 初始授权全面升级为 `wq.grantAccessAsync` 后台异步执行并在原厂备份副标题展示备份时的系统构建号（`CacheVersion`）；同步 `AppleFlow v1.0.5` 分流域名与零售版 `Metal 性能 HUD` 作用域说明。

---

## ErosionX v1.3.1 (Build 8) — 2026-12-23

1. **彻底修复进入「全站备份与恢复中心」触发 `Hotd0g` 重复消费沙盒令牌导致槽位耗尽报错 (`the sandbox extension could not be consumed`) 与界面卡顿的严重问题**：
   - **根因 1（沙盒扩展槽位耗尽）**：上游 `Facet` 的 `Hotd0gShim.m` (`hd_grant_path`) 未查询内存已授权目录缓存且未对相同 Token 去重，导致每次 `Hotd0g.fileExists` 探测不存在的备份文件时重复请求 XPC 并反复调用 `sandbox_extension_consume()`，1 秒内耗尽 XNU 进程沙盒扩展槽位上限并触发 4 重失败回退日志风暴；现已加入**父目录覆盖缓存、`ConsumeScope` 相同令牌字节去重、`/private/var/mobile/Library` 根句柄单次归并**及跨 `Hotd0g / worse_query` 授权共享，整个会话仅消费 **1 个** `Library` 内核句柄；
   - **根因 2（主线程同步 I/O 与重型全量扫描卡顿）**：原 `BackupsView` 在 SwiftUI `body` 渲染帧内直接同步调用 30+ 次 `Hotd0g.fileExists` 并在进入页面时触发全量钱包卡面重扫 (`model.rescan`) 与桌面全应用扫描 (`iconTheme.refreshApps`)；现已重构为 **`UnifiedBackupSnapshot` 纯后台单次异步快照**，`body` 渲染 **0 磁盘/XPC I/O**，推入动画丝滑零掉帧。

---

## ErosionX v1.3.0 (Build 7) — 2026-12-23

全应用 Apple 原生设计语言与铜橙品牌视觉体系大一统升级：

1. **全新模块化「主页」工作台 (`Erosion/Home/*`)**：
   - **设备状态卡 (`DeviceStatusCard`)**：实时展示本机型号、系统版本及环境异常提醒（待还原 APFS 暂存存档、LiveContainer 证书容器提示、iOS 27.3+ 路由预警），点击一键拉起运行终端；
   - **四列常用功能 (`PinnedToolsView`) 与六大原生分区 (`ToolList` / `TweakCatalog`)**：支持置顶添加、移除、长按拖拽排序及「分类折叠 / 展开全部 30 项功能」一键切换，全面采用原生 `List(.insetGrouped)` + `.listSectionSpacing(18)` 与连续曲率圆角 `ToolIcon` 徽章；
2. **「文件」Tab 深度重构与路径面包屑导航 (`FMRootView` / `FileBrowserView` / `FolderRow` / `FileRow`)**：
   - 文件首页全面对齐主页 `ToolIcon` 圆角图标 + 路径副标题规范，移除底部冗余终端区块，顶部原生 `.searchable` 同时支持目录实时过滤与输入 `/var/...` 绝对路径一键直达；
   - 目录浏览页顶部新增横向可点击路径面包屑导航栏（点击任意父级胶囊即刻跳转对应层级，右侧附带一键复制路径按钮），并为文件夹赋予铜橙品牌主色、为 Plist / SQLite / 图片 / 音频 / 视频 / 压缩包 / 动态库 / 符号链接赋予语义化文件类型着色图标；
3. **全局铜橙色 (`#CF7D46`) 品牌强调色与底部浮动操作栏统一**：
   - 消除 `ButtonStyles`、`ConsoleDrawerSheet`、`PendingApplyBar` 及多处 `Facet` 工具页遗留的硬编码蓝色，全局主操作按钮、胶囊徽标与浮动待应用提示栏统一延续铜橙品牌色，仅对成功/警告/危险销毁保留绿/橙/红语义色；
4. **`MobileGestalt` 清爽分层重构 (`GestaltView` + `GestaltSubPages`)**：
   - 告别 1400+ 行单页超长表单：主页新增机型/Build/读写权限与双金库状态总览卡，聚焦高频的「地区与 Apple 智能」、「国行网络与通信」、「常用硬件与显示特性」及「影像与健康增强」；
   - 将 14 项二进制「实验性硬件槽位」、「机型身份与屏幕子类型伪装」及「设置面板、内部调试与自定义键值」收纳为带实时状态角标的三个清爽原生二级页面（二级页右上角同样支持直接点击「应用」预览写入）；
5. **设置页居中应用名片与开源致谢独立二级页 (`SettingsView` / `LinkCreditCell`)**：
   - 新增居中应用图标、版本号与 `iOS / iPadOS 26.0 – 27.4 Beta` 徽章头部，所有设置与恢复操作补齐 `28×28` `ToolIcon` 图标，并将 21 项上游融合基座、核心研究者与社区致谢收纳至对齐排版的独立二级页面；
6. **电池实验室原生 `List(.insetGrouped)` 迁移与终端异常日志筛选 (`PowerTelemetryView` / `ConsoleDrawerSheet`)**：
   - 电池实验室全面迁移至原生 Apple「设置 → 电池」分组列表架构，完整保留四层防改区容量校准、原装验机审计、Swift `Charts` 历史容量/电量区间/内阻图与实时 Powerlog 温控遥测；运行终端抽屉新增「仅异常」告警与错误快速筛选；
7. **全站统一备份与恢复中心升级 (`BackupsView`)**：
   - 集中整合 `MobileGestalt` 跨卸载双金库状态核验与一键还原、`APFS` 零空间应用存档暂存舱、各应用容器原位 `.bak` 备份入口（开屏启动图、通知提示音、锁屏密码盘）与全部 `Facet` 模块原位备份，并在无待还原美化项时采用原生 `ContentUnavailableView` 呈现。

---

## ErosionX v1.2.0 (Build 6) — 2026-12-23

1. **合入 [huami1314 / BattLab v0.1.2](https://github.com/huami1314/BattLab) 并升级为双引擎「电池实验室与温控遥测」**：
   - 并行只读解析近 45 天 `/var/mobile/Library/Logs/CrashReporter/Analytics-20*.ips` 日志，新增原生 Swift `Charts` 满充衰减趋势线、每日充放电区间图、R1–R13 电芯极化内阻（`Ra Table`）柱状图、原装换芯/展示机/意外关机/安全事件四项验机审计与一生累计极值，同时联动 `CurrentPowerlog.PLSQL` 实时电压电流功率与芯片热状态（并修复原版 `BattLab` 4 处破损图标字符串）；
2. **独创「防改区四重物理真值容量校准引擎」**：
   - 针对 iPhone 17 Pro / Pro Max / Air 与 iPhone 18 Pro / Pro Max 等「有卡槽版 vs 美版纯 eSIM 无卡槽大电池版」存在物理容量差异的机型，综合 **BMS 硬件直读 + 双金库原厂地区/监管型号穿透 + 主板/WAPI 硬件特征位 + 电芯历史峰值（`MaximumQmax / MaximumFCC`）聚类 + 手动规格切换器**，彻底消除国行改美版 `LL/A` 后电池健康度被低估 `4%–6%` 的问题。

---

## ErosionX v1.1.2 (Build 5) — 2026-12-23

1. **极简双 Tab 信息架构重构 + 原生半屏可拉起终端抽屉（方案 A）**：
   - **功能工作台升格为首屏【主页】**：精简底部液态玻璃标签栏为对称的 **「主页」**（功能工作台）与 **「文件」**（跨容器文件浏览）双 Tab，启动应用直接进入「常用直达 + 6 大功能分区 + 全局搜索」，零多余点击；
   - **按需智能告警横幅**：仅当存在待还原的 APFS 暂存舱存档、LiveContainer 缺空 App Group 或 iOS 27.3+ 误选已修补路由时才在首屏顶部浮现提醒卡片，正常状态下 **0 像素干扰**；
   - **全新原生半屏/全屏运行终端抽屉 (`ConsoleDrawerSheet`)**：在「主页」与「文件」右上角（及文件页底部状态栏）均可一键拉起 `.presentationDetents([.medium, .large])` 原生半屏终端抽屉，统一整合「核心运行日志」与「美化操作流水」双通道切换、设备环境/路由状态胶囊与一键注销按钮，并将低频高危的「一键恢复原机出厂参数」安全收纳至「设置」面板。

---

## ErosionX v1.1.1 (Build 4) — 2026-12-23

1. **采用 Apple 原生组件重构「功能修改」工作台页面（告别纯文字大长列表）**：
   - **原生双列分区卡片工作台（Apple「提醒事项 / 快捷指令」Bento 风格）**：默认一屏展示顶部的 **「常用直达」双列磁贴** 与 **6 大「功能分区」原生卡片**（右上角带实时数量角标与圆环渐变 SF Symbol 图标），点击分区推入仅 4–6 项的二级页面，彻底告别 30 行无图标大列表；
   - **原生 iOS「设置」风格二级详情与切换模式**：每个功能均配备标准连续曲率圆角（`style: .continuous`）渐变色 SF Symbol 图标徽章 + 主标题 + 单行功能摘要；右上角工具栏原生 `Menu` 支持随时在「分区卡片工作台」与「系统设置分组列表」间一键切换；
   - **原生 `.searchable` 全局实时搜索 + `ContentUnavailableView.search` + 自定义置顶**：输入中英文关键词（如 `eSIM`、`状态栏`、`VPN`、`录音`、`卡面`）即刻跨分类筛选直达；支持左滑或长按原生 `.contextMenu` 自由将任意功能固定到顶部常用面板；
   - **统一「文件浏览」与全局 `TabView` 原生图标排版**：升级为 iOS 18+/26+ 原生 `Tab` + `.tabViewStyle(.sidebarAdaptable)`，并为 `FMRootView` 所有目录入口补齐对齐的原生 `Label` SF Symbol 图标。

---

## ErosionX v1.1.0 (Build 3) — 2026-12-23

全量智能合入 **[huami1314 / Facet v0.2.6 (`9880db5`)](https://github.com/huami1314/Facet)** 全部 12 大 `/private/var/mobile/Library` 用户态定制模块、统一备份还原中心与快捷指令动作，以及 **[jailbreakdotparty / Erosion (`53da3fd`)](https://github.com/jailbreakdotparty/Erosion)** `v1.0` 之后的最新更新（保持单主应用 Target `com.altion.ErosionX`，不捆绑额外扩展 Target 以节省个人证书 App ID 配额）：

1. **合入高频系统破限模块（免改 `MobileGestalt`）**：
   - **隔空投送（AirDrop）永久「对所有人开放」(`AirDropTool`)**：写入 `com.apple.sharingd.plist` (`OverrideTimeLimitEveryoneMode = true`) 并触发 Darwin 通知当场秒生效，免注销/免重启解除 10 分钟限制（国行与外版通用）；
   - **通话录音提示音静音 (`CallToneTool`)**：原地替换 `CallServices/Greetings/default` 通话录音开始/结束披露音为静音音频，支持 `UF_IMMUTABLE` 文件锁与一键原样还原；
   - **Apple Watch 跨版本双向配对 (`WatchPairingTool`)**：调整 `com.apple.NanoRegistry.plist` 配对兼容版本上下限与停更芯片列表，支持低系统配新表或高系统配老表。
2. **合入状态栏深度定制、加强版 Liquid Glass、原生相机隐藏功能与 80+ 项系统隐藏开关**：
   - **状态栏深度定制 (`StatusBarTool`)**：自动分流兼容 iOS 26 `statusBarOverrides` 结构体与 iOS 27+ `StatusBarOverrides.archive` 归档，支持自定义双卡主/副卡运营商文字、网络标识（`5G / 5GA / 5G+ / 4G / LTE / 卫星`）、信号/Wi-Fi 格数、时钟文字、电量百分比及隐藏 VPN / 定位 / 方向锁 / 闹钟 / 静音铃铛 / 专注 / 蓝牙图标，支持预设保存与 JSON 导入导出 (`SettingsTransfer`)；
   - **加强版液态玻璃定制 (`LiquidGlassTool`)**：实时动态预览、去除透明玻璃黑影、Dock / 文件夹 / 小组件分区独立去亮边、高光折射微调、强制老旧或禁用液态玻璃的 App 开启液态玻璃；
   - **原生相机隐藏专业开关 (`SpringBoardTool` · Camera)**：开启实时直方图、长焦放大画中画（Zoom PIP）、常驻快门速度/白平衡/光圈/对焦距离指示器、前后双摄同时录像、倒计时单拍、夜间星芒抑制、C2PA 认证及 iOS 27 `Personal Photographer` 模式；
   - **跨 11 域 `cfprefsd` 安全偏好引擎 (`PlistStore` + `SBCatalog`)**：读写前后通过 `_CFPreferencesFlushCachesForIdentifier` 双向同步刷写 `cfprefsd` 内存缓存、强制 `bplist00` 二进制校验并逐键保存快照备份（还原绝不覆盖无关系统设置），同时融合原版 `Erosion` 最新全局偏好开关（操作按钮映射相机控制键、强制应用横屏、禁止自动变暗、显示隐藏系统应用、截图保留按键水滴特效、系统时间显示秒数 `HH:mm:ss`、外接显示器高刷 VRR、Safari 无限标签与 iOS 27 网页自动深色、全局 Metal 性能 HUD 等）。
3. **合入钱包卡面、锁屏密码按键主题、CarPlay 壁纸与桌面图标/角标套件**：
   - **Apple 钱包卡面美化 (`WalletCardTool`)**：扫描卡片、交互式缩放拖动裁剪（`1536×969`）、50+ 内置卡面画廊、文字叠加与批量换卡面；
   - **真锁屏密码按键主题 (`LockScreenTool`)**：导入 `.passthm` / `.zip` 0–9 密码按键主题包，支持缓存校验、事务级写入读回与一键还原；
   - **CarPlay 车载壁纸替换 (`CarPlayWallpaperTool`)**：预览并原地替换车载深色/浅色 `.cpbitmap` 壁纸；
   - **自定义桌面应用图标 (`IconThemeTool`)、AI 桌面图标整理 (`HomeOrganizerTool`) 与应用红点角标 (`BadgeTool` + `AppIntents`)**：支持免跳横幅换图标并隐藏原应用、桌面布局快照与 AI 分类整理、自定义红点文字/数字或通过系统「快捷指令」一键清空全机红点角标；
   - **统一备份中心 (`BackupsView`)**：集中管理与一键还原上述所有 `/var/mobile/Library` 原地备份。
4. **合入原版 `Erosion` 文件浏览器新入口与 `iOS 27.2+` 容器 `xattr` 兼容**：
   - `FMRootView` 新增 `/var/mobile/Library`、`/var/mobile/Media` 与 `/var/mobile/Containers` 一键直达入口；
   - `InfoHelpers` 新增 `iOS 27.2+` `com.apple.containermanager.identity` 多行扩展属性解析兼容；
   - `Hotd0g` 底层自动继承 `ErosionX` 已导入的 `GXSandboxToken (blobswap)` 令牌并在容器路径自动回退 `worse_query`。

---

## ErosionX v1.0.1 (Build 2) — 2026-12-23

1. **修复「漏洞路由与沙盒令牌」切换分段选择器时「当前激活策略」滞后一步（对应不上）的 UI 状态同步 Bug**：
   - 原 `SandboxTokenView` 使用 `@State` + `.onChange` 更新底层 `NSUserDefaults`，导致 SwiftUI 在 `.onChange` 写入前先完成 `body` 求值，「当前激活策略」始终读取到上一次点击的旧路由；
   - 现改为 `@AppStorage("ErosionX.access.route.v1")` + 同步自定义 `Binding<Int>`，点击或滑动分段控件（`Auto` / `splork` / `worse_query`）的同一渲染帧即刻同步更新底层路由、释放旧句柄并实时刷新 `SandboxTokenView`、`SettingsView` 与主页状态横幅。

---

## ErosionX v1.0.0 (Build 1) — 2026-12-23

将 **[huami1314 / GestaltX v1.2.4 (`c0869e0`)](https://github.com/huami1314/GestaltX)** 特有的底层路由更新与个性化模块智能合入 **[Kianuni / Erosion-CN v1.0.11](https://github.com/Kianuni/Erosion-CN)**，并使用独立 Bundle ID `com.altion.ErosionX` 发布：

1. **合入 `splork` (`hotd0g` fork) 沙盒逃逸与统一 `MobileGestalt` 令牌路由 (`Auto` / `splork` / `worse_query`)**：
   - 完整解锁 **`iOS / iPadOS 26.0 – 27.3.1 / 27.4 Beta`** 全版本 `MobileGestalt` 与跨容器读写能力（包含 iOS 27.3.1 `containermanagerd` 容器 UUID 切换自愈与 iOS 26.x `0x81 / 0x09 / 0x08` 标志位自动回退）；
   - 重构 `worse_query` 底层临时链接逻辑为无损备份置换，不再清空共享 `App Group` 原有的 `Library/Caches` 数据。
2. **合入 `LiveContainer` 宿主证书保护与崩溃自愈恢复**：
   - 自动识别并拒绝将 LiveContainer 的活动证书容器用于 iOS 27.3+ 根目录竞态置换（允许使用额外的空/骨架 App Group；iOS 27.2 及以下安全使用仅触碰 `Library/Caches` 的 legacy 路线），并在启动时自动恢复异常中断的容器备份。
3. **合入 `Sandbox Token (blobswap)` 跨包沙盒令牌管理 (`SandboxTokenView`)**：
   - 支持一键通过当前漏洞路由签发并复制跨 Bundle ID 读写沙盒令牌（含应用容器、AppGroup、Media、Library 与 MobileGestalt 缓存目录），以及从剪贴板导入外部 `blobswap` 令牌并在应用启动时自动消费生效。
4. **合入免改机型 `SiriMode=2` 开关与「仅恢复硬件身份（修复 Face ID / 听写）」**：
   - 支持不伪装 `ProductType` 直接设置 `SiriMode = 2` 请求新版 Siri AI 界面；
   - 支持从已验证原厂备份中单独还原 `ProductType`、`HWModelStr`（主板）、`CPU` 与对应监管型号，同时完整保留 AI 与地区解锁配置，一键修复伪装机型导致的面容 ID 与听写失效。
5. **合入相册视频转 30fps 动态锁屏壁纸 (`VideoWallpaperMakerView` / `VideoCAML`)**：
   - 在「自定义锁屏壁纸」内置纯端侧视频转帧包引擎，支持首尾往返循环、突破 12 秒上限（最高 60 秒）、自动旋转矫正及一键写入 `PosterBoard` 或刷新系统壁纸合集索引。
6. **合入应用启动图定制 (`LaunchImagesView`) 与应用通知铃声替换 (`AppSoundReplacerView`)**：
   - 支持预览应用 `SplashBoard` 启动画面、以原始像素尺寸保存至系统相册、用相册自定义图片替换及 `.bak` SHA-256 校验一键还原（兼容识别既有 GestaltX 备份标记）；
   - 支持试听与替换应用通知铃声、免电脑/免 VPN 直接在端侧扫描应用 `.app` 安装包内置铃声文件名、自动按目标格式重采样转码（`<30s`）创建 `Library/Sounds` 同名覆盖并随时一键还原。

---

## 简体中文

> 本文档收录 **Erosion-CN** 相对上游 **[jailbreakdotparty/Erosion](https://github.com/jailbreakdotparty/Erosion)** 的完整技术改进与版本演进历史：

1. **修复重启后修改自动失效还原（反弹回原厂状态）的严重 Bug**
   - 原版在未手动切换过设置开关时，`mgWriteAtomically` 默认返回 `false`，导致实际走了临时文件替换（`replaceItemAt`），破坏了系统缓存文件的 Inode 与 `_mobilegestalt` POSIX 属主权限，设备一重启即被系统丢弃重建；同时原版在 iOS 27 上额外注入了非缓存键 `RegionInfo`（`zHeENZu+wbg7PUprwNwBWg`），触发开机缓存合法性校验整包重置。
   - 本分支已默认强制锁定原位覆盖写入，严格遵循 iOS 27 原厂缓存键结构，并自动匹配写入对应机型的监管型号（`RegulatoryModelNumber`），**真正做到持久化生效、重启不反弹**。
2. **修复内置 Plist 编辑器破坏布尔值与相机浮点参数导致「相机黑屏」的严重 Bug**
   - 原版 `PlistManager` 将 `CFBoolean`（`<true/>` / `<false/>`）以及整数值 `Double`（如相机变焦倍率 `1.0`、`2.0`、`5.0` 等）误判转换为了 `<integer>` 整型，导致编辑保存 `MobileGestalt` 后系统相机取景直接黑屏。
   - 本分支改用 `CFBooleanGetTypeID()` 与 `CFNumberIsFloatType()` 精确识别底层 CoreFoundation 类型，保留原始 Plist 根类型与编码格式，并对未修改项执行 **100% 原样无损直通（Lossless Pass-through）**，彻底解决相机黑屏问题。
3. **零 0 字节窗口原位写入协议（`pwrite` + 按需尾截断 + `F_FULLFSYNC`）**
   - 重构底层文件 I/O：不再先执行 `ftruncate(fd, 0)` 清空系统文件，而是直接从偏移 `0` 原位覆盖写入、写完后按需裁剪尾部，并调用 `fcntl(fd, F_FULLFSYNC)` 强制刷新 APFS 与物理闪存缓存，断电或异常中断绝不留空文件。
4. **写入前变更对比预览（Diff Preview）+ 写后全量读回校验与自动回滚**
   - 点击「应用」时逐条展示所有待修改键值与十六进制槽位对比（`修改前 → 修改后`）；
   - 写入前自动保存 `PreApplyGestalt.plist` 快照，写入后立即从磁盘读回并做二进制 Plist 反序列化与严格类型校验，一旦出现任何不一致立即自动原位回滚。
5. **本机 `libMobileGestalt.dylib` 运行时动态偏移解析（零硬编码）**
   - 在设备运行时只读扫描内存中加载的 `/usr/lib/libMobileGestalt.dylib` 查询描述符表，实时计算当前机型与当前系统版本的 `CacheUUID`、总槽位数及布尔槽位偏移（`green-tea`、`not-green-tea`、`wapi`）；
   - **严格多重校验门控**：仅当本机 `CacheUUID` 唯一匹配、总长度精确等于 `槽位数 × 9`、有效位 `validity == 1`、8 字节槽位填充全为 `0` 且无任何无关字节变动时才允许修改；解析未通过时自动锁定开关并拦截写入。
6. **双重原厂金库备份（跨卸载重装不丢备份）、四重指纹防呆与一键恢复原机出厂参数**
   - **沙盒 + 系统安全金库双冗余备份**：生成原始备份 `OriginalGestalt.plist` 时同步计算 `SHA-256` 摘要并镜像锁定至系统级共享容器安全金库（标记 `isExcludedFromBackup = true` 防换机污染）——**即使侧载证书过期卸载重装应用，也能自动无损找回最初未修改的原厂备份**，并支持手动导入/导出外部 `.plist` 备份及首次备份脏状态检测；
   - **全模块一键恢复原机出厂参数**：主页与 `MobileGestalt` 页顶均内置「一键恢复原机出厂参数」，强制核对 `SHA-256`、`CacheVersion`、`CacheUUID`、`CacheData` 长度与真实内核硬件 `ProductType`，同步清空本地自定义开关残留、锁屏文字/铭牌、伪监管文件与拨号盘缓存；跨 iOS 版本 OTA 升级拦截时可直接一键联动「重建系统纯净原厂缓存」。
7. **重签证书 `App Group` 自动探测与高危软砖项拆除**
   - 运行时通过 `SecTaskCopyValueForEntitlement` 与纯 Swift Mach-O `LC_CODE_SIGNATURE` 签名段解析自动匹配任意重签工具注入的可用 `group.*` 容器；
   - 默认移除并拦截上游版本中存在软砖/无限设置向导隐患的高危功能（如 iPhone 正则盲改切片的 iPadOS 模式、个人零售设备的监管模式开关、非缓存键注入等）。
8. **完善机型适配、iOS 27 进阶 AI 能力解锁与实用工具优化**
   - 补全 iPhone 15 / 16 / 17 / Air / 18 / Duo 全系列及 M 系列 iPad 监管型号映射与硬件特征表，修复原版“80% 充电上限”与“开机提示音”硬件判断互换笔误及自定义键值恒写入 `true` 的 Bug；
   - **Apple 智能子能力打包与进阶槽位冲突保护**：「启用 Apple 智能开关」自动联动解锁旧机型缺失的相册「消除」(Clean Up) 与备忘录「手写体合成」能力；针对实验性 `Personal Translator` / `Audio Intelligence` 槽位在 iPhone / iPad 上强开会导致 `ModelCatalog` 资产校验断路、使照片「高质量」消除报错的问题，内置自动防呆锁定与一键修复；
   - 新增 iOS 26/27「液态玻璃低功耗渲染（省电模式）」开关与机型外层描述同步；
   - 修复文件浏览器搜索栏失效与失焦清空问题，采用 `stat()` 动态探测本机实时最大 Inode 基线配合 `pathleak` 加速容器扫描（并为动态壁纸与拨号盘页面加入异步加载进度动画），同时新增核心缓存目录 0 秒一键直达入口；
9. **新增应用存档管理与容器缓存清理模块（`v0.6.0`）**
   - **应用与游戏存档备份、还原与修改器 (`AppDataBackupView`)**：自动扫描本机第三方应用与单机游戏容器，支持一键将 `Documents` 与 `Library/Preferences` 打包备份为 `.zip`、导出分享、跨重装自动匹配最新容器 UUID 原位还原存档，并支持一键跳入存档目录调用内置无损 Plist/文本编辑器修改；
   - **容器级缓存扫描与清理 (`CacheCleanerView`)**：专治 iOS「系统数据（其他）」暴涨，按体积排行展示各应用容器的 `Library/Caches` 与 `tmp` 可释放空间，支持单应用或批量一键清理（严格保护 `Documents`、聊天记录数据库与登录态）。
10. **新增真机底层生效核验探针、Apple 智能四要素一键体检、影像/健康硬件槽位解锁与全链路沙盒审计加固（`v0.7.2`）**
    - **真机 `MobileGestalt` 底层生效核验与动态槽位实时探针 (`MGInspectorView`)**：纯只读调用系统库 `MGCopyAnswer` 实时读取当前真机生效值，并与 `OriginalGestalt.plist` 原厂备份、当前 `CacheData / CacheExtra` 待写配置进行三源同屏对比；同时提供本机全量 `720+` 个二进制 `CacheData` 槽位的动态解析检索与自由键名实时探针；
    - **Apple 智能 (Apple Intelligence) 激活四要素一键体检面板 (`AppleIntelligenceCheckupCard`)**：实时聚合核验「销售地区 `LL/LL/A`」、「美版监管型号 `Axxxx`（基于真实主板型号防伪装误判）」、「端侧 AI 芯片准入」及「系统实时生效回读」，并在原生 AI 机型上自动锁定 `InternalInstall` 互斥开关，支持一键自动配齐全部缺失项；
    - **影像与健康进阶能力解锁（`CacheData` 二进制硬件槽位直写）**：针对 `libMobileGestalt.dylib` 中 `_MGCacheSetValueForKey` 的 `validity` 短路机制（仅写 `CacheExtra` 会被系统直接忽略的硬件设备树属性），通过运行时动态槽位解析直接写入 `CacheData`，新增 **相册与相机「混音 (Audio Mix)」**、**空间音频录制与 FaceTime 空间音频**、**按下快门瞬间抓拍 (Responsive Shutter)** 与 **健康「高血压趋势评估模式」** 4 项开关，并内置本机原生硬件防降级保护锁；
    - **全链路沙盒逃逸与文件编辑安全加固（`v0.7.2`）**：修复内置 Plist 编辑器因 `@Binding` 原地变异导致保存回旧值的 Bug；重构 `WorseQuerySwift` 支持只读容器令牌保留（`requireWrite: false`），修复 `System` / `AppGroup` 容器浏览、容器排序重复扫描、符号链接类型识别、壁纸与拨号盘父容器授权、存档备份还原 xattr 核验与 Zip Slip 防护等 24 个文件的边界缺陷。
11. **全量 `MobileGestalt` 槽位双写晋升、14 项底层硬件实验开关与 6 大跨容器系统模块（`v0.8.0` 测试特性）**
    - **14 项既有功能晋升 `CacheData + CacheExtra` 全量双写**：将灵动岛、全天候显示、液态玻璃低功耗渲染、80% 充电上限、开机提示音、车祸检测、PWM 防频闪、相机控制键、操作按钮、轻点唤醒、台前调度等 14 项既有功能全面纳入运行时 `CacheData` 槽位双写表，彻底突破 `_MGCacheSetValueForKey` 槽位短路；
    - **新增 14 项 `[测试特性]` 二进制 `CacheData` 硬件特性包**（均经真机 `libMobileGestalt.dylib` 校验 `slot >= 0, queryType == 11` 且带原生硬件防降级锁）：日韩版真·相机快门静音（3 槽联动）、高低功耗双麦并发拾音（录音棚叠录底座）、相册局部光影重绘与新一代色调映射、超取景框捕获与 P3 广色域立体声视频、相机控制电容滑动变焦与触觉阻尼完整面板、旧机型显示电池循环次数与生产日期、户外高亮全天候显示与 Flipbook 帧缓冲、CarPlay Ultra 多屏车载协议、120Hz 触控采样事件投递、AirPods 临床听力均衡与低功耗助听器模式（3 槽联动）、睡眠呼吸暂停风险趋势检测、解除美版血氧软件专利限制、户外极限运动模式与日光照射监测、端侧 Siri Hub 路由与指令模型动态剪枝，并附「国行普通话来电询问 + 海外 Apple 智能」共存配置指南；
    - **6 大跳出 `MobileGestalt` 的跨容器实验模块（`[测试特性]`）**：
      1. **`CSStore2` 极速容器与中文应用名映射引擎 (`CSStoreResolver` / `CSStoreEngine`)**：解析 LaunchServices `"bdsl"` 二进制数据库，`<50ms` 秒级映射全部应用容器与 AppGroup UUID（自动降级回退 `pathleak`）；
      2. **物理电池真实寿命与芯片温控遥测 (`PowerTelemetryView`)**：基于 APFS `clonefile()` 零锁只读快照解析 `CurrentPowerlog.PLSQL`，查看原始毫安时容量 (`RawMaxCapacity`)、精确循环次数、实时充放电瓦数、电芯温度及历史热节流事件；
      3. **系统崩溃与 Jetsam 杀后台分析器 (`CrashDiagnosticsView`)**：解析 `osanalytics` `.ips` 诊断日志，分类统计内存强杀 (`298`)、进程崩溃 (`309`) 与看门狗重置 (`210`)，支持安全清理日志释放空间；
      4. **锁屏防丢资产铭牌与伪监管死锁体检 (`ConfigView`)**：支持 `AssetTagInformation` 锁屏铭牌定制，并实时体检第三方伪监管残留（防 OTA 升级后触发 Setup Assistant 403 激活死锁，支持保留锁屏文字单独清理）；
      5. **跨容器 `AppGroup` 分流规则注入与 Safari 书签导出 (`AppGroupHubView`)**：一键生成或向 Surge 共享组注入国行普通话来电询问直连 + 海外 AI 分流 `.sgmodule`，并支持通过零锁快照无损导出 Safari 书签（HTML / JSON）；
      6. **语音备忘录与通话录音无损提取 + 端侧 AI 模型体检 (`VoiceMemosAIView`)**：跨容器关联 `CloudRecordings.db` 标题批量打包导出无损 `.m4a` 音轨，并只读探测离线翻译与语音模型缓存。
12. **地区解锁细化、脏环境一键直关、`SiriHub` / 照片「高质量消除」/ 空间音频硬件防呆、`iOS 26/27` 极速容器适配与 `Surge / Stash` 双格式分流（`v0.8.1 – v0.8.6`）**
    - **新增地区修改细化子选项**：在「解除地区限制（国行 AI / 美版 LL/A）」下方提供双模式切换——默认 **「完整美版 LL + LL/A」**（同步映射美版监管型号 `Axxxx`，跨区域受限特性最完整）；可选 **「仅改区域代码 LL（保留 CH/A 后缀与双卡兼容）」**（仅将 `RegionCode` 改为 `LL`，完整保留原机 `CH/A` 销售地区后缀与原厂监管型号，满足基础 Apple 智能准入的同时避免国行双实体卡槽 + eSIM 机型的美版无卡槽型号映射冲突）；
    - **污染基线布尔开关直关加固与多重硬件冲突防呆护栏（`v0.8.2 – v0.8.6`）**：若安装本应用前设备已被其他工具开启 `InternalInstall` / `InternalBuild` 等互斥项（导致 `OriginalGestalt.plist` 记录了脏值 `1`），直接关闭对应开关即可一键从 `CacheExtra` 彻底剥离残留键；针对在 iPhone / iPad 上开启会导致 Siri 无限卡死的 `DeviceSupportsSiriHub` 以及强开会导致**照片「高质量」消除报错**的非原生 `Audio Intelligence` 实验槽位，均已加入自动防呆锁定与一键自愈修复（同时精确保留原生 AI 机型的 `Personal Translator = true` 基线）；同时将 **「FaceTime 空间音频」** 与 **「空间音频录制」** 解耦独立，对非四麦克风旧机型（如 `iPhone 15 Pro` 及更早机型）自动防呆锁定空间音频录制，避免语音备忘录出现无效「录音室」档位；
    - **修复高 Inode 主力机容器扫描卡死与 `iOS 26.3.x` `CSStore2` 秒开适配（`v0.8.6`）**：修复长期使用设备（累计 APFS Inode 破 2 亿）回退 `pathleak` 时扫描上限保护失效导致耗时 5–6 分钟的问题，并新增不依赖结构体偏移的 `CSStore2` 书签 TLV 极速兜底提取，使 `iOS 26.3.x` 与 `iOS 27.x` 均可秒级加载容器列表；
    - **`Surge (.sgmodule)` + `Stash (.stoverride / YAML)` 双格式完整分流导出**：共享组中心支持切换导出 Surge 模块与 Stash 覆写文件（内置 `always-real-ip` / `fake-ip-filter`、Siri 主网关直连、PCC 隐私计算中继、`mask-api.icloud.com` 匿名令牌签发、`app.apple.com` 相册消除网关、OpenAI 及 Google 视觉智能全套置顶规则）。
13. **单包完整中英双语支持与 `Personal Translator (#266)` 基线双向自愈（`v0.9.0 – v0.9.1`）**
    - 单一 IPA 同时内置完整 **简体中文 (`zh-Hans`)** 与 **英文 (`en`)** 语言包：中文系统默认显示简体中文，非中文系统自动切换为英文界面，「设置 → 界面语言」支持 **跟随系统 / 简体中文 / English** 三档实时热切换；
    - **`v0.9.1` 修复原生 AI 机型 `Personal Translator` 槽位 `#266` 误关导致相册云端工具与相机 Siri 0 秒瞬间报错的问题**：锁定 `iPhone 15 Pro` 至 `iPhone 18 Pro Max` 全系原生 AI iPhone 的 `#266 = true`、`#178 = false` 原厂基线（免疫跨版本 OTA 与污染缓存），并新增双向异常检测与「一键配齐 / 修复」自愈还原。
14. **设置页生态推荐与内置分流规则同步（`v0.9.2`）**
    - **设置页重构与生态联动**：移除「特别致谢与特性参考」分组，将上游作者与特性参考统一合并至「致谢与开源参考」；同时新增「更多开源项目 (Kianuni)」推荐卡片，集中展示 `AppleFlow`、`WQGuard`、`Camlo`、`Enkard` 四个同系列开源项目（同步完整中英双语翻译）；
    - **内置分流导出同步 `AppleFlow v1.0.1`**：补齐 PCC 盲签名关键域名 `*.issuer.apple.com` 与 `ropes.apple.com`（消除内置导出规则下相册高质量消除报 `Code=32033`），并收窄过宽的 `google.com` / `googleapis.com` / `gstatic.com` 后缀，替换为 `lens.google.com`、`gemini.google.com`、`chatgpt.livekit.cloud`、`sora.com` 与 `claudeusercontent.com` 等精准生产域名。
15. **文件管理全能增强、APFS 零空间暂存舱、缓存极速清理与 `iOS 27.3` / `LiveContainer` 环境守卫（`v1.0.0`）**
    - **APFS `clonefile()` 零空间应用换签 / 重装暂存舱 (`APFSStagingVault` / `APFSStagingSheet`)**：参考 `yangokok886 / WCMigrate`（GPLv3）思路重构内核级写时复制（CoW）暂存与五重防呆护栏：
      1. **签名证书到期门控**：解析 `embedded.mobileprovision` 剩余有效期，不足 24 小时或已过期时发出高优预警，提示先在 SideStore / AltStore 刷新签名后再暂存卸载；
      2. **10 秒活跃 SQLite WAL 写入锁检测**：暂存与还原前扫描 `Documents` / `Library`（深度 ≤ 4）中最近 10 秒写入的 `*-wal` / `*.sqlite-wal` / `*.db-wal` 文件并拦截提示先上滑关闭目标应用；
      3. **只克隆不移动协议**：调用 `Darwin` `clonefile()` 暂存 `Documents`、`Library/Application Support` 与 `Library/Preferences`（绝不删除或改动源容器），并自动探测微信 32 位十六进制 MD5 账号目录数量；
      4. **`manifest.json` 完整性校验**：记录子目录、文件数、逻辑字节数与来源 Bundle ID，写后核验克隆项数一致才标记为就绪；
      5. **原子 `.erosion_pre_restore_bak` 交换回滚 + 跨 Bundle ID 适配 + 暂存舱保留**：还原时先迁移目标旧目录至 `.erosion_pre_restore_bak` 再从暂存舱 `clonefile()` 写入（保持暂存舱副本不删除），跨 Bundle ID 自动复制适配 `Library/Preferences/<sourceBID>.plist` → `<targetBID>.plist`，异常自动回滚，完成后展示 Keychain 重新登录与验证后手动点击「释放暂存舱」引导（主页同步常驻防误删横幅），全过程保持屏幕常亮。
    - **Wi-Fi 局域网 HTTP 文件传输 (`WiFiShareServer` / `WiFiShareSheet`)**：基于 `Network.framework` (`NWListener`) 构建轻量局域网服务（优先 8080 端口，支持随机可用端口回退与 `en0` IPv4 自动获取），默认开启 HTTP Basic Auth（用户名 `erosion` + 每轮随机 6 位 PIN）、暗黑响应式网页端、64 KB 分块下载、文件夹 `.zip` 打包下载（上限 2 GB）、`PUT /api/upload` 64 KB 流式直写 `.part` 零内存堆积上传及重名非破坏性自动顺延（`name 2.ext`），关闭弹窗或切入后台自动停服并释放防息屏锁。
    - **文件夹深度递归搜索、最大 100 文件分析、最近访问与路径直达 (`FolderAnalysisSheet` / `FMNavigationStore`)**：支持可取消异步深层搜索（实时扫描计数、最多 500 条结果，支持点击打开详情或跳转父目录）、`fstatat` 极速统计 Top 100 最大常规文件、记录最近打开的 15 个非根目录（带一键清空）以及自动识别剪贴板 `/var/` / `/private/var/` 路径的「路径直达」。
    - **POSIX 文件权限编辑器 (`InfoViewer`)**：仅对用户应用容器内部子路径与 App Group 数据子路径（严格封锁容器根目录、`SystemGroup`、`Bundle`、`Daemon`、`System` 与非 `mobile` 属主路径）开放可视化 `chmod` 修改，提供一键「设为只读（0555/0444 锁死本地开屏缓存广告）」、一键「恢复默认读写（0755/0644）」与 `r/w/x` 独立开关及 `lstat` 写后核验。
    - **容器缓存清理提速与选择菜单升级 (`CacheCleanerView`)**：切换扫描队列至 `.userInitiated` QoS，加入单轮 `deniedContainers` 拒绝缓存、POSIX `opendir` / `readdir` / `fstatat` 无桥接高速字节统计、实时进度与「停止」按钮；全选栏升级为「选择」菜单（`全选当前` / `反选当前` / `清空已选`，其中清空覆盖搜索过滤隐藏项）。
    - **`iOS 27.3 beta 2+` 漏洞封堵哨兵、`27.3 beta 1` 国行策略提醒与 `LiveContainer` 环境只读诊断 (`DeviceInfoHelpers` / `WorseQuerySwift` / `ContentView` / `ErosionApp` / `GestaltView`)**：
      - 保持应用正常启动不强退，精确识别 `iOS 27.3 beta 1`（`24C503*`）与已封堵 `worse_query` 的 `iOS 27.3 beta 2+`（`24C504*`+ / `26.7.3+`），在主页顶部与授权报错中给出中英双语提示（最高支持 `27.3 beta 1`，推荐 `27.2.1`），并在 `27.3 beta 1` 的 `MobileGestalt` 准入区新增 `eligibilityd` 国行策略本地拦截只读提醒；
      - 新增只读 `LiveContainer`（`LC_HOME_PATH` 环境变量）环境识别：当运行于 `LiveContainer` 内且遭遇容器授权失败时，在主页卡片、启动日志与授权错误中明确提示用户在 LiveContainer 应用设置中检查宿主 App Group 配置或改为独立侧载安装。
    - **开源致谢增补**：新增感谢 `kolbicz / WQFiles` 与 `yangokok886 / WCMigrate`（GPLv3）。
16. **APFS 换包内置分步使用说明、存档卡片单行排版优化与指南同步（`v1.0.1`）**
    - **内置交互式双语换包指南 (`APFSVaultGuideSheet`)**：在「应用与游戏存档管理」顶部栏、APFS 暂存舱简介卡片下方以及暂存舱管理台右上角同步加入 `? 使用说明` 入口，清晰拆解「APFS 极速暂存 vs `.zip` 存档备份」适用场景、同应用掉签重装标准 6 步、官微 ↔ 多开微信跨包搬家 4 步以及三条防翻车红线；
    - **修复存档卡片快捷按钮三行折行问题 (`AppDataBackupView`)**：将每条容器卡片底部的目录跳转按钮精简为单行防截断标签（「文档目录 / `Documents`」、「偏好配置 / `Preferences`」、「完整目录 / `Full Container`」），彻底消除 `修改 Docume / nts` 异常折行；
    - **同步扩充 [`USAGE_GUIDE.md`](./USAGE_GUIDE.md)**：补齐 `iOS 27.3 beta 2` 封堵说明及 `v1.0.0 – v1.0.1` 全新模块（APFS 换包、Wi-Fi 互传、POSIX 权限修改、深层搜索/百大文件与缓存清理）图文操作说明。
17. **开屏广告缓存精准定位锁死与 Wi-Fi 互传认证/浏览器体验优化（`v1.0.2`）**
    - **开屏广告缓存精准锁死 (`AdCacheBlockerView` / `AdFolderLocateBrowserView`)**：在 `功能修改 → 应用存档与空间清理` 与 `文件浏览 → 快捷访问` 同步加入 **「开屏广告缓存精准锁死」** 专页，结合主流 App 已知开屏路径与 `Documents` / `Library/Caches` / `Library/Application Support` / `tmp` 浅层 POSIX 扫描精准匹配 `KSAdSDK`、`BUAdSDK`/`Pangle`、`GDTMobSDK`/`TADCache`、`BaiduMobAd`、`SplashAd`、`LaunchAd` 等广告目录（严格排除 `SplashBoard`、WebKit、Cookies、`Downloads`、容器根目录与符号链接），提供一键 **`定位目录`**、清空物料后 **`一键锁死 (0555)`**、**`恢复读写 (0755)`**、单应用/全局批量操作及未命中容器人工排查开关；
    - **Wi-Fi 无线互传认证兼容、浏览器排查指引与按钮排版修复 (`WiFiShareServer` / `WiFiShareSheet`)**：
      - `WiFiShareEngine.isAuthorized` 放宽用户名校验为大小写不敏感的 `erosion` 或直接留空（仍严格要求 6 位随机 PIN 恒定时间校验），解决浏览器输完密码仍反复弹窗的问题；
      - 优化 `WiFiShareSheet` 中「复制 / 复制密码」按钮为紧凑胶囊排版（不再拉伸过长，并新增用户名一键复制），同时加入 **「浏览器打开说明」** 卡片，推荐优先使用 **Safari**、说明 Mac 上 Chrome/Edge/Arc **「本地网络」** 权限开启步骤、`http://` 协议提醒及前台保活规则。
18. **开屏广告锁死能力全面加固、AppGroup/配置文件扫描、自定义收藏与边界指引（`v1.0.3`）**
    - **防重建占位锁 (`.erosion_adlock` `0444` + 目录 `0555`)**：锁死广告目录清空物料后，自动在目录内写入 0 字节 `0444` 只读占位文件 `.erosion_adlock` 再将目录锁死为 `0555`，防止部分 SDK 在可写父目录下通过 `removeItem` 删空目录并重建；恢复读写 (`0755`) 时自动清除占位文件，且兼容识别旧版空 `0555` 目录一键 **「加固防重建」**；
    - **`AppGroup` 共享容器扫描与单文件广告配置锁死**：拓展扫描 `/var/mobile/Containers/Shared/AppGroup`（自动屏蔽系统组与代理工具共享组），同时精准匹配 `splash_ad.json`、`splash_ad.plist`、`launch_ad.*` 等常见广告配置文件，支持页面内直连 `PlistViewer`/`TextViewer` **预览内容**，并支持原地写入最小合法空 JSON/Plist 后锁定为 `0444`；
    - **自定义广告路径收藏 (`AdCustomWatchStore`)**：支持在「开屏广告缓存精准锁死」右上角 **`+`** 手动校验添加路径，或在 `文件浏览` 长按任意合规目录/配置文件点击 **「加入广告锁死列表」**（严格拦截系统目录、容器根目录、`Downloads`、符号链接与主偏好 plist）；
    - **新增「生效边界与搭配建议」独立卡片**：在去广告页面明确提示本地锁死只拦截素材落盘而广告网络请求仍在，推荐搭配代理工具（Surge / Quantumult X / Loon / Stash / Shadowrocket 等）去广告规则屏蔽网络请求，双管齐下实现精准拦截。
19. **「自定义锁屏壁纸」冷启动零阻塞与 Camlo 引导、去广告概览卡片排版修复（`v1.0.4`）**
    - **修复 iPad / 新装设备打开「自定义锁屏壁纸」白屏卡死的问题（`PosterBoardView`，感谢 [@iiichika](https://github.com/iiichika) 在 #51 的详细排查）**：取消 `isReady` 对整页内容、`.tendies` 壁纸包列表及底部/菜单导入按钮的阻塞，页面打开即刻可用；`com.apple.PosterBoard` 容器定位改为后台异步执行，顶部仅展示非阻塞进度/重试状态条，点击「应用」或前往「壁纸设置」时均可随时触发「重新定位」；
    - **加入同系列动态锁屏工坊「Camlo · 开幕」引导卡片 (`PosterBoardView`)**：在「自定义锁屏壁纸」页顶展示 `Camlo · 开幕` 中英双语推荐卡片，支持免电脑将相册视频与实况照片制作成上滑揭幕变身、裸眼 3D 景深动态锁屏（含 385+ 款云端与馆藏壁纸及 `.tendies` 导出），并提供 GitHub 直达与 SideStore / AltStore / Feather 一键订阅/复制软件源入口；
    - **修复去广告「防重建精准锁死概览」卡片水平溢出显示不全（`AdCacheBlockerView`，感谢 [@wvcq6xxvkj-star](https://github.com/wvcq6xxvkj-star) 在 #52 的反馈）**：重构概览卡片与条目操作栏布局，移除导致宽度撑破的 `.fixedSize()` 按钮约束，将 `一键全锁 (N)` 升级为卡片内全宽醒目按钮，并在单条广告路径操作栏引入 `ViewThatFits` 自适应换行，彻底解决小屏、放大显示或大字体模式下卡片左右裁切的问题。
20. **修复容器缓存「一键清理已选」不生效、详情页只读状态提示与定位高亮（`v1.0.5`）**
    - **修复「容器缓存清理」页面点击「一键清理已选」不生效（`CacheCleanerView`，感谢 [@KindLin99](https://github.com/KindLin99) 在 #53 反馈）**：由于 SwiftUI `List` 同一单元格内未显式指定 `.buttonStyle` 的多个按钮会触发点击串台，点「一键清理已选」时会先执行前面的「重新扫描」把已选列表清空导致无响应。现已将「重新扫描」明确限定为 `.borderless`，将「一键清理已选」升级为独立全宽 `.borderedProminent` 按钮并在弹窗前锁定目标快照；同时移除列表行内嵌 `NavigationLink` 避免抢占行内按钮热区；
    - **缓存清理防重建锁保护与写后实测刷新（`CacheCleanerView`）**：扫描与清理时统一扫描深度（`Library/Caches` 深 7 层、`tmp` 深 6 层），显式跳过包含 `.erosion_adlock` 的防重建锁死目录避免干扰去广告锁定，并在清理后按磁盘剩余实际体积保留残留项或移除已清空项、明确报告容器写授权失败原因；
    - **文件详情页 `InfoViewer` 只读/防重建状态直观提示与安全联动**：当目录/文件已处于 `0555` / `0444` 只读状态时，属性区新增 `.erosion_adlock` 防重建保护标识，并将「设为只读」按钮自动置灰显示「✓ 当前已是只读锁死 / 防重建锁死状态」（同理「恢复默认读写」与「应用权限」也会在无变更时置灰，且在详情页恢复可写时同步清理 `.erosion_adlock`）；
    - **去广告「定位」高亮自动居中滚动（`FileBrowserView` / `AdCacheBlockerView`）**：从「开屏广告缓存精准锁死」点击「定位」打开上级目录时，自动将目标广告目录/文件高亮显示并滚动居中止步定位，并优化锁死前内核属性探测授权顺序。
21. **去广告应用/路径通用白名单、淘宝开屏目录内置识别与 iPhone 15+ 电池循环原生提示（`v1.0.6`）**
    - **通用「应用 / 路径白名单」与手动管理面板（`AdWhitelistStore` / `AdWhitelistManagerSheet`，感谢 [@appleoner](https://github.com/appleoner) 在 #56 提出）**：在「开屏广告缓存精准锁死」新增顶部/概览卡白名单管理入口，支持按 `Bundle ID` / `AppGroup ID`（可从本机已装容器快速点选或手动输入）及具体目录/文件路径添加白名单（亦可在页面内按容器菜单 / 单条「加白」或「文件浏览」长按添加/移出）；白名单目标自动跳过顶部「一键全锁 / 全部锁死」，并在新加入白名单时自动恢复原可读写权限与清除 `.erosion_adlock`；首次初始化默认内置 `什么值得买` (`com.smzdm.client.ios`) 防闪退保护规则且支持随时手动移出；
    - **内置手机淘宝开屏启动图与配置路径识别（`AdCacheBlockerView`，感谢 [@guestwrt](https://github.com/guestwrt) 在 #56 实测反馈）**：新增 `com.taobao.taobao4iphone` 专属 `Documents/TBDocuments/bootImagebiz` 与 `Documents/TBDocuments/bootImageDoc` 扫描词条，支持一键防重建锁死（`0555`/`0444`）或随时恢复；
    - **iPhone 15 系列及以上电池循环与生产日期原生支持提示（`GestaltHelpers` / `GestaltView`，感谢 [@guestwrt](https://github.com/guestwrt) 在 #55 反馈）**：在 `MobileGestalt` 实验开关中识别原生已在系统「设置 → 电池 → 电池健康」显示电池循环次数与生产日期的 iPhone 15 全系列及更新机型与新款 M2/M4+ iPad，自动标注无需开启并锁定防误改（若先前曾开启则会提示建议关闭）。
22. **扩充主流应用内置开屏广告路径与 iOS Bundle ID 精准适配（`v1.0.7`）**
    - 感谢 [@oooasis](https://github.com/oooasis) 与 [@itmubai](https://github.com/itmubai) 在 [#58](https://github.com/Kianuni/Erosion-CN/issues/58) 实测分享，在 `AdCacheBlockerView` 内置词典新增 7 款常用 App 的精准开屏/广告缓存路径（均仅针对对应应用容器生效，不包含通用 WebView/网络框架缓存，随时支持一键恢复读写或加白）：
      - **淘宝 (`com.taobao.taobao4iphone`)**：补充 `Documents/TBDocuments/bootImagesDoc`（同时兼容 `bootImageDoc` 与 `bootImagesDoc`）；
      - **京东 (`com.360buy.jdmobile`)**：修正 iOS App Store 官方 Bundle ID 识别并新增 `Library/Caches/startADImage`；
      - **大众点评 (`com.dianping.dpscope`)**：新增 `Documents/splashes_new`；
      - **中国移动 (`cn.10086.app`)**：新增 `Library/DownloadCenter`；
      - **腾讯视频 (`com.tencent.live4iphone`)**：新增 `Library/Caches/QAD/PreloadImageAdOrderCache`、`QADWatchHistoryAdCache`、`maxViewAdCacheFolderName`、`Library/Caches/TAD/PushAdPendantCache` 与 `TADCache`；
      - **番茄小说 (`com.dragon.read`)**：新增 `Documents/TTAdSplashSimpleCache`；
      - **携程旅行 (`ctrip.com` / `ctrip.wireless`)**：新增 `Library/Caches/LoadingImages`。
    - 同步在 `CSStoreEngine` 与 `AppDataBackupView` 补全上述应用的官方 iOS Bundle ID 中英文友好名称映射。
23. **文件管理器全面升级：文件夹/多文件导入、多选批量操作、删除/解压确认与底层安全护栏（`v1.0.8`）**
    - **实现 [#75](https://github.com/Kianuni/Erosion-CN/issues/75) 全部 4 项文件管理体验建议（感谢 [@leopoldchou](https://github.com/leopoldchou)）**：
      1. **拆分「导入文件（多选）」与「导入文件夹（递归复制）」**：在文件浏览器右上角菜单提供独立的文件与文件夹导入入口，采用流式安全复制（避免大文件内存暴涨）与自动写入授权申请，同名冲突时弹窗选择 **保留两者（自动编号重命名）** 或 **覆盖替换**；
      2. **多选模式与批量操作栏**：右上角操作菜单新增 **「选择文件…」**，进入后支持顶部 **全选 / 取消全选** 与底部操作栏一键 **批量分享**、**批量打包 ZIP** 及 **批量删除（含二次确认与逐项失败汇总）**；
      3. **单文件 / 文件夹 / 批量删除二次确认弹窗**：点击删除时明确展示目标名称或数量与不可撤销警告，删除失败时直接弹窗呈现真实错误原因；
      4. **ZIP 解压缩确认与详细报错提示**：轻点 `.zip` 文件或长按选择「解压缩」均先弹窗确认，支持 **「解压到当前目录」** 与 **「解压到同名文件夹」** 双选项，后台异步解压并在失败时弹窗显示具体原因（不再仅靠振动提示或跳日志排查），同时为重命名、打包、创建副本与新建项目补全真实错误提示及原文件名预填。
    - **文件管理器底层安全与交互细节增强**：
      - **容器根目录与关键文件防呆保护**：拦截删除、重命名或覆盖应用/系统容器根目录、容器元数据文件、原厂安全备份金库、`.erosion_adlock` 占位锁与 `com.apple.MobileGestalt.plist`，并校验 ZIP 内符号链接越界；
      - **SQLite 数据库伴随文件（`-wal` / `-shm` / `-journal`）联动保护与占用检测**：通过无侵入 `fcntl(F_GETLK)` 与 10 秒活跃写入检测拦截正在被 App/小组件占用的数据库操作，支持删除/重命名/保留两者导入时自动保持伴随文件成组同步，并将 `errno 35 (EAGAIN)` / `EBUSY` / `EACCES` / `ENOSPC` 翻译为清晰中英双语提示；
      - **新增文件夹重命名、空目录 / 无搜索结果占位视图与可选异步文件夹体积显示**：支持在「浏览设置」开启 **「显示文件夹大小」**（后台 POSIX 异步计算并参与按大小排序），使用稳定路径标识避免刷新丢状态。
24. **修复中文系统拨号键盘美化失效、污染基线地区开关防回弹、旧机型 80% 充电上限防呆与规则/文案更新（`v1.0.9`）**
    - **修复中文系统语言下「拨号键盘美化」不生效（`KeypadManager`，感谢 [@netcookies](https://github.com/netcookies) 在 [#98](https://github.com/Kianuni/Erosion-CN/issues/98) 反馈）**：系统「电话」应用在中文等非英文语言下会读取 `other-*`（或带连字符的 `zh-Hans-*`）缓存文件，而旧版排除了 `other` 且仅按首个 `-` 切分单一前缀写入。现已改为完整提取 `TelephonyUI-10` 目录内全部已存在前缀，并同时写入检测到的全部前缀及 `other`、`en`（重置与主题导入同步兼容多语言前缀）；
    - **修复先用旧工具改机再安装本应用时「解除地区限制」开关卡绿无法关闭（`GestaltStore`，感谢 [@micalchan](https://github.com/micalchan) 在 [#93](https://github.com/Kianuni/Erosion-CN/issues/93) 反馈）**：引入非缓存硬件探针（`RegionalBehaviorChinaBrick`）与国行双卡主板型号识别，并在关闭该开关时杜绝将污染备份中的 `LL` / `LL/A` 原样回写；
    - **旧机型「启用 80% 充电上限」硬件防呆护栏（`GestaltView` / `GestaltStore`，感谢 [@paisu](https://github.com/paisu) 在 [#97](https://github.com/Kianuni/Erosion-CN/issues/97) 与 [@xiongqi798](https://github.com/xiongqi798) 在 [#67](https://github.com/Kianuni/Erosion-CN/issues/67) 反馈）**：对缺乏 iPhone 15+ 电源芯片寄存器的旧机型默认防呆锁定并标注说明（避免开启后导致「设置 → 电池健康」无限转圈；已开启设备保持解锁以便一键关闭恢复）；
    - **内置菜鸟开屏缓存规则、`AppleFlow v1.0.2` 分流域名同步与文案精简**：在 `AdCacheBlockerView` 新增菜鸟（`com.cainiao.cnwireless`）`CNLaunchSplashFileDiskCache` 开屏缓存目录（感谢 [@zoumingjie1703-oss](https://github.com/zoumingjie1703-oss) 在 [#96](https://github.com/Kianuni/Erosion-CN/issues/96) 分享）；在 `AppGroupHubView` 同步补齐 `DOMAIN,api-siri-prod.apple.com` 在线 Siri AI 分流与 `fake-ip-filter`；并精简多处冗长说明弹窗文案（[#95](https://github.com/Kianuni/Erosion-CN/issues/95)）。
25. **大幅优化文件管理器在万级大目录下的加载、滚动与多选流畅度（`v1.0.10`）**
    - **修复打开海量文件目录（如上万文件的缓存目录）时返回键无响应、滚动掉帧与开启多选卡死的问题（`FileBrowserView` / `FileItemHelpers` / `FileRow` / `FileHelpers`，感谢 [@leopoldchou](https://github.com/leopoldchou) 在 [#75](https://github.com/Kianuni/Erosion-CN/issues/75) 详细反馈）**：
      1. **单次 `lstat` 极速扫描与退出即刻取消**：采用可随时中断的底层 `opendir`/`readdir` + `lstat` 异步扫描，移除逐文件 `DateFormatter` 初始化与重复属性查询，并将排序、搜索过滤全部移出主线程，目录加载中途点击返回可即刻中断并秒退；
      2. **消除滚动期间的主线程磁盘读取**：移除单元格出现时对整个文件读取解析 Plist / UTF-8 文本的阻塞检查，改为仅在点击打开或长按菜单时按头部字节快速探测；
      3. **大目录按需增量挂载与 `O(1)` 多选计数**：预存稳定路径标识 `id` 与格式化体积字符串，对超大目录启用按需分批渐进渲染（下滑自动无缝加载后续批次，搜索与全选仍覆盖完整目录），并将多选模式切换、全选/取消全选与已选计数优化为 `O(1)` 复杂度，彻底消除万级文件目录下的视图卡顿。
26. **全面精简主界面与各模块分组脚注、移除技术术语堆砌（`v1.0.11`）**
    - **主界面与核心功能页视觉降噪（感谢 [@undef1ned-dev0](https://github.com/undef1ned-dev0) 在 [#107](https://github.com/Kianuni/Erosion-CN/issues/107) 的反馈建议）**：
      1. **移除长段底层原理脚注与内部键名副标题**：清理主页、功能修改、设置、MobileGestalt、锁屏配置、开屏去广告、容器缓存清理及扩展工具页中的冗长段落说明与底层符号术语，所有技术背景与注意事项统一收纳至各项右侧 `(i)` 说明弹窗或高级设置菜单中按需查看；
      2. **去除常驻测试标签与无异常状态占位行**：移除各功能条目与标题上的 `[测试特性]` / `[测试]` 前缀；默认收起正常状态下的动态偏移绿灯行与永久防呆锁定的高危实验开关（异常冲突或开启「显示被隐藏的修改项」时自动显现；动态偏移校准报告移至「Gestalt 设置 → 查看本机动态偏移详情」），完整保留全部硬件防呆护栏与中英双语支持。

---

## English

> Complete technical improvements and version history of **Erosion-CN** over upstream **[jailbreakdotparty/Erosion](https://github.com/jailbreakdotparty/Erosion)**:

1. **Fixed Persistent Reboot Reversion (Tweaks Reverting to Stock After Reboot)**
   - Upstream returned `false` by default for `mgWriteAtomically`, causing writes to go through temporary file replacement (`replaceItemAt`) that broke the system cache file's Inode and `_mobilegestalt` POSIX ownership; upstream also injected non-cached key `RegionInfo` (`zHeENZu+wbg7PUprwNwBWg`) on iOS 27, triggering full boot-time cache invalidation.
   - This fork enforces atomic in-place writes, strictly follows the iOS 27 stock cache schema, and maps matching hardware `RegulatoryModelNumber` automatically so edits survive cold reboots.
2. **Fixed Lossy Plist Serialization Causing Camera Black Screen**
   - Upstream `PlistManager` misclassified `CFBoolean` (`<true/>` / `<false/>`) and integral floats (camera zoom factors `1.0`, `2.0`, `5.0`) as `<integer>`, breaking camera preview after editing `MobileGestalt`.
   - Replaced with `CFBooleanGetTypeID()` and `CFNumberIsFloatType()` for exact CoreFoundation type fidelity and **100% lossless pass-through** of unmodified entries.
3. **Zero-Byte-Window In-Place Write Protocol (`pwrite` + Tail `ftruncate` + `F_FULLFSYNC`)**
   - Eliminates `ftruncate(fd, 0)` before writing; overwrites from offset `0` in-place, trims trailing bytes if shorter, and flushes APFS + NAND buffers via `fcntl(fd, F_FULLFSYNC)`.
4. **Pre-Apply Diff Preview + Post-Write Readback Verification & Auto-Rollback**
   - Previews every pending key/hex slot diff (`Before → After`) prior to commit, snapshots `PreApplyGestalt.plist`, reads back and validates binary plist integrity immediately after writing, and rolls back automatically on any mismatch.
5. **Runtime `libMobileGestalt.dylib` Slot Resolution (Zero Hardcoded Offsets)**
   - Scans the live in-memory `/usr/lib/libMobileGestalt.dylib` descriptor table on device to resolve `CacheUUID`, total slot count, and boolean `CacheData` offsets (`green-tea`, `not-green-tea`, `wapi`) dynamically.
   - Enforces strict pre-write gates (`CacheUUID` match, exact `slotCount * 9` byte length, `validity == 1`, zeroed 8-byte padding, zero unrelated byte diffs), locking writes whenever verification fails.
6. **Dual-Vault SHA-256 Factory Backup & One-Tap Factory Restore**
   - Mirrors the unmodified `OriginalGestalt.plist` + `SHA-256` digest across both app sandbox and the system-level vault (`isExcludedFromBackup = true`) so factory backups survive app reinstallation/resigning, alongside external `.plist` import/export and dirty-state detection.
   - **One-Tap Factory Restore** verifies `SHA-256`, `CacheVersion`, `CacheUUID`, `CacheData` length, and kernel `ProductType` while cleaning lock-screen text, asset tags, fake supervision plists, and keypad caches (with OTA Clean Cache Rebuild integration).
7. **Automatic Resigned App Group Detection & High-Risk Soft-Brick Removal**
   - Dynamically discovers resigned `group.*` entitlements via `SecTaskCopyValueForEntitlement` and pure-Swift Mach-O `LC_CODE_SIGNATURE` parsing, and removes/blocks bootloop-prone legacy toggles (regex-sliced iPadOS mode on iPhone, retail fake supervision, non-cached keys).
8. **Hardware Model Tables, iOS 27 AI Guardrails & Browser Fixes**
   - Completed regulatory model tables across iPhone 15 / 16 / 17 / Air / 18 / Duo and M-series iPads; fixed upstream `80%` Charge Limit vs Boot Chime hardware checks and hardcoded `true` custom writes; bundled Clean Up & Handwriting synthesis under Apple Intelligence while guarding `Personal Translator` / `Audio Intelligence` slot conflicts; added Liquid Glass low-power rendering and dynamic `stat()` max-Inode scanning.
9. **App & Game Save Manager + Container Cache Cleaner (`v0.6.0`)**
   - **`AppDataBackupView`**: Scans third-party containers to archive `Documents` and `Library/Preferences` into `.zip` backups, exports/imports via Share Sheet, restores to matching reinstalled Bundle IDs (new container UUIDs), and jumps straight into lossless Plist/text editing.
   - **`CacheCleanerView`**: Reclaims bloated iOS "System Data" by scanning `Library/Caches` and `tmp` across containers for safe single or batch purging while strictly protecting `Documents`, chat databases, and login states.
10. **Live `MGCopyAnswer` Inspector, Apple Intelligence 4-Factor Checkup, Camera/Health Slots & Security Audit (`v0.7.2`)**
    - **`MGInspectorView`**: Read-only 3-way comparison (`MGCopyAnswer` live kernel state vs `OriginalGestalt.plist` vs staged edits) across all `720+` binary `CacheData` slots.
    - **`AppleIntelligenceCheckupCard`**: 1-tap verification and auto-fix for `LL/LL/A` region, matching US regulatory model `Axxxx`, on-device AI eligibility, and live readback (locking conflicting `InternalInstall` toggles on native AI devices).
    - **Binary `CacheData` Hardware Slots**: Added Audio Mix, Spatial Audio Recording, FaceTime Spatial Audio, Responsive Shutter, and Health Hypertension Notifications with native hardware downgrade locks.
    - **24-File Sandbox & File-Handling Hardening**: Fixed `@Binding` mutation bug in `PlistManager`, added read-only `requireWrite: false` tokens, Zip Slip validation, symlink typing, and xattr verification.
11. **Dual-Write Slot Promotion, 14 Hardware Experiments & 6 Cross-Container Modules (`v0.8.0`)**
    - Promoted 14 existing features (Dynamic Island, AOD, Charge Limit, Boot Chime, Crash Detection, PWM, Camera Control, Action Button, Tap to Wake, Stage Manager, etc.) to dual `CacheData + CacheExtra` writes.
    - Added 14 experimental `CacheData` hardware toggles (JP/KR 3-slot Shutter Silence, Dual-Mic Studio Audio, Photographic Styles/Tone Mapping, P3 Stereo Video, Camera Control Capacitance, Battery Cycle/Manufacture Info, Outdoor AOD Brightness, CarPlay Ultra, 120Hz Touch Delivery, AirPods Hearing Health/Aid, Sleep Apnea, Blood Oxygen, Extreme Sports/Daylight, Siri Hub guardrails).
    - Added 6 read-only/cross-container modules: **`CSStore2`** `<50ms` app mapping (`CSStoreEngine`), APFS snapshot **Battery & Thermal Telemetry** (`PowerTelemetryView`), **Jetsam & Crash Log Diagnostics** (`CrashDiagnosticsView`), **Lock-Screen Asset Tag & Fake Supervision Scanner** (`ConfigView`), **AppGroup Routing Export** (`AppGroupHubView`), and **Voice Memos Lossless Extractor + On-Device AI Probe** (`VoiceMemosAIView`).
12. **Region Mode Split (`LL+LL/A` vs `LL` Only), Dirty Baseline Stripping, `iOS 26.3.x` CSStore2 & Surge/Stash Sync (`v0.8.1 – v0.8.6`)**
    - Split region unlock into **Full US (`LL + LL/A`)** vs **`RegionCode LL` Only (preserves `CH/A` & Dual Physical SIM compatibility)**; added clean stripping of leftover `InternalInstall` / `InternalBuild` keys, decoupled FaceTime Spatial Audio vs 4-mic Spatial Recording, fixed high-Inode (>200M) `pathleak` hangs + added TLV `CSStore2` fallback for `iOS 26.3.x`, and supported both Surge `.sgmodule` and Stash `.stoverride` exports.
13. **Single-IPA Full EN/ZH Localization & `Personal Translator (#266)` Auto-Heal (`v0.9.0 – v0.9.1`)**
    - Built complete English + Simplified Chinese localization into one IPA with instant switching in **Settings → App Language** (`Follow System` / `简体中文` / `English`).
    - Fixed `v0.9.1` `#266 = true` / `#178 = false` factory baseline preservation and bidirectional auto-heal on native AI iPhones (iPhone 15 Pro – 18 Pro Max) preventing instant 0-second Clean Up & Camera Siri errors.
14. **Settings Ecosystem Links & `AppleFlow v1.0.1` Routing Sync (`v0.9.2`)**
    - Unified in-app Credits and added a **More Open-Source Projects (Kianuni)** section linking `AppleFlow`, `WQGuard`, `Camlo`, and `Enkard`.
    - Synced built-in routing exports with `AppleFlow v1.0.1` (added `*.issuer.apple.com` and `ropes.apple.com` to prevent PCC `Code=32033`; narrowed broad Google suffixes to targeted production endpoints).
15. **All-in-One File Manager Upgrade, APFS Zero-Space Swap Vault, Fast Cache Cleaner & `iOS 27.3` / `LiveContainer` Guards (`v1.0.0`)**
    - **APFS `clonefile()` Zero-Space App Swap Vault (`APFSStagingVault` / `APFSStagingSheet`)**: Inspired by `yangokok886 / WCMigrate` (GPLv3), delivers CoW staging + 5-layer foolproofing:
      1. `embedded.mobileprovision` signing expiry gate (< 24h/expired high-priority warning before uninstalling);
      2. Active 10-second SQLite WAL lock scan across `Documents` and `Library` (`*-wal` / `*.sqlite-wal` / `*.db-wal`);
      3. Copy-never-move `Darwin.clonefile()` staging for `Documents`, `Library/Application Support`, and `Library/Preferences` + WeChat 32-hex MD5 account folder count detection;
      4. `manifest.json` file-count & byte-size integrity verification;
      5. Atomic `.erosion_pre_restore_bak` swap with auto-rollback, cross-Bundle-ID `.plist` adaptation, Vault retention until verified, `isIdleTimerDisabled = true` while running, and persistent Home uninstall-warning banner.
    - **Wi-Fi HTTP File Sharing (`WiFiShareServer` / `WiFiShareSheet`)**: `NWListener` LAN HTTP server (port `8080` with ephemeral fallback, `en0` IPv4 detection) featuring random 6-digit PIN Basic Auth (`erosion`), dark-mode Web UI, 64 KB chunked downloads, folder `.zip` downloads (2 GB cap), `PUT /api/upload` 64 KB chunked `.part` streaming uploads, collision auto-renaming (`name 2.ext`, never overwrites/deletes), and auto-stop on dismiss or background.
    - **Deep Subfolder Search, Top 100 Largest Files, Recent & Go to Path (`FolderAnalysisSheet` / `FMNavigationStore`)**: Cancellable async recursive search (500-match cap), fast `fstatat` Top 100 regular-file analyzer, 15-entry `Recent` folder history with Clear, and `/var/` / `/private/var/` clipboard-aware `Go to Path…`.
    - **POSIX File/Folder Permission Editor (`InfoViewer`)**: Safe scoped `chmod` UI for user app data and App Group subpaths (strictly blocks container roots, `SystemGroup`, `Bundle`, `Daemon`, `System`, symlinks, and non-`mobile` owners) with one-tap **Read-Only (`0555`/`0444`)**, **Restore Read-Write (`0755`/`0644`)**, custom `u/g/o` toggles, and `lstat` verification.
    - **Fast Cache Cleaner & Selection Menu (`CacheCleanerView`)**: Switched to `.userInitiated` QoS, added per-scan `deniedContainers` skip cache, fast POSIX `opendir`/`readdir`/`fstatat` sizing, live scan progress + **Stop** button, and **Select (`Select All` / `Invert Selection` / `Select None`)** menu (clearing hidden search-filtered rows as well).
    - **`iOS 27.3 beta 2+` Patched Sentinel, `27.3 beta 1` Notice & Read-Only `LiveContainer` Diagnostics (`DeviceInfoHelpers` / `WorseQuerySwift` / `ContentView` / `ErosionApp` / `GestaltView`)**:
      - Distinguishes `27.3 beta 1` (`24C503*`) from `worse_query`-patched `27.3 beta 2+` (`24C504*+` / `26.7.3+`), surfaces clear EN/ZH Home & error diagnostics without force-quitting, and shows a read-only `eligibilityd` CH/A notice on `27.3 beta 1`;
      - Detects read-only `LiveContainer` execution (`LC_HOME_PATH` env var) and displays clear EN/ZH guidance in startup logs, Home alert card, and container authorization failures advising users to check host App Group settings in LiveContainer or install standalone.
    - **Additional Open-Source Credits**: Added GPLv3 acknowledgments for **[kolbicz / WQFiles](https://github.com/kolbicz/WQFiles)** and **[yangokok886 / WCMigrate](https://github.com/yangokok886/WCMigrate)**.
16. **In-App APFS Swap Guide, Card Layout Polish & Updated `USAGE_GUIDE.md` (`v1.0.1`)**
    - **Built-in Bilingual Usage Guide (`APFSVaultGuideSheet`)**: Added `? Guide` / `使用说明` entry points in the Save Manager toolbar, APFS Swap Vault overview card, and `APFSStagingSheet` toolbar covering when to pick APFS Stage vs `.zip` Save Backup, the 6-step same-app re-sign/reinstall workflow, official-to-clone cross-Bundle-ID migration (`com.tencent.xin` → `com.tencent.wx`), and 3 critical safety rules.
    - **Fixed 3-Line Button Text Wrapping (`AppDataBackupView`)**: Refined container card link labels to single-line bilingual buttons (`Documents`, `Preferences`, `Full Container`) with `.lineLimit(1)` and `.minimumScaleFactor(0.85)`.
    - **Expanded [`USAGE_GUIDE.md`](./USAGE_GUIDE.md)**: Added the `iOS 27.3 beta 2` patched alert and complete walkthroughs for all `v1.0.0 – v1.0.1` file management, Wi-Fi sharing, POSIX `chmod`, Cache Cleaner, and APFS Swap Vault features.
17. **Per-App Splash Ad Cache Blocker (`chmod`) & Wi-Fi Sharing Auth / Browser UX Polish (`v1.0.2`)**
    - **Splash Ad Cache Blocker (`AdCacheBlockerView` / `AdFolderLocateBrowserView`)**: Added dedicated entry points in both `Tweaks → App Saves & Cleanup` and `File Browser → Quick Access` (`Splash Ad Cache Blocker`). Combines curated per-app splash ad paths with a shallow POSIX ad-SDK scan across `Documents`, `Library/Caches`, `Library/Application Support`, and `tmp` (`KSAdSDK`, `BUAdSDK`/`Pangle`, `GDTMobSDK`/`TADCache`, `BaiduMobAd`, `SplashAd`, `LaunchAd`, etc.) while strictly excluding `SplashBoard`, WebKit, Cookies, `Downloads`, container roots, and symlinks — offering one-tap **Locate** in File Browser, wipe + **`0555` Read-Only Lock**, **`0755` Restore**, per-app/global batch controls, and a manual inspection toggle for unmatched apps;
    - **Wi-Fi File Sharing Auth Flexibility, Browser Guide & Compact Buttons (`WiFiShareServer` / `WiFiShareSheet`)**:
      - Updated `WiFiShareEngine.isAuthorized` to accept case-insensitive `'erosion'` or a blank username when the 6-digit random PIN matches in constant time, eliminating browser password-prompt loops;
      - Replaced stretched Copy / Copy PIN row buttons with compact `.small` pill buttons (plus a Copy Username button) and added a bilingual **Browser & Connection Tips** section recommending **Safari** first, detailing macOS **Privacy & Security → Local Network** steps for Chrome/Edge/Arc, `http://` usage, and foreground keep-awake behavior.
18. **Splash Ad Blocker Anti-Recreate Hardening, AppGroup & Config File Scan, Custom Watch List & Boundary Guide (`v1.0.3`)**
    - **Anti-Recreate Sentinel Lock (`0555` + `0444` `.erosion_adlock`)**: Locking an ad folder now wipes cached assets, places a 0-byte `0444` sentinel file (`.erosion_adlock`) inside, and sets `0555` on the directory so SDKs cannot wipe and recreate an empty `0555` folder under a writable parent; unlocking cleanly removes the sentinel, and legacy weak `0555` folders show a one-tap **Harden** action;
    - **`Shared/AppGroup` Scanning & Single-File Config Wipe (`0444`) + Inline Preview**: Extends scanning to `/var/mobile/Containers/Shared/AppGroup` (excluding system/proxy tool groups) and recognizes standalone splash ad config files (`splash_ad.json`, `splash_ad.plist`, `launch_ad.*`, etc.) with inline `PlistViewer` / `TextViewer` **Preview** and safe in-place minimal empty overwrite + `0444` locking;
    - **Custom Watch List (`AdCustomWatchStore`)**: Add custom folders/files via the top-right **`+`** button or by long-pressing any eligible item in File Browser → **Add to Ad Blocker** (enforcing strict safety checks against system paths, container roots, `Downloads`, symlinks, and core app preference plists);
    - **In-App Boundary & Network Pairing Card**: Clearly explains that local locking stops disk caching while live ad requests still fire, recommending pairing with proxy ad-blocking rules (Surge / Quantumult X / Loon / Stash / Shadowrocket, etc.) for complete ad blocking.
19. **Non-Blocking Lock-Screen Tweaks Cold Start + Camlo Guide & Ad Blocker Overflow Fix (`v1.0.4`)**
    - **Fixed Blank UI Freeze in Custom Lock Screen Wallpapers on iPad / Fresh Installs (`PosterBoardView`, special thanks to [@iiichika](https://github.com/iiichika) for the root-cause analysis in #51)**: Removed the full-view `isReady` gate so the `.tendies` library and import buttons load instantaneously; `com.apple.PosterBoard` container discovery now runs non-blockingly in the background with an inline status/retry banner and an actionable `Retry Lookup` alert on **Apply**;
    - **Added Built-In `Camlo · 开幕` Dynamic Lock-Screen Companion Card (`PosterBoardView`)**: Introduces our companion on-device dynamic wallpaper studio (~9 MB, swipe-reveal, Live Photo/video & 3D depth lock screens, 385+ free cloud/museum wallpapers, `.tendies` export) with direct GitHub link and one-tap SideStore / AltStore / Feather repo source copy & subscribe menu;
    - **Fixed Horizontal Card Clipping in Splash Ad Blocker Overview & Rows (`AdCacheBlockerView`, thanks to [@wvcq6xxvkj-star](https://github.com/wvcq6xxvkj-star) for reporting #52)**: Removed intrinsic `.fixedSize()` button constraints inside inset-grouped cards, moved `Lock All Pending` to a full-width prominent row button, and added `ViewThatFits` responsive wrapping for per-item action bars across Display Zoom and Larger Text sizes.
20. **Fixed Container Cache Cleaner Batch Button, `InfoViewer` Read-Only State & Ad Locate Highlighting (`v1.0.5`)**
    - **Fixed Unresponsive "Clean Selected" in Container Cache Cleaner (`CacheCleanerView`, thanks to [@KindLin99](https://github.com/KindLin99) for reporting #53)**: SwiftUI `List` cells containing multiple unstyled `.automatic` buttons fire earlier buttons first on tap, causing **Clean Selected** to trigger **Rescan** first and wipe the selection before checking `selectedCount > 0`. Styled **Rescan** as `.borderless`, promoted **Clean Selected** to a full-width `.borderedProminent` button snapshotting targets before prompting, and replaced inline row `NavigationLink` with `.navigationDestination(item:)` to prevent hit-box hijacking;
    - **Ad-Sentinel Protection & Post-Clean Re-Sizing (`CacheCleanerView`)**: Unified scan/clean traversal depths (`Library/Caches` depth `7`, `tmp` depth `6`), skipped `.erosion_adlock` anti-recreate ad folders during cleaning, requested explicit `requireWrite: true` grants, and refreshed remaining bytes cleanly after purge;
    - **Explicit Read-Only & Sentinel State in `InfoViewer`**: Displays an `Anti-Recreate Lock` row when `.erosion_adlock` is present, disables redundant **Set Read-Only** / **Restore Read-Write** / **Apply** buttons when permissions already match (showing `Already Read-Only` / `Read-Only & Sentinel Active`), and removes `.erosion_adlock` cleanly when restoring owner write bits;
    - **Auto-Scroll & Highlight on Ad Locator (`FileBrowserView` / `AdCacheBlockerView`)**: Tapping **Locate** (`定位`) in Splash Ad Blocker highlights the target item in its parent folder and scrolls to center it automatically, with read-only locator grants and container authorization ordered before `lstat` checks.
21. **General Splash Ad Blocker Whitelist, Built-In Taobao `bootImage*` Detection & iPhone 15+ Native Battery Cycle Hint (`v1.0.6`)**
    - **General App/AppGroup & Exact-Path Whitelist (`AdWhitelistStore` / `AdWhitelistManagerSheet`, thanks to [@appleoner](https://github.com/appleoner) for suggesting #56)**: Added a dedicated **Whitelist** manager inside Splash Ad Blocker supporting manual `Bundle ID` / `AppGroup ID` input, quick-picking from installed third-party containers, manual container subpath input, per-app/per-row quick toggle buttons, and File Browser context-menu actions (`Add/Remove Ad Whitelist`). Whitelisted targets are skipped by global **Lock All** and automatically restored to writable permissions (clearing `.erosion_adlock`) when added; includes a removable first-run crash-guard entry for `com.smzdm.client.ios` (`SMZDM`);
    - **Built-In Taobao Splash Boot Paths (`AdCacheBlockerView`, thanks to [@guestwrt](https://github.com/guestwrt) in #56)**: Added `Documents/TBDocuments/bootImagebiz` and `Documents/TBDocuments/bootImageDoc` for `com.taobao.taobao4iphone` (`Taobao`) for one-tap `0555`/`0444` anti-recreate locking and restoration;
    - **Native Battery Cycle & Manufacture Date Guard on iPhone 15+ & Modern iPads (`GestaltHelpers` / `GestaltView`, thanks to [@guestwrt](https://github.com/guestwrt) in #55)**: Detects models that natively show Battery Cycle Count and Manufacture Date in iOS/iPadOS 17.4+ Settings (iPhone 15 series+ and M2/M4+ iPads), locking the legacy-hardware toggle when disabled or advising to turn it off if previously enabled.
22. **Expanded Built-In Splash Ad Blocker Paths & Official iOS Bundle ID Mappings (`v1.0.7`)**
    - **Curated Per-App Splash & Ad Paths (`AdCacheBlockerView`, thanks to [@oooasis](https://github.com/oooasis) and [@itmubai](https://github.com/itmubai) for testing and sharing in [#58](https://github.com/Kianuni/Erosion-CN/issues/58))**: Added verified splash/ad paths strictly scoped to 7 popular app containers (excluding generic WebView/networking caches, with full restore and whitelist support):
      - **Taobao (`com.taobao.taobao4iphone`)**: Added `Documents/TBDocuments/bootImagesDoc` alongside `bootImageDoc` and `bootImagebiz`;
      - **JD (`com.360buy.jdmobile`)**: Corrected the official iOS App Store Bundle ID mapping and added `Library/Caches/startADImage`;
      - **Dianping (`com.dianping.dpscope`)**: Added `Documents/splashes_new`;
      - **China Mobile (`cn.10086.app`)**: Added `Library/DownloadCenter`;
      - **Tencent Video (`com.tencent.live4iphone`)**: Added `Library/Caches/QAD/PreloadImageAdOrderCache`, `QADWatchHistoryAdCache`, `maxViewAdCacheFolderName`, `Library/Caches/TAD/PushAdPendantCache`, and `TADCache`;
      - **Fanqie Novel (`com.dragon.read`)**: Added `Documents/TTAdSplashSimpleCache`;
      - **Trip.com / Ctrip (`ctrip.com` / `ctrip.wireless`)**: Added `Library/Caches/LoadingImages`.
    - **Localized Bundle ID Display Names (`CSStoreEngine` & `AppDataBackupView`)**: Added English and Simplified Chinese display-name mappings for the corrected/new official iOS Bundle IDs above.
23. **Major File Manager Upgrade: Folder/Multi-File Import, Multi-Select Batch Actions, Delete/Unzip Confirmations & Safety Guardrails (`v1.0.8`)**
    - **Implemented all 4 File Manager feature requests from [#75](https://github.com/Kianuni/Erosion-CN/issues/75) (thanks to [@leopoldchou](https://github.com/leopoldchou))**:
      1. **Dedicated "Import Files" (Multi-Select) & "Import Folder" (Recursive Copy)**: Split into separate pickers in the top-right menu with automatic container write-access grants, streaming copy without memory spikes, and a collision dialog (**Keep Both** auto-renaming vs **Replace**);
      2. **Multi-Select Mode & Batch Action Bar**: Added **Select Items…** in the toolbar menu with **Select All / Deselect All** and a bottom glass action bar for **Batch Share**, **Batch Zip**, and **Batch Delete** (with destructive confirmation and per-item failure summaries);
      3. **Destructive Delete Confirmations**: Added confirmation dialogs displaying exact item names/counts before deleting any file, folder, or batch selection, surfacing real error reasons on failure;
      4. **Unzip Confirmation & Actionable Error Alerts**: Tapping or long-pressing a `.zip` file now prompts with **Extract to Current Folder** or **Extract to Subfolder** (preventing name collisions), extracts asynchronously off the main thread, and shows exact failure reasons in an alert (alongside real error alerts and pre-filled filenames for Rename, Zip, Duplicate, and Create).
    - **File Manager Safety & UX Hardening**:
      - **Container Root & Critical Path Guard**: Blocks deleting, renaming, or overwriting app/system container roots, container metadata plists, factory backup vault files, `.erosion_adlock` sentinels, and `com.apple.MobileGestalt.plist`, plus validates archive symlinks against directory escape;
      - **SQLite Companion Set (`-wal` / `-shm` / `-journal`) Protection & Active-Lock Detection**: Uses non-invasive `fcntl(F_GETLK)` and 10-second WAL write checks to block modifying in-use databases, keeps companions synchronized on delete/rename/Keep-Both imports, and translates POSIX `EAGAIN (35)` / `EBUSY` / `EACCES` / `ENOSPC` errors into clear bilingual guidance;
      - **Folder Rename, Empty/No-Results Placeholders & Optional Async Folder Sizes**: Added guarded folder renaming, `ContentUnavailableView` empty/search states, stable path-based item IDs, and an optional **Show Folder Sizes** toggle in Browser Settings (computed asynchronously via POSIX `fstatat` and integrated with Size sorting).
24. **Fixed Dialer Keypad Theme in Chinese Locale, Polluted-Baseline Region Toggle Bounce, Legacy 80% Charge Limit Guard & Rules/Copy Polish (`v1.0.9`)**
    - **Fixed Dialer Keypad Theme Not Applying in Chinese System Language (`KeypadManager`, thanks to [@netcookies](https://github.com/netcookies) in [#98](https://github.com/Kianuni/Erosion-CN/issues/98))**: Replaced `split(separator: "-").first` (which skipped `"other"` and truncated hyphenated tags like `zh-Hans`) with exact `TelephonyUI-10` prefix parsing, writing/resetting across all detected prefixes on disk plus `"other"` and `"en"`;
    - **Fixed "Lift Regional Restrictions" Toggle Bouncing Back to Green on Pre-Modified Devices (`GestaltStore`, thanks to [@micalchan](https://github.com/micalchan) in [#93](https://github.com/Kianuni/Erosion-CN/issues/93))**: Added live uncached `SysCfg` hardware detection (`RegionalBehaviorChinaBrick`) and dual-SIM board checks, and prevented polluted `"LL"` / `"LL/A"` backup entries from being written back when turning the toggle off;
    - **Legacy PMU Guardrail for 80% Charge Limit (`GestaltView` / `GestaltStore`, thanks to [@paisu](https://github.com/paisu) in [#97](https://github.com/Kianuni/Erosion-CN/issues/97) and [@xiongqi798](https://github.com/xiongqi798) in [#67](https://github.com/Kianuni/Erosion-CN/issues/67))**: Auto-locks `80%` Charge Limit on pre-iPhone-15 PMUs where missing hardware registers cause `Settings → Battery → Battery Health` to spin infinitely (while keeping the toggle unlocked if already enabled so users can turn it off in one tap);
    - **Added Cainiao Splash Ad Path, Synced `AppleFlow v1.0.2` Siri AI Domain & Streamlined In-App Copy**: Added `CNLaunchSplashFileDiskCache` for `com.cainiao.cnwireless` ([#96](https://github.com/Kianuni/Erosion-CN/issues/96)), synced `DOMAIN,api-siri-prod.apple.com` in Surge/Stash routing exports, and streamlined verbose alert/info copy across the app ([#95](https://github.com/Kianuni/Erosion-CN/issues/95)).
25. **Major File Manager Performance Optimization for Large (10,000+ File) Directories (`v1.0.10`)**
    - **Eliminated Main-Thread Freezes on Loading, Scrolling, and Multi-Select in Massive Directories (`FileBrowserView` / `FileItemHelpers` / `FileRow` / `FileHelpers`, thanks to [@leopoldchou](https://github.com/leopoldchou) for reporting in [#75](https://github.com/Kianuni/Erosion-CN/issues/75))**:
      1. **Cancellable Single-Pass POSIX `opendir`/`lstat` & Background Sort/Filter**: Replaced per-item `DateFormatter` allocations and main-thread sorting with cancellable `opendir`/`readdir` + `lstat` enumeration and off-main-thread sorting/filtering so Back navigation responds instantaneously even mid-scan;
      2. **Zero File-Body Disk I/O During Scrolling**: Removed synchronous full-file Plist/UTF-8 reads from `FileRow.onAppear`, replacing them with on-demand `128 B` / `4 KB` header prefix checks on tap or context-menu open;
      3. **Progressive Infinite-Scroll Mounting & `O(1)` Multi-Select**: Stored precomputed canonical item `id` and formatted byte strings, mounted large directories in progressive `400`-item pages (while keeping search and Select All scoped to the full directory), and reduced multi-select toggling and selection counts to `O(1)`.
26. **Streamlined Main UI Footers & Removed Technical Jargon Clutter (`v1.0.11`)**
    - **Decluttered Primary Views & Feature Lists (thanks to [@undef1ned-dev0](https://github.com/undef1ned-dev0) for the feedback in [#107](https://github.com/Kianuni/Erosion-CN/issues/107))**:
      1. **Trimmed Verbose Section Footers & Internal Key Subtitles**: Removed multi-line technical essays and internal symbol/flag names across Home, Tweaks, Settings, MobileGestalt, Lock-Screen Config, Splash Ad Blocker, Cache Cleaner, and Diagnostics views, keeping detailed notes accessible on demand via each item's `(i)` info popup;
      2. **Removed `[Beta]` Prefix Clutter & Redundant Healthy-State Rows**: Stripped repetitive `[Beta]` / `[测试特性]` row prefixes, hid healthy dynamic-offset status rows and permanently guarded high-risk experimental rows from the main list by default (auto-surfacing only on conflicts or when *Show Hidden Tweaks* is enabled, with full offset diagnostics moved to *Gestalt Settings → View Dynamic Cache Offsets*), while preserving 100% of safety guardrails and bilingual EN/ZH support.
