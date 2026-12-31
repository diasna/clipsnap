import AppKit
import ClipSnapCore
import SwiftUI

struct EditorContentView: View {
    @ObservedObject var viewModel: EditorViewModel
    @FocusState private var isBoxLabelFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            markupToolbar
                .fixedSize(horizontal: false, vertical: true)
            Divider()

            ZStack(alignment: .bottom) {
                AnnotationCanvasView(viewModel: viewModel)

                if let toast = viewModel.toastMessage {
                    Text(toast)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(
                            Capsule()
                                .fill(Color.black.opacity(0.82))
                                .shadow(color: .black.opacity(0.25), radius: 8, x: 0, y: 3)
                        )
                        .padding(.bottom, 18)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .animation(.easeInOut(duration: 0.2), value: viewModel.toastMessage)

            Divider()
            bottomStatusBar
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(minWidth: 960, maxWidth: .infinity, minHeight: 640, maxHeight: .infinity)
        .onChange(of: viewModel.strokeColor) { _, newColor in
            viewModel.customColor = newColor.swiftUIColor
        }
        .onChange(of: viewModel.boxLabelFocusRequestID) { _, _ in
            DispatchQueue.main.async {
                isBoxLabelFocused = true
            }
        }
        .alert("ClipSnap Editor", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    // MARK: - Single Apple Preview-Style Markup Toolbar

    private var markupToolbar: some View {
        HStack(spacing: 10) {
            shapesToolbarButton
            addTextToolbarButton
            toolbarDivider
            thicknessToolbarButton
            borderColorToolbarButton
            fillToolbarButton
            textStyleToolbarButton
            toolbarDivider
            historyToolbarButtons
            Spacer(minLength: 16)
            exportToolbarButtons
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var shapesToolbarButton: some View {
        Button {
            viewModel.togglePopover(.shapes)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "square.on.circle")
                    .font(.system(size: 15, weight: .regular))
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(toolbarButtonHighlight(viewModel.activePopover == .shapes))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("Insert Box (R) or drag anywhere on image")
        .popover(isPresented: popoverBinding(.shapes), arrowEdge: .bottom) {
            shapesPopover
        }
    }

    private var addTextToolbarButton: some View {
        Button {
            viewModel.insertNewTextSmart()
        } label: {
            Image(systemName: "character.textbox")
                .font(.system(size: 16, weight: .regular))
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(toolbarButtonHighlight(viewModel.editingTextID != nil))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("Add Text (T) — puts text on selected box or standalone")
    }

    private var thicknessToolbarButton: some View {
        Button {
            viewModel.togglePopover(.thickness)
        } label: {
            HStack(spacing: 5) {
                lineThicknessIcon
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(toolbarButtonHighlight(viewModel.activePopover == .thickness))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("Border Thickness & Corners (\(Int(viewModel.lineWidth)) px)")
        .popover(isPresented: popoverBinding(.thickness), arrowEdge: .bottom) {
            thicknessPopover
        }
    }

    private var borderColorToolbarButton: some View {
        Button {
            viewModel.togglePopover(.borderColor)
        } label: {
            HStack(spacing: 5) {
                borderColorIcon
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(toolbarButtonHighlight(viewModel.activePopover == .borderColor))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("Border / Text Color")
        .popover(isPresented: popoverBinding(.borderColor), arrowEdge: .bottom) {
            borderColorPopover
        }
    }

    private var fillToolbarButton: some View {
        Button {
            viewModel.togglePopover(.fill)
        } label: {
            HStack(spacing: 5) {
                fillStyleIcon
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(toolbarButtonHighlight(viewModel.activePopover == .fill))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("Box Fill Tint / Text Backdrop")
        .popover(isPresented: popoverBinding(.fill), arrowEdge: .bottom) {
            fillPopover
        }
    }

    private var textStyleToolbarButton: some View {
        Button {
            viewModel.togglePopover(.textStyle)
        } label: {
            HStack(spacing: 4) {
                Text("Aa")
                    .font(.system(size: 14, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .background(toolbarButtonHighlight(viewModel.activePopover == .textStyle))
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help("Text Size, Backdrop & Box Label")
        .popover(isPresented: popoverBinding(.textStyle), arrowEdge: .bottom) {
            textStylePopover
        }
    }

    private var historyToolbarButtons: some View {
        HStack(spacing: 4) {
            Button { viewModel.undo() } label: {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 13.5, weight: .medium))
                    .frame(width: 26, height: 24)
            }
            .buttonStyle(.plain)
            .opacity(viewModel.canUndo ? 1 : 0.35)
            .disabled(!viewModel.canUndo)
            .help("Undo (⌘Z)")

            Button { viewModel.redo() } label: {
                Image(systemName: "arrow.uturn.forward")
                    .font(.system(size: 13.5, weight: .medium))
                    .frame(width: 26, height: 24)
            }
            .buttonStyle(.plain)
            .opacity(viewModel.canRedo ? 1 : 0.35)
            .disabled(!viewModel.canRedo)
            .help("Redo (⌘⇧Z)")

            Button { viewModel.deleteSelected() } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13.5, weight: .medium))
                    .frame(width: 26, height: 24)
            }
            .buttonStyle(.plain)
            .opacity(viewModel.hasSelection ? 1 : 0.35)
            .disabled(!viewModel.hasSelection)
            .help("Delete selected item (⌫)")
        }
        .fixedSize()
    }

    private var exportToolbarButtons: some View {
        HStack(spacing: 10) {
            if viewModel.totalAnnotationCount > 0 {
                Button("Clear") {
                    viewModel.clearAllAnnotations()
                }
                .buttonStyle(.link)
                .font(.system(size: 12))
                .fixedSize()
            }

            Button {
                viewModel.saveImagePanel()
            } label: {
                Label("Save…", systemImage: "square.and.arrow.down")
                    .font(.system(size: 12.5, weight: .medium))
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .fixedSize()
            .help("Save annotated screenshot as PNG or JPEG (⌘S)")

            Button {
                viewModel.copyToClipboardAndClose()
            } label: {
                Label("Copy & Close", systemImage: "doc.on.doc")
                    .font(.system(size: 12.5, weight: .semibold))
                    .padding(.horizontal, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .controlSize(.regular)
            .fixedSize()
            .help("Copy annotated screenshot to clipboard & close editor (⌘C)")
        }
    }

    // MARK: - Preview-Style Toolbar Icons

    private var toolbarDivider: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.16))
            .frame(width: 1, height: 20)
            .padding(.horizontal, 4)
    }

    @ViewBuilder
    private func toolbarButtonHighlight(_ isActive: Bool) -> some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(isActive ? Color.primary.opacity(0.14) : Color.clear)
    }

    private var lineThicknessIcon: some View {
        VStack(spacing: 2.5) {
            RoundedRectangle(cornerRadius: 0.75).fill(Color.primary.opacity(0.85)).frame(width: 14, height: 1.5)
            RoundedRectangle(cornerRadius: 1).fill(Color.primary.opacity(0.85)).frame(width: 14, height: 2.5)
            RoundedRectangle(cornerRadius: 1).fill(Color.primary.opacity(0.85)).frame(width: 14, height: 4.0)
        }
        .frame(width: 16, height: 16)
    }

    private var borderColorIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.primary.opacity(0.14))
                .frame(width: 20, height: 18)
            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .stroke(viewModel.strokeColor.swiftUIColor, lineWidth: 2.2)
                .frame(width: 14, height: 12)
        }
    }

    private var fillStyleIcon: some View {
        let isFilled = viewModel.isFillActiveForCurrentSelection
        return ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(isFilled ? viewModel.strokeColor.swiftUIColor.opacity(0.85) : Color.white)
                .frame(width: 20, height: 18)
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(Color.primary.opacity(0.28), lineWidth: 1)
                )

            if !isFilled {
                Rectangle()
                    .fill(Color.red)
                    .frame(width: 18, height: 2)
                    .rotationEffect(.degrees(-42))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        }
    }

    private func popoverBinding(_ target: ToolbarPopover) -> Binding<Bool> {
        Binding(
            get: { viewModel.activePopover == target },
            set: { isPresented in
                if !isPresented && viewModel.activePopover == target {
                    viewModel.activePopover = nil
                }
            }
        )
    }

    // MARK: - Popovers

    private var shapesPopover: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Insert Box")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(.secondary)

            HStack(spacing: 10) {
                Button {
                    viewModel.insertCenteredBox(rounded: false)
                } label: {
                    VStack(spacing: 6) {
                        Rectangle()
                            .stroke(viewModel.strokeColor.swiftUIColor, lineWidth: 2.5)
                            .frame(width: 34, height: 24)
                        Text("Sharp Box")
                            .font(.system(size: 11))
                    }
                    .frame(width: 78, height: 58)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.primary.opacity(!viewModel.roundedCorners ? 0.1 : 0.04))
                    )
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.insertCenteredBox(rounded: true)
                } label: {
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(viewModel.strokeColor.swiftUIColor, lineWidth: 2.5)
                            .frame(width: 34, height: 24)
                        Text("Rounded")
                            .font(.system(size: 11))
                    }
                    .frame(width: 78, height: 58)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.primary.opacity(viewModel.roundedCorners ? 0.1 : 0.04))
                    )
                }
                .buttonStyle(.plain)
            }

            Text("Tip: You can also drag directly on empty canvas space to draw a box.")
                .font(.system(size: 10.5))
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 170)
        }
        .padding(12)
    }

    private var thicknessPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Border Thickness")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(.secondary)

            VStack(spacing: 4) {
                ForEach([2.0, 4.0, 6.0, 8.0, 12.0, 16.0], id: \.self) { width in
                    let isSelected = abs(viewModel.lineWidth - width) < 0.5
                    Button {
                        let prev = viewModel.currentSnapshot
                        viewModel.applyLineWidth(width)
                        viewModel.commitSliderChange(previousSnapshot: prev)
                    } label: {
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: width / 3)
                                .fill(viewModel.strokeColor.swiftUIColor)
                                .frame(width: 96, height: min(12, max(2, width * 0.75)))
                            Text(verbatim: "\(Int(width)) px")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(.secondary)
                                .frame(width: 36, alignment: .trailing)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6)
                                .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            HStack(spacing: 8) {
                Button {
                    viewModel.setRoundedCorners(false)
                } label: {
                    Text("Sharp")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(!viewModel.roundedCorners ? .accentColor : nil)

                Button {
                    viewModel.setRoundedCorners(true)
                } label: {
                    Text("Rounded")
                        .font(.system(size: 11.5, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(viewModel.roundedCorners ? .accentColor : nil)
            }
        }
        .padding(12)
        .frame(width: 184)
    }

    private var borderColorPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Color")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(.secondary)

            LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: 8), count: 4), spacing: 8) {
                ForEach(AnnotationColor.presets, id: \.name) { preset in
                    let isSelected = viewModel.strokeColor == preset.color
                    Button {
                        viewModel.applyColor(preset.color)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(preset.color.swiftUIColor)
                                .frame(width: 22, height: 22)
                            Circle()
                                .stroke(
                                    isSelected ? Color.primary : Color.primary.opacity(0.2),
                                    lineWidth: isSelected ? 2.2 : 1
                                )
                                .frame(width: isSelected ? 27 : 22, height: isSelected ? 27 : 22)
                        }
                        .frame(width: 28, height: 28)
                    }
                    .buttonStyle(.plain)
                    .help(preset.name)
                }
            }

            Divider()

            HStack {
                Text("Custom")
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                Spacer()
                ColorPicker("Custom", selection: $viewModel.customColor, supportsOpacity: false)
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: viewModel.customColor) { _, newValue in
                        viewModel.applyColor(AnnotationColor(nsColor: NSColor(newValue)))
                    }
            }
        }
        .padding(12)
        .frame(width: 168)
    }

    private var fillPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(viewModel.selectedTextID != nil ? "Text Backdrop" : "Box Fill")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(.secondary)

            HStack(spacing: 10) {
                Button {
                    if viewModel.selectedTextID != nil {
                        viewModel.setTextBackground(false)
                    } else {
                        viewModel.setTintFill(false)
                    }
                    viewModel.activePopover = nil
                } label: {
                    VStack(spacing: 5) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6)
                                .fill(Color.white)
                                .frame(width: 34, height: 24)
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.25), lineWidth: 1))
                            Rectangle()
                                .fill(Color.red)
                                .frame(width: 28, height: 2.2)
                                .rotationEffect(.degrees(-34))
                        }
                        Text("None")
                            .font(.system(size: 11))
                    }
                    .frame(width: 72, height: 54)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.primary.opacity(!viewModel.isFillActiveForCurrentSelection ? 0.12 : 0.04))
                    )
                }
                .buttonStyle(.plain)

                Button {
                    if viewModel.selectedTextID != nil {
                        viewModel.setTextBackground(true)
                    } else {
                        viewModel.setTintFill(true)
                    }
                    viewModel.activePopover = nil
                } label: {
                    VStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 6)
                            .fill(viewModel.strokeColor.swiftUIColor.opacity(viewModel.selectedTextID != nil ? 0.9 : 0.25))
                            .frame(width: 34, height: 24)
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(viewModel.strokeColor.swiftUIColor, lineWidth: 1.5)
                            )
                        Text(viewModel.selectedTextID != nil ? "Pill" : "Tint Fill")
                            .font(.system(size: 11))
                    }
                    .frame(width: 72, height: 54)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.primary.opacity(viewModel.isFillActiveForCurrentSelection ? 0.12 : 0.04))
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(12)
    }

    private var textStylePopover: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Text & Label")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(.secondary)

            // Font size slider
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Font Size")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(verbatim: "\(Int(viewModel.textFontSize)) px")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(.secondary)
                }

                Slider(
                    value: Binding(
                        get: { viewModel.textFontSize },
                        set: { viewModel.applyTextFontSize($0) }
                    ),
                    in: 14...56,
                    step: 2,
                    onEditingChanged: { editing in
                        if editing {
                            viewModel.sliderStartSnapshot = viewModel.currentSnapshot
                        } else if let start = viewModel.sliderStartSnapshot {
                            viewModel.commitSliderChange(previousSnapshot: start)
                            viewModel.sliderStartSnapshot = nil
                        }
                    }
                )
            }

            Toggle("Text Pill Backdrop", isOn: Binding(
                get: { viewModel.textHasBackground },
                set: { viewModel.setTextBackground($0) }
            ))
            .font(.system(size: 12))

            if let selectedBox = viewModel.selectedAnnotation {
                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    Text("Attached Box Label")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.secondary)

                    TextField(
                        "Type label on selected box…",
                        text: Binding(
                            get: { selectedBox.label },
                            set: { viewModel.updateSelectedBoxLabel($0) }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .focused($isBoxLabelFocused)
                    .onSubmit {
                        viewModel.commitBoxLabelEdit()
                        viewModel.activePopover = nil
                    }
                }
            } else if let selectedText = viewModel.selectedTextAnnotation {
                Button("Edit Selected Text") {
                    viewModel.activePopover = nil
                    viewModel.beginEditingExistingText(id: selectedText.id)
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(14)
        .frame(width: 224)
    }

    // MARK: - Bottom Status Bar

    private var bottomStatusBar: some View {
        HStack(spacing: 14) {
            let size = viewModel.imagePixelSize
            Text(verbatim: "\(Int(size.width)) × \(Int(size.height)) px")
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .fixedSize()

            Text("•")
                .foregroundColor(.secondary.opacity(0.5))
                .fixedSize()

            Text(verbatim: summaryCountText)
                .font(.system(size: 11.5))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .fixedSize()

            Spacer(minLength: 12)

            Text("Drag empty space to draw box · Drag box/text to move · Press T for text · ⌘C Copy & Close")
                .font(.system(size: 11.5))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 12)

            HStack(spacing: 6) {
                Button { viewModel.zoomOut() } label: { Image(systemName: "minus.magnifyingglass") }
                    .buttonStyle(.borderless)
                    .help("Zoom Out (⌘-)")

                Button(viewModel.fitToWindow ? "Fit" : "\(Int((viewModel.zoomScale * 100).rounded()))%") {
                    if viewModel.fitToWindow { viewModel.zoomActualSize() } else { viewModel.zoomFit() }
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(minWidth: 46)
                .help("Toggle Fit / 100% (⌘0 / ⌘9)")

                Button { viewModel.zoomIn() } label: { Image(systemName: "plus.magnifyingglass") }
                    .buttonStyle(.borderless)
                    .help("Zoom In (⌘+)")
            }
            .fixedSize()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var summaryCountText: String {
        let boxes = viewModel.annotations.count
        let texts = viewModel.textAnnotations.count
        let boxPart = boxes == 1 ? "1 box" : "\(boxes) boxes"
        if texts == 0 { return boxPart }
        let textPart = texts == 1 ? "1 text" : "\(texts) texts"
        return "\(boxPart), \(textPart)"
    }
}
