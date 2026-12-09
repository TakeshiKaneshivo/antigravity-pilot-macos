# Antigravity Pilot Plugin (macOS)

Standalone **Antigravity MCP Apps (SEP-1865)** plugin for **Antigravity Pilot**, providing in-app proxy diagnostics, live session context, shared model quota pools, and a 1-year (52-week) usage & billing dashboard — without requiring the desktop companion app.

> [!IMPORTANT]
> **Status / 状态说明**：Because newer versions of **Antigravity** natively support following the system proxy, the `Antigravity Pilot` project is archived and no longer updated, while **this standalone dashboard plugin remains fully usable as-is**.  
> 由于新版 **Antigravity** 已原生支持走系统代理，本项目已归档不再更新，但**本独立应用内看板插件仍可正常安装使用**。

## Requirements / 系统要求

- **macOS 13.0+** (Universal binary: `arm64` + `x86_64`)
- **Antigravity** (Desktop App or `agy` CLI)

## Features / 功能亮点

- **Pilot Live Monitor** (`aux_pane` via chat `+` menu): live session context gauge, cache hit rate, TTFT, tokens/s, shared `5h` / `7d` quota pools, and 3-stage local proxy health probe.
- **Pilot Usage & Billing** (`global` left sidebar view): 52-week token heatmap, 14-day trend, 24h activity rhythm, tool call breakdown, and estimated API cost across Desktop + `agy` CLI + Gemini CLI.
- **Zero-Token Refresh**: UI refreshes run via app-only MCP tools and consume 0 model tokens.

## Install / 安装方式

```bash
TMP_DIR="$(mktemp -d)" && \
git clone --depth 1 --branch plugin https://github.com/TakeshiKaneshivo/antigravity-pilot-macos.git "$TMP_DIR/antigravity-pilot" && \
rm -rf "$TMP_DIR/antigravity-pilot/.git" && \
agy plugin install "$TMP_DIR/antigravity-pilot" && \
rm -rf "$TMP_DIR"
```

Or clone directly into your Antigravity plugins folder:

```bash
rm -rf ~/.gemini/config/plugins/antigravity-pilot && \
git clone --depth 1 --branch plugin https://github.com/TakeshiKaneshivo/antigravity-pilot-macos.git ~/.gemini/config/plugins/antigravity-pilot
```

## Notes / 说明

- **Standalone proxy probe**: When `Antigravity Pilot.app` is not installed, the proxy health probe defaults to `127.0.0.1:7890` (or reads `~/Library/Application Support/Antigravity Pilot/config.json` if present). Live context, quota pools, and usage/billing work independently.
- **Desktop companion (discontinued / still downloadable)**: Although `Antigravity Pilot.app` is no longer updated, if you still need desktop-only features such as **customizable menu bar live metrics & launch at login**, **automatic sleep prevention while sessions run**, or **native macOS system notifications** (task completion/error, awaiting input/approval, low-quota `≤20%` / recovery `≥80%`, high-context `≥80%` / `>200K` alerts), you can still download it from the main repository's [Releases](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases) ([repo](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos)).  
  **桌面端伴侣（已停更 / 仍可下载）**：如果你仍需要**常驻菜单栏实时指标与开机自启**、**运行中防系统休眠**及**任务/审批/配额/高上下文系统通知**等桌面端独有功能，依然可以从主仓库 [Releases](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases) 下载使用。

## Uninstall / 卸载

```bash
agy plugin uninstall antigravity-pilot
# or
rm -rf ~/.gemini/config/plugins/antigravity-pilot
```
