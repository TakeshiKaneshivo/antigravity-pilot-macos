#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_PATH="$ROOT/Antigravity-Pilot.app"
LEGACY_APP_PATH="$ROOT/Antigravity-Proxy.app"
GEMINI_APP_PATH="$ROOT/Gemini-Pilot.app"
RUNTIME_APP_PATH="$HOME/Library/Application Support/Antigravity Pilot/Runtime/Antigravity-Pilot.app"
GEMINI_RUNTIME_APP_PATH="$HOME/Library/Application Support/Antigravity Pilot/Runtime/Gemini-Pilot.app"
LEGACY_RUNTIME_APP_PATH="$HOME/Library/Application Support/Antigravity Proxy/Runtime/Antigravity-Proxy.app"

patterns=(
  "$APP_PATH/Contents/MacOS/AntigravityProxyLauncher"
  "$APP_PATH/Contents/MacOS/Antigravity"
  "$APP_PATH/Contents/Frameworks/Antigravity Helper"
  "$GEMINI_APP_PATH/Contents/MacOS/AntigravityProxyLauncher"
  "$GEMINI_APP_PATH/Contents/MacOS/Gemini"
  "$GEMINI_APP_PATH/Contents/Helpers/"
  "$GEMINI_APP_PATH/Contents/XPCServices/"
  "$GEMINI_APP_PATH/Contents/PlugIns/"
  "$LEGACY_APP_PATH/Contents/MacOS/AntigravityProxyLauncher"
  "$LEGACY_APP_PATH/Contents/MacOS/Antigravity"
  "$LEGACY_APP_PATH/Contents/Frameworks/Antigravity Helper"
  "$LEGACY_APP_PATH/Contents/Resources/Antigravity.app"
  "$RUNTIME_APP_PATH/Contents/MacOS/AntigravityProxyLauncher"
  "$RUNTIME_APP_PATH/Contents/MacOS/Antigravity"
  "$RUNTIME_APP_PATH/Contents/Frameworks/Antigravity Helper"
  "$GEMINI_RUNTIME_APP_PATH/Contents/MacOS/AntigravityProxyLauncher"
  "$GEMINI_RUNTIME_APP_PATH/Contents/MacOS/Gemini"
  "$GEMINI_RUNTIME_APP_PATH/Contents/Helpers/"
  "$GEMINI_RUNTIME_APP_PATH/Contents/XPCServices/"
  "$GEMINI_RUNTIME_APP_PATH/Contents/PlugIns/"
  "$LEGACY_RUNTIME_APP_PATH/Contents/MacOS/AntigravityProxyLauncher"
  "$LEGACY_RUNTIME_APP_PATH/Contents/MacOS/Antigravity"
  "$LEGACY_RUNTIME_APP_PATH/Contents/Frameworks/Antigravity Helper"
  "$LEGACY_RUNTIME_APP_PATH/Contents/Resources/Antigravity.app"
)

collect_pids() {
  local pattern="$1"
  local pid
  while IFS= read -r pid; do
    [[ -n "$pid" && "$pid" != "$$" ]] || continue
    printf '%s\n' "$pid"
  done < <(pgrep -f "$pattern" || true)
}

found=0
for pattern in "${patterns[@]}"; do
  while IFS= read -r pid; do
    found=1
    kill "$pid" 2>/dev/null || true
  done < <(collect_pids "$pattern")
done

if [[ "$found" -eq 0 ]]; then
  echo "Antigravity Pilot / Gemini Pilot runtime is not running."
  exit 0
fi

sleep 2

for pattern in "${patterns[@]}"; do
  while IFS= read -r pid; do
    kill -9 "$pid" 2>/dev/null || true
  done < <(collect_pids "$pattern")
done

echo "Antigravity Pilot / Gemini Pilot runtime stopped."
