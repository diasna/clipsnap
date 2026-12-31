import AppKit
import ClipSnapCore
import SwiftUI

struct EditorContentView: View {
    @ObservedObject var viewModel: EditorViewModel

    var body: some View {
        VStack(spacing: 0) {
            primaryActionBar
            Divider()
            boxStyleBar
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
            .animation(.easeInOut(duration: 0.2), value: viewModel.toastMessage)

            Divider()
            bottomStatusBar
        }
        .frame(minWidth: 960, minHeight: 640)
        .onChange(of: viewModel.strokeColor) { _, newColor in
            viewModel.customColor = newColor.swiftUIColor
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
                Label("Select", systemImage: "cursorarrow").tag(EditorTool.select)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 176)
            .help("Box (R) draws boxes · Select (V) moves & resizes boxes")

            Divider().frame(height: 20)

            HStack(spacing: 6) {
                Button { viewModel.undo() } label: {
                    Label("Undo", systemImage: "arrow.uturn.backward")
                        .labelStyle(.iconOnly)
                        .frame(width: 22)
                }
                .buttonStyle(.bordered)
                .disabled(!viewModel.canUndo)
                .help("Undo (⌘Z)")

                Button { viewModel.redo() } label: {
                    Label("Redo", systemImage: "arrow.uturn.forward")
                        .labelStyle(.iconOnly)
                        .frame(width: 22)
                }
                .buttonStyle(.bordered)
                .disabled(!viewModel.canRedo)
                .help("Redo (⌘⇧Z)")

                Button { viewModel.deleteSelectedBox() } label: {
                    Label("Delete Box", systemImage: "trash")
                        .labelStyle(.iconOnly)
                        .frame(width: 22)
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.selectedAnnotationID == nil)
                .help("Delete selected box (⌫)")
            }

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
                .help("Copy annotated screenshot to clipboard & close editor (⌘C)")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Row 2: Dedicated Box Style Controls (Zero Overlap)

    private var boxStyleBar: some View {
        HStack(spacing: 18) {
            // Color swatches + naturally sized macOS ColorPicker
            HStack(spacing: 10) {
                Text("Color")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.secondary)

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

                ColorPicker("Custom", selection: $viewModel.customColor, supportsOpacity: false)
                    .labelsHidden()
                    .fixedSize()
                    .padding(.leading, 4)
                    .help("Pick any custom color")
                    .onChange(of: viewModel.customColor) { _, newValue in
                        viewModel.applyColor(AnnotationColor(nsColor: NSColor(newValue)))
                    }
            }

            Divider().frame(height: 18)

            // Border width slider
            HStack(spacing: 8) {
                Text("Thickness")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.secondary)

                Slider(
                    value: Binding(
                        get: { viewModel.lineWidth },
                        set: { viewModel.applyLineWidth($0) }
                    ),
                    in: 2...16,
                    step: 1,
                    onEditingChanged: { editing in
                        if editing {
                            viewModel.sliderStartAnnotations = viewModel.annotations
                        } else if let start = viewModel.sliderStartAnnotations {
                            viewModel.commitLineWidthChange(previousAnnotations: start)
                            viewModel.sliderStartAnnotations = nil
                        }
                    }
                )
                .frame(width: 110)
                .help("Box border thickness")

                Text("\(Int(viewModel.lineWidth)) px")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundColor(.secondary)
                    .frame(width: 38, alignment: .trailing)
            }

            Divider().frame(height: 18)

            // Clear labeled toggles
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
                .help("Toggle subtle translucent fill inside box")
            }

            Spacer(minLength: 12)

            if !viewModel.annotations.isEmpty {
                Button("Clear Boxes") {
                    viewModel.clearAllAnnotations()
                }
                .buttonStyle(.link)
                .font(.system(size: 11.5))
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 8)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
    }

    // MARK: - Bottom Status Bar

    private var bottomStatusBar: some View {
        HStack(spacing: 14) {
            let size = viewModel.imagePixelSize
            Text("\(Int(size.width)) × \(Int(size.height)) px")
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundColor(.secondary)

            Text("•").foregroundColor(.secondary.opacity(0.5))

            Text(viewModel.annotations.count == 1 ? "1 box" : "\(viewModel.annotations.count) boxes")
                .font(.system(size: 11.5))
                .foregroundColor(.secondary)

            Spacer()

            Text(viewModel.activeTool == .box
                 ? "Drag anywhere on the image to draw a box · ⌘C to Copy & Close"
                 : "Click a box to move or drag handles to resize · ⌘C to Copy & Close")
                .font(.system(size: 11.5))
                .foregroundColor(.secondary)

            Spacer()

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
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 7)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
