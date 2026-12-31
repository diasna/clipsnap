import AppKit
import ClipSnapCore
import SwiftUI

struct EditorContentView: View {
    @ObservedObject var viewModel: EditorViewModel
    @FocusState private var isBoxLabelFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            primaryActionBar
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            contextualStyleBar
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

    // MARK: - Row 1: Primary Tools, History & Export

    private var primaryActionBar: some View {
        HStack(spacing: 14) {
            Picker("Tool", selection: $viewModel.activeTool) {
                Label("Red Box", systemImage: "rectangle").tag(EditorTool.box)
                Label("Text", systemImage: "textformat").tag(EditorTool.text)
                Label("Select", systemImage: "cursorarrow").tag(EditorTool.select)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 248)
            .fixedSize()
            .help("Red Box (R) · Text (T) · Select/Move (V)")

            Divider().frame(height: 20)

            HStack(spacing: 6) {
                Button { viewModel.undo() } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                        .labelStyle(.iconOnly)
                        .frame(width: 24)
                }
                .buttonStyle(.bordered)
                .disabled(!viewModel.canUndo)
                .help("Undo (⌘Z)")

                Button { viewModel.redo() } label: {
                    Label("Redo", systemImage: "arrow.uturn.forward")
                        .labelStyle(.iconOnly)
                        .frame(width: 24)
                }
                .buttonStyle(.bordered)
                .disabled(!viewModel.canRedo)
                .help("Redo (⌘⇧Z)")

                Button { viewModel.deleteSelected() } label: {
                    Label("Delete Selected", systemImage: "trash")
                        .labelStyle(.iconOnly)
                        .frame(width: 24)
                }
                .buttonStyle(.bordered)
                .disabled(!viewModel.hasSelection)
                .help("Delete selected box or text (⌫)")
            }
            .fixedSize()

            Spacer(minLength: 16)

            HStack(spacing: 10) {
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
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Row 2: Contextual Style Bar (Box vs Text Controls — Zero Overlap / Zero Wrapping)

    private var contextualStyleBar: some View {
        HStack(spacing: 16) {
            // Shared Color Swatches + Custom ColorPicker
            HStack(spacing: 10) {
                Text("Color")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .fixedSize()

                HStack(spacing: 8) {
                    ForEach(AnnotationColor.presets.prefix(6), id: \.name) { preset in
                        let isSelected = viewModel.strokeColor == preset.color
                        Button {
                            viewModel.applyColor(preset.color)
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(preset.color.swiftUIColor)
                                    .frame(width: 18, height: 18)
                                if isSelected {
                                    Circle()
                                        .stroke(Color.primary.opacity(0.85), lineWidth: 2)
                                        .frame(width: 23, height: 23)
                                } else {
                                    Circle()
                                        .stroke(Color.primary.opacity(0.18), lineWidth: 1)
                                        .frame(width: 18, height: 18)
                                }
                            }
                            .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.plain)
                        .help(preset.name)
                    }
                }
                .fixedSize()

                ColorPicker("Custom", selection: $viewModel.customColor, supportsOpacity: false)
                    .labelsHidden()
                    .fixedSize()
                    .padding(.leading, 2)
                    .help("Pick any custom color")
                    .onChange(of: viewModel.customColor) { _, newValue in
                        viewModel.applyColor(AnnotationColor(nsColor: NSColor(newValue)))
                    }
            }
            .fixedSize()

            Divider().frame(height: 18)

            if viewModel.isShowingTextStyleControls {
                textStyleControls
            } else {
                boxStyleControls
            }

            Spacer(minLength: 10)

            if viewModel.totalAnnotationCount > 0 {
                Button("Clear All") {
                    viewModel.clearAllAnnotations()
                }
                .buttonStyle(.link)
                .font(.system(size: 11.5))
                .fixedSize()
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
    }

    @ViewBuilder
    private var boxStyleControls: some View {
        HStack(spacing: 8) {
            Text("Thickness")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .fixedSize()

            Slider(
                value: Binding(
                    get: { viewModel.lineWidth },
                    set: { viewModel.applyLineWidth($0) }
                ),
                in: 2...16,
                step: 1,
                onEditingChanged: { editing in
                    if editing {
                        viewModel.sliderStartSnapshot = viewModel.currentSnapshot
                    } else if let start = viewModel.sliderStartSnapshot {
                        viewModel.commitSliderChange(previousSnapshot: start)
                        viewModel.sliderStartSnapshot = nil
                    }
                }
            )
            .frame(width: 96)
            .help("Box border thickness")

            Text(verbatim: "\(Int(viewModel.lineWidth)) px")
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .frame(width: 38, alignment: .trailing)
                .fixedSize()
        }
        .fixedSize()

        Divider().frame(height: 18)

        HStack(spacing: 8) {
            Button {
                viewModel.toggleRoundedCorners()
            } label: {
                Label("Rounded", systemImage: "rectangle.roundedtop")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(viewModel.roundedCorners ? .accentColor : nil)
            .fixedSize()
            .help("Toggle rounded box corners")

            Button {
                viewModel.toggleTintFill()
            } label: {
                Label("Fill Tint", systemImage: viewModel.tintFill ? "square.fill" : "square")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(viewModel.tintFill ? .red : nil)
            .fixedSize()
            .help("Toggle subtle translucent fill inside box")
        }
        .fixedSize()

        // Inline Box Label input whenever a box is selected (attaches callout text directly onto the box!)
        if let selectedBox = viewModel.selectedAnnotation {
            Divider().frame(height: 18)

            HStack(spacing: 6) {
                Text("Label")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .fixedSize()

                TextField(
                    "Text on box…",
                    text: Binding(
                        get: { selectedBox.label },
                        set: { viewModel.updateSelectedBoxLabel($0) }
                    )
                )
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .frame(width: 150)
                .focused($isBoxLabelFocused)
                .onSubmit {
                    viewModel.commitBoxLabelEdit()
                    isBoxLabelFocused = false
                }
                .help("Attach text label directly onto the selected box (moves with the box)")
            }
            .fixedSize()
        }
    }

    @ViewBuilder
    private var textStyleControls: some View {
        HStack(spacing: 8) {
            Text("Font Size")
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .fixedSize()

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
            .frame(width: 112)
            .help("Text font size")

            Text(verbatim: "\(Int(viewModel.textFontSize)) px")
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .frame(width: 40, alignment: .trailing)
                .fixedSize()
        }
        .fixedSize()

        Divider().frame(height: 18)

        Button {
            viewModel.toggleTextBackground()
        } label: {
            Label("Backdrop", systemImage: viewModel.textHasBackground ? "text.badge.checkmark" : "textformat")
                .font(.system(size: 11.5, weight: .medium))
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint(viewModel.textHasBackground ? .red : nil)
        .fixedSize()
        .help("Toggle contrasting pill background behind text")

        if let selectedText = viewModel.selectedTextAnnotation, viewModel.editingTextID == nil {
            Button {
                viewModel.beginEditingExistingText(id: selectedText.id)
            } label: {
                Label("Edit Text", systemImage: "pencil")
                    .font(.system(size: 11.5, weight: .medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .fixedSize()
        }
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

            Text(contextualHint)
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

    private var contextualHint: String {
        switch viewModel.activeTool {
        case .box:
            return "Drag to draw a box · Double-click a box to label it · ⌘C to Copy & Close"
        case .text:
            return "Click anywhere (standalone or on a box) to type text · Return to confirm"
        case .select:
            return "Drag boxes or text to move · Double-click to edit text or box label · ⌘C to Copy & Close"
        }
    }
}
