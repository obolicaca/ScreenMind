import AppKit
import CaptureEngine
import ScreenMindCore
import SwiftUI

/// Unified Long Image Studio window combining:
/// - Tab 1: Image Editor (Fig 5 & Fig 8 — checkerboard canvas, vector annotations, rotate/flip/crop, Pin/OCR/AI/Save/Copy)
/// - Tab 2: Image Splitter (Fig 1, Fig 2, Fig 3 — pixel rulers, draggable dashed cut lines, Smart/Equal/Exact/Grid, Overlap, PDF & Batch Save)
struct LongImageStudioView: View {
    @ObservedObject var viewModel: LongImageStudioViewModel
    var showRecaptureScrollButton: Bool = true
    let onToggleAlwaysOnTop: (Bool) -> Void
    let onOpenSettings: () -> Void
    let onNewScrollCapture: () -> Void

    @State private var editDraftStartLogical: CGPoint?
    @State private var editDraftFreehandLogical: [CGPoint] = []
    @State private var draggingTextAnnotation: (id: UUID, startLogical: CGPoint, original: AnnotationElement, didPushUndo: Bool)?
    @State private var draggingActiveInlineOrigin: CGPoint?
    @State private var lastTextTap: (id: UUID, uptime: TimeInterval)?
    @State private var isHoveringCommittedText: Bool = false
    @State private var panDragBaseOffset: CGSize?
    @State private var editPinchBaseScale: CGFloat?
    @State private var cropDragBaseRect: CGRect?
    @State private var wholeEraseDidRecordUndo: Bool = false
    @State private var draggedCutUndoPushed: Bool = false

    private var palette: ThemePalette { viewModel.palette }
    private var theme: AppTheme { viewModel.theme }
    private var lang: AppLanguage { viewModel.lang }

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

            switch viewModel.activeTab {
            case .edit:
                imageEditorBody
            case .split:
                imageSplitterBody
            }
        }
        .background(
            ThemeWindowBackdrop(theme: theme, palette: palette)
                .ignoresSafeArea()
        )
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(theme.swiftUIColorScheme)
        .frame(minWidth: 920, minHeight: 620)
    }

    // MARK: - Unified Single-Row Titlebar (Matches OCRAISplitWindow 图2)

    private var titleBar: some View {
        ZStack {
            HStack(spacing: 8) {
                // Leave space for macOS traffic lights (same single row)
                Spacer().frame(width: 72)

                let iconTheme: AppTheme = viewModel.settingsStore.settings.syncIconWithTheme ? theme : .appleMonochrome
                Image(nsImage: BrandIcons.appIconImage(for: iconTheme, style: viewModel.settingsStore.settings.logoStyle, size: 36))
                    .resizable()
                    .frame(width: 18, height: 18)
                    .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))

                Text(
                    viewModel.activeTab == .edit
                        ? L10n.text("图像编辑", "Image Editor", language: lang)
                        : L10n.text("图像分割", "Image Splitter", language: lang)
                )
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.textPrimaryColor)
                .lineLimit(1)

                Spacer()

                Text(verbatim: "\(viewModel.workingCGImage.width) × \(viewModel.workingCGImage.height) px")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textSecondaryColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(palette.controlFillColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                Rectangle()
                    .fill(palette.subtleBorderColor)
                    .frame(width: 1, height: 14)

                if showRecaptureScrollButton {
                    Button {
                        onNewScrollCapture()
                    } label: {
                        Image(systemName: "arrow.up.and.down.text.horizontal")
                            .font(.system(size: 12.5, weight: .regular))
                            .foregroundStyle(palette.textSecondaryColor)
                            .frame(width: 26, height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .darkTooltip(L10n.text("重新选区滚动截图", "New Scrolling Capture", language: lang), edge: .bottom)
                }

                Button {
                    onOpenSettings()
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12.5, weight: .regular))
                        .foregroundStyle(palette.textSecondaryColor)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .darkTooltip(L10n.text("偏好设置", "Settings", language: lang), edge: .bottom)

                Button {
                    viewModel.isPinnedOnTop.toggle()
                    onToggleAlwaysOnTop(viewModel.isPinnedOnTop)
                } label: {
                    Image(systemName: viewModel.isPinnedOnTop ? "pin.fill" : "pin")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(viewModel.isPinnedOnTop ? palette.accentInkColor : palette.textSecondaryColor)
                        .frame(width: 26, height: 26)
                        .background(viewModel.isPinnedOnTop ? palette.accentSoftColor : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .darkTooltip(L10n.text("窗口置顶", "Pin Window on Top", language: lang), edge: .bottom)
            }
            .padding(.horizontal, 14)

            // Center Mode Switcher: 图像编辑 | 图像分割
            HStack(spacing: 3) {
                titleTabButton(
                    title: L10n.text("图像编辑", "Edit", language: lang),
                    icon: "slider.horizontal.below.rectangle",
                    tab: .edit
                )
                titleTabButton(
                    title: L10n.text("图像分割", "Split", language: lang),
                    icon: "rectangle.split.2x1",
                    tab: .split
                )
            }
            .padding(3)
            .background(palette.controlFillColor)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(palette.cardBorderColor, lineWidth: 1)
            )
        }
        .frame(height: 44)
        .background(palette.isGlass ? Color.clear : palette.chromeTintColor)
    }

    private func titleTabButton(title: String, icon: String, tab: LongImageStudioInitialTab) -> some View {
        let active = viewModel.activeTab == tab
        return Button {
            if tab == .split {
                viewModel.syncWorkingImageForSplitTab()
            }
            withAnimation(.easeOut(duration: 0.14)) {
                viewModel.activeTab = tab
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                Text(title)
                    .font(.system(size: 12, weight: active ? .semibold : .medium))
            }
            .foregroundStyle(active ? palette.accentForegroundColor : palette.textSecondaryColor)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(active ? palette.accentPrimaryColor : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - TAB 1: Image Editor (Fig 5 & Fig 8)

    private var imageEditorBody: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                GeometryReader { geo in
                    let imgW = max(1, CGFloat(viewModel.workingCGImage.width))
                    let imgH = max(1, CGFloat(viewModel.workingCGImage.height))
                    let scale = max(1.0, viewModel.originalAsset.backingScaleFactor)
                    let logicalW = imgW / scale
                    let logicalH = imgH / scale
                    let fitScale = min(
                        max(0.1, (geo.size.width - 48) / logicalW),
                        max(0.1, (geo.size.height - 64) / logicalH),
                        1.0
                    )
                    let effectiveScale = viewModel.isFitMode ? fitScale : viewModel.zoomScale
                    let displayW = logicalW * effectiveScale
                    let displayH = logicalH * effectiveScale
                    let _ = { viewModel.currentEditFitScale = fitScale }()
                    let isPanMode = (viewModel.editorState.activeTool == nil && !viewModel.isCropping)
                    let maxPanX = max(0, (displayW - geo.size.width + 80) * 0.5)
                    let maxPanY = max(0, (displayH - geo.size.height + 96) * 0.5)
                    let clampedPan = CGSize(
                        width: max(-maxPanX, min(maxPanX, viewModel.editPanOffset.width)),
                        height: max(-maxPanY, min(maxPanY, viewModel.editPanOffset.height))
                    )

                    ZStack {
                        CheckerboardBackground(isDark: palette.isDarkSurface)
                            .frame(width: geo.size.width, height: geo.size.height)

                        editorCanvas(displaySize: CGSize(width: displayW, height: displayH), logicalSize: CGSize(width: logicalW, height: logicalH))
                            .offset(clampedPan)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 2)
                            .onChanged { value in
                                guard isPanMode else { return }
                                if panDragBaseOffset == nil {
                                    panDragBaseOffset = clampedPan
                                }
                                let base = panDragBaseOffset ?? .zero
                                let nextX = max(-maxPanX, min(maxPanX, base.width + value.translation.width))
                                let nextY = max(-maxPanY, min(maxPanY, base.height + value.translation.height))
                                viewModel.editPanOffset = CGSize(width: nextX, height: nextY)
                            }
                            .onEnded { _ in
                                panDragBaseOffset = nil
                            }
                    )
                    .simultaneousGesture(
                        MagnificationGesture()
                            .onChanged { value in
                                if editPinchBaseScale == nil {
                                    editPinchBaseScale = effectiveScale
                                }
                                let base = editPinchBaseScale ?? effectiveScale
                                viewModel.isFitMode = false
                                viewModel.zoomScale = max(0.20, min(4.0, base * value))
                            }
                            .onEnded { _ in
                                editPinchBaseScale = nil
                            }
                    )
                }

                // Floating side-by-side overlay: LEFT = Tool Property Bar (floatingCapsuleMode), RIGHT = Transform/Zoom Capsule
                HStack(spacing: 8) {
                    if viewModel.editorState.activeTool != nil,
                       viewModel.editorState.isPropertyBarExpanded,
                       !viewModel.isCropping
                    {
                        AnnotationPropertyBarView(
                            editorState: viewModel.editorState,
                            floatingCapsuleMode: true
                        )
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                    }

                    HStack(spacing: 4) {
                        miniZoomButton("crop", active: viewModel.isCropping, tooltip: L10n.text("裁剪", "Crop", language: lang)) {
                            viewModel.isCropping.toggle()
                            if viewModel.isCropping { viewModel.editorState.deactivateTool() }
                        }
                        miniZoomButton("rotate.left", tooltip: L10n.text("向左旋转 90°", "Rotate Left", language: lang)) {
                            viewModel.rotate(clockwise: false)
                        }
                        miniZoomButton("rotate.right", tooltip: L10n.text("向右旋转 90°", "Rotate Right", language: lang)) {
                            viewModel.rotate(clockwise: true)
                        }
                        miniZoomButton("arrow.left.and.right.righttriangle.left.righttriangle.right", tooltip: L10n.text("水平翻转", "Flip Horizontal", language: lang)) {
                            viewModel.flip(horizontal: true)
                        }

                        Rectangle().fill(palette.subtleBorderColor).frame(width: 1, height: 14).padding(.horizontal, 2)

                        miniZoomButton("minus.magnifyingglass", tooltip: L10n.text("缩小", "Zoom Out", language: lang)) {
                            viewModel.isFitMode = false
                            viewModel.zoomScale = max(0.2, viewModel.zoomScale * 0.8)
                        }
                        Button {
                            viewModel.isFitMode.toggle()
                            if viewModel.isFitMode {
                                viewModel.editPanOffset = .zero
                            } else {
                                viewModel.zoomScale = 1.0
                            }
                        } label: {
                            Text(viewModel.isFitMode ? L10n.text("适配", "Fit", language: lang) : "\(Int(viewModel.zoomScale * 100))%")
                                .font(.system(size: 11, weight: .medium, design: .monospaced))
                                .foregroundStyle(palette.textPrimaryColor)
                                .frame(minWidth: 42, height: 26)
                        }
                        .buttonStyle(.plain)
                        .darkTooltip(
                            L10n.text("切换适配 / 1:1（⌘+滚轮随时缩放）", "Toggle Fit / 1:1 (⌘+Scroll to zoom anytime)", language: lang),
                            edge: .top
                        )
                        miniZoomButton("plus.magnifyingglass", tooltip: L10n.text("放大", "Zoom In", language: lang)) {
                            viewModel.isFitMode = false
                            viewModel.zoomScale = min(4.0, viewModel.zoomScale * 1.25)
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 36)
                    .background(
                        ZStack {
                            if palette.isDarkSurface {
                                Color(hex: 0x26292E, opacity: 0.90)
                            } else {
                                Color.white.opacity(0.92)
                            }
                        }
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(
                                palette.isDarkSurface ? Color.white.opacity(0.24) : Color.black.opacity(0.14),
                                lineWidth: 1
                            )
                    )
                    .shadow(color: Color.black.opacity(palette.isDarkSurface ? 0.35 : 0.14), radius: 8, x: 0, y: 2)
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
                .animation(.easeOut(duration: 0.15), value: viewModel.editorState.activeTool)
                .animation(.easeOut(duration: 0.15), value: viewModel.isCropping)
            }

            // Crop Confirm Bar when cropping
            if viewModel.isCropping {
                HStack(spacing: 10) {
                    Text(L10n.text("拖动边框调整裁剪范围", "Drag handles to adjust crop region", language: lang))
                        .font(.system(size: 12))
                        .foregroundStyle(palette.textSecondaryColor)
                    Spacer()
                    Button(L10n.text("取消裁剪", "Cancel", language: lang)) {
                        viewModel.isCropping = false
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(palette.textSecondaryColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(palette.controlFillColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

                    Button(L10n.text("应用裁剪", "Apply Crop", language: lang)) {
                        viewModel.applyCrop()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(palette.accentForegroundColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(palette.accentPrimaryColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(palette.cardSurfaceColor)
                .overlay(alignment: .top) { Rectangle().fill(palette.subtleBorderColor).frame(height: 1) }
            }

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

            // Reused exact double-layer AnnotationToolbarView + AnnotationPropertyBarView from Screenshot/Pin (Fig 2)
            HStack {
                Spacer(minLength: 0)
                AnnotationToolbarView(
                    editorState: viewModel.editorState,
                    mode: .selectionOverlay,
                    defaultSaveDisplayPath: viewModel.settingsStore.settings.displayPath(for: .screenshot),
                    defaultSaveMode: viewModel.settingsStore.settings.exportSaveMode,
                    completeActionPinAndCopy: viewModel.settingsStore.settings.completeActionPinAndCopy,
                    showCaptureHandoffButtons: false,
                    showInlinePropertyBar: false,
                    onPin: {
                        viewModel.onRequestPin?(viewModel.makeExportAsset())
                    },
                    onScrollCapture: {
                        viewModel.syncWorkingImageForSplitTab()
                        viewModel.activeTab = .split
                    },
                    onStartRecording: {},
                    onOCR: {
                        viewModel.onRequestOCR?(viewModel.makeExportAsset())
                    },
                    onAskAI: {
                        viewModel.onRequestAI?(viewModel.makeExportAsset())
                    },
                    onCancel: {
                        viewModel.onRequestClose?()
                    },
                    onSave: { mode, format in
                        viewModel.onRequestSave?(viewModel.makeExportAsset(), mode, format)
                    },
                    onCopyOnly: {
                        viewModel.onRequestCopy?(viewModel.makeExportAsset())
                    },
                    onComplete: {
                        let asset = viewModel.makeExportAsset()
                        if let onConfirmEdit = viewModel.onConfirmEdit {
                            onConfirmEdit(asset, viewModel.didTransformImageGeometry)
                            viewModel.onRequestClose?()
                        } else {
                            if viewModel.settingsStore.settings.completeActionPinAndCopy {
                                viewModel.onRequestPin?(asset)
                            }
                            viewModel.onRequestCopy?(asset)
                            viewModel.onRequestClose?()
                        }
                    }
                )
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(palette.chromeTintColor)
        }
    }

    private func editorCanvas(displaySize: CGSize, logicalSize: CGSize) -> some View {
        let _ = viewModel.canvasRevision
        let renderedImage: NSImage = {
            if viewModel.editorState.document.elements.isEmpty && viewModel.editorState.activeDraft == nil {
                return viewModel.workingNSImage
            }
            let cg = viewModel.compositeCurrentCGImage()
            return NSImage(cgImage: cg, size: logicalSize)
        }()

        let isPanMode = (viewModel.editorState.activeTool == nil && !viewModel.isCropping)
        let allowInnerDrag = (!isPanMode) || isHoveringCommittedText
        return ZStack(alignment: .topLeading) {
            Image(nsImage: renderedImage)
                .resizable()
                .interpolation(.high)
                .frame(width: displaySize.width, height: displaySize.height)
                .shadow(color: Color.black.opacity(0.14), radius: 8, x: 0, y: 2)
                .onContinuousHover { phase in
                    switch phase {
                    case let .active(loc):
                        let canHitText = !viewModel.isCropping
                            && viewModel.editorState.inlineTextDraft == nil
                            && (viewModel.editorState.activeTool == nil || viewModel.editorState.activeTool == .text)
                        if canHitText {
                            let sx = logicalSize.width / max(1, displaySize.width)
                            let sy = logicalSize.height / max(1, displaySize.height)
                            let logicalPt = CGPoint(x: loc.x * sx, y: loc.y * sy)
                            let hit = AnnotationCanvasInteractor.hitTestCommittedText(
                                at: logicalPt,
                                editor: viewModel.editorState
                            ) != nil
                            if hit != isHoveringCommittedText {
                                isHoveringCommittedText = hit
                            }
                            if hit {
                                AnnotationCanvasInteractor.fourWayMoveCursor.set()
                            } else if viewModel.editorState.activeTool == .text {
                                NSCursor.iBeam.set()
                            } else {
                                NSCursor.arrow.set()
                            }
                        } else {
                            if isHoveringCommittedText {
                                isHoveringCommittedText = false
                            }
                            NSCursor.arrow.set()
                        }
                    case .ended:
                        if isHoveringCommittedText {
                            isHoveringCommittedText = false
                        }
                        NSCursor.arrow.set()
                    }
                }

            if viewModel.isCropping {
                cropOverlay(displaySize: displaySize)
            }

            if let draft = viewModel.editorState.inlineTextDraft {
                let scaleX = displaySize.width / max(1, logicalSize.width)
                let scaleY = displaySize.height / max(1, logicalSize.height)
                let scaledFontSize = max(10, viewModel.editorState.style.fontSize * scaleX)
                let attrs = viewModel.editorState.style.textStyle.attributedAttributes(
                    fontSize: scaledFontSize,
                    color: viewModel.editorState.style.color,
                    opacity: viewModel.editorState.style.opacity,
                    includeShadow: false
                )
                let maxBoxW = max(120, displaySize.width - draft.origin.x * scaleX - 4)
                let boxSize = AnnotationCanvasInteractor.measureInlineTextBoxSize(
                    text: draft.text,
                    attrs: attrs,
                    maxWidth: maxBoxW,
                    language: lang
                )
                let posX = min(max(4, draft.origin.x * scaleX - 4), max(4, displaySize.width - boxSize.width - 4))
                let posY = min(max(4, draft.origin.y * scaleY - 4), max(4, displaySize.height - boxSize.height - 4))

                let caretLocalPt: CGPoint? = draft.initialCaretPoint.map { pt in
                    CGPoint(
                        x: max(4, pt.x * scaleX - posX),
                        y: max(4, pt.y * scaleY - posY)
                    )
                }

                let borderHalo: CGFloat = 6
                ZStack {
                    // 6pt outer border grab ring so dragging the edge of the active text box moves it smoothly
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(Color.clear, lineWidth: borderHalo * 2)
                        .contentShape(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(lineWidth: borderHalo * 2)
                        )
                        .onHover { hovering in
                            if hovering {
                                AnnotationCanvasInteractor.fourWayMoveCursor.set()
                            } else {
                                NSCursor.arrow.set()
                            }
                        }
                        .gesture(
                            DragGesture(minimumDistance: 1)
                                .onChanged { value in
                                    if draggingActiveInlineOrigin == nil {
                                        draggingActiveInlineOrigin = draft.origin
                                    }
                                    guard let baseOrigin = draggingActiveInlineOrigin else { return }
                                    let nextX = max(4 / max(0.01, scaleX), min(logicalSize.width - 24, baseOrigin.x + value.translation.width / max(0.01, scaleX)))
                                    let nextY = max(4 / max(0.01, scaleY), min(logicalSize.height - 20, baseOrigin.y + value.translation.height / max(0.01, scaleY)))
                                    viewModel.editorState.inlineTextDraft?.origin = CGPoint(x: nextX, y: nextY)
                                    AnnotationCanvasInteractor.fourWayMoveCursor.set()
                                }
                                .onEnded { _ in
                                    draggingActiveInlineOrigin = nil
                                }
                        )

                    InlineAnnotationCanvasTextField(
                        text: Binding(
                            get: { viewModel.editorState.inlineTextDraft?.text ?? "" },
                            set: { viewModel.editorState.inlineTextDraft?.text = $0 }
                        ),
                        style: viewModel.editorState.style,
                        displayScale: scaleX,
                        accentHex: palette.accentPrimaryHex,
                        language: lang,
                        initialCaretLocalPoint: caretLocalPt,
                        onCommit: { viewModel.commitInlineText() },
                        onCancel: { viewModel.cancelInlineText() }
                    )
                    .frame(width: boxSize.width, height: boxSize.height)
                }
                .frame(width: boxSize.width, height: boxSize.height)
                .offset(x: posX, y: posY)
            }
        }
        .frame(width: displaySize.width, height: displaySize.height)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard !viewModel.isCropping else { return }
                    let loc = CGPoint(
                        x: max(0, min(displaySize.width, value.location.x)),
                        y: max(0, min(displaySize.height, value.location.y))
                    )
                    let sx = logicalSize.width / max(1, displaySize.width)
                    let sy = logicalSize.height / max(1, displaySize.height)
                    let logicalPt = CGPoint(x: loc.x * sx, y: loc.y * sy)

                    // Single-click drag on an existing committed text annotation moves it smoothly
                    if let dragging = draggingTextAnnotation {
                        let delta = CGSize(
                            width: logicalPt.x - dragging.startLogical.x,
                            height: logicalPt.y - dragging.startLogical.y
                        )
                        if hypot(delta.width, delta.height) >= 1.5 {
                            viewModel.editorState.document.updateElement(id: dragging.id, recordUndo: !dragging.didPushUndo) {
                                $0 = dragging.original.translated(by: delta)
                            }
                            if !dragging.didPushUndo {
                                draggingTextAnnotation = (dragging.id, dragging.startLogical, dragging.original, true)
                            }
                            viewModel.canvasRevision &+= 1
                            AnnotationCanvasInteractor.fourWayMoveCursor.set()
                        }
                        return
                    }

                    if editDraftStartLogical == nil,
                       viewModel.editorState.inlineTextDraft == nil,
                       (viewModel.editorState.activeTool == nil || viewModel.editorState.activeTool == .text),
                       let hitText = AnnotationCanvasInteractor.hitTestCommittedText(at: logicalPt, editor: viewModel.editorState) {
                        draggingTextAnnotation = (hitText.id, logicalPt, hitText, false)
                        editDraftStartLogical = logicalPt
                        AnnotationCanvasInteractor.fourWayMoveCursor.set()
                        return
                    }

                    guard let tool = viewModel.editorState.activeTool else { return }
                    let style = viewModel.editorState.style

                    if editDraftStartLogical == nil {
                        editDraftStartLogical = logicalPt
                        editDraftFreehandLogical = [logicalPt]
                        wholeEraseDidRecordUndo = false
                    } else {
                        editDraftFreehandLogical.append(logicalPt)
                    }
                    let startLogical = editDraftStartLogical ?? logicalPt

                    switch tool {
                    case .eraser:
                        if style.eraserMode == .wholeObject {
                            viewModel.eraseWholeObject(at: logicalPt, recordUndo: !wholeEraseDidRecordUndo)
                            wholeEraseDidRecordUndo = true
                        } else {
                            viewModel.editorState.activeDraft = AnnotationElement(
                                payload: .partialEraser(points: editDraftFreehandLogical, diameter: style.eraserDiameter),
                                color: AnnotationPalette.eraserInk,
                                opacity: 1.0,
                                lineWidth: style.eraserDiameter
                            )
                            viewModel.canvasRevision &+= 1
                        }
                    case .shape:
                        let rect = CGRect(
                            x: min(startLogical.x, logicalPt.x),
                            y: min(startLogical.y, logicalPt.y),
                            width: abs(logicalPt.x - startLogical.x),
                            height: abs(logicalPt.y - startLogical.y)
                        )
                        viewModel.editorState.activeDraft = AnnotationElement(
                            payload: .shape(geometry: style.shapeGeometry, fillMode: style.shapeFillMode, rect: rect),
                            color: style.color,
                            opacity: style.opacity,
                            lineWidth: style.lineWidth
                        )
                        viewModel.canvasRevision &+= 1
                    case .lineArrow:
                        viewModel.editorState.activeDraft = AnnotationElement(
                            payload: .lineArrow(style: style.lineArrowStyle, start: startLogical, end: logicalPt),
                            color: style.color,
                            opacity: style.opacity,
                            lineWidth: style.lineWidth
                        )
                        viewModel.canvasRevision &+= 1
                    case .pen:
                        viewModel.editorState.activeDraft = AnnotationElement(
                            payload: .pen(points: editDraftFreehandLogical),
                            color: style.color,
                            opacity: style.opacity,
                            lineWidth: style.lineWidth
                        )
                        viewModel.canvasRevision &+= 1
                    case .highlighter:
                        viewModel.editorState.activeDraft = AnnotationElement(
                            payload: .highlighter(points: editDraftFreehandLogical),
                            color: style.color,
                            opacity: min(style.opacity, 0.42),
                            lineWidth: max(12, style.lineWidth * 3.5)
                        )
                        viewModel.canvasRevision &+= 1
                    case .gaussianBlur:
                        let rect = CGRect(
                            x: min(startLogical.x, logicalPt.x),
                            y: min(startLogical.y, logicalPt.y),
                            width: abs(logicalPt.x - startLogical.x),
                            height: abs(logicalPt.y - startLogical.y)
                        )
                        viewModel.editorState.activeDraft = AnnotationElement(
                            payload: .blur(rect: rect, radius: style.blurRadius, blurStyle: style.blurStyle, geometry: style.blurGeometry),
                            color: style.color,
                            opacity: 1.0,
                            lineWidth: style.lineWidth
                        )
                        viewModel.canvasRevision &+= 1
                    case .stepCounter, .text:
                        break
                    }
                }
                .onEnded { value in
                    let finishedTextDrag = draggingTextAnnotation
                    defer {
                        draggingTextAnnotation = nil
                        editDraftStartLogical = nil
                        editDraftFreehandLogical = []
                        wholeEraseDidRecordUndo = false
                    }
                    guard !viewModel.isCropping else { return }
                    let endLoc = CGPoint(
                        x: max(0, min(displaySize.width, value.location.x)),
                        y: max(0, min(displaySize.height, value.location.y))
                    )
                    let sx = logicalSize.width / max(1, displaySize.width)
                    let sy = logicalSize.height / max(1, displaySize.height)
                    let endLogical = CGPoint(x: endLoc.x * sx, y: endLoc.y * sy)

                    if let textDrag = finishedTextDrag {
                        let moved = hypot(
                            endLogical.x - textDrag.startLogical.x,
                            endLogical.y - textDrag.startLogical.y
                        )
                        if moved < 3.5 {
                            let now = ProcessInfo.processInfo.systemUptime
                            let isDouble = (NSApp.currentEvent?.clickCount ?? 1) >= 2
                                || (lastTextTap?.id == textDrag.id && (now - (lastTextTap?.uptime ?? 0)) <= NSEvent.doubleClickInterval)
                            if isDouble {
                                lastTextTap = nil
                                viewModel.beginInlineText(
                                    at: endLogical,
                                    existingElement: textDrag.original,
                                    initialCaretPoint: endLogical
                                )
                            } else {
                                lastTextTap = (textDrag.id, now)
                            }
                        } else {
                            lastTextTap = nil
                        }
                        return
                    }

                    guard let tool = viewModel.editorState.activeTool else { return }

                    switch tool {
                    case .text:
                        viewModel.beginInlineText(at: endLogical)
                    case .stepCounter:
                        viewModel.addStepMarker(at: endLogical)
                    case .eraser:
                        if let draft = viewModel.editorState.activeDraft {
                            viewModel.addAnnotation(draft)
                        }
                    case .shape, .lineArrow, .pen, .highlighter, .gaussianBlur:
                        if let draft = viewModel.editorState.activeDraft {
                            viewModel.addAnnotation(draft)
                        }
                    }
                },
            including: allowInnerDrag ? .all : .none
        )
    }

    private func cropOverlay(displaySize: CGSize) -> some View {
        let r = viewModel.cropNormalizedRect
        let cropRect = CGRect(
            x: r.minX * displaySize.width,
            y: r.minY * displaySize.height,
            width: r.width * displaySize.width,
            height: r.height * displaySize.height
        )
        return ZStack(alignment: .topLeading) {
            Path { p in
                p.addRect(CGRect(origin: .zero, size: displaySize))
                p.addRect(cropRect)
            }
            .fill(Color.black.opacity(0.45), style: FillStyle(eoFill: true))

            Rectangle()
                .stroke(palette.accentPrimaryColor, lineWidth: 2)
                .frame(width: cropRect.width, height: cropRect.height)
                .contentShape(Rectangle())
                .offset(x: cropRect.minX, y: cropRect.minY)
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { value in
                            if cropDragBaseRect == nil { cropDragBaseRect = viewModel.cropNormalizedRect }
                            let base = cropDragBaseRect ?? viewModel.cropNormalizedRect
                            let dx = value.translation.width / max(1, displaySize.width)
                            let dy = value.translation.height / max(1, displaySize.height)
                            let newMinX = max(0, min(1 - base.width, base.minX + dx))
                            let newMinY = max(0, min(1 - base.height, base.minY + dy))
                            viewModel.cropNormalizedRect = CGRect(x: newMinX, y: newMinY, width: base.width, height: base.height)
                        }
                        .onEnded { _ in cropDragBaseRect = nil }
                )

            // All 4 corner drag handles anchored cleanly to drag-start snapshot
            cropHandle(x: cropRect.minX, y: cropRect.minY, displaySize: displaySize) { base, dx, dy in
                let minX = max(0, min(base.maxX - 0.08, base.minX + dx))
                let minY = max(0, min(base.maxY - 0.08, base.minY + dy))
                return CGRect(x: minX, y: minY, width: base.maxX - minX, height: base.maxY - minY)
            }
            cropHandle(x: cropRect.maxX, y: cropRect.minY, displaySize: displaySize) { base, dx, dy in
                let maxX = max(base.minX + 0.08, min(1, base.maxX + dx))
                let minY = max(0, min(base.maxY - 0.08, base.minY + dy))
                return CGRect(x: base.minX, y: minY, width: maxX - base.minX, height: base.maxY - minY)
            }
            cropHandle(x: cropRect.minX, y: cropRect.maxY, displaySize: displaySize) { base, dx, dy in
                let minX = max(0, min(base.maxX - 0.08, base.minX + dx))
                let maxY = max(base.minY + 0.08, min(1, base.maxY + dy))
                return CGRect(x: minX, y: base.minY, width: base.maxX - minX, height: maxY - base.minY)
            }
            cropHandle(x: cropRect.maxX, y: cropRect.maxY, displaySize: displaySize) { base, dx, dy in
                let maxX = max(base.minX + 0.08, min(1, base.maxX + dx))
                let maxY = max(base.minY + 0.08, min(1, base.maxY + dy))
                return CGRect(x: base.minX, y: base.minY, width: maxX - base.minX, height: maxY - base.minY)
            }
        }
        .frame(width: displaySize.width, height: displaySize.height)
    }

    private func cropHandle(
        x: CGFloat,
        y: CGFloat,
        displaySize: CGSize,
        transform: @escaping (CGRect, CGFloat, CGFloat) -> CGRect
    ) -> some View {
        Circle()
            .fill(Color.white)
            .frame(width: 12, height: 12)
            .overlay(Circle().stroke(palette.accentPrimaryColor, lineWidth: 2))
            .offset(x: x - 6, y: y - 6)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if cropDragBaseRect == nil { cropDragBaseRect = viewModel.cropNormalizedRect }
                        let base = cropDragBaseRect ?? viewModel.cropNormalizedRect
                        let dx = value.translation.width / max(1, displaySize.width)
                        let dy = value.translation.height / max(1, displaySize.height)
                        viewModel.cropNormalizedRect = transform(base, dx, dy)
                    }
                    .onEnded { _ in cropDragBaseRect = nil }
            )
    }

    // MARK: - TAB 2: Image Splitter (Fig 1, Fig 2, Fig 3)

    private var imageSplitterBody: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                // Left Canvas with Pixel Rulers & Interactive Draggable Cut Lines
                ZStack(alignment: .bottom) {
                    splitCanvasArea
                    splitBottomCapsule
                        .padding(.bottom, 16)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Rectangle().fill(palette.subtleBorderColor).frame(width: 1)

                // Right Inspector Panel (280pt — exact Fig 1/2/3 structure)
                splitInspectorSidebar
                    .frame(width: 280)
            }

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)

            // Bottom Footer Bar (matches Fig 1/2/3 bottom bar)
            HStack(spacing: 10) {
                Text(
                    L10n.text(
                        "\(viewModel.workingCGImage.width) × \(viewModel.workingCGImage.height) 像素 · 共 \(viewModel.splitPlan.tiles.count) 张图像",
                        "\(viewModel.workingCGImage.width) × \(viewModel.workingCGImage.height) px · \(viewModel.splitPlan.tiles.count) images",
                        language: lang
                    )
                )
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(palette.textSecondaryColor)

                Spacer()

                Button {
                    viewModel.onRequestClose?()
                } label: {
                    Text(L10n.text("取消", "Cancel", language: lang))
                        .font(.system(size: 12.2, weight: .medium))
                        .foregroundStyle(palette.textPrimaryColor)
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .background(palette.controlFillColor)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.exportSplitPDF()
                } label: {
                    Text(L10n.text("拼接为 PDF", "Export PDF", language: lang))
                        .font(.system(size: 12.2, weight: .medium))
                        .foregroundStyle(palette.textPrimaryColor)
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .background(palette.controlFillColor)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.exportAllSplitImages()
                } label: {
                    Text(L10n.text("全部保存", "Save All", language: lang))
                        .font(.system(size: 12.2, weight: .semibold))
                        .foregroundStyle(palette.accentForegroundColor)
                        .padding(.horizontal, 16)
                        .frame(height: 30)
                        .background(palette.accentPrimaryColor)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(palette.chromeTintColor)
        }
    }

    private var splitCanvasArea: some View {
        GeometryReader { geo in
            let rulerThickness: CGFloat = 28
            let pad: CGFloat = 24
            let availW = max(120, geo.size.width - rulerThickness - pad * 2)
            let availH = max(120, geo.size.height - rulerThickness - pad * 2 - 48)
            let imgW = max(1, CGFloat(viewModel.workingCGImage.width))
            let imgH = max(1, CGFloat(viewModel.workingCGImage.height))
            let baseFit = min(availW / imgW, availH / imgH)
            let displayW = imgW * baseFit * viewModel.splitZoomScale
            let displayH = imgH * baseFit * viewModel.splitZoomScale

            ScrollView([.horizontal, .vertical], showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    // Top Horizontal Pixel Ruler
                    HStack(spacing: 0) {
                        Color.clear.frame(width: rulerThickness, height: rulerThickness)
                        SplitPixelRuler(
                            pixelLength: viewModel.workingCGImage.width,
                            displayLength: displayW,
                            isHorizontal: true,
                            palette: palette
                        )
                        .frame(width: displayW, height: rulerThickness)
                    }

                    HStack(alignment: .top, spacing: 0) {
                        // Left Vertical Pixel Ruler
                        SplitPixelRuler(
                            pixelLength: viewModel.workingCGImage.height,
                            displayLength: displayH,
                            isHorizontal: false,
                            palette: palette
                        )
                        .frame(width: rulerThickness, height: displayH)

                        // Image + Tile Badges + Draggable Cut Lines
                        ZStack(alignment: .topLeading) {
                            Image(nsImage: viewModel.workingNSImage)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: displayW, height: displayH)
                                .overlay(
                                    Rectangle().stroke(palette.cardBorderColor, lineWidth: 1)
                                )

                            // Numbered tile badges (1, 2, 3, 4...) matching Fig 1/2/3
                            ForEach(viewModel.splitPlan.tiles) { tile in
                                let badgeX = (tile.cellRect.minX / imgW) * displayW + 8
                                let badgeY = (tile.cellRect.minY / imgH) * displayH + 8
                                Text(verbatim: "\(tile.index)")
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(Color.white)
                                    .frame(minWidth: 22, minHeight: 22)
                                    .padding(.horizontal, 4)
                                    .background(Color.black.opacity(0.62))
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                                    .offset(x: badgeX, y: badgeY)
                                    .allowsHitTesting(false)
                            }

                            // Draggable Vertical Cut Lines
                            ForEach(Array(viewModel.splitPlan.verticalCuts.enumerated()), id: \.offset) { idx, cutX in
                                let xPos = (CGFloat(cutX) / imgW) * displayW
                                Path { p in
                                    p.move(to: CGPoint(x: 8, y: 0))
                                    p.addLine(to: CGPoint(x: 8, y: displayH))
                                }
                                .stroke(palette.accentPrimaryColor, style: StrokeStyle(lineWidth: 1.8, dash: [6, 4]))
                                .frame(width: 16, height: displayH)
                                .contentShape(Rectangle())
                                .offset(x: xPos - 8)
                                .onHover { hovering in
                                    if hovering { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                                }
                                .gesture(
                                    DragGesture(minimumDistance: 1)
                                        .onChanged { value in
                                            if !draggedCutUndoPushed {
                                                viewModel.pushSplitUndoCheckpoint()
                                                draggedCutUndoPushed = true
                                            }
                                            let newX = Int(((xPos + value.translation.width) / max(1, displayW) * imgW).rounded())
                                            viewModel.updateManualCut(isVertical: true, index: idx, newPixelPosition: newX)
                                        }
                                        .onEnded { _ in draggedCutUndoPushed = false }
                                )
                            }

                            // Draggable Horizontal Cut Lines
                            ForEach(Array(viewModel.splitPlan.horizontalCuts.enumerated()), id: \.offset) { idx, cutY in
                                let yPos = (CGFloat(cutY) / imgH) * displayH
                                Path { p in
                                    p.move(to: CGPoint(x: 0, y: 8))
                                    p.addLine(to: CGPoint(x: displayW, y: 8))
                                }
                                .stroke(palette.accentPrimaryColor, style: StrokeStyle(lineWidth: 1.8, dash: [6, 4]))
                                .frame(width: displayW, height: 16)
                                .contentShape(Rectangle())
                                .offset(y: yPos - 8)
                                .onHover { hovering in
                                    if hovering { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
                                }
                                .gesture(
                                    DragGesture(minimumDistance: 1)
                                        .onChanged { value in
                                            if !draggedCutUndoPushed {
                                                viewModel.pushSplitUndoCheckpoint()
                                                draggedCutUndoPushed = true
                                            }
                                            let newY = Int(((yPos + value.translation.height) / max(1, displayH) * imgH).rounded())
                                            viewModel.updateManualCut(isVertical: false, index: idx, newPixelPosition: newY)
                                        }
                                        .onEnded { _ in draggedCutUndoPushed = false }
                                )
                            }
                        }
                        .frame(width: displayW, height: displayH)
                    }
                }
                .padding(pad)
                .frame(
                    minWidth: geo.size.width,
                    minHeight: geo.size.height - 48,
                    alignment: .center
                )
                .themedSlimScrollbar(palette: palette)
            }
        }
    }

    private var splitBottomCapsule: some View {
        HStack(spacing: 4) {
            miniZoomButton("arrow.uturn.backward", disabled: !viewModel.canUndoSplit, tooltip: L10n.text("撤销", "Undo", language: lang)) {
                viewModel.undoSplit()
            }
            miniZoomButton("arrow.uturn.forward", disabled: !viewModel.canRedoSplit, tooltip: L10n.text("重做", "Redo", language: lang)) {
                viewModel.redoSplit()
            }
            miniZoomButton("arrow.up.left.and.arrow.down.right", tooltip: L10n.text("重置缩放", "Reset Zoom", language: lang)) {
                viewModel.splitZoomScale = 1.0
            }
            miniZoomButton("arrow.clockwise", tooltip: L10n.text("重置分割线", "Reset Cut Lines", language: lang)) {
                viewModel.resetSplitCuts()
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(palette.cardSurfaceColor)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))
    }

    private var splitInspectorSidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // 1. 分割方向: 垂直 | 水平 | 网格
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.text("分割方向", "Split Direction", language: lang))
                        .font(.system(size: 12.2, weight: .semibold))
                        .foregroundStyle(palette.textPrimaryColor)

                    segmentedRow(
                        items: [
                            (ImageSplitDirection.vertical, L10n.text("垂直", "Vertical", language: lang)),
                            (ImageSplitDirection.horizontal, L10n.text("水平", "Horizontal", language: lang)),
                            (ImageSplitDirection.grid, L10n.text("网格", "Grid", language: lang))
                        ],
                        selection: viewModel.splitSpec.direction
                    ) { dir in
                        viewModel.updateSplitSpec {
                            $0.direction = dir
                            $0.manualVerticalCuts = nil
                            $0.manualHorizontalCuts = nil
                        }
                    }
                }

                // 2. 分割类型: 智能分割 | 均等分割 | 精确分割 (hidden in Grid mode, matching Fig 3)
                if viewModel.splitSpec.direction != .grid {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.text("分割类型", "Split Mode", language: lang))
                            .font(.system(size: 12.2, weight: .semibold))
                            .foregroundStyle(palette.textPrimaryColor)

                        segmentedRow(
                            items: [
                                (ImageSplitType.smart, L10n.text("智能分割", "Smart", language: lang)),
                                (ImageSplitType.equal, L10n.text("均等分割", "Equal", language: lang)),
                                (ImageSplitType.exact, L10n.text("精确分割", "Exact", language: lang))
                            ],
                            selection: viewModel.splitSpec.splitType
                        ) { type in
                            viewModel.updateSplitSpec {
                                $0.splitType = type
                                $0.manualVerticalCuts = nil
                                $0.manualHorizontalCuts = nil
                            }
                        }
                    }
                }

                // 3. 重叠宽度 (像素)
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.text("重叠宽度", "Overlap", language: lang))
                        .font(.system(size: 12.2, weight: .semibold))
                        .foregroundStyle(palette.textPrimaryColor)

                    numericInputRow(
                        value: Binding(
                            get: { viewModel.splitSpec.overlapPx },
                            set: { val in
                                viewModel.updateSplitSpec({ $0.overlapPx = max(0, min(500, val)) }, recordUndo: false)
                            }
                        ),
                        unit: L10n.text("像素", "px", language: lang)
                    )
                }

                // 4. Dynamic parameters per mode
                if viewModel.splitSpec.direction == .grid {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L10n.text("行数", "Rows", language: lang))
                                .font(.system(size: 12.2, weight: .semibold))
                                .foregroundStyle(palette.textPrimaryColor)
                            numericInputRow(
                                value: Binding(
                                    get: { viewModel.splitSpec.gridRows },
                                    set: { val in
                                        viewModel.updateSplitSpec {
                                            $0.gridRows = max(1, min(16, val))
                                            $0.manualHorizontalCuts = nil
                                        }
                                    }
                                ),
                                unit: ""
                            )
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text(L10n.text("列数", "Cols", language: lang))
                                .font(.system(size: 12.2, weight: .semibold))
                                .foregroundStyle(palette.textPrimaryColor)
                            numericInputRow(
                                value: Binding(
                                    get: { viewModel.splitSpec.gridCols },
                                    set: { val in
                                        viewModel.updateSplitSpec {
                                            $0.gridCols = max(1, min(16, val))
                                            $0.manualVerticalCuts = nil
                                        }
                                    }
                                ),
                                unit: ""
                            )
                        }
                    }
                } else if viewModel.splitSpec.splitType == .exact {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(
                                viewModel.splitSpec.direction == .horizontal
                                    ? L10n.text("每张图像的高度", "Height per Image", language: lang)
                                    : L10n.text("每张图像的宽度", "Width per Image", language: lang)
                            )
                            .font(.system(size: 12.2, weight: .semibold))
                            .foregroundStyle(palette.textPrimaryColor)

                            Spacer()

                            HStack(spacing: 2) {
                                unitPill(title: L10n.text("像素", "px", language: lang), unit: .pixels)
                                unitPill(title: L10n.text("百分比", "%", language: lang), unit: .percent)
                            }
                            .padding(2)
                            .background(palette.controlFillColor)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }

                        numericInputRow(
                            value: Binding(
                                get: { Int(viewModel.splitSpec.exactSize.rounded()) },
                                set: { val in
                                    viewModel.updateSplitSpec {
                                        let maxV = $0.exactUnit == .percent ? 100 : 12_000
                                        $0.exactSize = Double(max(1, min(maxV, val)))
                                        $0.manualVerticalCuts = nil
                                        $0.manualHorizontalCuts = nil
                                    }
                                }
                            ),
                            unit: viewModel.splitSpec.exactUnit == .percent ? "%" : L10n.text("像素", "px", language: lang)
                        )
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L10n.text("图像数量", "Image Count", language: lang))
                            .font(.system(size: 12.2, weight: .semibold))
                            .foregroundStyle(palette.textPrimaryColor)

                        numericInputRow(
                            value: Binding(
                                get: { viewModel.splitSpec.pieceCount },
                                set: { val in
                                    viewModel.updateSplitSpec {
                                        $0.pieceCount = max(1, min(32, val))
                                        $0.manualVerticalCuts = nil
                                        $0.manualHorizontalCuts = nil
                                    }
                                }
                            ),
                            unit: ""
                        )
                    }
                }

                Text(
                    L10n.text(
                        "提示：可直接拖动左侧画布中的虚线微调每处分割位置。",
                        "Tip: Drag dashed cut lines on the canvas to fine-tune splits.",
                        language: lang
                    )
                )
                .font(.system(size: 11))
                .foregroundStyle(palette.textTertiaryColor)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
            .themedSlimScrollbar(palette: palette)
        }
        .background(palette.isGlass ? palette.paneAltTintColor : Color(hex: palette.bgPaneAltHex))
    }

    // MARK: - Reusable Controls

    private func segmentedRow<T: Equatable>(
        items: [(T, String)],
        selection: T,
        onSelect: @escaping (T) -> Void
    ) -> some View {
        HStack(spacing: 3) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, pair in
                let active = pair.0 == selection
                Button {
                    onSelect(pair.0)
                } label: {
                    Text(pair.1)
                        .font(.system(size: 11.8, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? palette.accentForegroundColor : palette.textSecondaryColor)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(active ? palette.accentPrimaryColor : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(palette.controlFillColor)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))
    }

    private func unitPill(title: String, unit: ImageSplitUnit) -> some View {
        let active = viewModel.splitSpec.exactUnit == unit
        return Button {
            viewModel.updateSplitSpec {
                $0.exactUnit = unit
                $0.exactSize = (unit == .percent) ? 50 : 800
                $0.manualVerticalCuts = nil
                $0.manualHorizontalCuts = nil
            }
        } label: {
            Text(title)
                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? palette.accentForegroundColor : palette.textSecondaryColor)
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .fill(active ? palette.accentPrimaryColor : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    private func numericInputRow(value: Binding<Int>, unit: String) -> some View {
        HStack(spacing: 6) {
            TextField("", value: value, format: .number)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5, weight: .medium, design: .monospaced))
                .foregroundStyle(palette.textPrimaryColor)
            if !unit.isEmpty {
                Text(unit)
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.textSecondaryColor)
            }
            Stepper("", value: value, in: 0...12_000)
                .labelsHidden()
                .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(palette.cardSurfaceColor)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))
    }

    private func editorToolButton(
        symbol: String,
        active: Bool,
        disabled: Bool = false,
        tooltip: String,
        action: @escaping () -> Void
    ) -> some View {
        ToolbarHoverIconTile(
            width: 30,
            height: 30,
            cornerRadius: 7,
            isActive: active,
            isDisabled: disabled,
            activeFill: palette.accentPrimaryColor,
            isDarkSurface: palette.isDarkSurface,
            action: action
        ) { _ in
            Image(systemName: symbol)
                .font(.system(size: 13.5, weight: active ? .semibold : .regular))
                .foregroundStyle(
                    disabled
                        ? palette.textTertiaryColor.opacity(0.45)
                        : (active ? palette.accentForegroundColor : palette.textPrimaryColor)
                )
        }
        .darkTooltip(tooltip, edge: .top)
    }

    private func miniZoomButton(
        _ symbol: String,
        active: Bool = false,
        disabled: Bool = false,
        tooltip: String,
        action: @escaping () -> Void
    ) -> some View {
        ToolbarHoverIconTile(
            width: 26,
            height: 26,
            cornerRadius: 6,
            isActive: active,
            isDisabled: disabled,
            activeFill: palette.accentPrimaryColor,
            isDarkSurface: palette.isDarkSurface,
            action: action
        ) { _ in
            Image(systemName: symbol)
                .font(.system(size: 12, weight: active ? .semibold : .regular))
                .foregroundStyle(
                    disabled
                        ? palette.textTertiaryColor.opacity(0.45)
                        : (active ? palette.accentForegroundColor : palette.textPrimaryColor)
                )
        }
        .darkTooltip(tooltip, edge: .top)
    }

    private var toolbarDivider: some View {
        Rectangle()
            .fill(palette.subtleBorderColor)
            .frame(width: 1, height: 18)
            .padding(.horizontal, 3)
    }
}

// MARK: - Pixel Ruler & Checkerboard Helpers

private struct SplitPixelRuler: View {
    let pixelLength: Int
    let displayLength: CGFloat
    let isHorizontal: Bool
    let palette: ThemePalette

    var body: some View {
        Canvas { ctx, size in
            guard pixelLength > 0, displayLength > 10 else { return }
            let majorStep: Int = {
                if pixelLength > 4000 { return 1000 }
                if pixelLength > 1200 { return 500 }
                if pixelLength > 400 { return 200 }
                return 100
            }()
            let minorStep = max(20, majorStep / 5)
            let tickColor = palette.textTertiaryColor.opacity(0.55)
            let textColor = palette.textSecondaryColor

            var px = 0
            while px <= pixelLength {
                let pos = (CGFloat(px) / CGFloat(pixelLength)) * displayLength
                let isMajor = (px % majorStep) == 0
                let tickLen: CGFloat = isMajor ? 9 : 4.5

                var path = Path()
                if isHorizontal {
                    path.move(to: CGPoint(x: pos, y: size.height))
                    path.addLine(to: CGPoint(x: pos, y: size.height - tickLen))
                } else {
                    path.move(to: CGPoint(x: size.width, y: pos))
                    path.addLine(to: CGPoint(x: size.width - tickLen, y: pos))
                }
                ctx.stroke(path, with: .color(tickColor), lineWidth: 0.8)

                if isMajor {
                    let label = Text(verbatim: "\(px)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundColor(textColor)
                    if isHorizontal {
                        ctx.draw(label, at: CGPoint(x: pos + 2, y: size.height - 16), anchor: .leading)
                    } else {
                        ctx.draw(label, at: CGPoint(x: size.width - 14, y: pos + 6), anchor: .trailing)
                    }
                }
                px += minorStep
            }
        }
    }
}

private struct CheckerboardBackground: View {
    let isDark: Bool

    var body: some View {
        Canvas { ctx, size in
            let cell: CGFloat = 12
            let c1 = isDark ? Color.white.opacity(0.05) : Color.black.opacity(0.035)
            let c2 = isDark ? Color.white.opacity(0.09) : Color.black.opacity(0.075)
            let cols = Int(ceil(size.width / cell))
            let rows = Int(ceil(size.height / cell))
            for r in 0..<rows {
                for c in 0..<cols {
                    let color = ((r + c) % 2 == 0) ? c1 : c2
                    ctx.fill(Path(CGRect(x: CGFloat(c) * cell, y: CGFloat(r) * cell, width: cell, height: cell)), with: .color(color))
                }
            }
        }
    }
}
