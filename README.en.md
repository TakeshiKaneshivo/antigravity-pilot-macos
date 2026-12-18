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
  <a href="README.md">简体中文</a> | <a href="README.zh-Hant.md">繁體中文</a> | <strong>English</strong> | <a href="README.ru.md">Русский</a>
</p>

A **zero-intrusion**, 100% native macOS companion for **Antigravity & Gemini**. Route Antigravity and Google Gemini Desktop through your local proxy without enabling Clash TUN mode, root daemons, or modifying `/Applications/Antigravity.app` or `/Applications/Gemini.app`, while getting native multi-account management & auto-rotation, live context monitoring, shared quota pools, token usage billing, and an official in-app dashboard.

> [!NOTE]
> **Project Unarchived & Back in Active Development**: While **Antigravity `≥ 2.39.0`** now natively supports following the macOS system proxy without TUN, **Google Gemini macOS Desktop (`/Applications/Gemini.app`)** still requires TUN mode. We have unarchived the project and added **zero-intrusion, root-free TUN-free proxy support for Gemini**:
>
> - **Gemini No-TUN Proxy (Zero-Root)**: Switch between `Antigravity` and `Gemini` right from the top bar of **Proxy Overview**. Reuses our isolated runtime copy design with macOS 14+ `Network.framework` process-wide SOCKS5 proxy (`NW_DEFAULT_PRIVACY_CONTEXT`) + `HTTPS_PROXY` + POSIX hook — never modifies `/Applications/Gemini.app` and never touches TCC permissions or Keychain.
> - **Antigravity `≥ 2.39.0` & Desktop Companion**: Automatically detects Antigravity `≥ 2.39.0` and displays a native-proxy notice, while keeping desktop-exclusive features (**4-host multi-account switching & quota guardian**, **menu bar live metrics & launch at login**, **automatic sleep prevention while running**, and **native macOS notifications**).
> - **Monitor & Billing Plugin Only**: You can also install the standalone **[`plugin` branch](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/tree/plugin)** in-app dashboard directly without installing the desktop app.

---

## Screenshots

<table>
  <tr>
    <td align="center" width="33.3%">
      <img src="docs/screenshots/proxy-overview.png" width="100%" alt="Antigravity Pilot - Proxy Overview">
      <br><sub>Proxy Overview (3-Stage Health & Hot Update)</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/screenshots/live-monitor.png" width="100%" alt="Antigravity Pilot - Live Monitor">
      <br><sub>Live Monitor (Context Gauge & Quota Pools)</sub>
    </td>
    <td align="center" width="33.3%">
      <img src="docs/screenshots/usage-billing.png" width="100%" alt="Antigravity Pilot - Usage & Billing">
      <br><sub>Usage & Billing (20-Week Heatmap & Cost)</sub>
    </td>
  </tr>
</table>

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/screenshots/in-app-monitor.png" width="100%" alt="Antigravity In-App MCP Live Monitor">
      <br><sub>In-App MCP Dashboard · Live Monitor (Proxy Probe & Context / Quotas)</sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/screenshots/in-app-plugin.png" width="100%" alt="Antigravity In-App MCP Usage & Billing">
      <br><sub>In-App MCP Dashboard · Usage & Billing (1-Year Heatmap & Cost)</sub>
    </td>
  </tr>
</table>

---

## Zero-Intrusion Design

| Dimension | Antigravity Pilot for macOS |
| :--- | :--- |
| **Original App** | `/Applications/Antigravity.app` & `/Applications/Gemini.app` stay **read-only with zero injection** (no TCC/Keychain resets); Antigravity is only replaced atomically with a verified official Google-signed bundle if you click **Update & Rebuild** |
| **Proxy Routing** | **No-TUN, Zero-Root Targeted Routing**: Proxies only the target app and its helpers while bypassing LAN CIDRs directly; Gemini uses macOS `Network.framework` process-wide SOCKS5 + `HTTPS_PROXY` + POSIX hook with no root daemon |
| **Telemetry** | **Zero JS Injection, Zero CDP**: Native SwiftUI reads local daemon RPC and transcript logs |
| **In-App Dashboard** | **Official MCP Apps (SEP-1865)**: Installed in user plugin space; works in both Original and Pilot |
| **Uninstall** | Isolated under `~/Library/Application Support/Antigravity Pilot/` and `~/.gemini/config/plugins/antigravity-pilot/` for a clean rollback |

---

## Key Features

- **4-Host Multi-Account Management & Auto-Rotation (New in v0.4.0)**: Unified **Accounts** tab managing **Desktop / IDE / CLI / ACP** credentials with dual-window (`5h` / `7d`) Gemini & Claude quota bars, per-account device fingerprint isolation, and one-click Sync to All Hosts. Supports browser OAuth (auto-open or Copy Login Link for incognito/custom browsers), direct Refresh Token import, local 4-host discovery, and lenient JSON paste/file import & export. Eliminates repeated macOS Keychain password prompts via metadata-only checks, `0600` stripped template caching, and open-ACL writes. Includes opt-in quota-exhaustion auto-rotation (off by default), silent background quota polling (on by default at 15 min; 5/15/30/60 min), and one-click privacy masking.
- **Antigravity + Gemini Dual-Target No-TUN Proxy & 0.1s Hot-Update**: Switch between `Antigravity` and `Gemini` in the top bar with automatic Antigravity `≥ 2.39.0` native-proxy detection; defaults to **Follow macOS System Proxy** (`SCDynamicStore`), and also supports manual multi-profile presets (7 built-in presets), RFC 1929 SOCKS5 username/password auth (Keychain-backed), shell proxy conflict detection, inline `agy` CLI proxy export copy, IPv4/IPv6, and `NO_PROXY` LAN bypass—with instant port/profile changes without rebuilding.
- **3-Stage Health Check & Conflict Guard**: Live probe for TCP reachability, SOCKS5 handshake (including RFC 1929 auth), and `generate_204` latency; validates the proxy before prompting and gracefully quitting running instances.
- **100% Native Live Monitor & Privacy Masking**: Expands Context Breakdown by default and tracks the `>200K` tier mark, compaction count, multi-model traces, step filters (anomalies / low cache / `>200K`), TTFT, generation speed, and dual-window (`5h` / `7d`) quota pools, with global one-click privacy masking.
- **Usage Heatmap, Deep Telemetry & Cost Ranking**: 20-week heatmap, 14-day trend & 24h hourly rhythm toggle, Agent tool-call matrix (`tool_calls`), Project workspace drilldown, and Desktop + `agy` CLI + Gemini CLI source filtering with cache savings and `>200K` tiered premium analysis (synced with 4 Morandi palettes to the in-app dashboard).
- **Long-Task Guardian & Smart Notifications**: 6 independent toggles in **Settings**: IOKit idle-sleep prevention while running (display may sleep), task complete/error (with 3-layer Subagent/Swarm child-task filtering), input/approval needed, quota pool recovery, and low-quota (`≤20%`) alert enabled by default, plus opt-in high-context alert (`≥80%` / `>200K`, off by default) via instant `hooks.json` + polling fallback.
- **Dual-View Menu Bar & In-App Plugin**: Minimizes to the menu bar with per-item toggles, drag-to-reorder metrics, left/right Pilot icon placement, GUI-clickable **Live / Today** views (profile quick-switch, today's cache hit rate, 24h mini rhythm), native update alerts, and an embedded 0-token in-app dashboard.
- **Safe Maintenance & 4 Languages**: Opt-in persistent local code signing (preserves macOS folder permissions across rebuilds), allowlisted Trash-based cache cleanup with one-click restore, config backup/restore, redacted diagnostics export, direct/proxy SHA-256 self-updates, per-target 3 copy icon styles (Badged / Original / Pilot, with Rainbow Star-Holding Cat for Gemini), and 4-language UI (`简体中文` / `繁體中文` / `English` / `Русский`).

---

## Table of Contents

- [Screenshots](#screenshots)
- [Zero-Intrusion Design](#zero-intrusion-design)
- [Key Features](#key-features)
- [Quick Start](#quick-start)
  - [Standalone In-App Dashboard Plugin](#standalone-in-app-dashboard-plugin)
  - [Desktop App Companion (Antigravity + Gemini)](#desktop-app-companion-antigravity--gemini)
- [Daily Usage & Maintenance](#daily-usage--maintenance)
- [How It Works](#how-it-works)
- [Build from Source & Local Test](#build-from-source--local-test)
- [Troubleshooting](#troubleshooting)
- [Limitations](#limitations)
- [Credits & License](#credits--license)
- [Contact](#contact)

---

## Quick Start

### Standalone In-App Dashboard Plugin

No `Antigravity Pilot.app` required — install or update the official MCP Apps dashboard plugin from the standalone [`plugin` branch](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/tree/plugin) with one command (macOS 13.0+ `arm64` & `x86_64` Universal, 0-token refreshes, zero restart):

```bash
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install-plugin.sh | bash
```

Or clone directly with `git`:

```bash
git clone --depth 1 -b plugin https://github.com/TakeshiKaneshivo/antigravity-pilot-macos.git ~/.gemini/config/plugins/antigravity-pilot
```

- **Uninstall plugin**: `agy plugin uninstall antigravity-pilot` or `rm -rf ~/.gemini/config/plugins/antigravity-pilot`.
- **Notes**: Without the desktop app installed, the proxy probe defaults to `127.0.0.1:7890`; live session context, shared quota pools, and the 52-week usage & billing dashboard all work independently.

---

### Desktop App Companion (Antigravity + Gemini)

#### System Requirements

- **macOS 13.0 (Ventura) or later** (Apple Silicon `arm64` and Intel `x86_64` Universal; Gemini process-wide `Network.framework` SOCKS5 proxy requires **macOS 14.0+**)
- **Xcode Command Line Tools** (used for local `codesign` when creating/rebuilding the proxy copy; run `xcode-select --install` if needed)
- Original **`/Applications/Antigravity.app`** and/or **`/Applications/Gemini.app`** installed (Releases do not bundle Google's apps)

#### Step 1: Download and Install Antigravity Pilot.app

**Option A: One-line installer (recommended — verifies SHA-256 and avoids Gatekeeper quarantine prompts)**

```bash
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install.sh | bash
```

**Option B: Homebrew Cask**

```bash
brew tap TakeshiKaneshivo/antigravity-pilot-macos https://github.com/TakeshiKaneshivo/antigravity-pilot-macos
brew install --cask antigravity-pilot
```

**Option C: Manual DMG download**

Download `Antigravity-Pilot-v0.4.0-macOS13-universal.dmg` from [Releases](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases) (or see [Build from Source & Local Test](#build-from-source--local-test)), open the DMG, and drag `Antigravity Pilot.app` into `Applications`.

> **Note**: Because the app is ad-hoc signed, if macOS reports **"is damaged and can't be opened"** or **"cannot be verified"** after a browser download, use Option A / B or clear quarantine in Terminal:
>
> ```bash
> xattr -cr "/Applications/Antigravity Pilot.app"
> ```

#### Step 2: Configure Proxy and Launch

Open `/Applications/Antigravity Pilot.app` to access six native tabs: **Proxy Overview**, **Live Monitor**, **Usage & Billing**, **Accounts**, **In-App Plugin**, and **Settings**.

1. Pick your target app at the top-left of **Proxy Overview**: **Antigravity** or **Gemini** (if Antigravity is `≥ 2.39.0`, Pilot shows a notice that it natively supports system proxy with a one-click jump to Gemini).
2. **Follow System Proxy** is enabled by default (automatically reads active macOS SOCKS5/HTTP proxy settings). To configure custom ports or auth, switch to **Manual**, choose or create a **Profile** / **Preset** (`Clash 7890`, `Verge 7897`, `Clash 7891`, `Surge 6153`, `v2ray 10808`, `Sing-box 12334`, or `SOCKS 1080`), and optionally add SOCKS5 username/password credentials (stored in macOS Keychain).
3. Once the 3-stage health chain turns green, click **Build & Launch** (or **Save & Quick Launch** when a matching copy exists) at the **top-right** of the hero card. To use the same proxy with `agy` CLI in Terminal, click **Copy CLI** inside the bottom address strip of **Core Proxy Settings**.

#### Step 3: Single-Icon Dock Launch & Menu Bar Companion

1. Once the proxied Antigravity opens, right-click its running Dock icon → **Options → Keep in Dock** (unpin the original icon to avoid launching it by mistake).
2. Closing `Antigravity Pilot` minimizes it to the menu bar (keeping only Antigravity in the Dock), showing compact metrics like `② 148K  5h 39%` (toggle, drag-reorder, and switch icon left/right in **Settings**) with a quick popover.
3. Configuration is saved at `~/Library/Application Support/Antigravity Pilot/config.json`.

---

## Daily Usage & Maintenance

### Multi-Account Management & 4-Host Switching

Open **Accounts** from the sidebar to manage **Desktop**, **IDE**, **CLI**, and **ACP** credentials from a single vault:

- **Add & Import Accounts**: Use **+ Add OAuth** (auto-open default browser or **Copy Login Link** for incognito/custom browsers), direct **Refresh Token** import, or click **Import ▾** to scan local 4-host installs and paste/import/export JSON backups.
- **Per-Host Switching & Sync All**: Pick a target host (`Desktop` / `IDE` / `CLI` / `ACP` / `All`) in the top bar and open **`···`** on any account to **Switch for Host**, **Sync to All Hosts**, **Refresh Quota**, **Force Restart Switch**, or **Reset Device Fingerprint**. Toggle the **Privacy** button on the host bar to mask email addresses.
- **Auto-Rotate & Silent Polling**: Under the **Auto-Rotate** sub-tab, **Silent Quota Polling** is enabled by default (`15 min`; supports `5 / 15 / 30 / 60 min` and active-only polling), while **Auto-Rotate on Exhaustion** and **Sync CLI on Manual Switch** default off and can be opted into with custom thresholds, strategies, and model pool preferences.
- **Zero-Prompt Keychain Switching**: On Antigravity `≥ 2.40.0`, if macOS prompts for Keychain access on your very first switch, click **Always Allow** once — Pilot caches a stripped non-secret template and writes open-ACL entries so subsequent switches require no password prompt.

### Icon Switching & Custom Icons

- **Built-in Styles**: Switch anytime per target between **Badged (Rec.)**, **Original**, and **Pilot** in **App Icon Style** (Gemini Pilot uses the Rainbow Star-Holding Cat icon; applies only to the proxy copy while `/Applications/Antigravity Pilot.app` always keeps the `PILOT` icon).
- **Custom PNG Icon**: Replace `icon.png`, `gemini-pilot-icon.png` (recommended `1024×1024` transparent canvas, `824×824` centered squircle, `100 px` padding), or `menubar-icon.png` (monochrome menu bar icon) in the repo root and run `./build.sh`.

### Updating Pilot & Original Antigravity

- **Updating Antigravity Pilot**: Click the version badge at the bottom of the sidebar to check GitHub Releases, download the DMG over direct/proxy routes, verify SHA-256, and update in place.
- **Updating Original `/Applications/Antigravity.app`**: The copy disables Squirrel's failing updater; instead, Pilot checks Google's feed over your proxy. Click **Update & Rebuild** to verify SHA-512 + Google's signature and atomically update & rebuild; Pilot also sends native macOS notifications whenever the original app updates.

### Cache Cleanup, Config Backup & Diagnostics

- Under **Settings → Channel Summary & Maintenance**, you can run **Clean Cache** (moves strictly allowlisted stateless caches to macOS Trash with one-click restore), **Backup & Restore** (`config.json` + `custom_pricing.json`, excluding Keychain secrets), and **Export Diagnostics** (redacted paths & privacy fields).

### Stop Background Processes

Quitting via `Cmd + Q` or the menu bar normally exits cleanly. To stop any lingering processes (including Helpers):

```bash
./stop-antigravity-proxy.sh
```

### Uninstall

- **Remove a single runtime copy only**: Click **`⋯` → Uninstall Copy…** next to the primary button in **Proxy Overview** to move only `Antigravity-Pilot.app` or `Gemini-Pilot.app` to Trash while keeping original apps, sign-in sessions, and Pilot monitoring intact.
- **Full uninstall**:
1. If installed, click **Uninstall** on the **In-App Plugin** tab.
2. Quit Antigravity and the Antigravity Pilot menu bar item, unpin the Dock icon, and delete `/Applications/Antigravity Pilot.app`.
3. Remove isolated user-space directories (original `/Applications/Antigravity.app` and `/Applications/Gemini.app` stay completely untouched):

```bash
rm -rf "$HOME/Library/Application Support/Antigravity Pilot"
rm -rf "$HOME/Library/Application Support/Antigravity Proxy"
rm -rf "$HOME/.gemini/config/plugins/antigravity-pilot"
```

---

## How It Works

1. **Zero-Intrusion Isolated Copy**: `/Applications/Antigravity.app` and `/Applications/Gemini.app` use Hardened Runtime and block external dylib injection, so Pilot keeps them read-only and creates isolated user-space copies (`Antigravity-Pilot.app` / `Gemini-Pilot.app`) with merged entitlements and local ad-hoc re-signing (for Gemini, restricted Apple entitlements and `embedded.provisionprofile` are stripped and `Helpers/`, `XPCServices/`, and `PlugIns/` are re-signed inside-out).
2. **Multi-Channel No-TUN, Zero-Root Proxy**:
   - **Antigravity**: `libantigravity_proxy.dylib` (`__DATA,__interpose` + `198.18.0.0/15` FakeIP over SOCKS5 with RFC 1929 auth and redacted logs), Go/Node env vars, and primary Chromium `--proxy-server` flags work together.
   - **Gemini**: `libantigravity_proxy.dylib` registers a process-wide SOCKS5 proxy via macOS 14+ `Network.framework` (`nw_privacy_context_add_proxy(NW_DEFAULT_PRIVACY_CONTEXT, ...)`) inside its constructor — covering Swift `NWConnection` / `NSURLSession` with real domain forwarding, zero root privileges, and no port-443 daemon — paired with `HTTPS_PROXY` (for embedded C++ gRPC) and the POSIX `connect()` hook, while bypassing LAN CIDRs via `NO_PROXY`.
3. **0.1s Hot-Update & Single Dock Icon**: `AntigravityProxyLauncher` reads external `proxy.env` (locked to `0600` permissions when auth credentials are present) and replaces itself via `execv()`, so port or profile edits only rewrite config without re-signing, while source SHA-256 hashes prevent false rebuilds after ad-hoc `codesign`.
4. **Native Live Telemetry**: Discovers `~/.gemini/antigravity/daemon/hub_*.json` and queries proxy-free loopback Connect-RPC for context usage, performance metrics, multi-model traces, and shared quota pools.
5. **Incremental Usage & Cost Estimates**: Incrementally scans Desktop + `agy` CLI + Gemini CLI session logs read-only into `usage_cache.json` (v5, including 24h hourly rhythm and `tool_calls`) by `size + mtime` and computes API costs, cache savings, and `>200K` tiered premiums via auto-synced `pricing-catalog.json` (overridable via `custom_pricing.json`).
6. **Official In-App Dashboard, Hooks & ASAR Sync**: Serves a zero-JS, 0-token-refresh dashboard via official MCP Apps (SEP-1865) alongside native lifecycle `hooks.json` for instant task alerts (filtering Subagent/Swarm child completions via conversation hierarchy & running-child checks), and updates `app.asar` + `ElectronAsarIntegrity` with 4-byte Chromium Pickle alignment when applying the Pilot icon.
7. **4-Host Multi-Account Switching & Zero-Prompt Keychain Sync**: Atomically updates host-specific SQLite Protobuf stores, `jetski-standalone-oauth-token`, CLI credentials, and ACP configs. For Antigravity `≥ 2.40.0` unified Keychain entries, Pilot checks entry existence without reading secrets, caches a stripped non-secret envelope template (`0600`), and replaces entries with delete + open-ACL add to avoid repeated macOS password prompts; all OAuth exchanges and quota polls reuse Pilot's local proxy.

---

## Build from Source & Local Test

### Build & Package

Xcode Command Line Tools are required (`xcode-select --install`):

```bash
# Build macOS 13.0+ Universal (arm64 + x86_64) app & native binaries (incremental build/.cache enabled)
./build.sh

# Fast incremental build for the host architecture only during local development
./build.sh --native

# Typecheck web dashboard, rebuild HTML bundle, and package .dmg + latest.json (prints SHA256)
npm --prefix src/McpAppWeb run typecheck && ./build.sh --build-web --dmg

# Package standalone in-app dashboard plugin and run `agy plugin validate --strict` (optionally add `--sync-branch plugin`)
./scripts/build_plugin_bundle.sh --build-web
```

- **Build flags**: `--native` builds for host arch only; `--clean` wipes `build/.cache` for a cold rebuild; `--notes-file <path>` supplies release notes.
- **Env overrides**: `APP_VERSION` (`0.4.0`), `MIN_MACOS` (`13.0`), `ARCHS` (`"arm64 x86_64"`), and `GITHUB_REPO`.

Outputs: `build/Antigravity Pilot.app`, `build/Antigravity-Pilot-v0.4.0-macOS13-universal.dmg`, `build/latest.json`, `build/antigravity-pilot-mcp`, `build/libantigravity_proxy.dylib`, `build/AntigravityProxyLauncher`, `build/test_client`.

### Automated Checks & Local SOCKS5 Test

```bash
# Native non-UI smoke tests & MCP server E2E tests
"build/Antigravity Pilot.app/Contents/MacOS/AntigravityProxyBuilder" --smoke-test
python3 tests/test_mcp_server.py

# Verify FakeIP allocation and SOCKS5 ATYP=0x03 domain forwarding (two terminals; supports optional --auth user:pass for RFC 1929)
./tests/socks5_capture.py 18081
AG_PROXY=socks5://127.0.0.1:18081 AG_PROXY_LOG=1 \
  DYLD_INSERT_LIBRARIES="$PWD/build/libantigravity_proxy.dylib" \
  ./build/test_client login.example.test 443
```

When working properly, the capture server prints `captured login.example.test:443`.

---

## Troubleshooting

- **macOS reports "is damaged" or "cannot be verified"**: Run `xattr -cr "/Applications/Antigravity Pilot.app"`.
- **Prompted for Xcode Command Line Tools**: Run `xcode-select --install`.
- **Health chain reports "Not SOCKS5" or "No Internet"**: **Not SOCKS5** means the port returned HTTP instead of a SOCKS5 greeting—use a Clash mixed port (`7890` / `7897`) or dedicated SOCKS5 port; **No Internet** means `www.google.com/generate_204` failed through your proxy node.
- **Dock icon doesn't update after toggling icon style**: Quit Antigravity and run `killall Dock`.
- **Blank Electron screen on launch (`To run a local app...`)**: Quit and click **Force Full Rebuild** in **Settings** to re-sync `ElectronAsarIntegrity`.
- **Original app won't open alongside Pilot**: They share the same user-data directory and single-instance lock; click the primary button (**Quit & Restart** / **Quit & Rebuild**) in **Proxy Overview** to switch cleanly.

---

## Limitations

- The dylib hook only intercepts TCP `connect()` (not UDP/QUIC); SOCKS5 supports no-auth and RFC 1929 username/password auth (other auth methods like GSSAPI are not supported).
- Numeric IP addresses (e.g. `127.0.0.1` or `[::1]`) or `localhost` are recommended for the proxy host.
- Historical billing figures are estimates based on public API pricing (overridable via `~/Library/Application Support/Antigravity Pilot/custom_pricing.json`), not actual subscription charges.
- `Antigravity Pilot.app` is ad-hoc signed; Developer ID signing and notarization are recommended for public distribution.

---

## Credits & License

- [OkamiFeng/mac-antigravity-proxy-dylib](https://github.com/OkamiFeng/mac-antigravity-proxy-dylib): Antigravity Pilot originally evolved from an early version of this project. Thanks to the original author for the pioneering macOS dylib proxy injection and re-signing workflow.
- [yuaotian/antigravity-proxy](https://github.com/yuaotian/antigravity-proxy): Inspired the network hooking approach (Windows DLL injection vs. `DYLD_INSERT_LIBRARIES` dylib injection on macOS).
- [OpsinTech/AntigravityProxyLauncher](https://github.com/OpsinTech/AntigravityProxyLauncher): Referenced for macOS `Gemini.app` proxy and re-signing research.
- [lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager): Referenced for Antigravity multi-account credential formats, 4-host switching, and macOS unified Keychain ACL handling.

MIT License. See [LICENSE](LICENSE).

---

## Contact

For business inquiries & collaboration: [takeshikaneshivo@gmail.com](mailto:takeshikaneshivo@gmail.com)
