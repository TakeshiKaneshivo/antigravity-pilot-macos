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
  <a href="README.md">简体中文</a> | <strong>繁體中文</strong> | <a href="README.en.md">English</a> | <a href="README.ru.md">Русский</a>
</p>

<p align="center">
  <a href="#介面預覽">介面預覽</a> ·
  <a href="#零侵入設計">零侵入</a> ·
  <a href="#三種使用方式對照">方式對照</a> ·
  <a href="#主要功能">主要功能</a> ·
  <a href="#快速開始">快速開始</a> ·
  <a href="#日常使用與維護">日常維護</a> ·
  <a href="#主要功能實現原理">實現原理</a> ·
  <a href="#本機建置與測試">建置測試</a> ·
  <a href="#疑難排解">疑難排解</a> ·
  <a href="#致謝與授權條款">致謝與條款</a>
  <br><sub>
    <a href="#僅安裝應用內看板外掛">僅看板外掛</a> ·
    <a href="#代理路由與官方更新">代理與更新</a> ·
    <a href="#多帳號管理與配額守護v040">多帳號</a> ·
    <a href="#即時監控與用量帳單">監控與帳單</a> ·
    <a href="#長任務護航通知與選單列">護航與選單列</a> ·
    <a href="#本機資料與目錄一覽">資料目錄</a>
  </sub>
</p>

macOS 原生 **Antigravity & Gemini 零侵入伴侶**：免 TUN、免 Root 走本機代理，不改動原版應用，整合四宿主多帳號切換、雙目標官方更新、即時監控、用量帳單與應用內看板。

> [!NOTE]
> **Antigravity `≥ 2.39.0`** 已原生支援系統代理；**Gemini 桌面端**仍需 TUN，本專案保持活躍維護並提供免 Root 代理與 Omaha v3.1 一鍵更新（macOS 14.0+）。僅需監控看板可直接裝 [`plugin` 分支](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/tree/plugin)。

---

## 介面預覽

<table>
  <tr>
    <td align="center" width="50%"><img src="docs/screenshots/proxy-overview.jpg" width="100%" alt="代理概覽（Gemini）"><br><sub>代理概覽 · Gemini</sub></td>
    <td align="center" width="50%"><img src="docs/screenshots/accounts.jpg" width="100%" alt="帳號管理"><br><sub>帳號管理 · 四宿主 & 5h/7d 配額</sub></td>
  </tr>
  <tr>
    <td align="center" width="50%"><img src="docs/screenshots/live-monitor.jpg" width="100%" alt="即時監控"><br><sub>即時監控 · 上下文 & 配額池</sub></td>
    <td align="center" width="50%"><img src="docs/screenshots/usage-billing.jpg" width="100%" alt="用量與帳單"><br><sub>用量與帳單 · 20 週熱力圖</sub></td>
  </tr>
  <tr>
    <td align="center" width="50%"><img src="docs/screenshots/in-app-monitor.png" width="100%" alt="應用內即時監控"><br><sub>應用內 MCP · 即時監控</sub></td>
    <td align="center" width="50%"><img src="docs/screenshots/in-app-plugin.jpg" width="100%" alt="應用內用量與帳單"><br><sub>應用內 MCP · 用量與帳單</sub></td>
  </tr>
</table>

---

## 零侵入設計

| 維度 | 說明 |
| :--- | :--- |
| **原版應用** | 預設唯讀不注入，不碰 TCC/Keychain；僅主動更新且通過 **SHA-512（AG）/ SHA-256（Gemini）** 與 Google 簽章校驗後原子替換 |
| **網路代理** | 免 TUN、免 Root 僅代理目標程序；區網 CIDR 直連繞過 |
| **監控看板** | 零 JS 注入、零 CDP，原生讀取本機 RPC/日誌；看板走官方 **MCP Apps (SEP-1865)** |
| **解除安裝還原** | 資料隔離於 `~/Library/Application Support/Antigravity Pilot/` 與 `~/.gemini/config/plugins/antigravity-pilot/` |

---

## 三種使用方式對照

| 能力 | 僅外掛（`plugin` 分支） | Antigravity（`≥ 2.39.0`） | Gemini（`macOS 14.0+`） |
| :--- | :---: | :---: | :---: |
| **免 TUN 代理** | — | 原生支援（可選副本） | **需 Pilot 副本** |
| **官方更新校驗重建** | — | SHA-512 + Google 簽章 | Omaha v3.1 + SHA-256 |
| **四宿主多帳號 / 輪換** | — | ✅ | — |
| **監控 / 配額 / 帳單** | ✅（52 週） | ✅（20 週 + 外掛 52 週） | — |
| **選單列 / 防休眠 / 通知** | 配合桌面端 `hooks.json` | ✅ | 僅更新通知 |

---

## 主要功能

### 代理路由與官方更新
- **雙目標免 TUN 代理**：頂列切換 `Antigravity` / `Gemini`（自動提示 AG `≥ 2.39.0`）；預設跟隨系統代理，支援手動 Profiles、7 組預設、IPv4/IPv6、RFC 1929 驗證、Shell 衝突偵測、複製 `agy` CLI 指令與 `NO_PROXY` 繞過，0.1 秒熱更新。
- **三階探測與官方更新**：即時探測 `TCP → SOCKS5 → generate_204` 與 ENV；停用副本 Squirrel，支援 **AG（SHA-512）** 與 **Gemini（Omaha v3.1 + 多鏡像 SHA-256 + cohort）** 驗簽更新與自動重建。

### 多帳號管理與配額守護（v0.4.0）
- **四宿主統一管理**：**Desktop / IDE / CLI / ACP**、`5h`/`7d` 配額池、篩選排序、裝置指紋隔離與一鍵同步。
- **多方式匯入**：瀏覽器 OAuth（標準 / **Enterprise GCP**、可複製登入連結）、Refresh Token、本機四宿主掃描、寬鬆 JSON 匯入匯出（相容 `Antigravity-Manager`，自動去程式碼區塊）。
- **免彈窗與守護**：AG `≥ 2.40.0` 統一鑰匙圈範本快取（`0600`）+ 開放 ACL（`-A`）；靜默輪詢預設開（`15 min`，`5/15/30/60`，僅活躍帳號）；自動輪換與同步 CLI 預設關；支援一鍵隱私遮擋。

### 即時監控與用量帳單
- **即時監控**：預設展開上下文構成、`>200K` 線、壓縮次數、多模型軌跡、步驟篩選、TTFT、tok/s 及 `5h`/`7d` 配額池。
- **用量與帳單**：20 週/52 週熱力圖、14 日趨勢、24h 節律、`tool_calls`、專案下鑽及 Desktop + `agy` CLI + Gemini CLI 三源篩選；按 **模型/專案/工作階段/工具** 4 維度及費用/Token 排序，含快取實省、`>200K` 溢價與 **3 套莫蘭迪 + 1 套經典原色**。

### 長任務護航、通知與選單列
- **護航與通知**：**6 項核心開關**（防休眠、任務完成/異常含 Subagent/Swarm 過濾、審批提醒、配額恢復 `≤20%→≥80%`、低配額 `≤20%` 預設開；高上下文 `≥80%`/`>200K` 預設關）+ **1 項條件「僅背景彈窗」開關** + 權限跳轉與 `hooks.json`。
- **選單列與自啟**：指標開關、拖曳排序、圖示左右切換、`SMAppService` 登入自啟；點擊切換「即時監控 / 今日用量」雙視圖（Profile 快切、快取率、24h 迷你節律）。

### 應用內看板與安全維運
- **MCP 看板**：SEP-1865 一鍵嵌入，0 Token 5 秒重新整理，免重啟。
- **維運與多語言**：可選持久化自簽章、垃圾桶白名單清理/還原、設定備份恢復、脫敏診斷匯出、SHA-256 自更新、雙目標 3 套圖示（Gemini Pilot 為「彩虹抱星貓」）與四語介面。

---

## 快速開始

### 僅安裝應用內看板外掛

無需桌面端（macOS 13.0+ Universal，重複執行即更新，免重啟）：

```bash
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install-plugin.sh | bash
# 或 git 複製：
git clone --depth 1 -b plugin https://github.com/TakeshiKaneshivo/antigravity-pilot-macos.git ~/.gemini/config/plugins/antigravity-pilot
```

解除安裝：`agy plugin uninstall antigravity-pilot` 或 `rm -rf ~/.gemini/config/plugins/antigravity-pilot`。無桌面端時預設偵測 `127.0.0.1:7890`。

---

### 桌面端伴侶（Antigravity + Gemini）

**系統需求**：macOS 13.0+（Gemini 代理需 **14.0+**） · Xcode CLI Tools（`xcode-select --install`） · 原版 `/Applications/Antigravity.app` 和/或 `/Applications/Gemini.app`。

#### Step 1: 安裝 Antigravity Pilot.app

```bash
# 方式 A：一行安裝（推薦，自動校驗 SHA-256 並免隔離彈窗；支援 APP_VERSION / INSTALL_DIR / GITHUB_REPO）
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install.sh | bash

# 方式 B：Homebrew Cask
brew tap TakeshiKaneshivo/antigravity-pilot-macos https://github.com/TakeshiKaneshivo/antigravity-pilot-macos
brew install --cask antigravity-pilot
```

方式 C：從 [Releases](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases) 下載 `Antigravity-Pilot-v0.4.0-macOS13-universal.dmg` 拖入 `Applications`。若提示「已損毀/無法驗證」，執行：

```bash
xattr -cr "/Applications/Antigravity Pilot.app"
```

#### Step 2: 設定並啟動

開啟 Pilot（6 頁：**代理概覽 / 即時監控 / 用量與帳單 / 帳號管理 / 應用內外掛 / 進階設定**）：
1. 左上角選 **Antigravity** 或 **Gemini**。
2. 預設 **跟隨系統代理**；手動模式可選 `Clash 7890` / `Verge 7897` / `Clash 7891` / `Surge 6153` / `v2ray 10808` / `Sing-box 12334` / `SOCKS 1080` 及可選 SOCKS5 帳密（Keychain）。
3. 三階變綠後點右上角 **重建並啟動**（同版本時顯示 **儲存並啟動**）；`agy` CLI 代理指令點網址列右側 **複製 CLI**。

#### Step 3: Dock 與選單列

代理副本啟動後可右鍵 **選項 → 在 Dock 中保留**（移出原版防誤點）；關閉主視窗即縮入選單列，設定位於 `~/Library/Application Support/Antigravity Pilot/config.json`。

---

## 日常使用與維護

- **多帳號管理**：於 **帳號管理** 透過 **+ OAuth 新增**（支援標準 / Enterprise GCP 與 **複製登入連結（自選瀏覽器）**）、**Refresh Token** 或 **匯入 ▾**（掃描四宿主 / 貼上匯入匯出 JSON）新增；卡片 **`···`** 支援 **選用至 `<宿主>`**、**同步至全部宿主**、**重新整理額度**、**強制重啟切換** 與 **重設裝置指紋**。首次於 AG `≥ 2.40.0` 授權點一次「永遠允許」後不再反覆彈窗；**自動輪換**若命中 `Desktop ≥ 2.40.0` 需重啟視窗，不想中斷可僅勾 `IDE / CLI` 或關閉。
- **圖示切換**：於 **應用圖示樣式** 按目標選 **角標（推薦）** / **原版** / **Pilot**（`Gemini Pilot` 為「彩虹抱星貓」）；自訂替換根目錄 `icon.png` / `gemini-pilot-icon.png`（1024×1024 留白 100 px）/ `menubar-icon.png` 後執行 `./build.sh`。
- **更新應用**：點側欄版本號更新 **Pilot 本體**（SHA-256 直連/代理）；**Antigravity** 與 **Gemini**（Omaha v3.1 膠囊 + 提示點）皆支援驗簽原子更新並自動重建，原版更新均會傳送原生通知。
- **維護與停程序**：**進階設定 → 通道摘要與副本維護** 提供 **清理快取**（垃圾桶可還原）、**備份與恢復**、**匯出診斷包**。清理殘留程序（涵蓋 `Antigravity-Pilot.app` 與 `Gemini-Pilot.app` 及 Helper/XPC/PlugIns）：

```bash
./stop-antigravity-proxy.sh
```

- **解除安裝**：僅刪單一副本於主按鈕旁 **`⋯` → 解除安裝代理副本…**。完整解除安裝：
  1. 於 **應用內外掛** 點 **解除安裝**（若已安裝）。
  2. 結束 Antigravity / Gemini 與 Pilot，刪除 `/Applications/Antigravity Pilot.app`。
  3. 清理使用者目錄（原版應用全程未修改）：

```bash
rm -rf "$HOME/Library/Application Support/Antigravity Pilot" \
       "$HOME/Library/Application Support/Antigravity Proxy" \
       "$HOME/.gemini/config/plugins/antigravity-pilot"
```

> 可選：如曾開啟持久化自簽章或存過 SOCKS5 密碼，可於鑰匙圈移除殘留項目，並檢查 `security list-keychains -d user`。

### 本機資料與目錄一覽

| 路徑 | 用途 |
| :--- | :--- |
| `~/Library/Application Support/Antigravity Pilot/config.json` | 主設定（代理/選單列/通知/語言/配色） |
| `~/Library/Application Support/Antigravity Pilot/proxy.env` | Launcher 環境變數（始終 `0600`） |
| `~/Library/Application Support/Antigravity Pilot/usage_cache.json` | 增量用量快取（v5，含 24h 與 `tool_calls`） |
| `~/Library/Application Support/Antigravity Pilot/custom_pricing.json` | 自訂定價覆寫（可選） |
| `~/Library/Application Support/Antigravity Pilot/Accounts/` | 帳號庫（`0700`）：`index.json` / `automation.json` / `unified_template.json`（`0600`） |
| `~/Library/Application Support/Antigravity Pilot/Runtime/` | 隔離副本（`Antigravity-Pilot.app` / `Gemini-Pilot.app`） |
| `~/Library/Application Support/Antigravity Pilot/Signing/` | 持久化自簽章鑰匙圈（可選） |
| `~/.gemini/config/plugins/antigravity-pilot/` | MCP Apps 看板外掛與 `hooks.json` |

---

## 主要功能實現原理

1. **隔離副本**：原版 Hardened Runtime 屏蔽注入，Pilot 保持原版唯讀並於使用者目錄重簽副本（Gemini 剝離受限 Entitlements 與 `embedded.provisionprofile`，由內而外重簽 `PlugIns/`、`XPCServices/`、`Helpers/`）。
2. **多通道代理**：Antigravity 使用 `libantigravity_proxy.dylib`（`__DATA,__interpose` + `198.18.0.0/15` FakeIP 轉 SOCKS5）+ Go/Node env + Chromium `--proxy-server`；Gemini 額外使用 macOS 14+ `Network.framework`（`nw_privacy_context_add_proxy`）+ `HTTPS_PROXY` + POSIX hook（`nw_proxy_config_add_excluded_domain` 排除 `localhost`/`local`/網域，CIDR 由 POSIX hook 直連）。
3. **0.1s 熱更新**：`AntigravityProxyLauncher` 讀 `proxy.env`（始終 `0600` 原子寫入）後 `execv()`，改連接埠免重簽，並校驗來源 SHA-256 防誤重建。
4. **即時監控**：探索 `~/.gemini/antigravity/daemon/hub_*.json`，禁代理迴環 Connect-RPC 讀取上下文、速率與配額池。
5. **增量帳單**：依 `size + mtime` 唯讀掃 Desktop + `agy` CLI + Gemini CLI 入 `usage_cache.json` v5，結合 `pricing-catalog.json` / `custom_pricing.json` 算費。
6. **外掛與圖示**：MCP Apps（SEP-1865）零 JS 注入、0 Token 重新整理；`hooks.json` 過濾 Subagent/Swarm 誤報；切 Pilot 圖示時同步 `app.asar` 與 `ElectronAsarIntegrity`。
7. **四宿主切號**：原子同步 SQLite Protobuf、`jetski-standalone-oauth-token`、CLI 與 ACP；AG `≥ 2.40.0` 無密文探測 + `0600` 範本快取 + 先刪後建 `-A` 開放 ACL（Desktop `≥ 2.40.0` 需重啟視窗）；OAuth/配額複用本機代理。

---

## 本機建置與測試

需要 Xcode Command Line Tools：

```bash
./build.sh                                                          # Universal 增量建置（build/.cache）
./build.sh --native                                                 # 僅編本機架構
npm --prefix src/McpAppWeb run typecheck && ./build.sh --build-web --dmg   # 編 Web + DMG + latest.json
./scripts/build_plugin_bundle.sh --build-web                        # 獨立外掛（可加 --sync-branch plugin）
```

- **參數**：`--dmg` / `--build-web` / `--native` / `--clean` / `--notes-file <path>` / `--sign-identity <id>`（非 `--dmg` 預設複用 `localSelfSigned`）。
- **環境變數**：`APP_VERSION`（`0.4.0`）、`MIN_MACOS`（`13.0`）、`ARCHS`（`"arm64 x86_64"`）、`SDKROOT`、`GITHUB_REPO`、`PILOT_CODESIGN_IDENTITY`、`PILOT_CODESIGN_KEYCHAIN`。
- **主要產物**：`build/Antigravity Pilot.app`、`*.dmg`、`latest.json`、`AntigravityProxyBuilder`、`antigravity-pilot-mcp`、`libantigravity_proxy.dylib`、`AntigravityProxyLauncher`、`test_client`。
- **註**：`prepare-app-copy.sh` / `launch-antigravity-proxy.sh` 為僅針對 Antigravity 的 CLI 輔助腳本。

```bash
# 冒煙測試 & MCP E2E 測試
"build/Antigravity Pilot.app/Contents/MacOS/AntigravityProxyBuilder" --smoke-test
python3 tests/test_mcp_server.py

# 本機 SOCKS5 網域轉發測試（雙終端機，支援 --auth user:pass；成功輸出 captured login.example.test:443）
./tests/socks5_capture.py 18081
AG_PROXY=socks5://127.0.0.1:18081 AG_PROXY_LOG=1 \
  DYLD_INSERT_LIBRARIES="$PWD/build/libantigravity_proxy.dylib" ./build/test_client login.example.test 443
```

---

## 疑難排解

| 現象 | 處理 |
| :--- | :--- |
| 提示「已損毀/無法驗證」 | `xattr -cr "/Applications/Antigravity Pilot.app"` |
| 缺少 Xcode 命令列工具 | `xcode-select --install` |
| 「非 SOCKS5」/「外網未通」 | 改用 Mixed/SOCKS5 連接埠（如 `7890`/`7897`）；檢查節點能否存取 `www.google.com/generate_204` |
| Gemini 代理未生效 | `Network.framework` SOCKS5 需 **macOS 14.0+** |
| AG `≥ 2.40.0` 彈鑰匙圈密碼框 | 首次點「永遠允許」一次，後續走範本 + 開放 ACL 免彈窗 |
| 自動輪換重啟 Desktop | `Desktop ≥ 2.40.0` 切號需重啟視窗；可僅勾 `IDE / CLI` 或關閉 |
| Dock 圖示未更新 | 結束 Antigravity 後執行 `killall Dock` |
| 空白 Electron 頁 | 「進階設定」點 **強制完整重建副本** |
| 原版與代理版不能同開 | 點主按鈕（**結束並熱重啟** / **結束並重建**）優雅切換 |

---

## 限制

- dylib 僅攔截 TCP `connect()`（不含 UDP/QUIC）；SOCKS5 僅支援無驗證與 RFC 1929（不含 GSSAPI）。
- Gemini 程序級 `Network.framework` SOCKS5 代理需 macOS 14.0+。
- 代理位址建議使用數字 IP（`127.0.0.1` / `[::1]`）或 `localhost`。
- 費用依公開 API 定價表估算（可用 `custom_pricing.json` 覆寫），非實際訂閱扣費。
- 目前為 ad-hoc 簽章；公開散布建議 Developer ID 簽章與公證。

---

## 致謝與授權條款

- [OkamiFeng/mac-antigravity-proxy-dylib](https://github.com/OkamiFeng/mac-antigravity-proxy-dylib) — 早期 dylib 注入與重簽基礎。
- [yuaotian/antigravity-proxy](https://github.com/yuaotian/antigravity-proxy) — Windows DLL 代理攔截思路啟發。
- [OpsinTech/AntigravityProxyLauncher](https://github.com/OpsinTech/AntigravityProxyLauncher) — Gemini.app 代理與重簽差異參考。
- [lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager) — 多帳號憑證結構、四宿主切換與鑰匙圈 ACL 參考。
- [yuhuan-dev/antigravity-usage-monitor](https://github.com/yuhuan-dev/antigravity-usage-monitor) — `pricing-catalog.json` 上游資料來源。

MIT License，詳見 [LICENSE](LICENSE)。

---

## 聯絡與合作

商務合作：[takeshikaneshivo@gmail.com](mailto:takeshikaneshivo@gmail.com)
