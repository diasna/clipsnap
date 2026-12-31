import Foundation
import Observation

@MainActor
@Observable
final class PopupState {
    var searchText: String = ""
    var selectedFilter: ClipboardFilter = .all
    var selectedItemID: UUID?
    var hoveredItemID: UUID?
    var isAccessibilityTrusted: Bool = AutoPasteManager.isAccessibilityTrusted
    var lastOpenedAt: Date = Date()
    var focusRequestID: UUID = UUID()

    func resetForOpen(items: [ClipboardItem]) {
        searchText = ""
        selectedFilter = .all
        hoveredItemID = nil
        isAccessibilityTrusted = AutoPasteManager.isAccessibilityTrusted
        lastOpenedAt = Date()
        focusRequestID = UUID()
        selectedItemID = items.first?.id
    }

    func ensureValidSelection(in visibleItems: [ClipboardItem]) {
        if let current = selectedItemID, visibleItems.contains(where: { $0.id == current }) {
            return
        }
        selectedItemID = visibleItems.first?.id
    }

    func moveSelection(by delta: Int, in visibleItems: [ClipboardItem]) {
        guard !visibleItems.isEmpty else {
            selectedItemID = nil
            return
        }
        guard let currentID = selectedItemID,
              let currentIndex = visibleItems.firstIndex(where: { $0.id == currentID }) else {
            selectedItemID = delta >= 0 ? visibleItems.first?.id : visibleItems.last?.id
            return
        }
        let nextIndex = max(0, min(visibleItems.count - 1, currentIndex + delta))
        selectedItemID = visibleItems[nextIndex].id
    }
}
