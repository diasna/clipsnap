import AppKit
import CoreGraphics
import SwiftUI

/// Windows Snipping Tool style floating notification toast:
/// - Never activates the app or steals focus from your current work.
/// - Click to open the Red Box editor; leave alone to auto-dismiss after ~5.5s (leaving the screenshot on clipboard).
@MainActor
final class ScreenshotToastController {
    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?
    private var isHovering: Bool = false
    private var activeChangeCount: Int?

    func show(
        thumbnail: CGImage?,
        changeCount: Int,
        onOpenEditor: @escaping () -> Void
    ) {
        dismiss(animated: false)
        activeChangeCount = changeCount
        isHovering = false

        let toastSize = NSSize(width: 326, height: 84)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: toastSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.canHide = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovable = false

        let contentView = ScreenshotToastView(
            thumbnail: thumbnail,
            onClick: { [weak self] in
                self?.dismiss(animated: false)
                onOpenEditor()
            },
            onClose: { [weak self] in
                self?.dismiss(animated: true)
            },
            onHoverChanged: { [weak self] hovering in
                self?.handleHoverChanged(hovering)
            }
        )

        let hostingView = NSHostingView(rootView: contentView)
        hostingView.frame = NSRect(origin: .zero, size: toastSize)
        panel.contentView = hostingView

        let mouseLocation = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first

        if let visibleFrame = targetScreen?.visibleFrame {
            let margin: CGFloat = 18
            panel.setFrameOrigin(NSPoint(
                x: visibleFrame.maxX - toastSize.width - margin,
                y: visibleFrame.minY + margin
            ))
        }

        panel.alphaValue = 0.0
        NSApp.unhideWithoutActivation()
        panel.orderFrontRegardless()
        self.panel = panel

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.18
            panel.animator().alphaValue = 1.0
        }

        scheduleAutoDismiss()
    }

    func dismissIfStale(currentChangeCount: Int) {
        if let active = activeChangeCount, active != currentChangeCount {
            dismiss(animated: true)
        }
    }

    func dismiss(animated: Bool) {
        dismissTask?.cancel()
        dismissTask = nil
        activeChangeCount = nil
        isHovering = false

        guard let existingPanel = panel else { return }
        panel = nil

        if animated {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.2
                existingPanel.animator().alphaValue = 0.0
            }, completionHandler: {
                Task { @MainActor in
                    existingPanel.orderOut(nil)
                    existingPanel.contentView = nil
                }
            })
        } else {
            existingPanel.orderOut(nil)
            existingPanel.contentView = nil
        }
    }

    private func handleHoverChanged(_ hovering: Bool) {
        isHovering = hovering
        if hovering {
            dismissTask?.cancel()
            dismissTask = nil
        } else {
            scheduleAutoDismiss(delaySeconds: 2.2)
        }
    }

    private func scheduleAutoDismiss(delaySeconds: Double = 5.5) {
        dismissTask?.cancel()
        let nanos = UInt64(delaySeconds * 1_000_000_000)
        dismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, !self.isHovering else { return }
                self.dismiss(animated: true)
            }
        }
    }
}

private struct ScreenshotToastView: View {
    let thumbnail: CGImage?
    let onClick: () -> Void
    let onClose: () -> Void
    let onHoverChanged: (Bool) -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.black.opacity(0.22))

                if let thumbnail {
                    Image(decorative: thumbnail, scale: 1.0, orientation: .up)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 72, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                } else {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundColor(.red)
                }
            }
            .frame(width: 72, height: 56)
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.red.opacity(0.85), lineWidth: 1.5)
            )

            VStack(alignment: .leading, spacing: 3) {
                Text("Screenshot saved to clipboard")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)

                Text("Click to edit with Red Box")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.red)
                    .lineLimit(1)

                Text("Or press ⌘V to paste · ⌃⇧V for history")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Button {
                onClose()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.secondary)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help("Dismiss")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .frame(width: 326, height: 84)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.regularMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(Color.primary.opacity(0.14), lineWidth: 1)
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture {
            onClick()
        }
        .onHover { hovering in
            onHoverChanged(hovering)
        }
    }
}
