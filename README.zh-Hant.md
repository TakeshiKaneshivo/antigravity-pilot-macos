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
  <a href="README.md">简体中文</a> | <strong>繁體中文</strong> | <a href="README.en.md">English</a> | <a href="README.ru.md">Русский</a>
</p>

專為 macOS 打造的 **Antigravity & Gemini 零侵入原生伴侶**。無需開啟 Clash TUN 模式，也不改動原版 `/Applications/Antigravity.app` 與 `/Applications/Gemini.app`，免 Root 讓代理流量穩定經由本機代理連線，並提供純原生多帳號切換與守護、即時監控、配額池、用量帳單與官方應用內看板。

> [!NOTE]
> **專案已恢復活躍維護（Unarchived）**：雖然 **Antigravity `≥ 2.39.0`** 已原生支援不開 TUN 走系統代理，但 **Google Gemini macOS 桌面端（`/Applications/Gemini.app`）** 目前仍依賴 TUN 模式，因此本專案重新恢復更新並新增 **Gemini 零侵入免 Root 代理支援**：
>
> - **Gemini 免 TUN 代理**：主介面頂部一鍵切換 `Antigravity` / `Gemini`，沿用與 Antigravity 一致的隔離副本架構，免 Root 透過 macOS `Network.framework` 程序級 SOCKS5 代理 + `HTTPS_PROXY` + POSIX hook 接管流量，完全不修改原版應用、不重置 TCC / Keychain。
> - **Antigravity `≥ 2.39.0` 與伴侶功能**：偵測到原版 Antigravity `≥ 2.39.0` 時介面會自動提示已原生支援系統代理；同時仍可繼續使用桌面端獨有的**四宿主多帳號切換與配額守護**、**常駐選單列即時指標與登入自動啟動**、**執行中自動防系統休眠（允許螢幕息屏）**與**原生 macOS 系統通知**。
> - **僅需監控與帳單看板**：亦可直接安裝獨立發佈的 **[`plugin` 分支](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/tree/plugin)** 應用內看板外掛（即時上下文監控、共享配額池與 1 年用量/帳單看板），無需安裝桌面端。

---

## 介面預覽

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="docs/screenshots/proxy-overview.png" width="100%" alt="Antigravity Pilot - 代理概覽">
      <br><sub>代理概覽（三階健康鏈路 & 熱更新）</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/screenshots/live-monitor.png" width="100%" alt="Antigravity Pilot - 即時監控">
      <br><sub>即時監控（上下文佔用 & 共享配額池）</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/screenshots/usage-billing.png" width="100%" alt="Antigravity Pilot - 用量與帳單">
      <br><sub>用量與帳單（20 週熱力圖 & 費用估算）</sub>
    </td>
  </tr>
</table>

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/in-app-monitor.png" width="100%" alt="Antigravity 應用內 MCP 即時監控">
      <br><sub>應用內 MCP 看板 · 即時監控（代理診斷 & 上下文 / 配額池）</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/in-app-plugin.png" width="100%" alt="Antigravity 應用內 MCP 用量與帳單">
      <br><sub>應用內 MCP 看板 · 用量與帳單（1 年熱力圖 & 模型佔比）</sub>
    </td>
  </tr>
</table>

---

## 零侵入設計

| 維度 | Antigravity Pilot for macOS |
| :--- | :--- |
| **原版應用** | `/Applications/Antigravity.app` 與 `/Applications/Gemini.app` **預設唯讀不注入**，不觸碰 TCC 權限與 Keychain；僅當你主動點擊「一鍵更新原版並重建」且新套件通過 SHA-512 與 Google 官方簽章校驗後才原子替換 Antigravity 原套件 |
| **網路代理** | **免 TUN、免 Root 精準分流**：僅代理目標應用及其子程序，區域網路 CIDR 直連繞過；Gemini 透過 `Network.framework` 程序級 SOCKS5 + `HTTPS_PROXY` + POSIX hook 接管，無需系統級 Root Daemon |
| **監控擷取** | **零 JS 注入、零 CDP**：純原生 SwiftUI 讀取本機常駐服務唯讀 RPC 與日誌歸檔 |
| **應用內看板** | **官方 MCP Apps (SEP-1865)**：安裝至使用者外掛目錄，原版與代理版通用 |
| **解除安裝還原** | 所有資料均在 `~/Library/Application Support/Antigravity Pilot/` 與 `~/.gemini/config/plugins/antigravity-pilot/`，刪除即徹底還原 |

---

## 主要功能

- **四宿主多帳號切換與自動輪換守護（v0.4.0 新增）**：新增獨立「帳號管理」頁，統一管理 **Desktop / IDE / CLI / ACP** 四宿主憑證，支援 `5h` / `7d` 雙視窗 Gemini & Claude 共享配額池一覽、裝置指紋隔離與一鍵同步至全部宿主；支援瀏覽器 OAuth（含複製登入連結至無痕/自訂瀏覽器）、Refresh Token、本機四宿主掃描及寬鬆 JSON 貼上/檔案匯入匯出；透過脫敏範本快取與開放 ACL 寫入徹底消除 macOS 鑰匙圈重複密碼彈窗；內建可選額度耗盡自動輪換（預設關閉）與定時靜默配額輪詢（預設開啟，5/15/30/60 分鐘可選）及一鍵隱私遮擋。
- **Antigravity + Gemini 雙目標免 TUN 代理與 0.1 秒熱更新**：頂部膠囊一鍵切換 `Antigravity` / `Gemini`，自動偵測 Antigravity `≥ 2.39.0` 原生代理支援並提示；預設「跟隨 macOS 系統代理（`SCDynamicStore`）」，亦支援手動多設定方案（Profiles）、7 組常用預設、RFC 1929 SOCKS5 帳密驗證（Keychain 儲存）、Shell 代理衝突偵測、內嵌複製 `agy` CLI 代理指令與 `NO_PROXY` 區網繞過，改連接埠免重建秒開。
- **三階健康偵測與衝突防護**：即時驗證「TCP 連接埠 → SOCKS5 交握（含 RFC 1929 驗證）→ 外網 `generate_204`」鏈路與 ENV 連接埠，先校驗代理再提示並一鍵優雅結束執行中執行個體。
- **純原生即時監控與隱私遮擋**：預設展開上下文構成並追蹤 `>200K` 階梯線、累計壓縮次數、多模型軌跡、步驟篩選（異常/低快取/`>200K`）、TTFT、輸出速度及 `5h` / `7d` 雙視窗共享配額池；支援全域一鍵隱私遮擋。
- **用量熱力圖與深度遙測**：20 週熱力圖、14 日趨勢與 24 小時活躍節律切換、Agent 工具呼叫矩陣（`tool_calls`）、專案工作區下鑽及 Desktop + `agy` CLI + Gemini CLI 三源篩選與歸因，支援快取實省、`>200K` 階梯溢價分析與按費用 (`$`) / Token / 工具排行（同步至應用內看板及 4 套莫蘭迪配色）。
- **長任務護航與智慧通知**：進階設定提供 6 項獨立開關：執行中自動防休眠（IOKit 斷言，允許螢幕息屏）、任務完成/異常（內建 Subagent / Swarm 子任務完成三層防誤報攔截）、等待審批/回覆、配額重置恢復及低配額預警（`≤20%`）預設開啟，高上下文預警（`≥80%` / 跨過 `200K`）預設關閉，支援 `hooks.json` 秒級觸發與背景防打擾。
- **選單列雙視圖與官方應用內外掛**：常駐選單列支援指標獨立開關、左右拖曳排序與圖示左/右位置切換，以及「即時監控 / 今日用量」純點擊雙視圖切換（Profile 快切、今日快取率與 24h 迷你節律），原版更新原生系統通知；一鍵嵌入 0 Token 重新整理的應用內看板。
- **安全維運與多語言**：支援可選持久化本機自簽章（跨重建保留 macOS 資料夾權限）、白名單快取移入垃圾桶清理及一鍵原位還原、設定備份/恢復、脫敏診斷包匯出、直連/代理 SHA-256 自更新、Antigravity / Gemini 各自獨立的 3 種副本圖示樣式（角標 / 原版 / Pilot，Gemini Pilot 採用「彩虹抱星貓」）與四語介面。

---

## 目錄

- [介面預覽](#介面預覽)
- [零侵入設計](#零侵入設計)
- [主要功能](#主要功能)
- [快速開始](#快速開始)
  - [僅安裝應用內看板外掛](#僅安裝應用內看板外掛)
  - [桌面端伴侶（Antigravity + Gemini）](#桌面端伴侶antigravity--gemini)
- [日常使用與維護](#日常使用與維護)
- [主要功能實現原理](#主要功能實現原理)
- [本機建置與測試](#本機建置與測試)
- [疑難排解](#疑難排解)
- [限制](#限制)
- [致謝與授權條款](#致謝與授權條款)
- [聯絡與合作](#聯絡與合作)

---

## 快速開始

### 僅安裝應用內看板外掛

無需安裝 `Antigravity Pilot.app`，一行指令即可安裝來自 [`plugin` 分支](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/tree/plugin) 的官方 MCP Apps 看板外掛（支援 macOS 13.0+ `arm64` & `x86_64` Universal，0 Token 重新整理，無需重新啟動 Antigravity，重複執行即可更新）：

```bash
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install-plugin.sh | bash
```

或使用 `git` 直接複製安裝：

```bash
git clone --depth 1 -b plugin https://github.com/TakeshiKaneshivo/antigravity-pilot-macos.git ~/.gemini/config/plugins/antigravity-pilot
```

- **解除安裝外掛**：`agy plugin uninstall antigravity-pilot` 或 `rm -rf ~/.gemini/config/plugins/antigravity-pilot`。
- **說明**：未安裝桌面端時，看板中的代理探測預設偵測 `127.0.0.1:7890`；即時工作階段上下文、共享配額池與 52 週用量/帳單功能皆可獨立正常運作。

---

### 桌面端伴侶（Antigravity + Gemini）

#### 系統需求

- **macOS 13.0 (Ventura) 及以上**（支援 Apple Silicon `arm64` 與 Intel `x86_64` Universal；Gemini 程序級 `Network.framework` SOCKS5 代理需 **macOS 14.0+**）
- **Xcode Command Line Tools**（產生/重建本機代理副本時用於重簽署，未安裝可執行 `xcode-select --install`）
- 本機已安裝原版 **`/Applications/Antigravity.app`** 和/或 **`/Applications/Gemini.app`**（Release 套件不含原版應用）

#### Step 1: 下載並安裝 Antigravity Pilot.app

**方式 A：一行腳本安裝（推薦，自動校驗 SHA-256 並免瀏覽器隔離彈窗）**

```bash
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install.sh | bash
```

**方式 B：Homebrew Cask 安裝**

```bash
brew tap TakeshiKaneshivo/antigravity-pilot-macos https://github.com/TakeshiKaneshivo/antigravity-pilot-macos
brew install --cask antigravity-pilot
```

**方式 C：手動下載 DMG**

前往 [Releases](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases) 下載 `Antigravity-Pilot-v0.4.0-macOS13-universal.dmg`（或參考[本機建置與測試](#本機建置與測試)自行編譯），開啟映像檔後將 `Antigravity Pilot.app` 拖入 `Applications`。

> **提示**：應用採用本機 ad-hoc 簽章，若經瀏覽器下載並首次開啟時出現「**已損毀，無法打開**」或「**無法驗證開發者**」，改用方式 A / B 或執行以下指令清除隔離屬性即可：
>
> ```bash
> xattr -cr "/Applications/Antigravity Pilot.app"
> ```

#### Step 2: 設定代理並啟動

開啟 `/Applications/Antigravity Pilot.app`，左側邊欄提供六個原生頁面：**代理概覽**、**即時監控**、**用量與帳單**、**帳號管理**、**應用內外掛**、**進階設定**。

1. 在「代理概覽」頂部左上角選擇目標應用：**Antigravity** 或 **Gemini**（若 Antigravity 版本 `≥ 2.39.0`，介面會提示已原生支援系統代理，可一鍵切換至 Gemini）。
2. 預設即採用 **跟隨系統代理**（自動讀取 macOS 系統 SOCKS5/HTTP 代理）；如需獨立連接埠，切換至 **手動設定**，在「設定方案 / 常用預設」中選擇代理軟體（內建 `Clash 7890`、`Verge 7897`、`Clash 7891`、`Surge 6153`、`v2ray 10808`、`Sing-box 12334`、`SOCKS 1080` 7 組預設），或依需求填寫 Host、連接埠與可選 SOCKS5 使用者名稱/密碼（密碼僅存入 macOS Keychain）。
3. 確認三階健康鏈全綠後，點擊頂部卡片**右上角**的 **重建副本並啟動**（已存在同版本副本時顯示 **儲存並極速啟動**）。如需讓終端機裡的 `agy` CLI 走同一代理，可直接於「核心代理設定」底部網址列右側點擊 **複製 CLI**。

#### Step 3: Dock 單圖示秒開與選單列常駐

1. 代理版 Antigravity 啟動後，右鍵 Dock 上正在執行的圖示 → **「選項 → 在 Dock 中保留」**（可將原版圖示移出 Dock 以免誤點）。
2. 關閉 `Antigravity Pilot` 主視窗後縮入選單列（Dock 僅保留 Antigravity 單圖示），顯示 `② 148K  5h 39%` 等精簡指標（可在「進階設定」依需求開關、左右拖曳排序並切換圖示左/右位置），點擊展開快速浮窗。
3. 設定檔儲存於 `~/Library/Application Support/Antigravity Pilot/config.json`。

---

## 日常使用與維護

### 多帳號管理與四宿主切換

在左側邊欄進入 **帳號管理**，即可於單一帳號庫統一管理 **Desktop**、**IDE**、**CLI** 與 **ACP** 四個宿主：

- **新增與匯入帳號**：支援 **+ OAuth 新增**（可自動開啟瀏覽器，或點擊 **複製登入連結** 於無痕/自訂瀏覽器授權）、**Refresh Token** 直連匯入，以及點擊 **匯入 ▾** 一鍵掃描本機四宿主既有登入狀態，或直接貼上/匯入匯出 JSON 備份。
- **單宿主切換與全部同步**：頂部選擇目標宿主（`Desktop` / `IDE` / `CLI` / `ACP` / `全部`），點擊帳號右側 **`···`** 可執行 **選用至目前宿主**、**同步至全部宿主**、**重新整理額度**、**強制重啟切換** 或 **重設裝置指紋**；右上角提供一鍵 **隱私遮擋** 開關以隱藏信箱。
- **自動輪換與靜默輪詢**：切換至 **自動輪換與守護** 子分頁，**定時靜默配額輪詢** 預設開啟（預設 `15 min`，可選 `5 / 15 / 30 / 60 min`，預設僅輪詢活躍帳號）；**額度耗盡自動輪換** 與 **手動切換同步 CLI** 預設關閉，可依需求開啟並設定觸發閾值、選號策略與偏好模型池。
- **鑰匙圈免重複輸密碼**：首次於 Antigravity `≥ 2.40.0` 切換帳號時若彈出 macOS 鑰匙圈授權，點擊「永遠允許」一次後，Pilot 會快取非敏感範本並以開放 ACL 重建條目，後續切換不再反覆彈窗。

### 圖示切換與自訂圖示

- **切換內建樣式**：在主視窗「應用圖示樣式」可依目標應用分別在 **角標（推薦）**、**原版** 與 **Pilot** 間切換（Gemini 的 Pilot 樣式採用「彩虹抱星貓」圖示；僅作用於對應代理副本，`/Applications/Antigravity Pilot.app` 伴侶始終保持 `PILOT` 圖示以便區分）。
- **自訂 PNG 圖示**：替換倉庫根目錄 `icon.png`、`gemini-pilot-icon.png`（建議 `1024×1024` 透明底、置中 `824×824`、留白 `100 px`）或 `menubar-icon.png`（自訂單色選單列圖示），再執行 `./build.sh` 即可。

### 更新 Pilot 與原版 Antigravity

- **更新 Antigravity Pilot 本體**：點擊左側邊欄底部版本號可開啟軟體更新浮窗，支援自動偵測 GitHub Releases、直連/代理雙路由下載 DMG 並校驗 SHA-256 後原地替換重新啟動。
- **更新原版 `/Applications/Antigravity.app`**：副本已停用會因簽章差異報錯的內建 Squirrel 更新器，改為由 Pilot 經本機代理檢查官方來源。點擊 **一鍵更新原版並重建** 即可完成 SHA-512 與 Google 簽章校驗並原子替換重建；當原版更新（含手動更新）時，Pilot 還會傳送原生 macOS 通知提醒重建。

### 儲存清理、設定備份與診斷

- 於 **進階設定 → 通道摘要與副本維護** 展開區中提供 **清理快取**（嚴格掃描白名單無狀態快取，僅呼叫系統垃圾桶遷移並支援一鍵原位還原）、**備份與恢復**（匯出/匯入設定與 `custom_pricing.json`，不含鑰匙圈密碼）及 **匯出診斷包**（自動脫敏路徑與隱私欄位）。

### 停止背景程序

通常使用 `Cmd + Q` 或從選單列結束即可；若需清理殘留子程序（含 Helper 程序），可在倉庫目錄執行：

```bash
./stop-antigravity-proxy.sh
```

### 解除安裝與清理

- **僅解除安裝單一代理副本**：在「代理概覽」主按鈕右側點擊 **`⋯` → 解除安裝代理副本…**，即可僅將對應的隔離副本（`Antigravity-Pilot.app` 或 `Gemini-Pilot.app`）移入垃圾桶，不影響原版應用、登入狀態與 Pilot 監控功能。
- **完整解除安裝 Antigravity Pilot**：
1. 若安裝了應用內看板，可在 **應用內外掛** 分頁點擊 **解除安裝**。
2. 結束 Antigravity 與選單列中的 Antigravity Pilot，取消固定 Dock 圖示並刪除 `/Applications/Antigravity Pilot.app`。
3. 清理使用者空間隔離目錄（原版 `/Applications/Antigravity.app` 與 `/Applications/Gemini.app` 全程未受任何修改）：

```bash
rm -rf "$HOME/Library/Application Support/Antigravity Pilot"
rm -rf "$HOME/Library/Application Support/Antigravity Proxy"
rm -rf "$HOME/.gemini/config/plugins/antigravity-pilot"
```

---

## 主要功能實現原理

1. **零侵入隔離副本**：原版 `/Applications/Antigravity.app` 與 `/Applications/Gemini.app` 啟用了 Hardened Runtime 會屏蔽外部動態函式庫注入，因此 Pilot 保持原版唯讀不動，僅於使用者目錄建立隔離的 `Antigravity-Pilot.app` / `Gemini-Pilot.app` 副本（Gemini 副本自動剝離受限 Apple 簽章 Entitlements 與 `embedded.provisionprofile`，並由內而外重簽 `Helpers/`、`XPCServices/`、`PlugIns/`）。
2. **多通道免 TUN、免 Root 代理**：
   - **Antigravity**：由 `libantigravity_proxy.dylib`（`__DATA,__interpose` + `198.18.0.0/15` FakeIP 轉 SOCKS5，支援 RFC 1929 帳密驗證與脫敏日誌）、Go/Node 環境變數及主 Chromium `--proxy-server` 參數協同接管全部程序流量。
   - **Gemini**：由 `libantigravity_proxy.dylib` 在建構函式中透過 macOS 14+ `Network.framework`（`nw_privacy_context_add_proxy(NW_DEFAULT_PRIVACY_CONTEXT, ...)`）向整個程序註冊 SOCKS5 代理（涵蓋 Swift `NWConnection` / `NSURLSession` 並原樣轉發真實網域，無需 Root、不佔 443 連接埠），配合 `HTTPS_PROXY`（涵蓋內嵌 C++ gRPC）與 POSIX `connect()` hook 協同兜底，並依 `NO_PROXY` 規則直連區網 CIDR。
3. **0.1 秒熱更新與單圖示**：`AntigravityProxyLauncher` 讀取外置 `proxy.env`（含驗證憑據時自動設為 `0600` 權限）後原地 `execv()` 拉起主程式；改連接埠或切換代理方案只重寫設定免重簽署，並記錄來源二進位 SHA-256 防止局部重簽後誤判重建。
4. **原生即時監控**：自動探索本機 `~/.gemini/antigravity/daemon/hub_*.json`，透過停用代理的迴環 Connect-RPC 讀取上下文佔用、效能指標、多模型軌跡與模型共享配額池。
5. **增量用量與帳單**：依 `size + mtime` 增量唯讀掃描 Desktop + `agy` CLI + Gemini CLI 工作階段日誌並快取至 `usage_cache.json`（v5，含 24h 節律與 `tool_calls`），結合自動同步的 `pricing-catalog.json`（支援 `custom_pricing.json` 覆寫）精確核算 API 費用、快取實省與 `>200K` 階梯溢價。
6. **官方應用內看板、Hooks 與圖示同步**：透過官方 MCP Apps（SEP-1865）與原生生命週期 `hooks.json` 提供零 JS 注入、0 Token 重新整理的應用內看板及秒級任務通知（配合工作階段樹與子代理執行狀態過濾 Subagent / Swarm 誤報）；切換 Pilot 圖示時同步依 Chromium Pickle 4 位元組對齊更新 `app.asar` 與 `ElectronAsarIntegrity`。
7. **四宿主多帳號切換與免彈窗鑰匙圈同步**：依目標宿主原子同步 SQLite Protobuf 狀態庫、`jetski-standalone-oauth-token`、CLI 憑證與 ACP 設定；針對 Antigravity `≥ 2.40.0` 統一鑰匙圈，先以無密文方式探測條目並快取脫敏後的非敏感範本（`0600`），切換時採用先刪後建並賦予開放 ACL 的策略，避免 macOS 鑰匙圈重複彈窗；所有 OAuth 換票與配額拉取皆自動複用 Pilot 本機代理。

---

## 本機建置與測試

### 編譯與打包

需要 Xcode Command Line Tools（`xcode-select --install`）：

```bash
# 編譯 macOS 13.0+ Universal (arm64 + x86_64) 應用與原生二進位檔（自動啟用 build/.cache 增量快取）
./build.sh

# 日常開發僅編譯本機架構（跳過雙架構組譯，速度更快）
./build.sh --native

# 執行 Web 型別檢查、重編前端看板並打包 .dmg 與 latest.json（輸出 SHA256）
npm --prefix src/McpAppWeb run typecheck && ./build.sh --build-web --dmg

# 打包獨立應用內看板外掛並透過 agy plugin validate --strict 校驗（可選加 --sync-branch plugin）
./scripts/build_plugin_bundle.sh --build-web
```

- **建置參數**：`--native` 僅編本機架構；`--clean` 清除 `build/.cache` 冷重建；`--notes-file <path>` 傳入發佈說明。
- **環境變數**：支援覆寫 `APP_VERSION`（`0.4.0`）、`MIN_MACOS`（`13.0`）、`ARCHS`（`"arm64 x86_64"`）與 `GITHUB_REPO`。

主要產物：`build/Antigravity Pilot.app`、`build/Antigravity-Pilot-v0.4.0-macOS13-universal.dmg`、`build/latest.json`、`build/antigravity-pilot-mcp`、`build/libantigravity_proxy.dylib`、`build/AntigravityProxyLauncher`、`build/test_client`。

### 自動化校驗與本機抓包測試

```bash
# 非 UI 原生冒煙測試 & MCP Server 端到端協定測試
"build/Antigravity Pilot.app/Contents/MacOS/AntigravityProxyBuilder" --smoke-test
python3 tests/test_mcp_server.py

# 驗證 FakeIP 分配與 SOCKS5 ATYP=0x03 網域轉發（於兩個終端機依序執行；支援可選 --auth user:pass 驗證 RFC 1929）
./tests/socks5_capture.py 18081
AG_PROXY=socks5://127.0.0.1:18081 AG_PROXY_LOG=1 \
  DYLD_INSERT_LIBRARIES="$PWD/build/libantigravity_proxy.dylib" \
  ./build/test_client login.example.test 443
```

成功時擷取服務會輸出 `captured login.example.test:443`。

---

## 疑難排解

- **提示「已損毀，無法打開」或「無法驗證開發者」**：於終端機執行 `xattr -cr "/Applications/Antigravity Pilot.app"`。
- **點擊重建提示缺少 Xcode 命令列工具**：執行 `xcode-select --install`。
- **診斷鏈提示「非 SOCKS5 連接埠」或「外網未通」**：前者說明填入的是純 HTTP 連接埠，請改用 Clash Mixed Port（如 `7890` / `7897`）或獨立 SOCKS5 連接埠；後者表示連接埠可達但代理節點未能存取 `www.google.com/generate_204`，請檢查代理節點與規則。
- **切換圖示後 Dock 圖示未立即更新**：完全結束 Antigravity 後執行 `killall Dock`。
- **啟動後顯示空白 Electron 頁面（`To run a local app...`）**：結束後在「進階設定」點擊 **強制完整重建副本** 重新同步 `ElectronAsarIntegrity`。
- **原版與代理版無法同時開啟**：兩者共用同一個使用者資料目錄與單一執行個體鎖，直接點擊「代理概覽」主按鈕（**結束並熱重啟** / **結束並重建**）即可自動優雅切換。

---

## 限制

- dylib hook 僅攔截 TCP `connect()`，不處理 UDP/QUIC；SOCKS5 支援無驗證與 RFC 1929 使用者名稱/密碼驗證，暫不支援 GSSAPI 等其他驗證方式。
- 代理位址建議使用數字 IP（如 `127.0.0.1` 或 `[::1]`）或 `localhost`。
- 歷史費用帳單依內建公開 API 參考定價表估算（可在 `~/Library/Application Support/Antigravity Pilot/custom_pricing.json` 覆寫），不代表實際訂閱扣費。
- `Antigravity Pilot.app` 目前採用本機 ad-hoc 簽章；公開散布時建議進一步使用 Developer ID 簽章與公證。

---

## 致謝與授權條款

- [OkamiFeng/mac-antigravity-proxy-dylib](https://github.com/OkamiFeng/mac-antigravity-proxy-dylib)：本專案最初基於該專案的早期版本演進與重構而來，感謝原作者在 macOS dylib 代理注入與簽章流程上的開創性工作。
- [yuaotian/antigravity-proxy](https://github.com/yuaotian/antigravity-proxy)：感謝 Windows 版本的 DLL 注入代理攔截思路啟發（本專案在 macOS 上採用 `DYLD_INSERT_LIBRARIES` 注入 dylib 實作）。
- [OpsinTech/AntigravityProxyLauncher](https://github.com/OpsinTech/AntigravityProxyLauncher)：感謝在 macOS Gemini.app 代理與重簽署差異分析上的參考啟發。
- [lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager)：感謝在 Antigravity 多帳號憑證結構、四宿主切換與 macOS 統一鑰匙圈 ACL 處理上的參考啟發。

MIT License。詳見 [LICENSE](LICENSE)。

---

## 聯絡與合作

商務合作請聯繫：[takeshikaneshivo@gmail.com](mailto:takeshikaneshivo@gmail.com)
