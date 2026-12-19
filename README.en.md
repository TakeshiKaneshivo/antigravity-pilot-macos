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
  <a href="README.md">简体中文</a> | <a href="README.zh-Hant.md">繁體中文</a> | <strong>English</strong> | <a href="README.ru.md">Русский</a>
</p>

<p align="center">
  <a href="#screenshots">Screenshots</a> ·
  <a href="#zero-intrusion-design">Zero-Intrusion</a> ·
  <a href="#mode-comparison">Modes</a> ·
  <a href="#key-features">Features</a> ·
  <a href="#quick-start">Quick Start</a> ·
  <a href="#daily-usage--maintenance">Maintenance</a> ·
  <a href="#how-it-works">How It Works</a> ·
  <a href="#build-from-source--local-test">Build &amp; Test</a> ·
  <a href="#troubleshooting">Troubleshooting</a> ·
  <a href="#credits--license">Credits</a>
  <br><sub>
    <a href="#standalone-in-app-dashboard-plugin">Plugin Only</a> ·
    <a href="#proxy-routing--official-updates">Proxy &amp; Updates</a> ·
    <a href="#4-host-multi-account-management--guardian-v040">Accounts</a> ·
    <a href="#live-monitor--usage-billing">Monitor &amp; Billing</a> ·
    <a href="#guardian-notifications--menu-bar">Guardian &amp; Menu Bar</a> ·
    <a href="#local-data--paths">Data Paths</a>
  </sub>
</p>

Zero-intrusion native macOS companion for **Antigravity & Gemini**: TUN-free, root-free local proxying without touching original apps, plus 4-host multi-account switching, verified official updates, live monitoring, billing, and an in-app MCP dashboard.

> [!NOTE]
> **Antigravity `≥ 2.39.0`** follows the macOS system proxy natively; **Gemini Desktop** still needs TUN, so Pilot stays actively maintained with root-free proxy + Omaha v3.1 updates (macOS 14.0+). Need only the dashboard? Install the [`plugin` branch](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/tree/plugin).

---

## Screenshots

<table>
  <tr>
    <td align="center" width="50%"><img src="docs/screenshots/proxy-overview.jpg" width="100%" alt="Proxy Overview (Gemini)"><br><sub>Proxy Overview · Gemini</sub></td>
    <td align="center" width="50%"><img src="docs/screenshots/accounts.jpg" width="100%" alt="Accounts"><br><sub>Accounts · 4 Hosts & 5h/7d Quotas</sub></td>
  </tr>
  <tr>
    <td align="center" width="50%"><img src="docs/screenshots/live-monitor.jpg" width="100%" alt="Live Monitor"><br><sub>Live Monitor · Context & Quota Pools</sub></td>
    <td align="center" width="50%"><img src="docs/screenshots/usage-billing.jpg" width="100%" alt="Usage & Billing"><br><sub>Usage & Billing · 20-Week Heatmap</sub></td>
  </tr>
  <tr>
    <td align="center" width="50%"><img src="docs/screenshots/in-app-monitor.png" width="100%" alt="In-App Live Monitor"><br><sub>In-App MCP · Live Monitor</sub></td>
    <td align="center" width="50%"><img src="docs/screenshots/in-app-plugin.jpg" width="100%" alt="In-App Usage & Billing"><br><sub>In-App MCP · Usage & Billing</sub></td>
  </tr>
</table>

---

## Zero-Intrusion Design

| Area | Design |
| :--- | :--- |
| **Original Apps** | Read-only, zero injection, no TCC/Keychain resets; replaced atomically only on explicit update after **SHA-512 (AG) / SHA-256 (Gemini)** + Google signature check |
| **Proxy Routing** | TUN-free, root-free routing for target processes only; LAN CIDRs bypass directly |
| **Dashboard** | Zero JS injection, zero CDP — native RPC/log reader + official **MCP Apps (SEP-1865)** |
| **Uninstall** | Isolated in `~/Library/Application Support/Antigravity Pilot/` and `~/.gemini/config/plugins/antigravity-pilot/` |

---

## Mode Comparison

| Capability | Plugin Only (`plugin` branch) | Antigravity (`≥ 2.39.0`) | Gemini (`macOS 14.0+`) |
| :--- | :---: | :---: | :---: |
| **TUN-Free Proxy** | — | Native (Pilot copy optional) | **Requires Pilot copy** |
| **Verified Official Updates** | — | SHA-512 + Google sig | Omaha v3.1 + SHA-256 |
| **4-Host Accounts / Rotation** | — | ✅ | — |
| **Monitor / Quotas / Billing** | ✅ (52-week) | ✅ (20-week + 52-week plugin) | — |
| **Menu Bar / Sleep / Alerts** | `hooks.json` w/ desktop app | ✅ | Update alerts only |

---

## Key Features

### Proxy Routing & Official Updates
- **Dual-Target TUN-Free Proxy**: Top-bar `Antigravity` / `Gemini` switcher (auto-detects AG `≥ 2.39.0`); defaults to Follow System, plus manual Profiles, 7 presets, IPv4/IPv6, RFC 1929 auth, shell conflict detection, `agy` CLI export copy, and `NO_PROXY` bypass with 0.1s hot update.
- **3-Stage Probe & Updates**: Live `TCP → SOCKS5 → generate_204` + ENV check; disables Squirrel in copies and runs verified updates/rebuilds for **AG (SHA-512)** and **Gemini (Omaha v3.1 + multi-mirror SHA-256 + cohort)**.

### 4-Host Multi-Account Management & Guardian (v0.4.0)
- **Unified 4-Host Vault**: **Desktop / IDE / CLI / ACP**, `5h`/`7d` quota pools, filter/sort, device fingerprint isolation, and Sync to All Hosts.
- **Import & Backup**: Browser OAuth (standard & **Enterprise GCP**, Copy Login Link), Refresh Token, local 4-host scan, and lenient JSON import/export (**Antigravity-Manager** compatible, strips code fences).
- **Zero-Prompt & Guardian**: AG `≥ 2.40.0` unified Keychain template cache (`0600`) + open-ACL (`-A`) write; silent polling defaults on (`15 min`, `5/15/30/60`, active only); auto-rotation & CLI sync default off; global privacy mask toggle.

### Live Monitor & Usage Billing
- **Live Monitor**: Context Breakdown expanded by default, `>200K` line, compaction count, multi-model traces, step filters, TTFT, tok/s, and `5h`/`7d` pools.
- **Usage & Billing**: 20-week / 52-week heatmaps, 14-day trend, 24h rhythm, `tool_calls`, project drilldown, and Desktop + `agy` CLI + Gemini CLI sources; **4 dimensions (Model / Project / Session / Tool)** by Cost/Tokens with cache savings, `>200K` premiums, and **3 Morandi + 1 Classic Vibrant** palettes.

### Guardian, Notifications & Menu Bar
- **Guardian & Alerts**: **6 core toggles** (IOKit idle-sleep prevention, task complete/error w/ Subagent/Swarm filtering, approval needed, quota recovery `≤20%→≥80%`, low quota `≤20%` default on; high context `≥80%`/`>200K` default off) + **1 conditional background-only toggle** + permission shortcut + `hooks.json`.
- **Menu Bar & Login Item**: Per-item toggles, drag-reorder, icon left/right, `SMAppService` launch at login, and clickable **Live / Today** popover (profile quick-switch, cache rate, 24h mini rhythm).

### In-App Plugin & Safe Maintenance
- **MCP Dashboard**: SEP-1865 one-click install, 0-token 5s refresh, zero restart.
- **Maintenance & i18n**: Opt-in persistent self-signing, allowlisted Trash cleanup/restore, backup/restore, redacted diagnostics, SHA-256 self-updates, 3 copy icon styles per target (Gemini Pilot: Star-holding cat), and 4 languages.

---

## Quick Start

### Standalone In-App Dashboard Plugin

No desktop app required (macOS 13.0+ Universal, re-run to update, zero restart):

```bash
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install-plugin.sh | bash
# Or clone with git:
git clone --depth 1 -b plugin https://github.com/TakeshiKaneshivo/antigravity-pilot-macos.git ~/.gemini/config/plugins/antigravity-pilot
```

Uninstall: `agy plugin uninstall antigravity-pilot` or `rm -rf ~/.gemini/config/plugins/antigravity-pilot`. Probes `127.0.0.1:7890` by default without the desktop app.

---

### Desktop App Companion (Antigravity + Gemini)

**Requirements**: macOS 13.0+ (**14.0+** for Gemini proxy) · Xcode CLI Tools (`xcode-select --install`) · `/Applications/Antigravity.app` and/or `/Applications/Gemini.app`.

#### Step 1: Install Antigravity Pilot.app

```bash
# Option A: One-line installer (SHA-256 verified, no Gatekeeper prompt; env: APP_VERSION / INSTALL_DIR / GITHUB_REPO)
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install.sh | bash

# Option B: Homebrew Cask
brew tap TakeshiKaneshivo/antigravity-pilot-macos https://github.com/TakeshiKaneshivo/antigravity-pilot-macos
brew install --cask antigravity-pilot
```

Option C: Download `Antigravity-Pilot-v0.4.0-macOS13-universal.dmg` from [Releases](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases) and drag into `Applications`. If macOS reports "damaged / cannot be verified", run:

```bash
xattr -cr "/Applications/Antigravity Pilot.app"
```

#### Step 2: Configure & Launch

Open Pilot (6 tabs: **Proxy Overview / Live Monitor / Usage & Billing / Accounts / In-App Plugin / Settings**):
1. Pick **Antigravity** or **Gemini** at top-left.
2. **Follow System** is default; Manual mode includes `Clash 7890` / `Verge 7897` / `Clash 7891` / `Surge 6153` / `v2ray 10808` / `Sing-box 12334` / `SOCKS 1080` and optional SOCKS5 auth (Keychain).
3. Once all 3 stages turn green, click **Build & Launch** (or **Save & Launch** if matching copy exists); click **Copy CLI** in the address bar for `agy` CLI env exports.

#### Step 3: Dock & Menu Bar

Right-click the running copy → **Options → Keep in Dock** (unpin original to avoid mistakes). Closing Pilot minimizes to the menu bar; config lives at `~/Library/Application Support/Antigravity Pilot/config.json`.

---

## Daily Usage & Maintenance

- **Accounts**: Under **Accounts**, add via **+ Add OAuth** (standard / Enterprise GCP, **Copy Login Link** for incognito/custom browsers), **Refresh Token**, or **Import ▾** (scan 4 hosts / paste or import/export JSON). Each **`···`** menu offers **Use on `<Host>`**, **Sync to All Hosts**, **Refresh Quota**, **Force Restart Switch**, and **Regenerate Device ID**. Click **Always Allow** once on AG `≥ 2.40.0` to avoid repeat Keychain prompts; auto-rotation on `Desktop ≥ 2.40.0` restarts its window (pick `IDE / CLI` only or disable to avoid interruption).
- **Icons**: Switch **App Icon Style** per target (`Badged` / `Original` / `Pilot` — Gemini Pilot uses Star-holding cat), or replace `icon.png` / `gemini-pilot-icon.png` (1024×1024, 100 px padding) / `menubar-icon.png` and run `./build.sh`.
- **Updates**: Click sidebar version to update **Pilot** (SHA-256 direct/proxy). Both **Antigravity** and **Gemini** (Omaha v3.1 pill + dot) support verified atomic updates + auto-rebuild and native update alerts.
- **Maintenance & Stop**: **Settings → Channel Summary & Maintenance** provides **Clean Cache** (Trash, restorable), **Backup & Restore**, and **Export Diagnostics**. Stop lingering processes (`Antigravity-Pilot.app` & `Gemini-Pilot.app` incl. Helpers/XPC/PlugIns):

```bash
./stop-antigravity-proxy.sh
```

- **Uninstall**: Single copy via **`⋯` → Uninstall Copy…**. Full uninstall:
  1. Click **Uninstall** in **In-App Plugin** (if installed).
  2. Quit Antigravity / Gemini & Pilot, and delete `/Applications/Antigravity Pilot.app`.
  3. Remove user directories (original apps remain untouched):

```bash
rm -rf "$HOME/Library/Application Support/Antigravity Pilot" \
       "$HOME/Library/Application Support/Antigravity Proxy" \
       "$HOME/.gemini/config/plugins/antigravity-pilot"
```

> Optional: If you enabled persistent signing or saved a SOCKS5 password, remove leftover Keychain items and check `security list-keychains -d user`.

### Local Data & Paths

| Path | Purpose |
| :--- | :--- |
| `~/Library/Application Support/Antigravity Pilot/config.json` | Main config (proxy/menu bar/alerts/lang/palette) |
| `~/Library/Application Support/Antigravity Pilot/proxy.env` | Launcher env vars (always `0600`) |
| `~/Library/Application Support/Antigravity Pilot/usage_cache.json` | Incremental usage cache (v5, 24h & `tool_calls`) |
| `~/Library/Application Support/Antigravity Pilot/custom_pricing.json` | Optional custom pricing overrides |
| `~/Library/Application Support/Antigravity Pilot/Accounts/` | Vault (`0700`): `index.json` / `automation.json` / `unified_template.json` (`0600`) |
| `~/Library/Application Support/Antigravity Pilot/Runtime/` | Isolated copies (`Antigravity-Pilot.app` / `Gemini-Pilot.app`) |
| `~/Library/Application Support/Antigravity Pilot/Signing/` | Optional persistent self-signing keychain |
| `~/.gemini/config/plugins/antigravity-pilot/` | MCP Apps plugin & `hooks.json` |

---

## How It Works

1. **Isolated Copy**: Original Hardened Runtime blocks injection, so Pilot leaves originals read-only and re-signs user-space copies (Gemini strips restricted entitlements + `embedded.provisionprofile` and signs `PlugIns/`, `XPCServices/`, `Helpers/` inside-out).
2. **Multi-Channel Proxy**: Antigravity combines `libantigravity_proxy.dylib` (`__DATA,__interpose` + `198.18.0.0/15` FakeIP → SOCKS5), Go/Node env, and Chromium `--proxy-server`; Gemini adds macOS 14+ `Network.framework` (`nw_privacy_context_add_proxy`) + `HTTPS_PROXY` + POSIX hook (`nw_proxy_config_add_excluded_domain` handles `localhost`/`local`/domains; POSIX hook handles CIDRs).
3. **0.1s Hot Update**: `AntigravityProxyLauncher` reads `proxy.env` (always atomically written `0600`) and calls `execv()`, avoiding re-signs on port changes and hashing source binaries to skip redundant rebuilds.
4. **Live Telemetry**: Discovers `~/.gemini/antigravity/daemon/hub_*.json` and queries proxy-free loopback Connect-RPC.
5. **Incremental Billing**: Read-only `size + mtime` scan of Desktop + `agy` CLI + Gemini CLI into `usage_cache.json` v5, priced via `pricing-catalog.json` / `custom_pricing.json`.
6. **Plugin & Icons**: MCP Apps (SEP-1865) with zero JS injection and 0-token refreshes; `hooks.json` filters Subagent/Swarm alerts; Pilot icon updates sync `app.asar` + `ElectronAsarIntegrity`.
7. **4-Host Switching**: Atomically updates SQLite Protobuf, `jetski-standalone-oauth-token`, CLI, and ACP; AG `≥ 2.40.0` uses metadata-only check + `0600` template cache + delete/re-add open ACL (`-A`; `Desktop ≥ 2.40.0` restarts window); OAuth/quotas reuse Pilot's proxy.

---

## Build from Source & Local Test

Requires Xcode Command Line Tools:

```bash
./build.sh                                                                 # Universal incremental (build/.cache)
./build.sh --native                                                        # Host arch only
npm --prefix src/McpAppWeb run typecheck && ./build.sh --build-web --dmg   # Web + DMG + latest.json
./scripts/build_plugin_bundle.sh --build-web                               # Standalone plugin (--sync-branch plugin)
```

- **Flags**: `--dmg` / `--build-web` / `--native` / `--clean` / `--notes-file <path>` / `--sign-identity <id>` (reuses `localSelfSigned` without `--dmg`).
- **Env**: `APP_VERSION` (`0.4.0`), `MIN_MACOS` (`13.0`), `ARCHS` (`"arm64 x86_64"`), `SDKROOT`, `GITHUB_REPO`, `PILOT_CODESIGN_IDENTITY`, `PILOT_CODESIGN_KEYCHAIN`.
- **Outputs**: `build/Antigravity Pilot.app`, `*.dmg`, `latest.json`, `AntigravityProxyBuilder`, `antigravity-pilot-mcp`, `libantigravity_proxy.dylib`, `AntigravityProxyLauncher`, `test_client`.
- **Note**: `prepare-app-copy.sh` / `launch-antigravity-proxy.sh` are Antigravity-only CLI helpers.

```bash
# Smoke tests & MCP E2E
"build/Antigravity Pilot.app/Contents/MacOS/AntigravityProxyBuilder" --smoke-test
python3 tests/test_mcp_server.py

# Local SOCKS5 domain forwarding (two terminals; supports --auth user:pass; prints captured login.example.test:443)
./tests/socks5_capture.py 18081
AG_PROXY=socks5://127.0.0.1:18081 AG_PROXY_LOG=1 \
  DYLD_INSERT_LIBRARIES="$PWD/build/libantigravity_proxy.dylib" ./build/test_client login.example.test 443
```

---

## Troubleshooting

| Symptom | Fix |
| :--- | :--- |
| "Damaged / cannot be verified" | `xattr -cr "/Applications/Antigravity Pilot.app"` |
| Missing Xcode CLI Tools | `xcode-select --install` |
| "Not SOCKS5" / "No Internet" | Use a mixed/SOCKS5 port (`7890`/`7897`); verify node reaches `www.google.com/generate_204` |
| Gemini proxy inactive | `Network.framework` SOCKS5 requires **macOS 14.0+** |
| Keychain prompt on AG `≥ 2.40.0` | Click **Always Allow** once; later switches use template + open ACL |
| Auto-rotation restarts Desktop | `Desktop ≥ 2.40.0` requires window restart; pick `IDE / CLI` or disable |
| Dock icon unchanged | Quit Antigravity and run `killall Dock` |
| Blank Electron screen | Click **Force Full Rebuild** in **Settings** |
| Original won't open with Pilot | Click **Quit & Restart** / **Quit & Rebuild** to switch cleanly |

---

## Limitations

- The dylib intercepts TCP `connect()` only (no UDP/QUIC); SOCKS5 supports no-auth and RFC 1929 (no GSSAPI).
- Gemini process-wide `Network.framework` SOCKS5 requires macOS 14.0+.
- Prefer numeric IPs (`127.0.0.1` / `[::1]`) or `localhost` for the proxy host.
- Billing figures estimate public API rates (overridable via `custom_pricing.json`), not subscription charges.
- Ad-hoc signed; Developer ID + notarization recommended for public distribution.

---

## Credits & License

- [OkamiFeng/mac-antigravity-proxy-dylib](https://github.com/OkamiFeng/mac-antigravity-proxy-dylib) — early dylib injection & signing foundation.
- [yuaotian/antigravity-proxy](https://github.com/yuaotian/antigravity-proxy) — Windows DLL proxy-hooking inspiration.
- [OpsinTech/AntigravityProxyLauncher](https://github.com/OpsinTech/AntigravityProxyLauncher) — `Gemini.app` proxy & re-signing reference.
- [lbjlaq/Antigravity-Manager](https://github.com/lbjlaq/Antigravity-Manager) — multi-account formats, 4-host switching & Keychain ACL reference.
- [yuhuan-dev/antigravity-usage-monitor](https://github.com/yuhuan-dev/antigravity-usage-monitor) — upstream `pricing-catalog.json` source.

MIT License. See [LICENSE](LICENSE).

---

## Contact

Business inquiries: [takeshikaneshivo@gmail.com](mailto:takeshikaneshivo@gmail.com)
