import AppKit
import ClipSnapCore
import SwiftUI

struct EditorContentView: View {
    @ObservedObject var viewModel: EditorViewModel

    var body: some View {
        VStack(spacing: 0) {
            topToolbar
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
        .frame(minWidth: 820, minHeight: 520)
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

    private var topToolbar: some View {
        HStack(spacing: 12) {
            Picker("Tool", selection: $viewModel.activeTool) {
                Label("Box", systemImage: "rectangle").tag(EditorTool.box)
                Label("Select", systemImage: "cursorarrow").tag(EditorTool.select)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 138)
            .help("Box (R) draws boxes · Select (V) moves & resizes boxes")

            Divider().frame(height: 22)

            HStack(spacing: 5) {
                ForEach(AnnotationColor.presets.prefix(6), id: \.name) { preset in
                    let isSelected = viewModel.strokeColor == preset.color
                    Button {
                        viewModel.applyColor(preset.color)
                    } label: {
                        Circle()
                            .fill(preset.color.swiftUIColor)
                            .frame(width: 16, height: 16)
                            .overlay(
                                Circle()
                                    .stroke(Color.primary.opacity(isSelected ? 0.85 : 0.2), lineWidth: isSelected ? 2 : 1)
                                    .padding(-2)
                            )
                    }
                    .buttonStyle(.plain)
                    .help(preset.name)
                }

                ColorPicker("", selection: $viewModel.customColor, supportsOpacity: false)
                    .labelsHidden()
                    .frame(width: 22, height: 22)
                    .help("Custom box color")
                    .onChange(of: viewModel.customColor) { _, newValue in
                        viewModel.applyColor(AnnotationColor(nsColor: NSColor(newValue)))
                    }
            }

            Divider().frame(height: 22)

            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Image(systemName: "lineweight")
                        .font(.system(size: 11))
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
                    .frame(width: 72)
                    .help("Box border thickness")

                    Text("\(Int(viewModel.lineWidth))px")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundColor(.secondary)
                        .frame(width: 30, alignment: .trailing)
                }

                Button {
                    viewModel.toggleRoundedCorners()
                } label: {
                    Image(systemName: viewModel.roundedCorners ? "square.dashed" : "rectangle.roundedtop")
                        .symbolVariant(viewModel.roundedCorners ? .fill : .none)
                }
                .buttonStyle(.bordered)
                .tint(viewModel.roundedCorners ? .accentColor : nil)
                .help(viewModel.roundedCorners ? "Rounded corners: ON" : "Rounded corners: OFF")

                Button {
                    viewModel.toggleTintFill()
                } label: {
                    Image(systemName: viewModel.tintFill ? "square.fill" : "square")
                }
                .buttonStyle(.bordered)
                .tint(viewModel.tintFill ? .red : nil)
                .help(viewModel.tintFill ? "Subtle fill tint: ON" : "Subtle fill tint: OFF")
            }

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                Button { viewModel.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(.bordered)
                    .disabled(!viewModel.canUndo)
                    .help("Undo (⌘Z)")

                Button { viewModel.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                    .buttonStyle(.bordered)
                    .disabled(!viewModel.canRedo)
                    .help("Redo (⌘⇧Z)")

                Button { viewModel.deleteSelectedBox() } label: { Image(systemName: "trash") }
                    .buttonStyle(.bordered)
                    .disabled(viewModel.selectedAnnotationID == nil)
                    .help("Delete selected box (⌫)")
            }

            Divider().frame(height: 22)

            HStack(spacing: 6) {
                Button {
                    viewModel.saveImagePanel()
                } label: {
                    Label("Save", systemImage: "square.and.arrow.down")
                        .font(.system(size: 12, weight: .medium))
                }
                .buttonStyle(.bordered)
                .help("Save annotated screenshot as PNG or JPEG (⌘S)")

                Button {
                    viewModel.copyToClipboardAndClose()
                } label: {
                    Label("Copy & Close", systemImage: "doc.on.doc")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .help("Copy annotated screenshot to clipboard & close editor (⌘C)")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Color(nsColor: .windowBackgroundColor))
    }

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

            if !viewModel.annotations.isEmpty {
                Button("Clear Boxes") {
                    viewModel.clearAllAnnotations()
                }
                .buttonStyle(.link)
                .font(.system(size: 11.5))
            }

            Spacer()

            Text(viewModel.activeTool == .box
                 ? "Drag anywhere to draw a red box · ⌘C to Copy & Close"
                 : "Click a box to move or drag handles to resize · ⌘C to Copy & Close")
                .font(.system(size: 11.5))
                .foregroundColor(.secondary)

            Spacer()

            HStack(spacing: 4) {
                Button { viewModel.zoomOut() } label: { Image(systemName: "minus.magnifyingglass") }
                    .buttonStyle(.borderless)
                    .help("Zoom Out (⌘-)")

                Button(viewModel.fitToWindow ? "Fit" : "\(Int((viewModel.zoomScale * 100).rounded()))%") {
                    if viewModel.fitToWindow { viewModel.zoomActualSize() } else { viewModel.zoomFit() }
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(minWidth: 44)
                .help("Toggle Fit / 100% (⌘0 / ⌘9)")

                Button { viewModel.zoomIn() } label: { Image(systemName: "plus.magnifyingglass") }
                    .buttonStyle(.borderless)
                    .help("Zoom In (⌘+)")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
