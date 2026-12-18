# Antigravity Pilot Plugin (macOS)

Standalone **Antigravity MCP Apps (SEP-1865)** plugin for **Antigravity Pilot**, providing in-app proxy diagnostics, live session context, shared model quota pools, and a 1-year (52-week) usage & billing dashboard — without requiring the desktop companion app.

> [!NOTE]
> **Status / 状态说明**：The `Antigravity Pilot` project has been **unarchived and resumed active updates** — while **Antigravity `≥ 2.39.0`** natively supports system proxy without TUN, **Google Gemini macOS Desktop (`/Applications/Gemini.app`)** still requires TUN mode, so the desktop companion now adds zero-intrusion, root-free TUN-free proxy support for Gemini alongside this standalone in-app dashboard plugin.
>
> 本项目已**取消归档并恢复活跃更新**：虽然 **Antigravity `≥ 2.39.0`** 已原生支持不开 TUN 走系统代理，但 **Google Gemini macOS 桌面端（`/Applications/Gemini.app`）** 仍需 TUN，因此桌面端伴侣已新增免 Root、零侵入的 Gemini 代理支持；本 `plugin` 分支继续提供可独立安装使用的应用内看板插件。

## Requirements / 系统要求

- **macOS 13.0+** (Universal binary: `arm64` + `x86_64`)
- **Antigravity** (Desktop App or `agy` CLI)

## Features / 功能亮点

- **Pilot Live Monitor** (`aux_pane` via chat `+` menu): live session context gauge, cache hit rate, TTFT, tokens/s, shared `5h` / `7d` quota pools, and 3-stage local proxy health probe.
- **Pilot Usage & Billing** (`global` left sidebar view): 52-week token heatmap, 14-day trend, 24h activity rhythm, tool call breakdown, and estimated API cost across Desktop + `agy` CLI + Gemini CLI.
- **Zero-Token Refresh**: UI refreshes run via app-only MCP tools and consume 0 model tokens.

## Install / 安装方式

One-line installer (macOS, no `git` or `agy` CLI required / 一键安装，支持重复执行更新):

```bash
curl -fsSL https://raw.githubusercontent.com/TakeshiKaneshivo/antigravity-pilot-macos/main/install-plugin.sh | bash
```

Or clone directly with `git`:

```bash
git clone --depth 1 -b plugin https://github.com/TakeshiKaneshivo/antigravity-pilot-macos.git ~/.gemini/config/plugins/antigravity-pilot
```

## Notes / 说明

- **Standalone proxy probe**: When `Antigravity Pilot.app` is not installed, the proxy health probe defaults to `127.0.0.1:7890` (or reads `~/Library/Application Support/Antigravity Pilot/config.json` if present). Live context, quota pools, and usage/billing work independently.
- **Desktop companion (`Antigravity Pilot.app`)**: Actively maintained on the [`main` branch](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos) — download from [Releases](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases) if you need **zero-intrusion, root-free TUN-free proxy for Google Gemini Desktop (`/Applications/Gemini.app`)**, **customizable menu bar live metrics & launch at login**, **automatic sleep prevention while sessions run**, or **native macOS system notifications** (task completion/error, awaiting input/approval, low-quota `≤20%` / recovery `≥80%`, high-context `≥80%` / `>200K` alerts).
- **桌面端伴侣（`Antigravity Pilot.app`）**：已在主分支 [`main`](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos) 恢复持续更新，如需 **Google Gemini 桌面端（`/Applications/Gemini.app`）零侵入免 Root 代理**、**常驻菜单栏实时指标与开机自启**、**运行中防系统休眠**及**任务/审批/配额/高上下文系统通知**等功能，可前往主仓库 [Releases](https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases) 下载使用。

## Uninstall / 卸载

```bash
agy plugin uninstall antigravity-pilot
# or
rm -rf ~/.gemini/config/plugins/antigravity-pilot
```
