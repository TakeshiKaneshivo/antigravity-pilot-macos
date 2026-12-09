#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Error: Antigravity Pilot plugin is only supported on macOS." >&2
  exit 1
fi

for cmd in curl tar mktemp; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Error: required command '$cmd' not found." >&2
    exit 1
  fi
done

GITHUB_REPO="${GITHUB_REPO:-TakeshiKaneshivo/antigravity-pilot-macos}"
PLUGIN_BRANCH="${PLUGIN_BRANCH:-plugin}"
PLUGIN_DIR="${PLUGIN_DIR:-$HOME/.gemini/config/plugins/antigravity-pilot}"
TARBALL_URL="${TARBALL_URL:-https://github.com/${GITHUB_REPO}/archive/refs/heads/${PLUGIN_BRANCH}.tar.gz}"

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ag-pilot-plugin-install.XXXXXX")"
PLUGINS_PARENT="$(dirname "$PLUGIN_DIR")"
STAGING_DIR=""
BACKUP_DIR=""

cleanup() {
  if [[ -n "$STAGING_DIR" && -d "$STAGING_DIR" ]]; then
    rm -rf "$STAGING_DIR"
  fi
  if [[ -n "$BACKUP_DIR" && -d "$BACKUP_DIR" && ! -d "$PLUGIN_DIR" ]]; then
    mv "$BACKUP_DIR" "$PLUGIN_DIR" >/dev/null 2>&1 || true
  fi
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

TARBALL_PATH="${TMP_DIR}/plugin.tar.gz"
EXTRACT_DIR="${TMP_DIR}/extract"
mkdir -p "$EXTRACT_DIR"

echo "==> Downloading Antigravity Pilot plugin (${PLUGIN_BRANCH})..."
curl -fL --retry 2 --connect-timeout 15 --progress-bar "$TARBALL_URL" -o "$TARBALL_PATH"

echo "==> Extracting plugin bundle..."
tar -xzf "$TARBALL_PATH" -C "$EXTRACT_DIR"

SRC_DIR=""
if [[ -f "${EXTRACT_DIR}/plugin.json" ]]; then
  SRC_DIR="$EXTRACT_DIR"
else
  for candidate in "${EXTRACT_DIR}"/*; do
    if [[ -d "$candidate" && -f "${candidate}/plugin.json" ]]; then
      SRC_DIR="$candidate"
      break
    fi
  done
fi

if [[ -z "$SRC_DIR" ]]; then
  echo "Error: plugin.json not found in downloaded archive." >&2
  exit 1
fi

for req in "plugin.json" "mcp_config.json" "bin/antigravity-pilot-mcp" "assets/dashboard.html"; do
  if [[ ! -f "${SRC_DIR}/${req}" ]]; then
    echo "Error: missing required plugin file: ${req}" >&2
    exit 1
  fi
done

chmod 755 "${SRC_DIR}/bin/antigravity-pilot-mcp"
xattr -dr com.apple.quarantine "$SRC_DIR" >/dev/null 2>&1 || true

if command -v codesign >/dev/null 2>&1; then
  if ! codesign -v "${SRC_DIR}/bin/antigravity-pilot-mcp" >/dev/null 2>&1; then
    codesign --force --sign - "${SRC_DIR}/bin/antigravity-pilot-mcp" >/dev/null 2>&1 || true
  fi
fi

if command -v python3 >/dev/null 2>&1; then
  python3 - "$SRC_DIR/plugin.json" "$SRC_DIR/mcp_config.json" <<'PYEOF'
import json, sys
for p in sys.argv[1:]:
    with open(p, "r", encoding="utf-8") as fh:
        json.load(fh)
PYEOF
fi

mkdir -p "$PLUGINS_PARENT"
STAGING_DIR="${PLUGINS_PARENT}/.antigravity-pilot-staging.$$"
BACKUP_DIR="${PLUGINS_PARENT}/.antigravity-pilot-backup.$$"
rm -rf "$STAGING_DIR" "$BACKUP_DIR"

cp -R "$SRC_DIR" "$STAGING_DIR"
chmod 755 "${STAGING_DIR}/bin/antigravity-pilot-mcp"

if [[ -e "$PLUGIN_DIR" ]]; then
  mv "$PLUGIN_DIR" "$BACKUP_DIR"
fi

mv "$STAGING_DIR" "$PLUGIN_DIR"
STAGING_DIR=""

if [[ -d "$BACKUP_DIR" ]]; then
  rm -rf "$BACKUP_DIR"
  BACKUP_DIR=""
fi

echo "==> Installed Antigravity Pilot plugin to: ${PLUGIN_DIR}"
echo "    - Chat '+' menu -> Pilot Live Monitor"
echo "    - Left sidebar  -> Pilot Usage & Billing"
echo "    - Uninstall: rm -rf \"${PLUGIN_DIR}\""
