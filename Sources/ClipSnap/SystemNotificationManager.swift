import AppKit
import ClipSnapCore
import CoreGraphics
import Foundation
import UserNotifications

/// Native macOS Notification Center manager (`UNUserNotificationCenter`).
/// Shows built-in macOS banners with a lightweight screenshot thumbnail attachment,
/// respects Focus / Do Not Disturb automatically, and opens the Red Box editor when clicked.
@MainActor
final class SystemNotificationManager: NSObject, UNUserNotificationCenterDelegate {
    private static let screenshotNotificationID = "com.github.diasna.ClipSnap.screenshot"
    nonisolated private static let itemIDKey = "itemID"

    private let onOpenScreenshot: (UUID?) -> Void
    private var isBundledApp: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    init(onOpenScreenshot: @escaping (UUID?) -> Void) {
        self.onOpenScreenshot = onOpenScreenshot
        super.init()
    }

    func configure() {
        guard isBundledApp else { return }
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert]) { _, _ in }
    }

    func showScreenshotNotification(itemID: UUID, thumbnail: CGImage?) {
        guard isBundledApp else { return }
        let center = UNUserNotificationCenter.current()

        let content = UNMutableNotificationContent()
        content.title = "Screenshot copied to clipboard"
        content.body = "Click to edit with Red Box, or press ⌘V to paste"
        content.userInfo = [Self.itemIDKey: itemID.uuidString]

        // Attach a compact thumbnail PNG (UNNotificationAttachment moves it into Notification Center's store).
        if let thumbnail, let pngData = AnnotationRenderer.pngData(from: thumbnail) {
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("clipsnap-notif-\(UUID().uuidString).png")
            if (try? pngData.write(to: tempURL, options: .atomic)) != nil {
                if let attachment = try? UNNotificationAttachment(
                    identifier: "preview",
                    url: tempURL,
                    options: [UNNotificationAttachmentOptionsTypeHintKey: "public.png"]
                ) {
                    content.attachments = [attachment]
                } else {
                    try? FileManager.default.removeItem(at: tempURL)
                }
            }
        }

        // Reuse the same identifier so consecutive screenshots replace the banner instead of stacking.
        let request = UNNotificationRequest(
            identifier: Self.screenshotNotificationID,
            content: content,
            trigger: nil
        )
        center.add(request) { _ in }
    }

    func clearScreenshotNotification() {
        guard isBundledApp else { return }
        UNUserNotificationCenter.current().removeDeliveredNotifications(
            withIdentifiers: [Self.screenshotNotificationID]
        )
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let uuidString = response.notification.request.content.userInfo[Self.itemIDKey] as? String
        let itemID = uuidString.flatMap(UUID.init(uuidString:))

        if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            Task { @MainActor [weak self] in
                self?.onOpenScreenshot(itemID)
            }
        }
        completionHandler()
    }
}
