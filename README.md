# Antigravity Pilot Plugin (macOS)

Standalone **Antigravity MCP Apps (SEP-1865)** plugin for **Antigravity Pilot**, providing in-app proxy diagnostics, live session context, shared model quota pools, and a 1-year (52-week) usage & billing dashboard — without requiring the desktop companion app.

> 本分支为 **Antigravity Pilot** 的独立插件分发分支，未安装桌面端 `Antigravity Pilot.app` 也可单独安装使用。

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
- **Full desktop companion**: For TUN-free Antigravity proxy routing, menu bar monitor, and native completion notifications, see the main repository: [`TakeshiKaneshivo/antigravity-pilot-macos`](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos).

## Uninstall / 卸载

```bash
agy plugin uninstall antigravity-pilot
# or
rm -rf ~/.gemini/config/plugins/antigravity-pilot
```
