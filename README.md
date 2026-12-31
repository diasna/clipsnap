# ClipSnap

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple)](https://www.apple.com/macos/)
[![Apple Silicon](https://img.shields.io/badge/arch-Apple%20Silicon-blue)](https://github.com/diasna/clipsnap/releases)
[![Swift](https://img.shields.io/badge/Swift-Native%20AppKit%20%2B%20SwiftUI-F05138?logo=swift&logoColor=white)](https://swift.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

**ClipSnap** is a tiny (~724 KB), memory-efficient native macOS menu bar app that combines:

1. **Windows-style Clipboard History (`⌃⇧V`)** — instant searchable history for text, links, files, and images with pinning and optional auto-paste.
2. **Native macOS Screenshot Notification (`⌘⌃⇧4`)** — built-in macOS Notification Center banner with a preview thumbnail whenever you take a clipboard screenshot. Click to annotate, or leave it alone to paste straight away with `⌘V`.
3. **Crisp Red-Box & Text Screenshot Editor** — draw red boxes (`#FF3B30` by default), attach callout labels directly onto boxes, or place standalone text anywhere (`T`), resize/move with 8 handles, tweak stroke/font size/colors/backdrop/corners/fill, undo/redo, save PNG/JPEG, or press `⌘C` to copy & immediately return focus to your previous app.
4. **Automatic 3-Day Cleanup** — automatically removes unpinned history items (and their disk images) older than 3 days, and clears unchanged active system clipboard items older than 3 days.

No Electron, no background bloat, no Screen Recording permission required.

---

## Install

### Option 1: Homebrew Cask (Recommended)
```bash
brew tap diasna/clipsnap https://github.com/diasna/clipsnap
brew install --cask --no-quarantine diasna/clipsnap/clipsnap
```

### Option 2: One-Line Installer
```bash
curl -fsSL https://raw.githubusercontent.com/diasna/clipsnap/main/scripts/install.sh | bash
```

### Option 3: Download `.app` from GitHub Releases
1. Download `ClipSnap-v1.2.0-macos-arm64.zip` from the [Releases](https://github.com/diasna/clipsnap/releases/latest) page.
2. Unzip and move **`ClipSnap.app`** to `/Applications`.
3. Because ClipSnap is ad-hoc signed (not notarized with a paid Apple Developer ID), remove the macOS download quarantine attribute once before opening:
   ```bash
   xattr -dr com.apple.quarantine /Applications/ClipSnap.app
   open -a ClipSnap
   ```

### Option 4: Build from Source (Apple Silicon or Intel)
Requires macOS 14+ and Xcode Command Line Tools (`xcode-select --install`):
```bash
git clone https://github.com/diasna/clipsnap.git
cd clipsnap
./scripts/build-app.sh
cp -R dist/ClipSnap.app /Applications/
open -a ClipSnap
```

---

## How It Works

### 1. Clipboard History (`⌃⇧V`)
- Press **`⌃⇧V`** anywhere on your Mac to open the floating clipboard popup near your cursor.
- Supports **Text**, **Links**, **Images / Screenshots**, and **Copied Files**.
- Automatically ignores password manager concealed/transient clipboard entries (e.g. 1Password, `org.nspasteboard.ConcealedType`, `org.nspasteboard.TransientType`).
- Click any item or press **`↩`** to copy (or auto-paste into the previous app when Accessibility is enabled).
- Click the red box icon or press **`⌘E`** on any saved image to open it in the Red-Box Editor.

### 2. Screenshot Notification & Red-Box Editor (`⌘⌃⇧4`)
- Press macOS's native **`⌘⌃⇧4`** (Capture Area to Clipboard) — or configure `⌘⇧4` → Options → Clipboard.
- ClipSnap sends a native macOS Notification Center banner (respecting Focus / Do Not Disturb) with a preview thumbnail:
  - **Click the notification** → opens the Red-Box Editor with the full-resolution screenshot.
  - **Leave it alone** → dismisses naturally with macOS Notification Center while your original screenshot stays untouched on the clipboard ready to paste (`⌘V`) and saved in your 3-day history.
- In the editor, drag to draw vivid red boxes, press **`⌘C`** to copy the annotated PNG, free image memory, close the editor, and immediately return focus to your previous app for instant `⌘V`.

### 3. Automatic 3-Day Retention
- Unpinned history items (and their `.png` files in `~/Library/Application Support/ClipSnap/images/`) older than **72 hours** are automatically pruned on launch, periodically, and on wake from sleep. Pinned items are kept until unpinned.
- If the active macOS system clipboard itself remains unchanged for **72 hours**, ClipSnap clears it automatically.

---

## Keyboard Shortcuts

### Global
| Shortcut | Action |
|---|---|
| **`⌃⇧V`** | Toggle Clipboard History popup |
| **`⌘⌃⇧4`** | macOS native area capture to clipboard (triggers ClipSnap notification toast) |

### Inside Clipboard History Popup (`⌃⇧V`)
| Shortcut | Action |
|---|---|
| **`↑` / `↓`** | Navigate items |
| **`↩`** | Paste selected item (or copy if Accessibility isn't enabled) |
| **`⌘1` – `⌘9`** | Quick-paste items 1–9 |
| **`⌘E`** | Open selected image in the Red-Box Editor |
| **`⌘P`** | Pin / Unpin selected item |
| **`⌘⌫`** | Delete selected item |
| **`Esc`** | Close popup and restore previous app |

### Inside Markup Screenshot Editor (Apple Preview Style — No Mode Tabs)
| Shortcut / Action | Description |
|---|---|
| **Drag empty canvas** | Draw a new red box directly |
| **Drag any box border or text** | Select and move it immediately (drag 8 handles to resize) |
| **Double-click box / text** | Edit attached box label or inline standalone text |
| **`R`** (or Shapes `⌄` button) | Insert a centered box (Sharp or Rounded) |
| **`T`** / **`⌘T`** (or `[ A ]` button) | Insert inline text (on the selected box or standalone) |
| **Style icons (`≡`, Border, Fill, `Aa`)** | Popovers for border thickness, colors, fill/backdrop, font size & box label |
| **`⌫` / `Delete`** | Delete selected box or text |
| **`Esc`** | Close popover / cancel inline text / deselect (or close editor) |
| **`⌘Z` / `⌘⇧Z`** | Undo / Redo (unified across boxes & text) |
| **`⌘C`** | Copy annotated screenshot to clipboard & history, free memory, and close editor |
| **`⌘S`** | Save annotated screenshot as full-resolution PNG or JPEG |
| **`⌘+` / `⌘-` / `⌘0` / `⌘9`** | Zoom In / Zoom Out / 100% / Fit |
| **`⌘W`** | Close editor without copying |

---

## Design & Efficiency

- **Single lightweight process (`LSUIElement = true`)**: Lives quietly in the menu bar with zero Dock icon clutter and a single coalesced `0.5s` (`0.25s` tolerance) clipboard changeCount check.
- **Lazy UI & immediate memory reclamation**: Neither the clipboard popup nor the screenshot editor window exists in memory when closed. When a screenshot notification toast is ignored, the full-resolution bitmap is **never even decoded** (only a 160px thumbnail is decoded for 5.5 seconds and freed on dismiss).
- **Zero Screen Recording permission required**: Delegates screen capture to macOS's built-in `⌘⌃⇧4` instead of running its own capture process.
- **Optional Accessibility permission**: Only needed if you want selecting an item in `⌃⇧V` to automatically press `⌘V` into your previous app; without it, ClipSnap copies the item cleanly to your clipboard.
- **Autostart on Login**: Toggle **Launch at Login** from the menu bar menu (managed via `~/Library/LaunchAgents/com.github.diasna.ClipSnap.plist` with `KeepAlive = false`, so quitting with `⌘Q` never respawns it).

---

## Project Structure

```text
ClipSnap/
├── Package.swift
├── Resources/
│   └── Info.plist
├── Casks/
│   └── clipsnap.rb                 # Homebrew Cask formula
├── scripts/
│   ├── build-app.sh                # Size-optimized release build + .icns + codesign
│   └── install.sh                  # One-line release installer
├── Sources/
│   ├── ClipSnapCore/               # Pure, testable core library
│   │   ├── AnnotationModels.swift
│   │   ├── AnnotationHistory.swift
│   │   ├── AnnotationRenderer.swift
│   │   └── ClipboardRules.swift
│   └── ClipSnap/                   # Native AppKit + SwiftUI macOS app
│       ├── main.swift
│       ├── AppDelegate.swift
│       ├── ClipboardStore.swift
│       ├── ClipboardItem.swift
│       ├── ClipboardPopupView.swift
│       ├── FloatingPanel.swift
│       ├── HotKeyManager.swift
│       ├── AutoPasteManager.swift
│       ├── PopupState.swift
│       ├── LaunchAtLoginManager.swift
│       ├── SystemNotificationManager.swift
│       ├── EditorWindowController.swift
│       ├── EditorViewModel.swift
│       ├── EditorContentView.swift
│       └── AnnotationCanvasView.swift
└── Tests/
    └── ClipSnapCoreTests/
        └── ClipSnapCoreTests.swift # Swift Testing unit test suite
```

## Development & Testing

```bash
# Run unit tests
swift test --disable-sandbox

# Build size-optimized release bundle (~724 KB)
./scripts/build-app.sh
```

## Uninstall

If installed via Homebrew:
```bash
brew uninstall --cask --zap diasna/clipsnap/clipsnap
```

Or manually:
```bash
pkill -x ClipSnap 2>/dev/null || true
rm -rf /Applications/ClipSnap.app \
       ~/Library/LaunchAgents/com.github.diasna.ClipSnap.plist \
       ~/Library/Application\ Support/ClipSnap
```

## License

[MIT](LICENSE)
