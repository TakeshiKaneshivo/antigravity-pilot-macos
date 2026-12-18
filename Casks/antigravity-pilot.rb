cask "antigravity-pilot" do
  version "0.4.0"
  # Universal DMG checksum is intentionally :no_check until the release artifact is published and pinned.
  sha256 :no_check

  url "https://github.com/TakeshiKaneshivo/antigravity-pilot-macos/releases/download/v#{version}/Antigravity-Pilot-v#{version}-macOS13-universal.dmg"
  name "Antigravity Pilot"
  desc "Zero-intrusion TUN-free local proxy launcher, live monitor, and billing dashboard for Antigravity & Gemini"
  homepage "https://github.com/TakeshiKaneshivo/antigravity-pilot-macos"

  depends_on macos: ">= :ventura"

  app "Antigravity Pilot.app"

  zap trash: [
    "~/Library/Application Support/Antigravity Pilot",
    "~/Library/Application Support/Antigravity Proxy",
    "~/.gemini/config/plugins/antigravity-pilot",
  ]
end
