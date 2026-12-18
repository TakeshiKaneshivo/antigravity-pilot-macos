# Antigravity Pilot for macOS

<p align="center">
  <img src="icon.png" width="160" alt="Antigravity Pilot icon">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13.0%2B-007AFF?style=flat-square" alt="macOS 13.0+">
  <img src="https://img.shields.io/badge/Arch-Universal%20(arm64%20%2B%20x86__64)-34C759?style=flat-square" alt="Universal arm64 + x86_64">
  <img src="https://img.shields.io/badge/Design-Zero--Intrusion-5856D6?style=flat-square" alt="Zero-Intrusion">
  <img src="https://img.shields.io/badge/License-MIT-gray?style=flat-square" alt="MIT License">
  <img src="https://img.shields.io/badge/Desktop%20App-Active%20(AG%20%2B%20Gemini)-brightgreen?style=flat-square" alt="Desktop App Active (Antigravity + Gemini)">
  <img src="https://img.shields.io/badge/Dashboard%20Plugin-Available-brightgreen?style=flat-square" alt="Dashboard Plugin Available">
</p>

<p align="center">
  <strong>简体中文</strong> | <a href="README.zh-Hant.md">繁體中文</a> | <a href="README.en.md">English</a> | <a href="README.ru.md">Русский</a>
</p>

专为 macOS 打造的 **Antigravity & Gemini 零侵入原生伴侣**。无需开启 Clash TUN 模式，也不改动原版 `/Applications/Antigravity.app` 与 `/Applications/Gemini.app`，免 Root 让代理流量稳定走本机代理，并提供纯原生多账号切换与守护、实时监控、配额池、用量账单与官方应用内看板。

> [!NOTE]
> **项目已恢复活跃维护（Unarchived）**：虽然 **Antigravity `≥ 2.39.0`** 已原生支持不开 TUN 走系统代理，但 **Google Gemini macOS 桌面端（`/Applications/Gemini.app`）** 目前仍依赖 TUN 模式，因此本项目重新恢复更新并新增 **Gemini 零侵入免 Root 代理支持**：
>
> - **Gemini 免 TUN 代理**：主界面顶部一键切换 `Antigravity` / `Gemini`，使用与 Antigravity 一致的隔离副本架构，免 Root 通过 macOS `Network.framework` 进程级 SOCKS5 代理 + `HTTPS_PROXY` + POSIX hook 接管流量，完全不修改原版应用、不重置 TCC / Keychain。
> - **Antigravity `≥ 2.39.0` 与伴侣功能**：检测到原版 Antigravity `≥ 2.39.0` 时界面会自动提示已原生支持系统代理；同时仍可继续使用桌面端独有的**四宿主多账号切换与配额守护**、**常驻菜单栏实时指标与开机自启**、**运行中自动防系统休眠（允许屏幕息屏）**与**原生 macOS 系统通知**。
> - **仅需监控与账单看板**：也可直接安装独立分发的 **[`plugin` 分支](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/tree/plugin)** 应用内看板插件（实时上下文监控、共享配额池与 1 年用量/账单看板），无需安装桌面端。

---

## 界面预览

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="docs/screenshots/proxy-overview.png" width="100%" alt="Antigravity Pilot - 代理概览">
      <br><sub>代理概览（三阶健康链路 & 热更新）</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/screenshots/live-monitor.png" width="100%" alt="Antigravity Pilot - 实时监控">
      <br><sub>实时监控（上下文占用 & 共享配额池）</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/screenshots/usage-billing.png" width="100%" alt="Antigravity Pilot - 用量与账单">
      <br><sub>用量与账单（20 周热力图 & 费用估算）</sub>
    </td>
  </tr>
</table>

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/in-app-monitor.png" width="100%" alt="Antigravity 应用内 MCP 实时监控">
      <br><sub>应用内 MCP 看板 · 实时监控（代理诊断 & 上下文 / 配额池）</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/in-app-plugin.png" width="100%" alt="Antigravity 应用内 MCP 用量与账单">
      <br><sub>应用内 MCP 看板 · 用量与账单（1 年热力图 & 模型占比）</sub>
    </td>
  </tr>
</table>

---

## 零侵入设计

| 维度 | Antigravity Pilot for macOS |
| :--- | :--- |
| **原版应用** | `/Applications/Antigravity.app` 与 `/Applications/Gemini.app` **默认只读不注入**，不触碰 TCC 权限与 Keychain；仅当你主动点击「一键更新原版并重建」且新包通过 SHA-512 与 Google 官方签名校验后才原子替换 Antigravity 原包 |
| **网络代理** | **免 TUN、免 Root 精准分流**：仅代理目标应用及其子进程，局域网 CIDR 直连绕过；Gemini 通过 `Network.framework` 进程级 SOCKS5 + `HTTPS_PROXY` + POSIX hook 接管，无需系统级 Root Daemon |
| **监控采集** | **零 JS 注入、零 CDP**：纯原生 SwiftUI 读取本地守护进程只读 RPC 与日志归档 |
| **应用内看板** | **官方 MCP Apps (SEP-1865)**：安装至用户插件目录，原版与代理版通用 |
| **卸载还原** | 所有数据均在 `~/Library/Application Support/Antigravity Pilot/` 与 `~/.gemini/config/plugins/antigravity-pilot/`，删除即彻底还原 |

---

## 主要功能

- **四宿主多账号切换与自动轮换守护（v0.4.0 新增）**：新增独立「账号管理」页，统一管理 **Desktop / IDE / CLI / ACP** 四宿主凭据，支持 `5h` / `7d` 双窗口 Gemini & Claude 共享配额池一览、设备指纹隔离与一键同步至全部宿主；支持浏览器 OAuth（含复制登录链接至无痕/自定义浏览器）、Refresh Token、本机四宿主扫描及宽松 JSON 粘贴/文件导入导出；通过脱敏模板缓存与开放 ACL 写入彻底消除 macOS 钥匙串重复密码弹窗；内置可选额度耗尽自动轮换（默认关闭）与定时静默配额轮询（默认开启，5/15/30/60 分钟可选）及一键隐私遮挡。
- **Antigravity + Gemini 双目标免 TUN 代理与 0.1 秒热更新**：顶部胶囊一键切换 `Antigravity` / `Gemini`，自动检测 Antigravity `≥ 2.39.0` 原生代理支持并提示；默认「跟随 macOS 系统代理（`SCDynamicStore`）」，也支持手动多配置方案（Profiles）、7 组常用预设、RFC 1929 SOCKS5 账密认证（Keychain 存储）、Shell 代理冲突检测、内联复制 `agy` CLI 代理命令与 `NO_PROXY` 局域网绕过，改端口免重建秒开。
- **三阶健康检测与冲突防护**：实时验证「TCP 端口 → SOCKS5 握手（含 RFC 1929 认证）→ 外网 `generate_204`」链路与 ENV 端口，先校验代理再提示并一键优雅退出运行中实例。
- **纯原生实时监控与隐私遮挡**：默认展开上下文构成并追踪 `>200K` 阶梯线、累计压缩次数、多模型轨迹、步骤筛选（异常/低缓存/`>200K`）、TTFT、生成速度及 `5h` / `7d` 双窗口共享配额池；支持全局一键隐私遮挡。
- **用量热力图与深度遥测**：20 周热力图、14 日趋势与 24 小时活跃节律切换、Agent 工具调用矩阵（`tool_calls`）、项目工作区下钻及 Desktop + `agy` CLI + Gemini CLI 三源筛选与归因，支持缓存实省、`>200K` 阶梯溢价分析与按费用 (`$`) / Token / 工具排行（同步至应用内看板及 4 套莫兰迪配色）。
- **长任务护航与智能通知**：高级设置提供 6 项独立开关：运行中自动防休眠（IOKit 断言，允许屏幕息屏）、任务完成/异常（内置 Subagent / Swarm 子任务完成三层防误报拦截）、等待审批/回复、配额重置恢复及低配额预警（`≤20%`）默认开启，高上下文预警（`≥80%` / 跨过 `200K`）默认关闭，支持 `hooks.json` 秒级触发与后台防打扰。
- **菜单栏双视图与官方应用内插件**：常驻菜单栏支持指标独立开关、左右拖拽排序与图标左/右位置切换，以及「实时监控 / 今日用量」纯点击双视图切换（Profile 快切、今日缓存率与 24h 迷你节律），原版更新原生系统通知；一键嵌入 0 Token 刷新的应用内看板。
- **安全运维与多语言**：支持可选持久化本地自签名（跨重建保留 macOS 文件夹权限）、白名单缓存移入废纸篓清理及一键原位还原、配置备份/恢复、脱敏诊断包导出、直连/代理 SHA-256 自更新、Antigravity / Gemini 各自独立的 3 种副本图标样式（角标 / 原版 / Pilot，Gemini Pilot 采用「彩虹抱星猫」）与四语界面。

---

## 目录

- [界面预览](#界面预览)
- [零侵入设计](#零侵入设计)
- [主要功能](#主要功能)
- [快速开始](#快速开始)
  - [仅安装应用内看板插件](#仅安装应用内看板插件)
  - [桌面端伴侣（Antigravity + Gemini）](#桌面端伴侣antigravity--gemini)
- [日常使用与维护](#日常使用与维护)
- [主要功能实现原理](#主要功能实现原理)
- [本地构建与测试](#本地构建与测试)
- [故障排查](#故障排查)
- [限制](#限制)
- [致谢与许可证](#致谢与许可证)
- [联系与合作](#联系与合作)

---

## 快速开始

### 仅安装应用内看板插件

无需安装 `Antigravity Pilot.app`，一键安装来自 [`plugin` 分支](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/tree/plugin) 的官方 MCP Apps 看板插件（支持 macOS 13.0+ `arm64` & `x86_64` Universal，0 Token 刷新，无需重启 Antigravity，重复执行即可更新）：

```bash
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install-plugin.sh | bash
```

或使用 `git` 直接克隆安装：

```bash
git clone --depth 1 -b plugin https://github.com/TakeshiKaneshivo/antigravity-pilot-macos.git ~/.gemini/config/plugins/antigravity-pilot
```

- **卸载插件**：`agy plugin uninstall antigravity-pilot` 或 `rm -rf ~/.gemini/config/plugins/antigravity-pilot`。
- **说明**：未安装桌面端时，看板中的代理探测默认检测 `127.0.0.1:7890`；实时会话上下文、共享配额池与 52 周用量/账单功能均可独立正常运行。

---

### 桌面端伴侣（Antigravity + Gemini）

#### 系统要求

- **macOS 13.0 (Ventura) 及以上**（支持 Apple Silicon `arm64` 与 Intel `x86_64` Universal；Gemini 进程级 `Network.framework` SOCKS5 代理需 **macOS 14.0+**）
- **Xcode Command Line Tools**（生成/重建本地代理副本时用于重签名，未安装可执行 `xcode-select --install`）
- 本机已安装原版 **`/Applications/Antigravity.app`** 和/或 **`/Applications/Gemini.app`**（Release 包不含原版应用）

#### Step 1: 下载并安装 Antigravity Pilot.app

**方式 A：一键脚本安装（推荐，自动校验 SHA-256 并免浏览器隔离弹窗）**

```bash
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install.sh | bash
```

**方式 B：Homebrew Cask 安装**

```bash
brew tap TakeshiKaneshivo/antigravity-pilot-macos https://github.com/TakeshiKaneshivo/antigravity-pilot-macos
brew install --cask antigravity-pilot
```

**方式 C：手动下载 DMG**

前往 [Releases](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases) 下载 `Antigravity-Pilot-v0.4.0-macOS13-universal.dmg`（或参考[本地构建与测试](#本地构建与测试)自行编译），打开镜像后将 `Antigravity Pilot.app` 拖入 `Applications`。

> **提示**：应用采用本地 ad-hoc 签名，若通过浏览器下载并首次打开时提示“**已损坏，无法打开**”或“**无法验证开发者**”，改用方式 A / B 或执行以下命令清除隔离属性即可：
>
> ```bash
> xattr -cr "/Applications/Antigravity Pilot.app"
> ```

#### Step 2: 配置代理并启动

打开 `/Applications/Antigravity Pilot.app`，左侧边栏提供六个原生页面：**代理概览**、**实时监控**、**用量与账单**、**账号管理**、**应用内插件**、**高级设置**。

1. 在「代理概览」顶部左上角选择目标应用：**Antigravity** 或 **Gemini**（若 Antigravity 版本 `≥ 2.39.0`，界面会提示已原生支持系统代理，可一键切换至 Gemini）。
2. 默认即采用 **跟随系统代理**（自动读取 macOS 系统 SOCKS5/HTTP 代理）；如需独立端口，切换至 **手动配置**，在「配置方案 / 常用预设」中选择代理客户端（内置 `Clash 7890`、`Verge 7897`、`Clash 7891`、`Surge 6153`、`v2ray 10808`、`Sing-box 12334`、`SOCKS 1080` 7 组预设），或按需填写 Host、端口与可选 SOCKS5 用户名/密码（密码仅存入 macOS Keychain）。
3. 确认三阶健康链全绿后，点击顶部卡片**右上角**的 **重建副本并启动**（已存在同版本副本时显示 **保存并极速启动**）。如需让终端里的 `agy` CLI 走同一代理，可直接在「核心代理配置」底部地址栏右侧点击 **复制 CLI**。

#### Step 3: Dock 单图标秒开与菜单栏常驻

1. 代理版 Antigravity 启动后，右键 Dock 上正在运行的图标 → **「选项 → 在程序坞中保留」**（可将原版图标移出 Dock 以免误点）。
2. 关闭 `Antigravity Pilot` 主窗口后缩入菜单栏（Dock 仅保留 Antigravity 单图标），显示 `② 148K  5h 39%` 等紧凑指标（可在「高级设置」按需开关、左右拖拽排序并切换图标左/右位置），点击展开快捷浮窗。
3. 配置文件保存在 `~/Library/Application Support/Antigravity Pilot/config.json`。

---

## 日常使用与维护

### 多账号管理与四宿主切换

在左侧边栏进入 **账号管理**，即可在一个账号库中统一管理 **Desktop**、**IDE**、**CLI** 与 **ACP** 四个宿主：

- **添加与导入账号**：支持 **+ OAuth 添加**（可自动打开浏览器，或点击 **复制登录链接** 在无痕/自定义浏览器中授权）、**Refresh Token** 直连导入，以及点击 **导入 ▾** 一键扫描本机四宿主已有登录态，或直接粘贴/导入导出 JSON 备份。
- **单宿主切换与全部同步**：顶部选择目标宿主（`Desktop` / `IDE` / `CLI` / `ACP` / `全部`），点击账号右侧 **`···`** 可执行 **选用至当前宿主**、**同步至全部宿主**、**刷新额度**、**强制重启切换** 或 **重置设备指纹**；右上角提供一键 **隐私遮挡** 开关以隐藏邮箱。
- **自动轮换与静默轮询**：切换至 **自动轮换与守护** 子页签，**定时静默配额轮询** 默认开启（默认 `15 min`，可选 `5 / 15 / 30 / 60 min`，默认仅轮询活跃账号）；**额度耗尽自动轮换** 与 **手动切换同步 CLI** 默认关闭，可按需开启并配置触发阈值、选号策略与偏好模型池。
- **钥匙串免重复输密码**：首次在 Antigravity `≥ 2.40.0` 上切换账号时若弹出 macOS 钥匙串授权，点击「始终允许」一次后，Pilot 会缓存非敏感模板并以开放 ACL 重建条目，后续切换不再反复弹窗。

### 图标切换与自定义图标

- **切换内置样式**：在主窗口「应用图标样式」可按目标应用分别在 **角标（推荐）**、**原版** 与 **Pilot** 间切换（Gemini 的 Pilot 样式采用「彩虹抱星猫」图标；仅作用于对应代理副本，`/Applications/Antigravity Pilot.app` 伴侣始终保持 `PILOT` 图标以便区分）。
- **自定义 PNG 图标**：替换仓库根目录 `icon.png`、`gemini-pilot-icon.png`（建议 `1024×1024` 透明底、居中 `824×824`、留白 `100 px`）或 `menubar-icon.png`（自定义单色菜单栏图标），再运行 `./build.sh` 即可。

### 更新 Pilot 与原版 Antigravity

- **更新 Antigravity Pilot 本体**：点击左侧边栏底部版本号可打开软件更新浮窗，支持自动检测 GitHub Releases、直连/代理双路由下载 DMG 并校验 SHA-256 后原地替换重启。
- **更新原版 `/Applications/Antigravity.app`**：副本已停用会因签名差异报错的内置 Squirrel 更新器，改为由 Pilot 走本地代理检查官方源。点击 **一键更新原版并重建** 即可完成 SHA-512 与 Google 签名校验并原子替换重建；当原版更新（含手动更新）时，Pilot 还会发送原生 macOS 通知提醒重建。

### 存储清理、配置备份与诊断

- 在 **高级设置 → 通道摘要与副本维护** 展开区中提供 **清理缓存**（严格扫描白名单无状态缓存，仅调用系统废纸篓迁移并支持一键原位还原）、**备份与恢复**（导出/导入配置与 `custom_pricing.json`，不含钥匙串密码）及 **导出诊断包**（自动脱敏路径与隐私字段）。

### 停止后台进程

通常使用 `Cmd + Q` 或从菜单栏退出即可；若需清理残留子进程（含 Helper 进程），可在仓库目录运行：

```bash
./stop-antigravity-proxy.sh
```

### 卸载与清理

- **仅卸载单个代理副本**：在「代理概览」主按钮右侧点击 **`⋯` → 卸载代理副本…**，即可仅将对应的隔离副本（`Antigravity-Pilot.app` 或 `Gemini-Pilot.app`）移入废纸篓，不影响原版应用、登录态与 Pilot 监控功能。
- **完全卸载 Antigravity Pilot**：
1. 若安装了应用内看板，可在 **应用内插件** 页签点击 **卸载**。
2. 退出 Antigravity 与菜单栏中的 Antigravity Pilot，取消固定 Dock 图标并删除 `/Applications/Antigravity Pilot.app`。
3. 清理用户空间隔离目录（原版 `/Applications/Antigravity.app` 与 `/Applications/Gemini.app` 全程未受任何修改）：

```bash
rm -rf "$HOME/Library/Application Support/Antigravity Pilot"
rm -rf "$HOME/Library/Application Support/Antigravity Proxy"
rm -rf "$HOME/.gemini/config/plugins/antigravity-pilot"
```

---

## 主要功能实现原理

1. **零侵入隔离副本**：原版 `/Applications/Antigravity.app` 与 `/Applications/Gemini.app` 开启了 Hardened Runtime 会屏蔽外部动态库注入，因此 Pilot 保持原版只读不动，仅在用户目录创建隔离的 `Antigravity-Pilot.app` / `Gemini-Pilot.app` 副本（Gemini 副本自动剥离受限 Apple 签名 Entitlements 与 `embedded.provisionprofile`，并由内向外重签 `Helpers/`、`XPCServices/`、`PlugIns/`）。
2. **多通道免 TUN、免 Root 代理**：
   - **Antigravity**：由 `libantigravity_proxy.dylib`（`__DATA,__interpose` + `198.18.0.0/15` FakeIP 转 SOCKS5，支持 RFC 1929 账密认证与脱敏日志）、Go/Node 环境变量及主 Chromium `--proxy-server` 参数协同接管全部进程流量。
   - **Gemini**：由 `libantigravity_proxy.dylib` 在构造函数中通过 macOS 14+ `Network.framework`（`nw_privacy_context_add_proxy(NW_DEFAULT_PRIVACY_CONTEXT, ...)`）向整个进程注册 SOCKS5 代理（覆盖 Swift `NWConnection` / `NSURLSession` 并原样转发真实域名，无需 Root、不占 443 端口），配合 `HTTPS_PROXY`（覆盖内嵌 C++ gRPC）与 POSIX `connect()` hook 协同兜底，并按 `NO_PROXY` 规则直连局域网 CIDR。
3. **0.1 秒热更新与单图标**：`AntigravityProxyLauncher` 读取外置 `proxy.env`（含鉴权凭据时自动设为 `0600` 权限）后原地 `execv()` 拉起主程序；改端口或切换代理方案只重写配置免重签名，并记录源二进制 SHA-256 防止局部重签后误判重建。
4. **原生实时监控**：自动发现本地 `~/.gemini/antigravity/daemon/hub_*.json`，通过禁用代理的回环 Connect-RPC 读取上下文占用、性能指标、多模型轨迹与模型共享配额池。
5. **增量用量与账单**：按 `size + mtime` 增量只读扫描 Desktop + `agy` CLI + Gemini CLI 会话日志并缓存至 `usage_cache.json`（v5，含 24h 节律与 `tool_calls`），结合自动同步的 `pricing-catalog.json`（支持 `custom_pricing.json` 覆写）精确核算 API 费用、缓存实省与 `>200K` 阶梯溢价。
6. **官方应用内看板、Hooks 与图标同步**：通过官方 MCP Apps（SEP-1865）与原生生命周期 `hooks.json` 提供零 JS 注入、0 Token 刷新的应用内看板及秒级任务通知（配合会话树与子代理运行态过滤 Subagent / Swarm 误报）；切换 Pilot 图标时同步按 Chromium Pickle 4 字节对齐更新 `app.asar` 与 `ElectronAsarIntegrity`。
7. **四宿主多账号切换与免弹窗钥匙串同步**：按目标宿主原子同步 SQLite Protobuf 状态库、`jetski-standalone-oauth-token`、CLI 凭据与 ACP 配置；针对 Antigravity `≥ 2.40.0` 统一钥匙串，先以无密文方式探测条目并缓存脱敏后的非敏感模板（`0600`），切换时采用先删后建并赋予开放 ACL 的策略，避免 macOS 钥匙串重复弹窗；所有 OAuth 换票与配额拉取均自动复用 Pilot 本地代理。

---

## 本地构建与测试

### 编译与打包

需要 Xcode Command Line Tools（`xcode-select --install`）：

```bash
# 编译 macOS 13.0+ Universal (arm64 + x86_64) 应用与原生二进制（自动启用 build/.cache 增量缓存）
./build.sh

# 日常开发仅编译本机架构（跳过双架构汇编，速度更快）
./build.sh --native

# 运行 Web 类型检查、重编前端看板并打包 .dmg 与 latest.json（输出 SHA256）
npm --prefix src/McpAppWeb run typecheck && ./build.sh --build-web --dmg

# 打包独立应用内看板插件并通过 agy plugin validate --strict 校验（可选加 --sync-branch plugin）
./scripts/build_plugin_bundle.sh --build-web
```

- **构建参数**：`--native` 仅编本机架构；`--clean` 清理 `build/.cache` 冷重建；`--notes-file <path>` 传入发布说明。
- **环境变量**：支持覆写 `APP_VERSION`（`0.4.0`）、`MIN_MACOS`（`13.0`）、`ARCHS`（`"arm64 x86_64"`）与 `GITHUB_REPO`。

主要产物：`build/Antigravity Pilot.app`、`build/Antigravity-Pilot-v0.4.0-macOS13-universal.dmg`、`build/latest.json`、`build/antigravity-pilot-mcp`、`build/libantigravity_proxy.dylib`、`build/AntigravityProxyLauncher`、`build/test_client`。

### 自动化校验与本地抓包测试

```bash
# 非 UI 原生冒烟测试 & MCP Server 端到端协议测试
"build/Antigravity Pilot.app/Contents/MacOS/AntigravityProxyBuilder" --smoke-test
python3 tests/test_mcp_server.py

# 验证 FakeIP 分配与 SOCKS5 ATYP=0x03 域名转发（在两个终端依次执行；支持可选 --auth user:pass 验证 RFC 1929）
./tests/socks5_capture.py 18081
AG_PROXY=socks5://127.0.0.1:18081 AG_PROXY_LOG=1 \
  DYLD_INSERT_LIBRARIES="$PWD/build/libantigravity_proxy.dylib" \
  ./build/test_client login.example.test 443
```

成功时捕获服务会输出 `captured login.example.test:443`。

---

## 故障排查

- **提示“已损坏，无法打开”或“无法验证开发者”**：在终端执行 `xattr -cr "/Applications/Antigravity Pilot.app"`。
- **点击重建提示缺少 Xcode 命令行工具**：执行 `xcode-select --install`。
- **诊断链提示「非 SOCKS5 端口」或「外网未通」**：前者说明填入的是纯 HTTP 端口，请改用 Clash Mixed Port（如 `7890` / `7897`）或独立 SOCKS5 端口；后者表示端口可达但代理节点未能访问 `www.google.com/generate_204`，请检查代理节点与规则。
- **切换图标后 Dock 图标未立即变化**：完全退出 Antigravity 后执行 `killall Dock`。
- **启动后显示空白 Electron 页面（`To run a local app...`）**：退出后在「高级设置」点击 **强制完整重建副本** 重新同步 `ElectronAsarIntegrity`。
- **原版与代理版不能同时打开**：两者共用同一个用户数据目录与单实例锁，直接点击「代理概览」主按钮（**退出并热重启** / **退出并重建**）即可自动优雅切换。

---

## 限制

- dylib hook 仅拦截 TCP `connect()`，不处理 UDP/QUIC；SOCKS5 支持无认证与 RFC 1929 用户名/密码认证，暂不支持 GSSAPI 等其他认证方式。
- 代理地址建议使用数字 IP（如 `127.0.0.1` 或 `[::1]`）或 `localhost`。
- 历史费用账单基于内置公开 API 参考定价表估算（可在 `~/Library/Application Support/Antigravity Pilot/custom_pricing.json` 覆写），不代表实际订阅扣费。
- `Antigravity Pilot.app` 目前使用本地 ad-hoc 签名；公开分发时建议进一步使用 Developer ID 签名并公证。

---

## 致谢与许可证

- [OkamiFeng/mac-antigravity-proxy-dylib](https://github.com/OkamiFeng/mac-antigravity-proxy-dylib)：本项目最初基于该项目的早期版本演进与重构而来，感谢原作者在 macOS dylib 代理注入与签名流程上的开创性工作。
- [yuaotian/antigravity-proxy](https://github.com/yuaotian/antigravity-proxy)：感谢 Windows 版本的 DLL 注入代理拦截思路启发（本项目在 macOS 上采用 `DYLD_INSERT_LIBRARIES` 注入 dylib 实现）。
- [OpsinTech/AntigravityProxyLauncher](https://github.com/OpsinTech/AntigravityProxyLauncher)：感谢在 macOS Gemini.app 代理与重签名差异分析上的参考启发。
- [lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager)：感谢在 Antigravity 多账号凭据结构、四宿主切换与 macOS 统一钥匙串 ACL 处理上的参考启发。

MIT License。详见 [LICENSE](LICENSE)。

---

## 联系与合作

商务合作请联系：[takeshikaneshivo@gmail.com](mailto:takeshikaneshivo@gmail.com)
