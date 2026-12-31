cask "clipsnap" do
  version "1.0.0"
  sha256 "cebe1698efd8bfe1067975bfc4571c772340badfc540923a412d9ff5bcfb8fbf"

  url "https://github.com/diasna/clipsnap/releases/download/v#{version}/ClipSnap-v#{version}-macos-arm64.zip"
  name "ClipSnap"
  desc "Lightweight macOS clipboard history manager with Windows-style screenshot notifications and a red-box editor"
  homepage "https://github.com/diasna/clipsnap"

  depends_on macos: ">= :sonoma"
  depends_on arch: :arm64

  app "ClipSnap.app"

  uninstall quit: "com.local.ClipSnap"

  zap trash: [
    "~/Library/Application Support/ClipSnap",
    "~/Library/LaunchAgents/com.local.ClipSnap.plist",
    "~/Library/Preferences/com.local.ClipSnap.plist",
  ]

  caveats <<~EOS
    ClipSnap is ad-hoc signed (not notarized with a paid Apple Developer ID).
    If macOS Gatekeeper blocks opening it, install with --no-quarantine or run:
      xattr -dr com.apple.quarantine /Applications/ClipSnap.app
  EOS
end
