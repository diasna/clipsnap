import AppKit
import Carbon
import ClipSnapCore
import CoreGraphics
import SwiftUI

/// Lazily created Red Box Screenshot Editor window controller.
/// Allocated ONLY while editing a screenshot and completely torn down on Copy (`⌘C`) or window close
/// so zero screenshot bitmaps or SwiftUI hierarchies remain in RAM while idle.
@MainActor
final class EditorWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var viewModel: EditorViewModel?
    private var keyMonitor: Any?
    private var previousApp: NSRunningApplication?

    func open(
        image: CGImage,
        previousApp: NSRunningApplication?,
        onCommitCopy: @escaping (Data, Int, Int) -> Bool
    ) {
        teardown(restorePreviousApp: false)
        self.previousApp = previousApp

        let vm = EditorViewModel(
            image: image,
            onCommitCopy: onCommitCopy,
            onRequestCloseAfterCopy: { [weak self] in
                self?.teardown(restorePreviousApp: true)
            }
        )
        self.viewModel = vm

        // Compute a spacious initial window size scaled comfortably to the screenshot & active screen.
        let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) })
            ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let targetW = min(max(1100, CGFloat(image.width) * 0.72 + 120), visible.width * 0.88)
        let targetH = min(max(740, CGFloat(image.height) * 0.72 + 180), visible.height * 0.88)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: targetW, height: targetH),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "ClipSnap — Screenshot Editor"
        window.minSize = NSSize(width: 960, height: 640)
        window.isReleasedWhenClosed = false
        window.delegate = self

        let hosting = NSHostingController(rootView: EditorContentView(viewModel: vm))
        // Prevent NSHostingController from overriding our NSWindow content size with SwiftUI's intrinsic scroll size.
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.setContentSize(NSSize(width: targetW.rounded(), height: targetH.rounded()))

        let frameSize = window.frame.size
        let originX = visible.midX - frameSize.width / 2
        let originY = visible.midY - frameSize.height / 2
        window.setFrameOrigin(NSPoint(x: originX.rounded(), y: originY.rounded()))

        self.window = window
        installKeyMonitor()

        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func teardown(restorePreviousApp: Bool) {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }

        viewModel?.releaseImageMemory()
        viewModel = nil

        if let existing = window {
            existing.delegate = nil
            existing.orderOut(nil)
            existing.contentViewController = nil
            window = nil
        }

        let targetApp = previousApp
        previousApp = nil
        if restorePreviousApp, let targetApp, !targetApp.isTerminated {
            targetApp.activate(options: [])
        }
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        teardown(restorePreviousApp: true)
    }

    // MARK: - Editor Keyboard Shortcuts

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self,
                  let window = self.window,
                  window.isKeyWindow,
                  let vm = self.viewModel else {
                return event
            }

            if window.firstResponder is NSTextView {
                // Allow Escape to cleanly exit inline text editing or the box label input.
                if event.keyCode == UInt16(kVK_Escape) {
                    if vm.editingTextID != nil {
                        vm.cancelInlineTextEditing()
                    } else {
                        vm.commitBoxLabelEdit()
                    }
                    window.makeFirstResponder(nil)
                    return nil
                }
                return event
            }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            // Cmd shortcuts
            if flags == .command {
                switch chars {
                case "c":
                    vm.copyToClipboardAndClose()
                    return nil
                case "s":
                    vm.saveImagePanel()
                    return nil
                case "z":
                    vm.undo()
                    return nil
                case "w":
                    self.teardown(restorePreviousApp: true)
                    return nil
                case "1":
                    vm.activeTool = .box
                    vm.applyColor(.red)
                    return nil
                case "2":
                    vm.activeTool = .text
                    return nil
                case "3":
                    vm.activeTool = .select
                    return nil
                case "+", "=":
                    vm.zoomIn()
                    return nil
                case "-":
                    vm.zoomOut()
                    return nil
                case "0":
                    vm.zoomActualSize()
                    return nil
                case "9":
                    vm.zoomFit()
                    return nil
                default:
                    break
                }
            }

            if flags == [.command, .shift] && chars == "z" {
                vm.redo()
                return nil
            }

            if flags.isEmpty {
                if event.keyCode == UInt16(kVK_Delete) || event.keyCode == UInt16(kVK_ForwardDelete) {
                    if vm.hasSelection {
                        vm.deleteSelected()
                        return nil
                    }
                }
                if event.keyCode == UInt16(kVK_Escape) {
                    if vm.editingTextID != nil {
                        vm.cancelInlineTextEditing()
                    } else if vm.hasSelection {
                        vm.deselectAll()
                    } else {
                        self.teardown(restorePreviousApp: true)
                    }
                    return nil
                }
                if chars == "r" {
                    vm.activeTool = .box
                    return nil
                }
                if chars == "t" {
                    vm.activeTool = .text
                    return nil
                }
                if chars == "v" {
                    vm.activeTool = .select
                    return nil
                }
            }

            return event
        }
    }
}
