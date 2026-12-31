import Foundation

/// Pure filtering logic to detect macOS system screenshots copied to clipboard (`⌘⌃⇧4`, `⌘⌃⇧3`, `⌘⇧5` → Clipboard)
/// while excluding Finder file copies, plain text, HTML, and RTF copies.
public enum ClipboardScreenshotFilter {
    private static let imageIdentifiers: Set<String> = [
        "public.png",
        "public.tiff",
        "NeXT TIFF v4.0 pasteboard type"
    ]

    private static let excludedIdentifiers: Set<String> = [
        "public.file-url",
        "NSFilenamesPboardType",
        "public.utf8-plain-text",
        "NSStringPboardType",
        "public.html",
        "public.rtf",
        "public.rtfd"
    ]

    public static func isSystemScreenshotPasteboard(typeIdentifiers: [String]) -> Bool {
        let typeSet = Set(typeIdentifiers)
        guard !typeSet.isDisjoint(with: imageIdentifiers) else {
            return false
        }
        return typeSet.isDisjoint(with: excludedIdentifiers)
    }
}

/// Pure 3-day (72-hour) retention rules for both history items and the active macOS clipboard.
public struct ClipboardRetentionPolicy: Equatable, Sendable {
    public static let threeDays: TimeInterval = 3 * 24 * 60 * 60

    public let maxAge: TimeInterval
    public private(set) var trackedChangeCount: Int?
    public private(set) var trackedTimestamp: Date?

    public init(
        maxAge: TimeInterval = ClipboardRetentionPolicy.threeDays,
        trackedChangeCount: Int? = nil,
        trackedTimestamp: Date? = nil
    ) {
        self.maxAge = max(1, maxAge)
        self.trackedChangeCount = trackedChangeCount
        self.trackedTimestamp = trackedTimestamp
    }

    /// Returns true if an unpinned history item created at `createdAt` has expired.
    public static func isHistoryItemExpired(
        createdAt: Date,
        isPinned: Bool,
        now: Date = Date(),
        maxAge: TimeInterval = ClipboardRetentionPolicy.threeDays
    ) -> Bool {
        if isPinned { return false }
        return now.timeIntervalSince(createdAt) >= maxAge
    }

    /// Evaluates whether the active system pasteboard item has remained unchanged for >= `maxAge`.
    public mutating func evaluateActivePasteboard(
        changeCount: Int,
        hasContent: Bool,
        now: Date
    ) -> (shouldClear: Bool, stateChanged: Bool) {
        if !hasContent {
            let changed = trackedChangeCount != changeCount || trackedTimestamp != nil
            trackedChangeCount = changeCount
            trackedTimestamp = nil
            return (false, changed)
        }

        if trackedChangeCount != changeCount || trackedTimestamp == nil {
            trackedChangeCount = changeCount
            trackedTimestamp = now
            return (false, true)
        }

        if let timestamp = trackedTimestamp, now.timeIntervalSince(timestamp) >= maxAge {
            return (true, false)
        }

        return (false, false)
    }

    public mutating func markUpdated(changeCount: Int, now: Date) {
        trackedChangeCount = changeCount
        trackedTimestamp = now
    }

    public mutating func markCleared(changeCount: Int) {
        trackedChangeCount = changeCount
        trackedTimestamp = nil
    }
}
