# Antigravity Pilot for macOS

<p align="center">
  <img src="icon.png" width="160" alt="Antigravity Pilot icon">
</p>

<p align="center">
  <a href="https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases"><img src="https://img.shields.io/github/v/release/TakeshiKaneshivo/antigravity-pilot-macos?style=flat-square&label=Release&color=007AFF" alt="Latest Release"></a>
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

<p align="center">
  <a href="#界面预览">界面预览</a> ·
  <a href="#零侵入设计">零侵入</a> ·
  <a href="#三种使用方式对照">方式对照</a> ·
  <a href="#主要功能">主要功能</a> ·
  <a href="#快速开始">快速开始</a> ·
  <a href="#日常使用与维护">日常维护</a> ·
  <a href="#主要功能实现原理">实现原理</a> ·
  <a href="#本地构建与测试">构建测试</a> ·
  <a href="#故障排查">故障排查</a> ·
  <a href="#致谢与许可证">致谢与协议</a>
  <br><sub>
    <a href="#仅安装应用内看板插件">仅看板插件</a> ·
    <a href="#代理路由与官方更新">代理与更新</a> ·
    <a href="#多账号管理与配额守护v040">多账号</a> ·
    <a href="#实时监控与用量账单">监控与账单</a> ·
    <a href="#长任务护航通知与菜单栏">护航与菜单栏</a> ·
    <a href="#本地数据与目录一览">数据目录</a>
  </sub>
</p>

macOS 原生 **Antigravity & Gemini 零侵入伴侣**：免 TUN、免 Root 走本机代理，不改动原版应用，集成四宿主多账号切换、双目标官方更新、实时监控、用量账单与应用内看板。

> [!NOTE]
> **Antigravity `≥ 2.39.0`** 已原生支持系统代理；**Gemini 桌面端**仍需 TUN，本项目已恢复活跃维护并提供免 Root 代理与 Omaha v3.1 一键更新（macOS 14.0+）。只需要监控看板可直接装 [`plugin` 分支](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/tree/plugin)。

---

## 界面预览

<table>
  <tr>
    <td align="center" width="50%"><img src="docs/screenshots/proxy-overview.jpg" width="100%" alt="代理概览（Gemini）"><br><sub>代理概览 · Gemini</sub></td>
    <td align="center" width="50%"><img src="docs/screenshots/accounts.jpg" width="100%" alt="账号管理"><br><sub>账号管理 · 四宿主 & 5h/7d 配额</sub></td>
  </tr>
  <tr>
    <td align="center" width="50%"><img src="docs/screenshots/live-monitor.jpg" width="100%" alt="实时监控"><br><sub>实时监控 · 上下文 & 配额池</sub></td>
    <td align="center" width="50%"><img src="docs/screenshots/usage-billing.jpg" width="100%" alt="用量与账单"><br><sub>用量与账单 · 20 周热力图</sub></td>
  </tr>
  <tr>
    <td align="center" width="50%"><img src="docs/screenshots/in-app-monitor.png" width="100%" alt="应用内实时监控"><br><sub>应用内 MCP · 实时监控</sub></td>
    <td align="center" width="50%"><img src="docs/screenshots/in-app-plugin.jpg" width="100%" alt="应用内用量与账单"><br><sub>应用内 MCP · 用量与账单</sub></td>
  </tr>
</table>

---

## 零侵入设计

| 维度 | 说明 |
| :--- | :--- |
| **原版应用** | 默认只读不注入，不碰 TCC/Keychain；仅主动更新且通过 **SHA-512（AG）/ SHA-256（Gemini）** 与 Google 签名校验后原子替换 |
| **网络代理** | 免 TUN、免 Root 仅代理目标进程；局域网 CIDR 直连绕过 |
| **监控看板** | 零 JS 注入、零 CDP，原生读取本地 RPC/日志；看板走官方 **MCP Apps (SEP-1865)** |
| **卸载还原** | 数据隔离于 `~/Library/Application Support/Antigravity Pilot/` 与 `~/.gemini/config/plugins/antigravity-pilot/` |

---

## 三种使用方式对照

| 能力 | 仅插件（`plugin` 分支） | Antigravity（`≥ 2.39.0`） | Gemini（`macOS 14.0+`） |
| :--- | :---: | :---: | :---: |
| **免 TUN 代理** | — | 原生支持（可选副本） | **需 Pilot 副本** |
| **官方更新校验重建** | — | SHA-512 + Google 签名 | Omaha v3.1 + SHA-256 |
| **四宿主多账号 / 轮换** | — | ✅ | — |
| **监控 / 配额 / 账单** | ✅（52 周） | ✅（20 周 + 插件 52 周） | — |
| **菜单栏 / 防休眠 / 通知** | 配合桌面端 `hooks.json` | ✅ | 仅更新通知 |

---

## 主要功能

### 代理路由与官方更新
- **双目标免 TUN 代理**：顶栏切换 `Antigravity` / `Gemini`（自动提示 AG `≥ 2.39.0`）；默认跟随系统代理，支持手动 Profiles、7 组预设、IPv4/IPv6、RFC 1929 认证、Shell 冲突检测、复制 `agy` CLI 命令与 `NO_PROXY` 绕过，0.1 秒热更新。
- **三阶探测与官方更新**：实时探测 `TCP → SOCKS5 → generate_204` 与 ENV；停用副本 Squirrel，支持 **AG（SHA-512）** 与 **Gemini（Omaha v3.1 + 多镜像 SHA-256 + cohort）** 验签更新与自动重建。

### 多账号管理与配额守护（v0.4.0）
- **四宿主统一管理**：**Desktop / IDE / CLI / ACP**、`5h`/`7d` 配额池、筛选排序、设备指纹隔离与一键同步。
- **多方式录入**：浏览器 OAuth（标准 / **Enterprise GCP**、可复制登录链接）、Refresh Token、本机四宿主扫描、宽松 JSON 导入导出（兼容 `Antigravity-Manager`，自动去代码块）。
- **免弹窗与守护**：AG `≥ 2.40.0` 统一钥匙串模板缓存（`0600`）+ 开放 ACL（`-A`）；静默轮询默认开（`15 min`，`5/15/30/60`，仅活跃账号）；自动轮换与同步 CLI 默认关；支持一键隐私遮挡。

### 实时监控与用量账单
- **实时监控**：默认展开上下文构成、`>200K` 线、压缩次数、多模型轨迹、步骤筛选、TTFT、tok/s 及 `5h`/`7d` 配额池。
- **用量与账单**：20 周/52 周热力图、14 日趋势、24h 节律、`tool_calls`、项目下钻及 Desktop + `agy` CLI + Gemini CLI 三源筛选；按 **模型/项目/会话/工具** 4 维度及费用/Token 排序，含缓存实省、`>200K` 溢价与 **3 套莫兰迪 + 1 套经典原色**。

### 长任务护航、通知与菜单栏
- **护航与通知**：**6 项核心开关**（防休眠、任务完成/异常含 Subagent/Swarm 过滤、审批提醒、配额恢复 `≤20%→≥80%`、低配额 `≤20%` 默认开；高上下文 `≥80%`/`>200K` 默认关）+ **1 项条件「仅后台弹窗」开关** + 权限跳转与 `hooks.json`。
- **菜单栏与自启**：指标开关、拖拽排序、图标左右切换、`SMAppService` 开机自启；点击切换「实时监控 / 今日用量」双视图（Profile 快切、缓存率、24h 迷你节律）。

### 应用内看板与安全运维
- **MCP 看板**：SEP-1865 一键嵌入，0 Token 5 秒刷新，无需重启。
- **运维与多语言**：可选持久化自签名、废纸篓白名单清理/还原、配置备份恢复、脱敏诊断导出、SHA-256 自更新、双目标 3 套图标（Gemini Pilot 为「彩虹抱星猫」）与四语界面。

---

## 快速开始

### 仅安装应用内看板插件

无需桌面端（macOS 13.0+ Universal，重复执行即更新，免重启）：

```bash
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install-plugin.sh | bash
# 或 git 克隆：
git clone --depth 1 -b plugin https://github.com/TakeshiKaneshivo/antigravity-pilot-macos.git ~/.gemini/config/plugins/antigravity-pilot
```

卸载：`agy plugin uninstall antigravity-pilot` 或 `rm -rf ~/.gemini/config/plugins/antigravity-pilot`。无桌面端时默认探测 `127.0.0.1:7890`。

---

### 桌面端伴侣（Antigravity + Gemini）

**系统要求**：macOS 13.0+（Gemini 代理需 **14.0+**） · Xcode CLI Tools（`xcode-select --install`） · 原版 `/Applications/Antigravity.app` 和/或 `/Applications/Gemini.app`。

#### Step 1: 安装 Antigravity Pilot.app

```bash
# 方式 A：一键安装（推荐，自动校验 SHA-256 并免隔离弹窗；支持 APP_VERSION / INSTALL_DIR / GITHUB_REPO）
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install.sh | bash

# 方式 B：Homebrew Cask
brew tap TakeshiKaneshivo/antigravity-pilot-macos https://github.com/TakeshiKaneshivo/antigravity-pilot-macos
brew install --cask antigravity-pilot
```

方式 C：从 [Releases](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases) 下载 `Antigravity-Pilot-v0.4.0-macOS13-universal.dmg` 拖入 `Applications`。若提示“已损坏/无法验证”，执行：

```bash
xattr -cr "/Applications/Antigravity Pilot.app"
```

#### Step 2: 配置并启动

打开 Pilot（6 页：**代理概览 / 实时监控 / 用量与账单 / 账号管理 / 应用内插件 / 高级设置**）：
1. 左上角选 **Antigravity** 或 **Gemini**。
2. 默认 **跟随系统代理**；手动模式可选 `Clash 7890` / `Verge 7897` / `Clash 7891` / `Surge 6153` / `v2ray 10808` / `Sing-box 12334` / `SOCKS 1080` 及可选 SOCKS5 账密（Keychain）。
3. 三阶变绿后点右上角 **重建并启动**（同版本时显示 **保存并启动**）；`agy` CLI 代理命令点地址栏右侧 **复制 CLI**。

#### Step 3: Dock 与菜单栏

代理副本启动后可右键 **选项 → 在程序坞中保留**（移出原版防误点）；关闭主窗口即缩入菜单栏，配置位于 `~/Library/Application Support/Antigravity Pilot/config.json`。

---

## 日常使用与维护

- **多账号管理**：在 **账号管理** 通过 **+ OAuth 添加**（支持标准 / Enterprise GCP 与 **复制登录链接（自选浏览器）**）、**Refresh Token** 或 **导入 ▾**（扫描四宿主 / 粘贴导入导出 JSON）录入；卡片 **`···`** 支持 **选用至 `<宿主>`**、**同步至全部宿主**、**刷新额度**、**强制重启切换** 与 **重置设备指纹**。首次在 AG `≥ 2.40.0` 授权点一次「始终允许」后不再反复弹窗；**自动轮换**若命中 `Desktop ≥ 2.40.0` 需重启窗口，不想打断可仅勾 `IDE / CLI` 或关闭。
- **图标切换**：在 **应用图标样式** 按目标选 **角标（推荐）** / **原版** / **Pilot**（`Gemini Pilot` 为「彩虹抱星猫」）；自定义替换根目录 `icon.png` / `gemini-pilot-icon.png`（1024×1024 留白 100 px）/ `menubar-icon.png` 后运行 `./build.sh`。
- **更新应用**：点侧栏版本号更新 **Pilot 本体**（SHA-256 直连/代理）；**Antigravity** 与 **Gemini**（Omaha v3.1 胶囊 + 提示点）均支持验签原子更新并自动重建，原版更新均会发原生通知。
- **维护与停进程**：**高级设置 → 通道摘要与副本维护** 提供 **清理缓存**（废纸篓可还原）、**备份与恢复**、**导出诊断包**。清理残留进程（覆盖 `Antigravity-Pilot.app` 与 `Gemini-Pilot.app` 及 Helper/XPC/PlugIns）：

```bash
./stop-antigravity-proxy.sh
```

- **卸载**：仅删单个副本在主按钮旁 **`⋯` → 卸载代理副本…**。完全卸载：
  1. 在 **应用内插件** 点 **卸载**（若已安装）。
  2. 退出 Antigravity / Gemini 与 Pilot，删除 `/Applications/Antigravity Pilot.app`。
  3. 清理用户目录（原版应用全程未修改）：

```bash
rm -rf "$HOME/Library/Application Support/Antigravity Pilot" \
       "$HOME/Library/Application Support/Antigravity Proxy" \
       "$HOME/.gemini/config/plugins/antigravity-pilot"
```

> 可选：如曾开启持久化自签名或存过 SOCKS5 密码，可在钥匙串移除残留条目，并检查 `security list-keychains -d user`。

### 本地数据与目录一览

| 路径 | 用途 |
| :--- | :--- |
| `~/Library/Application Support/Antigravity Pilot/config.json` | 主配置（代理/菜单栏/通知/语言/配色） |
| `~/Library/Application Support/Antigravity Pilot/proxy.env` | Launcher 环境变量（始终 `0600`） |
| `~/Library/Application Support/Antigravity Pilot/usage_cache.json` | 增量用量缓存（v5，含 24h 与 `tool_calls`） |
| `~/Library/Application Support/Antigravity Pilot/custom_pricing.json` | 自定义定价覆写（可选） |
| `~/Library/Application Support/Antigravity Pilot/Accounts/` | 账号库（`0700`）：`index.json` / `automation.json` / `unified_template.json`（`0600`） |
| `~/Library/Application Support/Antigravity Pilot/Runtime/` | 隔离副本（`Antigravity-Pilot.app` / `Gemini-Pilot.app`） |
| `~/Library/Application Support/Antigravity Pilot/Signing/` | 持久化自签名钥匙串（可选） |
| `~/.gemini/config/plugins/antigravity-pilot/` | MCP Apps 看板插件与 `hooks.json` |

---

## 主要功能实现原理

1. **隔离副本**：原版 Hardened Runtime 屏蔽注入，Pilot 保持原版只读并在用户目录重签副本（Gemini 剥离受限 Entitlements 与 `embedded.provisionprofile`，由内向外重签 `PlugIns/`、`XPCServices/`、`Helpers/`）。
2. **多通道代理**：Antigravity 使用 `libantigravity_proxy.dylib`（`__DATA,__interpose` + `198.18.0.0/15` FakeIP 转 SOCKS5）+ Go/Node env + Chromium `--proxy-server`；Gemini 额外使用 macOS 14+ `Network.framework`（`nw_privacy_context_add_proxy`）+ `HTTPS_PROXY` + POSIX hook（`nw_proxy_config_add_excluded_domain` 排除 `localhost`/`local`/域名，CIDR 由 POSIX hook 直连）。
3. **0.1s 热更新**：`AntigravityProxyLauncher` 读 `proxy.env`（始终 `0600` 原子写入）后 `execv()`，改端口免重签，并校验源 SHA-256 防误重建。
4. **实时监控**：发现 `~/.gemini/antigravity/daemon/hub_*.json`，禁代理回环 Connect-RPC 读取上下文、速率与配额池。
5. **增量账单**：按 `size + mtime` 只读扫 Desktop + `agy` CLI + Gemini CLI 入 `usage_cache.json` v5，结合 `pricing-catalog.json` / `custom_pricing.json` 算费。
6. **插件与图标**：MCP Apps（SEP-1865）零 JS 注入、0 Token 刷新；`hooks.json` 过滤 Subagent/Swarm 误报；切 Pilot 图标时同步 `app.asar` 与 `ElectronAsarIntegrity`。
7. **四宿主切号**：原子同步 SQLite Protobuf、`jetski-standalone-oauth-token`、CLI 与 ACP；AG `≥ 2.40.0` 无密文探测 + `0600` 模板缓存 + 先删后建 `-A` 开放 ACL（Desktop `≥ 2.40.0` 需重启窗口）；OAuth/配额复用本地代理。

---

## 本地构建与测试

需要 Xcode Command Line Tools：

```bash
./build.sh                                                          # Universal 增量构建（build/.cache）
./build.sh --native                                                 # 仅编本机架构
npm --prefix src/McpAppWeb run typecheck && ./build.sh --build-web --dmg   # 编 Web + DMG + latest.json
./scripts/build_plugin_bundle.sh --build-web                        # 独立插件（可加 --sync-branch plugin）
```

- **参数**：`--dmg` / `--build-web` / `--native` / `--clean` / `--notes-file <path>` / `--sign-identity <id>`（非 `--dmg` 默认复用 `localSelfSigned`）。
- **环境变量**：`APP_VERSION`（`0.4.0`）、`MIN_MACOS`（`13.0`）、`ARCHS`（`"arm64 x86_64"`）、`SDKROOT`、`GITHUB_REPO`、`PILOT_CODESIGN_IDENTITY`、`PILOT_CODESIGN_KEYCHAIN`。
- **主要产物**：`build/Antigravity Pilot.app`、`*.dmg`、`latest.json`、`AntigravityProxyBuilder`、`antigravity-pilot-mcp`、`libantigravity_proxy.dylib`、`AntigravityProxyLauncher`、`test_client`。
- **注**：`prepare-app-copy.sh` / `launch-antigravity-proxy.sh` 为仅针对 Antigravity 的 CLI 辅助脚本。

```bash
# 冒烟测试 & MCP E2E 测试
"build/Antigravity Pilot.app/Contents/MacOS/AntigravityProxyBuilder" --smoke-test
python3 tests/test_mcp_server.py

# 本地 SOCKS5 域名转发测试（双终端，支持 --auth user:pass；成功输出 captured login.example.test:443）
./tests/socks5_capture.py 18081
AG_PROXY=socks5://127.0.0.1:18081 AG_PROXY_LOG=1 \
  DYLD_INSERT_LIBRARIES="$PWD/build/libantigravity_proxy.dylib" ./build/test_client login.example.test 443
```

---

## 故障排查

| 现象 | 处理 |
| :--- | :--- |
| 提示“已损坏/无法验证” | `xattr -cr "/Applications/Antigravity Pilot.app"` |
| 缺少 Xcode 命令行工具 | `xcode-select --install` |
| 「非 SOCKS5」/「外网未通」 | 改用 Mixed/SOCKS5 端口（如 `7890`/`7897`）；检查节点能否访问 `www.google.com/generate_204` |
| Gemini 代理未生效 | `Network.framework` SOCKS5 需 **macOS 14.0+** |
| AG `≥ 2.40.0` 弹钥匙串密码框 | 首次点「始终允许」一次，后续走模板 + 开放 ACL 免弹窗 |
| 自动轮换重启 Desktop | `Desktop ≥ 2.40.0` 切号需重启窗口；可仅勾 `IDE / CLI` 或关闭 |
| Dock 图标未更新 | 退出 Antigravity 后执行 `killall Dock` |
| 空白 Electron 页 | 「高级设置」点 **强制完整重建副本** |
| 原版与代理版不能同开 | 点主按钮（**退出并热重启** / **退出并重建**）优雅切换 |

---

## 限制

- dylib 仅拦截 TCP `connect()`（不含 UDP/QUIC）；SOCKS5 仅支持无认证与 RFC 1929（不含 GSSAPI）。
- Gemini 进程级 `Network.framework` SOCKS5 代理需 macOS 14.0+。
- 代理地址建议使用数字 IP（`127.0.0.1` / `[::1]`）或 `localhost`。
- 费用按公开 API 定价表估算（可用 `custom_pricing.json` 覆写），非实际订阅扣费。
- 当前为 ad-hoc 签名；公开分发建议 Developer ID 签名与公证。

---

## 致谢与许可证

- [OkamiFeng/mac-antigravity-proxy-dylib](https://github.com/OkamiFeng/mac-antigravity-proxy-dylib) — 早期 dylib 注入与重签基础。
- [yuaotian/antigravity-proxy](https://github.com/yuaotian/antigravity-proxy) — Windows DLL 代理拦截思路启发。
- [OpsinTech/AntigravityProxyLauncher](https://github.com/OpsinTech/AntigravityProxyLauncher) — Gemini.app 代理与重签差异参考。
- [lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager) — 多账号凭据结构、四宿主切换与钥匙串 ACL 参考。
- [yuhuan-dev/antigravity-usage-monitor](https://github.com/yuhuan-dev/antigravity-usage-monitor) — `pricing-catalog.json` 上游数据源。

MIT License，详见 [LICENSE](LICENSE)。

---

## 联系与合作

商务合作：[takeshikaneshivo@gmail.com](mailto:takeshikaneshivo@gmail.com)
