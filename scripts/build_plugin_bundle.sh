#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$ROOT/build/plugin-bundle"
PLUGIN_VERSION="${APP_VERSION:-0.2.3}"
GITHUB_REPO="${GITHUB_REPO:-TakeshiKaneshivo/antigravity-pilot-macos}"
BUILD_WEB=0
NATIVE_ONLY=0
SKIP_BUILD=0
VALIDATE=1
SYNC_BRANCH=""

usage() {
  cat <<'EOF'
Usage:
  ./scripts/build_plugin_bundle.sh [options]

Options:
  --out <dir>            Output directory for the standalone plugin bundle (default: build/plugin-bundle)
  --version <ver>        Plugin version (default: APP_VERSION or 0.2.3)
  --build-web            Rebuild src/McpAppWeb/dist/dashboard.html before packaging
  --native               Build antigravity-pilot-mcp for host CPU architecture only
  --skip-build           Reuse existing build/antigravity-pilot-mcp and dist/dashboard.html
  --no-validate          Skip running `agy plugin validate --strict`
  --sync-branch <name>   Commit the bundle to a local orphan/dist branch (e.g. plugin) without pushing
  -h, --help             Show this help.
EOF
}

while (($#)); do
  case "$1" in
    --out)
      [[ $# -lt 2 ]] && { echo "--out requires a directory path" >&2; exit 2; }
      OUT_DIR="$2"
      shift 2
      ;;
    --version)
      [[ $# -lt 2 ]] && { echo "--version requires a version string" >&2; exit 2; }
      PLUGIN_VERSION="$2"
      shift 2
      ;;
    --build-web)
      BUILD_WEB=1
      shift
      ;;
    --native)
      NATIVE_ONLY=1
      shift
      ;;
    --skip-build)
      SKIP_BUILD=1
      shift
      ;;
    --no-validate)
      VALIDATE=0
      shift
      ;;
    --sync-branch)
      [[ $# -lt 2 ]] && { echo "--sync-branch requires a branch name" >&2; exit 2; }
      SYNC_BRANCH="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ "$SKIP_BUILD" -eq 0 ]]; then
  BUILD_ARGS=()
  if [[ "$BUILD_WEB" -eq 1 ]]; then
    BUILD_ARGS+=(--build-web)
  fi
  if [[ "$NATIVE_ONLY" -eq 1 ]]; then
    BUILD_ARGS+=(--native)
  fi
  APP_VERSION="$PLUGIN_VERSION" GITHUB_REPO="$GITHUB_REPO" \
    "$ROOT/build.sh" ${BUILD_ARGS[@]+"${BUILD_ARGS[@]}"}
fi

MCP_BIN="$ROOT/build/antigravity-pilot-mcp"
DASHBOARD_HTML="$ROOT/src/McpAppWeb/dist/dashboard.html"
ICON_PNG="$ROOT/icon.png"
PRICING_JSON="$ROOT/pricing-catalog.json"
LICENSE_FILE="$ROOT/LICENSE"

for required in "$MCP_BIN" "$DASHBOARD_HTML" "$ICON_PNG" "$PRICING_JSON" "$LICENSE_FILE"; do
  if [[ ! -f "$required" ]]; then
    echo "Missing required asset: $required" >&2
    exit 1
  fi
done

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/pilot-plugin-stage.XXXXXX")"
WT_DIR=""
cleanup() {
  if [[ -n "$WT_DIR" && -d "$WT_DIR" ]]; then
    git -C "$ROOT" worktree remove --force "$WT_DIR" >/dev/null 2>&1 || rm -rf "$WT_DIR"
  fi
  rm -rf "$STAGE_DIR"
}
trap cleanup EXIT

mkdir -p "$STAGE_DIR/bin" "$STAGE_DIR/assets"

cp "$MCP_BIN" "$STAGE_DIR/bin/antigravity-pilot-mcp"
chmod 755 "$STAGE_DIR/bin/antigravity-pilot-mcp"
if command -v codesign >/dev/null 2>&1; then
  codesign --force --sign - "$STAGE_DIR/bin/antigravity-pilot-mcp" >/dev/null
fi

cp "$DASHBOARD_HTML" "$STAGE_DIR/assets/dashboard.html"
cp "$PRICING_JSON" "$STAGE_DIR/assets/pricing-catalog.json"

if command -v sips >/dev/null 2>&1; then
  sips -z 256 256 "$ICON_PNG" --out "$STAGE_DIR/assets/logo.png" >/dev/null
else
  cp "$ICON_PNG" "$STAGE_DIR/assets/logo.png"
fi

cp "$LICENSE_FILE" "$STAGE_DIR/LICENSE"

python3 - "$STAGE_DIR" "$PLUGIN_VERSION" "$GITHUB_REPO" <<'PYEOF'
import json
import os
import sys

stage_dir, version, repo = sys.argv[1:4]
owner = repo.split("/")[0] if "/" in repo else repo

plugin_manifest = {
    "name": "antigravity-pilot",
    "displayName": "Antigravity Pilot",
    "version": version,
    "description": (
        "In-app proxy health diagnostics, live session context, shared model quota pools, "
        "and 1-year usage & billing dashboard for Antigravity on macOS."
    ),
    "logo": "assets/logo.png",
    "author": {
        "name": owner,
        "url": f"https://github.com/{owner}",
    },
    "homepage": f"https://github.com/{repo}",
    "repository": {
        "type": "git",
        "url": f"https://github.com/{repo}.git",
    },
    "suggestedPrompts": [
        "Open Pilot Live Monitor to inspect active session context & model quotas",
        "Open Pilot Usage & Billing dashboard to review token usage & estimated cost",
        "Check local proxy 3-stage health status",
    ],
}

mcp_config = {
    "mcpServers": {
        "pilot": {
            "command": "/usr/bin/env",
            "args": [
                "${PLUGIN_ROOT}/bin/antigravity-pilot-mcp",
                "--html",
                "${PLUGIN_ROOT}/assets/dashboard.html",
                "--version",
                version,
            ],
            "env": {
                "DYLD_INSERT_LIBRARIES": "",
            },
        }
    }
}

for filename, payload in (
    ("plugin.json", plugin_manifest),
    ("mcp_config.json", mcp_config),
):
    path = os.path.join(stage_dir, filename)
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(payload, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
PYEOF

cat >"$STAGE_DIR/README.md" <<EOF
# Antigravity Pilot Plugin (macOS)

Standalone **Antigravity MCP Apps (SEP-1865)** plugin for **Antigravity Pilot**, providing in-app proxy diagnostics, live session context, shared model quota pools, and a 1-year (52-week) usage & billing dashboard — without requiring the desktop companion app.

> 本分支为 **Antigravity Pilot** 的独立插件分发分支，未安装桌面端 \`Antigravity Pilot.app\` 也可单独安装使用。

## Requirements / 系统要求

- **macOS 13.0+** (Universal binary: \`arm64\` + \`x86_64\`)
- **Antigravity** (Desktop App or \`agy\` CLI)

## Features / 功能亮点

- **Pilot Live Monitor** (\`aux_pane\` via chat \`+\` menu): live session context gauge, cache hit rate, TTFT, tokens/s, shared \`5h\` / \`7d\` quota pools, and 3-stage local proxy health probe.
- **Pilot Usage & Billing** (\`global\` left sidebar view): 52-week token heatmap, 14-day trend, 24h activity rhythm, tool call breakdown, and estimated API cost across Desktop + \`agy\` CLI + Gemini CLI.
- **Zero-Token Refresh**: UI refreshes run via app-only MCP tools and consume 0 model tokens.

## Install / 安装方式

\`\`\`bash
TMP_DIR="\$(mktemp -d)" && \\
git clone --depth 1 --branch plugin https://github.com/${GITHUB_REPO}.git "\$TMP_DIR/antigravity-pilot" && \\
rm -rf "\$TMP_DIR/antigravity-pilot/.git" && \\
agy plugin install "\$TMP_DIR/antigravity-pilot" && \\
rm -rf "\$TMP_DIR"
\`\`\`

Or clone directly into your Antigravity plugins folder:

\`\`\`bash
rm -rf ~/.gemini/config/plugins/antigravity-pilot && \\
git clone --depth 1 --branch plugin https://github.com/${GITHUB_REPO}.git ~/.gemini/config/plugins/antigravity-pilot
\`\`\`

## Notes / 说明

- **Standalone proxy probe**: When \`Antigravity Pilot.app\` is not installed, the proxy health probe defaults to \`127.0.0.1:7890\` (or reads \`~/Library/Application Support/Antigravity Pilot/config.json\` if present). Live context, quota pools, and usage/billing work independently.
- **Full desktop companion**: For TUN-free Antigravity proxy routing, menu bar monitor, and native completion notifications, see the main repository: [\`${GITHUB_REPO}\`](https://github.com/${GITHUB_REPO}).

## Uninstall / 卸载

\`\`\`bash
agy plugin uninstall antigravity-pilot
# or
rm -rf ~/.gemini/config/plugins/antigravity-pilot
\`\`\`
EOF

rm -rf "$OUT_DIR"
mkdir -p "$(dirname "$OUT_DIR")"
cp -R "$STAGE_DIR" "$OUT_DIR"
chmod 755 "$OUT_DIR/bin/antigravity-pilot-mcp"

if [[ "$VALIDATE" -eq 1 ]]; then
  if ! command -v agy >/dev/null 2>&1; then
    echo "agy CLI not found; pass --no-validate to skip strict validation." >&2
    exit 1
  fi
  agy plugin validate --strict "$OUT_DIR"
fi

if [[ -n "$SYNC_BRANCH" ]]; then
  WT_DIR="$(mktemp -d "${TMPDIR:-/tmp}/pilot-plugin-wt.XXXXXX")"
  if git -C "$ROOT" show-ref --verify --quiet "refs/heads/$SYNC_BRANCH"; then
    git -C "$ROOT" worktree add "$WT_DIR" "$SYNC_BRANCH" >/dev/null
    find "$WT_DIR" -mindepth 1 -maxdepth 1 ! -name '.git' -exec rm -rf {} +
  else
    git -C "$ROOT" worktree add --detach "$WT_DIR" >/dev/null
    git -C "$WT_DIR" checkout --orphan "$SYNC_BRANCH" >/dev/null 2>&1
    git -C "$WT_DIR" rm -rf --quiet . >/dev/null 2>&1 || true
    find "$WT_DIR" -mindepth 1 -maxdepth 1 ! -name '.git' -exec rm -rf {} +
  fi

  cp -R "$OUT_DIR"/. "$WT_DIR"/
  chmod 755 "$WT_DIR/bin/antigravity-pilot-mcp"
  git -C "$WT_DIR" add -A

  if git -C "$WT_DIR" diff --cached --quiet; then
    printf 'Branch %s is already up to date (no changes to commit).\n' "$SYNC_BRANCH"
  else
    git -C "$WT_DIR" commit -m "chore(plugin): publish standalone plugin bundle v${PLUGIN_VERSION}" >/dev/null
    printf 'Committed standalone plugin bundle v%s to branch %s.\n' "$PLUGIN_VERSION" "$SYNC_BRANCH"
  fi
fi

printf 'Built standalone plugin bundle at: %s\n' "$OUT_DIR"
