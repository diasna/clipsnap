import AppKit
import Carbon
import ClipSnapCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var store: ClipboardStore!
    private var popupState: PopupState!
    private var panel: FloatingPanel?
    private var hotKeyManager: HotKeyManager!
    private var notificationManager: SystemNotificationManager!
    private var editorController: EditorWindowController!
    private var previousApp: NSRunningApplication?
    private var localKeyMonitor: Any?
    private var panelOpenedAt: Date = .distantPast

    private var pauseMenuItem: NSMenuItem?
    private var screenshotNotifyMenuItem: NSMenuItem?
    private var launchAtLoginMenuItem: NSMenuItem?
    private var accessibilityMenuItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let bundleID = Bundle.main.bundleIdentifier {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            if running.count > 1 {
                NSApp.terminate(nil)
                return
            }
        }

        // Pure menu bar agent: zero Dock icon clutter and zero open windows at launch/login.
        NSApp.setActivationPolicy(.accessory)
        setupMinimalMainMenu()

        store = ClipboardStore()
        popupState = PopupState()
        editorController = EditorWindowController()
        notificationManager = SystemNotificationManager { [weak self] itemID in
            self?.handleNotificationClicked(itemID: itemID)
        }
        notificationManager.configure()

        store.onScreenshotCaptured = { [weak self] item, thumbnail, _ in
            self?.notificationManager.showScreenshotNotification(itemID: item.id, thumbnail: thumbnail)
        }
        store.onClipboardMovedOn = { [weak self] _ in
            self?.notificationManager.clearScreenshotNotification()
        }

        setupHotKey()
        setupStatusBar()
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager?.unregister()
        store?.stopMonitoring()
        notificationManager?.clearScreenshotNotification()
        editorController?.teardown(restorePreviousApp: false)
        teardownPanel()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let first = urls.first, first.isFileURL else { return }
        if let cgImage = AnnotationRenderer.loadCGImage(from: first) {
            openEditor(with: cgImage, previousApp: captureFrontmostExternalApp())
        }
    }

    // MARK: - Native Notification & Lazy Editor

    private func handleNotificationClicked(itemID: UUID?) {
        let targetApp = captureFrontmostExternalApp()
        if let itemID, let item = store.items.first(where: { $0.id == itemID }) {
            openEditor(for: item, previousApp: targetApp)
        } else {
            editCurrentClipboardImage(targetApp: targetApp)
        }
    }

    private func openEditor(for item: ClipboardItem, previousApp: NSRunningApplication?) {
        guard let fullImage = store.loadFullCGImage(for: item) else { return }
        openEditor(with: fullImage, previousApp: previousApp)
    }

    private func openEditor(with image: CGImage, previousApp: NSRunningApplication?) {
        notificationManager.clearScreenshotNotification()
        teardownPanel()
        editorController.open(image: image, previousApp: previousApp) { [weak self] pngData, width, height in
            self?.store.commitAnnotatedScreenshot(pngData: pngData, width: width, height: height) ?? false
        }
    }

    private func captureFrontmostExternalApp() -> NSRunningApplication? {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return nil
        }
        return front
    }

    // MARK: - Setup

    /// Lightweight main menu so standard Edit shortcuts work cleanly inside text fields.
    private func setupMinimalMainMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit ClipSnap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }

    private func makePanel() -> FloatingPanel {
        let panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 390, height: 530))
        let rootView = ClipboardPopupView(
            store: store,
            state: popupState,
            onSelectItem: { [weak self] item in
                self?.pasteItem(item)
            },
            onEditImageItem: { [weak self] item in
                guard let self else { return }
                self.openEditor(for: item, previousApp: self.previousApp)
            },
            onClose: { [weak self] in
                self?.hidePanel(restorePreviousApp: true)
            },
            onRequestAccessibility: { [weak self] in
                self?.requestAccessibilityAccess()
            }
        )

        let hosting = NSHostingController(rootView: rootView)
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentViewController = hosting
        panel.onResignKey = { [weak self] in
            guard let self else { return }
            if Date().timeIntervalSince(self.panelOpenedAt) > 0.2 {
                self.hidePanel(restorePreviousApp: false)
            }
        }
        return panel
    }

    private func teardownPanel() {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        if let panel {
            panel.onResignKey = nil
            panel.orderOut(nil)
            panel.contentViewController = nil
            self.panel = nil
        }
        store?.clearThumbnailCache()
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        updateStatusBarIcon()

        let menu = NSMenu()
        menu.delegate = self

        let showItem = NSMenuItem(
            title: "Show Clipboard History",
            action: #selector(togglePanelFromMenu),
            keyEquivalent: "v"
        )
        showItem.keyEquivalentModifierMask = [.control, .shift]
        showItem.target = self
        menu.addItem(showItem)

        let editCurrentItem = NSMenuItem(
            title: "Edit Clipboard Image (Red Box)",
            action: #selector(editCurrentClipboardImageFromMenu),
            keyEquivalent: ""
        )
        editCurrentItem.target = self
        menu.addItem(editCurrentItem)

        menu.addItem(.separator())

        let notifyItem = NSMenuItem(
            title: "Notify on macOS Screenshots (⌘⌃⇧4)",
            action: #selector(toggleScreenshotNotifications),
            keyEquivalent: ""
        )
        notifyItem.target = self
        menu.addItem(notifyItem)
        self.screenshotNotifyMenuItem = notifyItem

        let pauseItem = NSMenuItem(
            title: "Pause Monitoring",
            action: #selector(togglePause),
            keyEquivalent: ""
        )
        pauseItem.target = self
        menu.addItem(pauseItem)
        self.pauseMenuItem = pauseItem

        let clearItem = NSMenuItem(
            title: "Clear Unpinned History",
            action: #selector(clearUnpinnedFromMenu),
            keyEquivalent: ""
        )
        clearItem.target = self
        menu.addItem(clearItem)

        menu.addItem(.separator())

        let loginItem = NSMenuItem(
            title: "Launch at Login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        loginItem.target = self
        menu.addItem(loginItem)
        self.launchAtLoginMenuItem = loginItem

        let axItem = NSMenuItem(
            title: "Enable Auto-Paste (Accessibility)…",
            action: #selector(openAccessibilityFromMenu),
            keyEquivalent: ""
        )
        axItem.target = self
        menu.addItem(axItem)
        self.accessibilityMenuItem = axItem

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit ClipSnap",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func updateStatusBarIcon() {
        guard let button = statusItem?.button else { return }
        let symbol = store.isPaused ? "clipboard.badge.clock" : "clipboard"
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "ClipSnap")
        button.image?.isTemplate = true
        button.toolTip = "ClipSnap (⌃⇧V) · ⌘⌃⇧4 Screenshot Editor · 3-Day Auto-Cleanup"
    }

    private func setupHotKey() {
        hotKeyManager = HotKeyManager { [weak self] in
            self?.togglePanel()
        }
        let ok = hotKeyManager.registerControlShiftV()
        if !ok {
            NSLog("ClipSnap: Failed to register global hotkey Ctrl+Shift+V.")
        }
    }

    private func installKeyboardMonitor() {
        guard localKeyMonitor == nil else { return }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel?.isVisible == true else { return event }
            return self.handlePanelKeyEvent(event)
        }
    }

    // MARK: - Panel Control

    func togglePanel() {
        if panel?.isVisible == true {
            hidePanel(restorePreviousApp: true)
        } else {
            showPanel()
        }
    }

    func showPanel() {
        if let front = captureFrontmostExternalApp() {
            previousApp = front
        }

        store.pruneExpiredHistory()
        let initialVisible = store.filteredItems(searchText: "", filter: .all)
        popupState.resetForOpen(items: initialVisible)

        let activePanel = panel ?? makePanel()
        panel = activePanel
        panelOpenedAt = Date()

        installKeyboardMonitor()
        activePanel.positionNearCursor()
        activePanel.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        activePanel.makeKeyAndOrderFront(nil)
    }

    func hidePanel(restorePreviousApp: Bool) {
        guard panel != nil else { return }
        let targetApp = previousApp
        teardownPanel()
        if restorePreviousApp, let targetApp, !targetApp.isTerminated {
            targetApp.activate(options: [])
        }
    }

    private func pasteItem(_ item: ClipboardItem) {
        store.copyToPasteboard(item)
        let targetApp = previousApp
        teardownPanel()
        AutoPasteManager.pasteInto(previousApp: targetApp)
    }

    private func requestAccessibilityAccess() {
        hidePanel(restorePreviousApp: false)
        AutoPasteManager.promptAccessibilityPermission()
        AutoPasteManager.openAccessibilitySettings()
    }

    // MARK: - Keyboard Navigation

    private func handlePanelKeyEvent(_ event: NSEvent) -> NSEvent? {
        let visible = store.filteredItems(
            searchText: popupState.searchText,
            filter: popupState.selectedFilter
        )
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if event.keyCode == UInt16(kVK_Escape) {
            hidePanel(restorePreviousApp: true)
            return nil
        }

        if event.keyCode == UInt16(kVK_DownArrow) {
            popupState.moveSelection(by: 1, in: visible)
            return nil
        }

        if event.keyCode == UInt16(kVK_UpArrow) {
            popupState.moveSelection(by: -1, in: visible)
            return nil
        }

        if event.keyCode == UInt16(kVK_Return) || event.keyCode == UInt16(kVK_ANSI_KeypadEnter) {
            if let selectedID = popupState.selectedItemID,
               let item = visible.first(where: { $0.id == selectedID }) {
                pasteItem(item)
            } else if let first = visible.first {
                pasteItem(first)
            }
            return nil
        }

        if flags == .command {
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            if let digit = Int(chars), (1...9).contains(digit) {
                let idx = digit - 1
                if idx < visible.count {
                    pasteItem(visible[idx])
                }
                return nil
            }

            if chars == "e" {
                if let selectedID = popupState.selectedItemID,
                   let item = visible.first(where: { $0.id == selectedID }),
                   item.content.isImage {
                    openEditor(for: item, previousApp: previousApp)
                }
                return nil
            }

            if chars == "p" {
                if let selectedID = popupState.selectedItemID,
                   let item = visible.first(where: { $0.id == selectedID }) {
                    store.togglePin(item)
                }
                return nil
            }

            if event.keyCode == UInt16(kVK_Delete) || event.keyCode == UInt16(kVK_ForwardDelete) {
                if let selectedID = popupState.selectedItemID,
                   let item = visible.first(where: { $0.id == selectedID }) {
                    store.delete(item)
                    let updated = store.filteredItems(
                        searchText: popupState.searchText,
                        filter: popupState.selectedFilter
                    )
                    popupState.ensureValidSelection(in: updated)
                }
                return nil
            }
        }

        return event
    }

    // MARK: - Menu Actions

    @objc private func togglePanelFromMenu() {
        togglePanel()
    }

    @objc private func editCurrentClipboardImageFromMenu() {
        editCurrentClipboardImage(targetApp: captureFrontmostExternalApp())
    }

    private func editCurrentClipboardImage(targetApp: NSRunningApplication?) {
        let pb = NSPasteboard.general
        let loaded: CGImage? = autoreleasepool {
            if let png = pb.data(forType: .png) {
                return AnnotationRenderer.loadCGImage(from: png)
            }
            if let tiff = pb.data(forType: .tiff) {
                return AnnotationRenderer.loadCGImage(from: tiff)
            }
            return nil
        }

        if let loaded {
            openEditor(with: loaded, previousApp: targetApp)
        } else if let latestImage = store.items.first(where: { $0.content.isImage }) {
            openEditor(for: latestImage, previousApp: targetApp)
        }
    }

    @objc private func toggleScreenshotNotifications() {
        store.showScreenshotNotifications.toggle()
        if !store.showScreenshotNotifications {
            notificationManager.clearScreenshotNotification()
        }
    }

    @objc private func togglePause() {
        store.isPaused.toggle()
        if store.isPaused {
            notificationManager.clearScreenshotNotification()
        }
        updateStatusBarIcon()
    }

    @objc private func clearUnpinnedFromMenu() {
        store.clearUnpinned()
    }

    @objc private func toggleLaunchAtLogin() {
        LaunchAtLoginManager.setEnabled(!LaunchAtLoginManager.isEnabled)
    }

    @objc private func openAccessibilityFromMenu() {
        AutoPasteManager.promptAccessibilityPermission()
        AutoPasteManager.openAccessibilitySettings()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        pauseMenuItem?.title = store.isPaused ? "Resume Monitoring" : "Pause Monitoring"
        screenshotNotifyMenuItem?.state = store.showScreenshotNotifications ? .on : .off
        launchAtLoginMenuItem?.state = LaunchAtLoginManager.isEnabled ? .on : .off
        let trusted = AutoPasteManager.isAccessibilityTrusted
        accessibilityMenuItem?.state = trusted ? .on : .off
        accessibilityMenuItem?.title = trusted
            ? "Auto-Paste Enabled (Accessibility)"
            : "Enable Auto-Paste (Accessibility)…"
    }
}
