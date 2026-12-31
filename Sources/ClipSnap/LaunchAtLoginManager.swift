import Foundation

/// Manages user-level LaunchAgent (`~/Library/LaunchAgents/com.github.diasna.ClipSnap.plist`)
/// so ClipSnap launches silently in the menu bar on login with zero respawn loop (`KeepAlive = false`).
enum LaunchAtLoginManager {
    static let label = "com.github.diasna.ClipSnap"
    static let installedAppPath = "/Applications/ClipSnap.app"

    static var launchAgentsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
    }

    static var plistURL: URL {
        launchAgentsDirectory.appendingPathComponent("\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        enabled ? enable() : disable()
    }

    static func enable() -> Bool {
        let appPath: String
        if FileManager.default.fileExists(atPath: installedAppPath) {
            appPath = installedAppPath
        } else if Bundle.main.bundlePath.hasSuffix(".app") {
            appPath = Bundle.main.bundlePath
        } else {
            appPath = installedAppPath
        }

        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": [
                "/usr/bin/open",
                "-gj",
                "-a",
                appPath
            ],
            "RunAtLoad": true,
            "KeepAlive": false
        ]

        do {
            try FileManager.default.createDirectory(
                at: launchAgentsDirectory,
                withIntermediateDirectories: true
            )
            let data = try PropertyListSerialization.data(
                fromPropertyList: plist,
                format: .xml,
                options: 0
            )
            try data.write(to: plistURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    static func disable() -> Bool {
        guard FileManager.default.fileExists(atPath: plistURL.path) else { return true }
        do {
            try FileManager.default.removeItem(at: plistURL)
            return true
        } catch {
            return false
        }
    }
}
