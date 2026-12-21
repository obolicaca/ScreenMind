import AppKit
import CaptureEngine
import ScreenMindCore
import SwiftUI

/// Unified Long Image Studio window combining:
/// - Tab 1: Image Editor (Fig 5 & Fig 8 — checkerboard canvas, vector annotations, rotate/flip/crop, Pin/OCR/AI/Save/Copy)
/// - Tab 2: Image Splitter (Fig 1, Fig 2, Fig 3 — pixel rulers, draggable dashed cut lines, Smart/Equal/Exact/Grid, Overlap, PDF & Batch Save)
struct LongImageStudioView: View {
    @ObservedObject var viewModel: LongImageStudioViewModel
    let onToggleAlwaysOnTop: (Bool) -> Void

    @State private var showSavePopover = false
    @State private var splitZoomScale: CGFloat = 1.0
    @State private var editDraftStart: CGPoint?
    @State private var editDraftCurrent: CGPoint?
    @State private var editDraftFreehand: [CGPoint] = []
    @State private var draggedCutUndoPushed: Bool = false

    private var palette: ThemePalette { viewModel.palette }
    private var theme: AppTheme { viewModel.theme }
    private var lang: AppLanguage { viewModel.lang }

    private let colorSwatches: [UInt32] = [
        0xFF3B30, 0xFF9500, 0xFFCC00, 0x34C759, 0x007AFF, 0x1D1D1F, 0xFFFFFF
    ]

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
        .background(ThemeWindowBackdrop(theme: theme, palette: palette))
        .preferredColorScheme(theme.swiftUIColorScheme)
        .frame(minWidth: 920, minHeight: 620)
    }

    // MARK: - Unified Titlebar (Matches Fig 1/2/3/5/8 + ScreenMind Split Window)

    private var titleBar: some View {
        ZStack {
            HStack(spacing: 10) {
                // Leave space for macOS traffic lights
                Spacer().frame(width: 66)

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

                Spacer()

                Text(verbatim: "\(viewModel.workingCGImage.width) × \(viewModel.workingCGImage.height) px")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textSecondaryColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(palette.controlFillColor)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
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

                    ScrollView([.horizontal, .vertical], showsIndicators: true) {
                        ZStack {
                            CheckerboardBackground(isDark: palette.isDarkSurface)
                                .frame(
                                    width: max(geo.size.width, displayW + 48),
                                    height: max(geo.size.height, displayH + 64)
                                )

                            editorCanvas(displaySize: CGSize(width: displayW, height: displayH), logicalSize: CGSize(width: logicalW, height: logicalH))
                        }
                        .themedSlimScrollbar(palette: palette)
                    }
                }

                // Floating zoom capsule (bottom center above toolbar, matching Fig 8)
                HStack(spacing: 6) {
                    miniZoomButton("minus.magnifyingglass", tooltip: L10n.text("缩小", "Zoom Out", language: lang)) {
                        viewModel.isFitMode = false
                        viewModel.zoomScale = max(0.2, viewModel.zoomScale * 0.8)
                    }
                    Button {
                        viewModel.isFitMode.toggle()
                        if !viewModel.isFitMode { viewModel.zoomScale = 1.0 }
                    } label: {
                        Text(viewModel.isFitMode ? L10n.text("适配", "Fit", language: lang) : "\(Int(viewModel.zoomScale * 100))%")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.textPrimaryColor)
                            .frame(minWidth: 44)
                    }
                    .buttonStyle(.plain)
                    .darkTooltip(L10n.text("切换适配 / 1:1", "Toggle Fit / 1:1", language: lang), edge: .top)
                    miniZoomButton("plus.magnifyingglass", tooltip: L10n.text("放大", "Zoom In", language: lang)) {
                        viewModel.isFitMode = false
                        viewModel.zoomScale = min(4.0, viewModel.zoomScale * 1.25)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(palette.cardSurfaceColor)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(palette.cardBorderColor, lineWidth: 1))
                .padding(.bottom, 12)
            }

            // Inline Text Entry Bar if user clicked with Text tool
            if viewModel.pendingTextPointNormalized != nil {
                HStack(spacing: 8) {
                    Image(systemName: "textformat")
                        .foregroundStyle(palette.accentInkColor)
                    TextField(L10n.text("输入标注文字，回车确认…", "Type annotation text, Enter to place…", language: lang), text: $viewModel.pendingTextInput)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .foregroundStyle(palette.textPrimaryColor)
                        .onSubmit { viewModel.commitPendingText() }
                    Button(L10n.text("确认", "Place", language: lang)) { viewModel.commitPendingText() }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.accentForegroundColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(palette.accentPrimaryColor)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    Button(L10n.text("取消", "Cancel", language: lang)) {
                        viewModel.pendingTextPointNormalized = nil
                        viewModel.pendingTextInput = ""
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundStyle(palette.textSecondaryColor)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(palette.cardSurfaceColor)
                .overlay(alignment: .top) { Rectangle().fill(palette.subtleBorderColor).frame(height: 1) }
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

            // Secondary Color & Stroke Width Bar when annotation tool is active (matches Fig 5)
            if let tool = viewModel.activeTool, tool != .eraser {
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        ForEach(colorSwatches, id: \.self) { hex in
                            let selected = viewModel.strokeColorHex == hex
                            Button {
                                viewModel.strokeColorHex = hex
                            } label: {
                                Circle()
                                    .fill(Color(hex: hex))
                                    .frame(width: 16, height: 16)
                                    .overlay(
                                        Circle()
                                            .stroke(selected ? palette.accentPrimaryColor : palette.cardBorderColor, lineWidth: selected ? 2.2 : 1)
                                            .padding(-2)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Rectangle().fill(palette.subtleBorderColor).frame(width: 1, height: 16)

                    HStack(spacing: 5) {
                        ForEach([CGFloat(2), CGFloat(3.5), CGFloat(6)], id: \.self) { width in
                            let active = abs(viewModel.strokeWidth - width) < 0.5
                            Button {
                                viewModel.strokeWidth = width
                            } label: {
                                Circle()
                                    .fill(active ? palette.accentPrimaryColor : palette.textSecondaryColor)
                                    .frame(width: width + 4, height: width + 4)
                                    .frame(width: 22, height: 22)
                                    .background(active ? palette.accentSoftColor : Color.clear)
                                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity)
                .background(palette.cardSurfaceColor.opacity(0.92))
                .overlay(alignment: .top) { Rectangle().fill(palette.subtleBorderColor).frame(height: 1) }
            }

            Rectangle().fill(palette.subtleBorderColor).frame(height: 1)
            editorBottomToolbar
        }
    }

    private func editorCanvas(displaySize: CGSize, logicalSize: CGSize) -> some View {
        let renderedImage: NSImage = {
            if viewModel.annotations.elements.isEmpty {
                return viewModel.workingNSImage
            }
            let cg = viewModel.compositeCurrentCGImage()
            return NSImage(cgImage: cg, size: logicalSize)
        }()

        return ZStack(alignment: .topLeading) {
            Image(nsImage: renderedImage)
                .resizable()
                .interpolation(.high)
                .frame(width: displaySize.width, height: displaySize.height)
                .shadow(color: Color.black.opacity(0.14), radius: 8, x: 0, y: 2)

            // Live draft annotation preview while dragging
            if let tool = viewModel.activeTool, let start = editDraftStart, let curr = editDraftCurrent {
                Canvas { ctx, _ in
                    let color = Color(hex: viewModel.strokeColorHex)
                    let rect = CGRect(
                        x: min(start.x, curr.x),
                        y: min(start.y, curr.y),
                        width: abs(curr.x - start.x),
                        height: abs(curr.y - start.y)
                    )
                    switch tool {
                    case .rectangle, .mosaic:
                        ctx.stroke(Path(rect), with: .color(color), lineWidth: viewModel.strokeWidth)
                    case .ellipse:
                        ctx.stroke(Path(ellipseIn: rect), with: .color(color), lineWidth: viewModel.strokeWidth)
                    case .arrow:
                        var p = Path()
                        p.move(to: start)
                        p.addLine(to: curr)
                        ctx.stroke(p, with: .color(color), lineWidth: viewModel.strokeWidth)
                    case .pen, .highlighter:
                        var p = Path()
                        if let first = editDraftFreehand.first {
                            p.move(to: first)
                            for pt in editDraftFreehand.dropFirst() { p.addLine(to: pt) }
                        }
                        ctx.stroke(
                            p,
                            with: .color(tool == .highlighter ? color.opacity(0.42) : color),
                            lineWidth: tool == .highlighter ? viewModel.strokeWidth * 4 : viewModel.strokeWidth
                        )
                    default:
                        break
                    }
                }
                .frame(width: displaySize.width, height: displaySize.height)
                .allowsHitTesting(false)
            }

            // Interactive Crop Overlay
            if viewModel.isCropping {
                cropOverlay(displaySize: displaySize)
            }
        }
        .frame(width: displaySize.width, height: displaySize.height)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    guard !viewModel.isCropping, let tool = viewModel.activeTool else { return }
                    let loc = CGPoint(
                        x: max(0, min(displaySize.width, value.location.x)),
                        y: max(0, min(displaySize.height, value.location.y))
                    )
                    if tool == .eraser {
                        let logicalPt = CGPoint(
                            x: loc.x / max(1, displaySize.width) * logicalSize.width,
                            y: loc.y / max(1, displaySize.height) * logicalSize.height
                        )
                        viewModel.eraseAnnotation(nearImagePoint: logicalPt)
                        return
                    }
                    if editDraftStart == nil {
                        editDraftStart = loc
                        editDraftFreehand = [loc]
                    } else {
                        editDraftFreehand.append(loc)
                    }
                    editDraftCurrent = loc
                }
                .onEnded { value in
                    defer {
                        editDraftStart = nil
                        editDraftCurrent = nil
                        editDraftFreehand = []
                    }
                    guard !viewModel.isCropping, let tool = viewModel.activeTool else { return }
                    let startLoc = editDraftStart ?? value.startLocation
                    let endLoc = CGPoint(
                        x: max(0, min(displaySize.width, value.location.x)),
                        y: max(0, min(displaySize.height, value.location.y))
                    )
                    let sx = logicalSize.width / max(1, displaySize.width)
                    let sy = logicalSize.height / max(1, displaySize.height)
                    let startLogical = CGPoint(x: startLoc.x * sx, y: startLoc.y * sy)
                    let endLogical = CGPoint(x: endLoc.x * sx, y: endLoc.y * sy)

                    switch tool {
                    case .text:
                        viewModel.pendingTextPointNormalized = CGPoint(
                            x: endLoc.x / max(1, displaySize.width),
                            y: endLoc.y / max(1, displaySize.height)
                        )
                    case .step:
                        viewModel.addStepMarker(at: endLogical)
                    case .pen:
                        let pts = editDraftFreehand.map { CGPoint(x: $0.x * sx, y: $0.y * sy) }
                        guard pts.count >= 2 else { return }
                        let el = AnnotationElement(
                            payload: .pen(points: pts),
                            color: AnnotationRGBA(hex: viewModel.strokeColorHex),
                            opacity: 1.0,
                            lineWidth: viewModel.strokeWidth
                        )
                        viewModel.addAnnotation(el)
                    case .highlighter:
                        let pts = editDraftFreehand.map { CGPoint(x: $0.x * sx, y: $0.y * sy) }
                        guard pts.count >= 2 else { return }
                        let el = AnnotationElement(
                            payload: .highlighter(points: pts),
                            color: AnnotationRGBA(hex: viewModel.strokeColorHex),
                            opacity: 0.42,
                            lineWidth: max(12, viewModel.strokeWidth * 3.5)
                        )
                        viewModel.addAnnotation(el)
                    case .rectangle, .ellipse:
                        guard hypot(endLogical.x - startLogical.x, endLogical.y - startLogical.y) >= 4 else { return }
                        let rect = CGRect(
                            x: min(startLogical.x, endLogical.x),
                            y: min(startLogical.y, endLogical.y),
                            width: abs(endLogical.x - startLogical.x),
                            height: abs(endLogical.y - startLogical.y)
                        )
                        let el = AnnotationElement(
                            payload: .shape(geometry: tool == .rectangle ? .rectangle : .ellipse, fillMode: .solidStroke, rect: rect),
                            color: AnnotationRGBA(hex: viewModel.strokeColorHex),
                            opacity: 1.0,
                            lineWidth: viewModel.strokeWidth
                        )
                        viewModel.addAnnotation(el)
                    case .arrow:
                        guard hypot(endLogical.x - startLogical.x, endLogical.y - startLogical.y) >= 4 else { return }
                        let el = AnnotationElement(
                            payload: .lineArrow(style: .solidArrow, start: startLogical, end: endLogical),
                            color: AnnotationRGBA(hex: viewModel.strokeColorHex),
                            opacity: 1.0,
                            lineWidth: viewModel.strokeWidth
                        )
                        viewModel.addAnnotation(el)
                    case .mosaic:
                        guard hypot(endLogical.x - startLogical.x, endLogical.y - startLogical.y) >= 4 else { return }
                        let rect = CGRect(
                            x: min(startLogical.x, endLogical.x),
                            y: min(startLogical.y, endLogical.y),
                            width: abs(endLogical.x - startLogical.x),
                            height: abs(endLogical.y - startLogical.y)
                        )
                        let el = AnnotationElement(
                            payload: .blur(rect: rect, radius: 14, blurStyle: viewModel.settingsStore.settings.defaultMaskStyle, geometry: .rectangle),
                            color: AnnotationRGBA(hex: viewModel.strokeColorHex),
                            opacity: 1.0,
                            lineWidth: viewModel.strokeWidth
                        )
                        viewModel.addAnnotation(el)
                    case .eraser:
                        break
                    }
                }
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
                .offset(x: cropRect.minX, y: cropRect.minY)

            // Corner drag handles
            cropHandle(x: cropRect.minX, y: cropRect.minY) { delta in
                let dx = delta.width / max(1, displaySize.width)
                let dy = delta.height / max(1, displaySize.height)
                let newMinX = max(0, min(r.maxX - 0.1, r.minX + dx))
                let newMinY = max(0, min(r.maxY - 0.1, r.minY + dy))
                viewModel.cropNormalizedRect = CGRect(x: newMinX, y: newMinY, width: r.maxX - newMinX, height: r.maxY - newMinY)
            }
            cropHandle(x: cropRect.maxX, y: cropRect.maxY) { delta in
                let dx = delta.width / max(1, displaySize.width)
                let dy = delta.height / max(1, displaySize.height)
                let newMaxX = max(r.minX + 0.1, min(1, r.maxX + dx))
                let newMaxY = max(r.minY + 0.1, min(1, r.maxY + dy))
                viewModel.cropNormalizedRect = CGRect(x: r.minX, y: r.minY, width: newMaxX - r.minX, height: newMaxY - r.minY)
            }
        }
        .frame(width: displaySize.width, height: displaySize.height)
    }

    private func cropHandle(x: CGFloat, y: CGFloat, onDrag: @escaping (CGSize) -> Void) -> some View {
        Circle()
            .fill(Color.white)
            .frame(width: 12, height: 12)
            .overlay(Circle().stroke(palette.accentPrimaryColor, lineWidth: 2))
            .offset(x: x - 6, y: y - 6)
            .gesture(DragGesture().onChanged { onDrag($0.translation) })
    }

    private var editorBottomToolbar: some View {
        HStack(spacing: 5) {
            // Pan / Hand tool
            editorToolButton(symbol: "hand.draw", active: viewModel.activeTool == nil && !viewModel.isCropping, tooltip: L10n.text("浏览 / 拖拽", "Pan", language: lang)) {
                viewModel.activeTool = nil
                viewModel.isCropping = false
            }

            // Crop
            editorToolButton(symbol: "crop", active: viewModel.isCropping, tooltip: L10n.text("裁剪", "Crop", language: lang)) {
                viewModel.isCropping.toggle()
                if viewModel.isCropping { viewModel.activeTool = nil }
            }

            toolbarDivider

            // Vector Annotation Tools (Fig 5 & Fig 8)
            editorToolButton(symbol: "rectangle", active: viewModel.activeTool == .rectangle, tooltip: L10n.text("矩形", "Rectangle", language: lang)) { selectEditTool(.rectangle) }
            editorToolButton(symbol: "circle", active: viewModel.activeTool == .ellipse, tooltip: L10n.text("椭圆", "Ellipse", language: lang)) { selectEditTool(.ellipse) }
            editorToolButton(symbol: "arrow.up.right", active: viewModel.activeTool == .arrow, tooltip: L10n.text("箭头", "Arrow", language: lang)) { selectEditTool(.arrow) }
            editorToolButton(symbol: "pencil", active: viewModel.activeTool == .pen, tooltip: L10n.text("画笔", "Pen", language: lang)) { selectEditTool(.pen) }
            editorToolButton(symbol: "highlighter", active: viewModel.activeTool == .highlighter, tooltip: L10n.text("荧光笔", "Highlighter", language: lang)) { selectEditTool(.highlighter) }
            editorToolButton(symbol: "character", active: viewModel.activeTool == .text, tooltip: L10n.text("文字", "Text", language: lang)) { selectEditTool(.text) }
            editorToolButton(symbol: "1.circle", active: viewModel.activeTool == .step, tooltip: L10n.text("步骤标", "Step", language: lang)) { selectEditTool(.step) }
            editorToolButton(symbol: "checkerboard.rectangle", active: viewModel.activeTool == .mosaic, tooltip: L10n.text("马赛克 / 模糊", "Mosaic", language: lang)) { selectEditTool(.mosaic) }
            editorToolButton(symbol: "eraser", active: viewModel.activeTool == .eraser, tooltip: L10n.text("橡皮擦", "Eraser", language: lang)) { selectEditTool(.eraser) }

            toolbarDivider

            // Undo / Redo / Rotate / Flip (Fig 5 & Fig 8)
            editorToolButton(symbol: "arrow.uturn.backward", active: false, disabled: !viewModel.canUndoEdit, tooltip: L10n.text("撤销", "Undo", language: lang)) {
                viewModel.undoEdit()
            }
            editorToolButton(symbol: "arrow.uturn.forward", active: false, disabled: !viewModel.canRedoEdit, tooltip: L10n.text("重做", "Redo", language: lang)) {
                viewModel.redoEdit()
            }
            editorToolButton(symbol: "rotate.left", active: false, tooltip: L10n.text("向左旋转 90°", "Rotate Left", language: lang)) {
                viewModel.rotate(clockwise: false)
            }
            editorToolButton(symbol: "rotate.right", active: false, tooltip: L10n.text("向右旋转 90°", "Rotate Right", language: lang)) {
                viewModel.rotate(clockwise: true)
            }
            editorToolButton(symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right", active: false, tooltip: L10n.text("水平翻转", "Flip Horizontal", language: lang)) {
                viewModel.flip(horizontal: true)
            }

            Spacer(minLength: 8)

            // Ecosystem Handoff & Save / Copy
            editorToolButton(symbol: "pin", active: false, tooltip: L10n.text("贴图到桌面", "Pin to Desktop", language: lang)) {
                viewModel.onRequestPin?(viewModel.makeExportAsset())
            }
            editorToolButton(symbol: "text.viewfinder", active: false, tooltip: L10n.text("OCR 与翻译", "OCR & Translate", language: lang)) {
                viewModel.onRequestOCR?(viewModel.makeExportAsset())
            }
            editorToolButton(symbol: "sparkles", active: false, tooltip: L10n.text("问 AI", "Ask AI", language: lang)) {
                viewModel.onRequestAI?(viewModel.makeExportAsset())
            }

            toolbarDivider

            ToolbarHoverIconTile(
                width: 30,
                height: 30,
                cornerRadius: 7,
                isActive: showSavePopover,
                isDisabled: false,
                activeFill: palette.accentPrimaryColor,
                isDarkSurface: palette.isDarkSurface,
                action: { showSavePopover.toggle() }
            ) { _ in
                Image(systemName: "arrow.down.to.line")
                    .font(.system(size: 13.5, weight: .regular))
                    .foregroundStyle(showSavePopover ? palette.accentForegroundColor : palette.textPrimaryColor)
            }
            .darkTooltip(L10n.text("保存图像", "Save Image", language: lang), edge: .top)
            .compactPopover(isPresented: $showSavePopover, palette: palette, edge: .top) {
                UnifiedExportPopoverView(
                    initialMode: viewModel.settingsStore.settings.exportSaveMode,
                    defaultDirectoryDisplay: viewModel.settingsStore.settings.displayPath(for: .screenshot),
                    options: [
                        UnifiedExportOption(
                            id: "studio-png",
                            symbol: "photo",
                            title: L10n.text("无损原图", "Lossless", language: lang),
                            extensionBadge: ".png"
                        ) { mode in
                            viewModel.onRequestSave?(viewModel.makeExportAsset(), mode, .png)
                        },
                        UnifiedExportOption(
                            id: "studio-jpg",
                            symbol: "photo.stack",
                            title: L10n.text("压缩图片", "Compressed", language: lang),
                            extensionBadge: ".jpg"
                        ) { mode in
                            viewModel.onRequestSave?(viewModel.makeExportAsset(), mode, .jpeg)
                        }
                    ],
                    palette: palette,
                    language: lang
                ) {
                    showSavePopover = false
                }
            }

            Button {
                viewModel.onRequestCopy?(viewModel.makeExportAsset())
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 12, weight: .medium))
                    Text(AppCopy.copy(lang))
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(palette.accentForegroundColor)
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(palette.accentPrimaryColor)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(palette.chromeTintColor)
    }

    private func selectEditTool(_ tool: StudioEditTool) {
        viewModel.isCropping = false
        viewModel.activeTool = (viewModel.activeTool == tool) ? nil : tool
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
            let displayW = imgW * baseFit * splitZoomScale
            let displayH = imgH * baseFit * splitZoomScale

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
                splitZoomScale = 1.0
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
        disabled: Bool = false,
        tooltip: String,
        action: @escaping () -> Void
    ) -> some View {
        ToolbarHoverIconTile(
            width: 26,
            height: 26,
            cornerRadius: 6,
            isActive: false,
            isDisabled: disabled,
            activeFill: palette.accentPrimaryColor,
            isDarkSurface: palette.isDarkSurface,
            action: action
        ) { _ in
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(disabled ? palette.textTertiaryColor.opacity(0.45) : palette.textPrimaryColor)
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
