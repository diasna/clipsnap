import AppKit
import CryptoKit
import Foundation

enum ClipboardFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case pinned = "Pinned"
    case text = "Text"
    case images = "Images"

    var id: String { rawValue }
}

enum ClipboardContent: Codable, Equatable, Sendable {
    case text(String)
    case image(filename: String, width: Int, height: Int)
    case files([String])

    var kindLabel: String {
        switch self {
        case .text(let value):
            if value.hasPrefix("http://") || value.hasPrefix("https://"),
               !value.contains("\n"),
               URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)) != nil {
                return "Link"
            }
            return "Text"
        case .image(_, let width, let height):
            return "Image \(width)×\(height)"
        case .files(let paths):
            return paths.count == 1 ? "File" : "\(paths.count) Files"
        }
    }

    var isImage: Bool {
        if case .image = self { return true }
        return false
    }

    var isText: Bool {
        if case .text = self { return true }
        return false
    }

    var searchableText: String {
        switch self {
        case .text(let value):
            return value
        case .image(_, let width, let height):
            return "image screenshot png \(width)x\(height)"
        case .files(let paths):
            return paths.map { URL(fileURLWithPath: $0).lastPathComponent + " " + $0 }.joined(separator: " ")
        }
    }
}

struct ClipboardItem: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let content: ClipboardContent
    let contentHash: String
    var createdAt: Date
    var isPinned: Bool
    var sourceApp: String?

    init(
        id: UUID = UUID(),
        content: ClipboardContent,
        contentHash: String,
        createdAt: Date = Date(),
        isPinned: Bool = false,
        sourceApp: String? = nil
    ) {
        self.id = id
        self.content = content
        self.contentHash = contentHash
        self.createdAt = createdAt
        self.isPinned = isPinned
        self.sourceApp = sourceApp
    }

    var previewText: String {
        switch content {
        case .text(let value):
            return value
                .replacingOccurrences(of: "\r\n", with: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        case .image(_, let width, let height):
            return "Image (\(width) × \(height))"
        case .files(let paths):
            let names = paths.prefix(3).map { URL(fileURLWithPath: $0).lastPathComponent }
            if paths.count > 3 {
                return names.joined(separator: ", ") + " +\(paths.count - 3) more"
            }
            return names.joined(separator: "\n")
        }
    }

    var characterMeta: String? {
        switch content {
        case .text(let value):
            let lines = value.components(separatedBy: .newlines).count
            if lines > 1 {
                return "\(lines) lines · \(value.count) chars"
            }
            return "\(value.count) chars"
        case .image(_, let width, let height):
            return "\(width) × \(height) px"
        case .files(let paths):
            if let first = paths.first, paths.count == 1 {
                return URL(fileURLWithPath: first).deletingLastPathComponent().path
            }
            return "\(paths.count) items"
        }
    }

    func relativeTimestamp(now: Date = Date()) -> String {
        let elapsed = max(0, now.timeIntervalSince(createdAt))
        if elapsed < 10 { return "Just now" }
        if elapsed < 60 { return "\(Int(elapsed))s ago" }
        if elapsed < 3600 { return "\(Int(elapsed / 60))m ago" }
        if elapsed < 86400 { return "\(Int(elapsed / 3600))h ago" }
        return "\(Int(elapsed / 86400))d ago"
    }

    static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
