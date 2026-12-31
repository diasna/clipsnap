import AppKit
import SwiftUI

struct ClipboardPopupView: View {
    let store: ClipboardStore
    @Bindable var state: PopupState
    let onSelectItem: (ClipboardItem) -> Void
    let onEditImageItem: (ClipboardItem) -> Void
    let onClose: () -> Void
    let onRequestAccessibility: () -> Void

    @FocusState private var isSearchFocused: Bool

    private var visibleItems: [ClipboardItem] {
        store.filteredItems(searchText: state.searchText, filter: state.selectedFilter)
    }

    private var unpinnedCount: Int {
        store.items.filter { !$0.isPinned }.count
    }

    var body: some View {
        ZStack {
            VisualEffectBackground(material: .popover, blendingMode: .behindWindow)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

            VStack(spacing: 0) {
                headerBar
                searchBar
                filterBar

                Divider()
                    .opacity(0.45)

                contentList

                if !state.isAccessibilityTrusted {
                    accessibilityBanner
                }

                Divider()
                    .opacity(0.4)

                footerBar
            }
        }
        .frame(width: 390, height: 530)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
        .onChange(of: state.focusRequestID) { _, _ in
            DispatchQueue.main.async {
                isSearchFocused = true
            }
        }
        .onChange(of: state.searchText) { _, _ in
            state.ensureValidSelection(in: visibleItems)
        }
        .onChange(of: state.selectedFilter) { _, _ in
            state.ensureValidSelection(in: visibleItems)
        }
        .onAppear {
            DispatchQueue.main.async {
                isSearchFocused = true
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "clipboard.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.tint)

            Text("Clipboard")
                .font(.system(size: 15, weight: .semibold))

            if store.isPaused {
                Text("Paused")
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.orange.opacity(0.2))
                    .foregroundStyle(.orange)
                    .clipShape(Capsule())
            } else {
                Text("\(store.items.count)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Color.primary.opacity(0.07))
                    .clipShape(Capsule())
            }

            Spacer()

            Button {
                store.clearUnpinned()
                state.ensureValidSelection(in: visibleItems)
            } label: {
                Text("Clear all")
                    .font(.system(size: 11.5, weight: .medium))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(unpinnedCount > 0 ? 0.08 : 0.03))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(unpinnedCount == 0)
            .opacity(unpinnedCount > 0 ? 1 : 0.45)
            .help("Clear all unpinned items (pinned items are kept; unpinned auto-expire after 3 days)")

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Color.primary.opacity(0.06))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Close (Esc)")
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    // MARK: - Search

    private var searchBar: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)

            TextField("Search clipboard history…", text: $state.searchText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($isSearchFocused)

            if !state.searchText.isEmpty {
                Button {
                    state.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.primary.opacity(0.07))
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
        )
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    // MARK: - Filters

    private var filterBar: some View {
        HStack(spacing: 6) {
            ForEach(ClipboardFilter.allCases) { filter in
                let isActive = state.selectedFilter == filter
                Button {
                    state.selectedFilter = filter
                } label: {
                    HStack(spacing: 4) {
                        if filter == .pinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9))
                        }
                        Text(filter.rawValue)
                            .font(.system(size: 11.5, weight: isActive ? .semibold : .medium))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(isActive ? Color.accentColor.opacity(0.18) : Color.clear)
                    .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            Spacer()

            Text("⌃⇧V")
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    // MARK: - List

    private var contentList: some View {
        Group {
            if visibleItems.isEmpty {
                emptyStateView
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 7) {
                            ForEach(Array(visibleItems.enumerated()), id: \.element.id) { index, item in
                                ClipboardCardRow(
                                    item: item,
                                    index: index,
                                    isSelected: state.selectedItemID == item.id,
                                    isHovered: state.hoveredItemID == item.id,
                                    referenceDate: state.lastOpenedAt,
                                    imageProvider: { store.loadThumbnail(filename: $0) },
                                    onSelect: { onSelectItem(item) },
                                    onEditImage: { onEditImageItem(item) },
                                    onTogglePin: { store.togglePin(item) },
                                    onDelete: {
                                        store.delete(item)
                                        state.ensureValidSelection(in: visibleItems)
                                    }
                                )
                                .id(item.id)
                                .onHover { hovering in
                                    if hovering {
                                        state.hoveredItemID = item.id
                                    } else if state.hoveredItemID == item.id {
                                        state.hoveredItemID = nil
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                    }
                    .onChange(of: state.selectedItemID) { _, newID in
                        guard let newID else { return }
                        withAnimation(.easeOut(duration: 0.12)) {
                            proxy.scrollTo(newID, anchor: .center)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyStateView: some View {
        VStack(spacing: 10) {
            Image(systemName: state.searchText.isEmpty ? "clipboard" : "magnifyingglass")
                .font(.system(size: 30, weight: .light))
                .foregroundStyle(.tertiary)

            Text(emptyTitle)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.secondary)

            Text(emptySubtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyTitle: String {
        if !state.searchText.isEmpty { return "No matching clips" }
        switch state.selectedFilter {
        case .all:    return "Your clipboard is empty"
        case .pinned: return "No pinned items yet"
        case .text:   return "No text clips yet"
        case .images: return "No image clips yet"
        }
    }

    private var emptySubtitle: String {
        if !state.searchText.isEmpty {
            return "Try a different keyword or switch filters."
        }
        return "Copy text, images, or screenshots (⌘⌃⇧4) anywhere on your Mac and press ⌃⇧V to view, edit, or paste."
    }

    // MARK: - Accessibility Banner

    private var accessibilityBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.raised.circle.fill")
                .font(.system(size: 14))
                .foregroundStyle(.orange)

            Text("Enable Accessibility for instant auto-paste (currently copies to clipboard)")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)

            Spacer(minLength: 4)

            Button("Enable") {
                onRequestAccessibility()
            }
            .font(.system(size: 11, weight: .semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.orange.opacity(0.2))
            .foregroundStyle(.orange)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.orange.opacity(0.08))
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 10) {
            shortcutHint("↩", "Paste")
            shortcutHint("⌘E", "Edit")
            shortcutHint("⌘P", "Pin")
            shortcutHint("⌘⌫", "Del")
            Spacer()
            shortcutHint("Esc", "Close")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.03))
    }

    private func shortcutHint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 3) {
            Text(key)
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .padding(.horizontal, 4)
                .padding(.vertical, 1.5)
                .background(Color.primary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            Text(label)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Card Row

private struct ClipboardCardRow: View {
    let item: ClipboardItem
    let index: Int
    let isSelected: Bool
    let isHovered: Bool
    let referenceDate: Date
    let imageProvider: (String) -> NSImage?
    let onSelect: () -> Void
    let onEditImage: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                contentBody
                    .frame(maxWidth: .infinity, alignment: .leading)

                trailingActions
            }

            metaFooter
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(cardBorderColor, lineWidth: isSelected ? 1.25 : 0.75)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onTapGesture {
            onSelect()
        }
    }

    @ViewBuilder
    private var contentBody: some View {
        switch item.content {
        case .text:
            Text(item.previewText)
                .font(.system(size: 12.5))
                .foregroundStyle(.primary)
                .lineLimit(3)
                .multilineTextAlignment(.leading)

        case .image(let filename, _, _):
            if let nsImage = imageProvider(filename) {
                Image(nsImage: nsImage)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 96, alignment: .leading)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
                    )
            } else {
                Label("Image unavailable", systemImage: "photo")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

        case .files(let paths):
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: paths.count > 1 ? "doc.on.doc.fill" : "doc.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.tint)
                    .padding(.top, 1)

                Text(item.previewText)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(3)
            }
        }
    }

    private var trailingActions: some View {
        HStack(spacing: 4) {
            if item.content.isImage && (isHovered || isSelected) {
                Button(action: onEditImage) {
                    Image(systemName: "rectangle.dashed")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.red)
                        .frame(width: 22, height: 22)
                        .background(Color.red.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Edit with Red Box (⌘E)")
            }

            if isHovered || isSelected || item.isPinned {
                Button(action: onTogglePin) {
                    Image(systemName: item.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(item.isPinned ? Color.accentColor : Color.secondary)
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(isHovered ? 0.08 : 0.04))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(item.isPinned ? "Unpin (⌘P)" : "Pin to top (⌘P)")
            }

            if isHovered || isSelected {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Color.primary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Delete (⌘⌫)")
            } else if index < 9 {
                Text("⌘\(index + 1)")
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
            }
        }
    }

    private var metaFooter: some View {
        HStack(spacing: 6) {
            Text(item.content.kindLabel)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Color.primary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

            if let sourceApp = item.sourceApp, !sourceApp.isEmpty {
                Text(sourceApp)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if let meta = item.characterMeta {
                Text("·")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                Text(meta)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            Text(item.relativeTimestamp(now: referenceDate))
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
        }
    }

    private var cardBackground: Color {
        if isSelected { return Color.accentColor.opacity(0.14) }
        if isHovered { return Color.primary.opacity(0.08) }
        return Color.primary.opacity(0.045)
    }

    private var cardBorderColor: Color {
        isSelected ? Color.accentColor.opacity(0.55) : Color.primary.opacity(0.08)
    }
}
