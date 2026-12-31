cask "clipsnap" do
  version "1.0.0"
  sha256 "ce16b963eae2d31f0a48d97332cc7e9dbfb4bb8015bde69454a1b41c02227cce"

  url "https://github.com/diasna/clipsnap/releases/download/v#{version}/ClipSnap-v#{version}-macos-arm64.zip"
  name "ClipSnap"
  desc "Lightweight macOS clipboard history manager with Windows-style screenshot notifications and a red-box editor"
  homepage "https://github.com/diasna/clipsnap"

  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64

  app "ClipSnap.app"

  uninstall quit: "com.github.diasna.ClipSnap"

  zap trash: [
    "~/Library/Application Support/ClipSnap",
    "~/Library/LaunchAgents/com.github.diasna.ClipSnap.plist",
    "~/Library/Preferences/com.github.diasna.ClipSnap.plist",
  ]

  caveats <<~EOS
    ClipSnap is ad-hoc signed (not notarized with a paid Apple Developer ID).
    If macOS Gatekeeper blocks opening it, install with --no-quarantine or run:
      xattr -dr com.apple.quarantine /Applications/ClipSnap.app
  EOS
end
