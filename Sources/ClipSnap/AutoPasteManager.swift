import AppKit
import ApplicationServices
import Carbon
import Foundation

@MainActor
enum AutoPasteManager {
    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    static func promptAccessibilityPermission() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Restores focus to the previously active app and sends Cmd+V if Accessibility is granted.
    @discardableResult
    static func pasteInto(previousApp: NSRunningApplication?) -> Bool {
        if let previousApp, !previousApp.isTerminated {
            previousApp.activate(options: [])
        }

        guard isAccessibilityTrusted else {
            return false
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
            sendCommandV()
        }
        return true
    }

    private static func sendCommandV() {
        guard let source = CGEventSource(stateID: .hidSystemState) else { return }

        let vKeyCode = CGKeyCode(kVK_ANSI_V)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false) else {
            return
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand

        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
