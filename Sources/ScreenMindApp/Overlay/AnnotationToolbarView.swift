import CaptureEngine
import ScreenMindCore
import SwiftUI

/// Snipaste-style double-layer floating toolbar (`FR-02.1` + `FR-02.2`).
/// Strictly unified across BOTH full-screen screenshot selection overlay and borderless Pin `Space` inline editing
/// with zero bottom shadow artifacts (`Bug 1` & `Bug 2`) and crisp dark floating tooltips (`Bug 3`).
struct AnnotationToolbarView: View {
    @ObservedObject var editorState: AnnotationEditorState
    let mode: AnnotationToolbarMode
    let defaultSaveDisplayPath: String
    let defaultSaveMode: ExportSaveMode
    let completeActionPinAndCopy: Bool

    let onPin: () -> Void
    let onScrollCapture: () -> Void
    let onStartRecording: () -> Void
    let onOCR: () -> Void
    let onAskAI: () -> Void
    let onCancel: () -> Void
    let onSave: (ExportSaveMode?, ImageExportFormat) -> Void
    let onCopyOnly: () -> Void
    let onComplete: () -> Void

    @State private var showSavePopover = false

    private var palette: ThemePalette { editorState.palette }
    private var lang: AppLanguage { editorState.language }
    private func t(_ zh: String, _ en: String) -> String { L10n.text(zh, en, language: lang) }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            primaryToolbarRow

            AnnotationPropertyBarView(editorState: editorState)
        }
        .padding(1)
        .fixedSize()
        .environment(\.locale, lang.locale)
    }

    private var primaryToolbarRow: some View {
        HStack(spacing: 3) {
            // Group 1: 8 Annotation Tools
            toolButton(.shape, symbol: "square.on.circle", help: t("形状（矩形 / 圆形）", "Shapes (Rect / Circle)"))
            toolButton(.lineArrow, symbol: "arrow.up.right", help: t("直线与箭头", "Line & Arrow"))
            toolButton(.pen, symbol: "highlighter", help: t("自由画笔", "Freehand Pen"))
            toolButton(.highlighter, symbol: "pencil.tip", help: t("荧光记号笔", "Highlighter"))
            toolButton(.gaussianBlur, symbol: "aqi.medium", help: t("高斯模糊隐私打码", "Blur / Mosaic Mask"))
            toolButton(.stepCounter, symbol: "1.circle", help: t("步骤序号标 (①②③)", "Step Counter (1, 2, 3)"))
            serifTextToolButton
            toolButton(.eraser, symbol: "eraser", help: t("橡皮擦（局部擦除 / 整条擦除）", "Eraser (Partial / Whole Object)"))

            toolbarDivider

            // Group 2: Edit History
            actionButton(symbol: "arrow.uturn.backward", help: t("撤销 (⌘Z)", "Undo (⌘Z)"), disabled: !editorState.canUndo) {
                editorState.undo()
            }
            actionButton(symbol: "arrow.uturn.forward", help: t("重做 (⇧⌘Z)", "Redo (⇧⌘Z)"), disabled: !editorState.canRedo) {
                editorState.redo()
            }
            actionButton(symbol: "trash", help: t("清空全部标注", "Clear All Annotations"), disabled: !editorState.hasAnnotations) {
                editorState.clearAll()
            }

            toolbarDivider

            // Group 3: Cross-Engine Handoff (100% unified across selectionOverlay and pinInlineEdit)
            actionButton(
                symbol: "pin",
                help: mode == .pinInlineEdit
                    ? t("复制为新贴图副本 (Pin)", "Duplicate as New Pin")
                    : t("仅贴图置顶到桌面 (Pin)", "Pin to Desktop"),
                action: onPin
            )
            actionButton(
                symbol: "arrow.up.and.down.text.horizontal",
                help: t("滚动长截图（后续迭代）", "Scrolling Capture (Coming Soon)"),
                action: onScrollCapture
            )
            actionButton(
                symbol: "record.circle",
                help: mode == .pinInlineEdit
                    ? t("录制当前贴图所在区域", "Record Pin Region")
                    : t("直接录制当前选区（无需重框选）", "Record Current Selection"),
                action: onStartRecording
            )
            actionButton(
                symbol: "text.viewfinder",
                help: t("OCR 离线识字与翻译", "Offline OCR & Translation"),
                action: onOCR
            )
            actionButton(
                symbol: "sparkles",
                help: t("发给 AI 多模态问答", "Ask Multimodal AI"),
                action: onAskAI
            )

            toolbarDivider

            // Group 4: Output & Finish (100% unified across selectionOverlay and pinInlineEdit)
            actionButton(
                symbol: "xmark",
                help: mode == .pinInlineEdit
                    ? t("取消本次编辑 (Esc)", "Cancel Editing (Esc)")
                    : t("取消截图 (Esc)", "Cancel Capture (Esc)"),
                action: onCancel
            )
            dualModeSaveControl
            ToolbarHoverIconTile(
                width: 28,
                height: 28,
                cornerRadius: 8,
                isActive: false,
                isDisabled: false,
                activeFill: palette.accentPrimaryColor,
                isDarkSurface: palette.isDarkSurface,
                action: onCopyOnly
            ) { _ in
                ToolbarCopySquaresIcon()
                    .stroke(
                        palette.textPrimaryColor,
                        style: StrokeStyle(lineWidth: 1.45, lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: 14.5, height: 14.5)
            }
            .darkTooltip(
                mode == .pinInlineEdit
                    ? t("复制贴图到剪贴板 (⌘C)", "Copy Pin to Clipboard (⌘C)")
                    : t("仅复制到剪贴板并关闭 (⌘C)", "Copy to Clipboard & Close (⌘C)"),
                edge: .top
            )

            Button(action: onComplete) {
                Image(systemName: "checkmark")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(palette.accentForegroundColor)
                    .frame(width: 30, height: 28)
                    .background(palette.accentPrimaryColor)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(completeButtonTooltip, edge: .top)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(floatingBarBackground(cornerRadius: 12))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(floatingBarBorder(cornerRadius: 12))
    }

    @ViewBuilder
    private func floatingBarBackground(cornerRadius: CGFloat) -> some View {
        if palette.isGlass {
            ZStack {
                VisualEffectBackdropView(
                    material: palette.isDarkSurface ? .hudWindow : .popover,
                    blendingMode: .behindWindow,
                    appearance: NSAppearance(named: palette.isDarkSurface ? .darkAqua : .aqua)
                )
                palette.chromeTintColor
            }
        } else {
            Color(hex: palette.bgWindowHex).opacity(0.98)
        }
    }

    private func floatingBarBorder(cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(
                palette.isGlass ? palette.outerBorderColor : Color.black.opacity(0.14),
                lineWidth: palette.hasLuminousRim ? 1.25 : 1
            )
    }

    private var completeButtonTooltip: String {
        if mode == .pinInlineEdit {
            return t("保存新标注并返回纯净贴图 (Space)", "Apply Annotations & Exit Edit (Space)")
        }
        return completeActionPinAndCopy
            ? t("完成：同时贴图置顶 + 复制到剪贴板 (↵)", "Done: Pin & Copy to Clipboard (↵)")
            : t("完成：复制到剪贴板 (↵)", "Done: Copy to Clipboard (↵)")
    }

    /// Dual-mode local save button (`⌘S` default mode + compact `▾` instant choice, pure borderless matching sibling icons).
    private var dualModeSaveControl: some View {
        HStack(spacing: 0) {
            ToolbarHoverIconTile(
                width: 24,
                height: 28,
                cornerRadius: 8,
                isActive: false,
                isDisabled: false,
                activeFill: palette.accentPrimaryColor,
                isDarkSurface: palette.isDarkSurface,
                action: { onSave(nil, .png) }
            ) { _ in
                ToolbarSaveTrayIcon()
                    .stroke(
                        palette.textPrimaryColor,
                        style: StrokeStyle(lineWidth: 1.45, lineCap: .round, lineJoin: .round)
                    )
                    .frame(width: 14.5, height: 14.5)
            }
            .darkTooltip(t("保存本地 (⌘S) · 默认目录：\(defaultSaveDisplayPath)", "Save (⌘S) · Folder: \(defaultSaveDisplayPath)"), edge: .top)

            ToolbarHoverIconTile(
                width: 14,
                height: 28,
                cornerRadius: 6,
                isActive: showSavePopover,
                isDisabled: false,
                activeFill: palette.accentPrimaryColor,
                isDarkSurface: palette.isDarkSurface,
                action: { showSavePopover.toggle() }
            ) { _ in
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(showSavePopover ? palette.accentForegroundColor : palette.textPrimaryColor.opacity(0.72))
            }
            .darkTooltip(t("保存格式与方式", "Save Format & Mode"), edge: .top)
            .compactPopover(isPresented: $showSavePopover, palette: palette, edge: .top) {
                UnifiedExportPopoverView(
                    initialMode: defaultSaveMode,
                    defaultDirectoryDisplay: defaultSaveDisplayPath,
                    options: [
                        UnifiedExportOption(
                            id: "shot-png",
                            symbol: "photo",
                            title: t("无损原图", "Lossless"),
                            extensionBadge: ".png"
                        ) { mode in
                            onSave(mode, .png)
                        },
                        UnifiedExportOption(
                            id: "shot-jpg",
                            symbol: "photo.stack",
                            title: t("压缩图片", "Compressed"),
                            extensionBadge: ".jpg"
                        ) { mode in
                            onSave(mode, .jpeg)
                        }
                    ],
                    palette: palette,
                    language: lang
                ) {
                    showSavePopover = false
                }
            }
        }
    }

    private var serifTextToolButton: some View {
        let isActive = editorState.activeTool == .text
        return ToolbarHoverIconTile(
            width: 28,
            height: 28,
            cornerRadius: 8,
            isActive: isActive,
            isDisabled: false,
            activeFill: palette.accentPrimaryColor,
            isDarkSurface: palette.isDarkSurface,
            action: { editorState.selectTool(.text) }
        ) { _ in
            Text("T")
                .font(.system(size: 15.5, weight: isActive ? .semibold : .regular, design: .serif))
                .foregroundStyle(isActive ? palette.accentForegroundColor : palette.textPrimaryColor)
        }
        .darkTooltip(t("原地文字标注", "Inline Text Annotation"), edge: .top)
    }

    private func toolButton(_ tool: AnnotationToolKind, symbol: String, help: String) -> some View {
        let isActive = editorState.activeTool == tool
        return ToolbarHoverIconTile(
            width: 28,
            height: 28,
            cornerRadius: 8,
            isActive: isActive,
            isDisabled: false,
            activeFill: palette.accentPrimaryColor,
            isDarkSurface: palette.isDarkSurface,
            action: { editorState.selectTool(tool) }
        ) { _ in
            Image(systemName: symbol)
                .font(.system(size: 13, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? palette.accentForegroundColor : palette.textPrimaryColor)
        }
        .darkTooltip(help, edge: .top)
    }

    private func actionButton(
        symbol: String,
        help: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        ToolbarHoverIconTile(
            width: 28,
            height: 28,
            cornerRadius: 8,
            isActive: false,
            isDisabled: disabled,
            activeFill: palette.accentPrimaryColor,
            isDarkSurface: palette.isDarkSurface,
            action: action
        ) { _ in
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.textPrimaryColor.opacity(disabled ? 0.30 : 1.0))
        }
        .darkTooltip(help, edge: .top)
    }

    private var toolbarDivider: some View {
        Rectangle()
            .fill(palette.subtleBorderColor)
            .frame(width: 1, height: 18)
            .padding(.horizontal, 2)
    }
}

/// High-level (`screenSaver + 10`) non-activating floating dropdown menu rendered via a crisp `NSPanel`.
/// Why not `NSMenu.popUp`? Because `SelectionOverlayPanel` lives at `.screenSaver` (1000) and
/// `FloatingToolbarPanel` at `.screenSaver + 2` (1002), whereas AppKit's `NSMenu` renders at `.popUpMenu` (101) —
/// completely invisible behind full-screen screenshot overlays!
@MainActor
final class ToolbarPopupMenuHelper {
    struct MenuEntry: Identifiable {
        let id: Int
        let title: String
        let previewFont: NSFont?
        let isSelected: Bool
        let action: () -> Void

        init(
            id: Int = 0,
            title: String,
            previewFont: NSFont? = nil,
            isSelected: Bool = false,
            action: @escaping () -> Void
        ) {
            self.id = id
            self.title = title
            self.previewFont = previewFont
            self.isSelected = isSelected
            self.action = action
        }
    }

    private static var activePanel: NSPanel?
    private static var activeMenuID: String?
    private static var lastDismissedMenuID: String?
    private static var lastDismissedAt: TimeInterval = 0
    private static var localEventMonitor: Any?
    private static var globalEventMonitor: Any?
    private static var resignActiveObserver: NSObjectProtocol?

    static var isPresented: Bool {
        activePanel != nil
    }

    static func dismiss() {
        if let local = localEventMonitor {
            NSEvent.removeMonitor(local)
            localEventMonitor = nil
        }
        if let global = globalEventMonitor {
            NSEvent.removeMonitor(global)
            globalEventMonitor = nil
        }
        if let observer = resignActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            resignActiveObserver = nil
        }
        if let id = activeMenuID {
            lastDismissedMenuID = id
            lastDismissedAt = ProcessInfo.processInfo.systemUptime
        }
        activePanel?.orderOut(nil)
        activePanel = nil
        activeMenuID = nil
    }

    static func popUp(
        items: [(title: String, action: () -> Void)],
        separatorIndices: Set<Int> = [],
        menuID: String? = nil,
        palette: ThemePalette = AppTheme.appleMonochrome.palette
    ) {
        popUp(
            entries: items.enumerated().map { MenuEntry(id: $0.offset, title: $0.element.title, action: $0.element.action) },
            separatorIndices: separatorIndices,
            menuID: menuID,
            palette: palette
        )
    }

    static func popUp(
        entries: [MenuEntry],
        separatorIndices: Set<Int> = [],
        menuID: String? = nil,
        palette: ThemePalette = AppTheme.appleMonochrome.palette
    ) {
        // Clicking the same trigger while open (or right after mouseDown outside-dismiss) toggles closed cleanly
        if let menuID {
            if activePanel != nil, activeMenuID == menuID {
                dismiss()
                return
            }
            if lastDismissedMenuID == menuID,
               (ProcessInfo.processInfo.systemUptime - lastDismissedAt) < 0.25 {
                lastDismissedMenuID = nil
                return
            }
        }
        dismiss()

        let indexedEntries = entries.enumerated().map { idx, e in
            MenuEntry(
                id: idx,
                title: e.title,
                previewFont: e.previewFont,
                isSelected: e.isSelected,
                action: e.action
            )
        }

        let menuView = FloatingPopupMenuContentView(
            entries: indexedEntries,
            separatorIndices: separatorIndices,
            palette: palette
        ) { entry in
            dismiss()
            entry.action()
        }

        let hosting = NSHostingController(rootView: menuView)
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.view.layoutSubtreeIfNeeded()
        let size = hosting.view.fittingSize

        let mouseLoc = NSEvent.mouseLocation
        let screenFrame = NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let margin: CGFloat = 10
        var originX = mouseLoc.x - min(size.width * 0.35, 42)
        originX = max(screenFrame.minX + margin, min(screenFrame.maxX - size.width - margin, originX))

        var originY = mouseLoc.y - size.height - 14
        if originY < screenFrame.minY + margin {
            originY = min(screenFrame.maxY - size.height - margin, mouseLoc.y + 14)
        }

        let panel = FloatingPopupMenuPanel(
            contentRect: NSRect(origin: NSPoint(x: originX, y: originY), size: size)
        )
        panel.contentViewController = hosting
        panel.setFrame(NSRect(origin: NSPoint(x: originX, y: originY), size: size), display: true)
        panel.orderFrontRegardless()

        activePanel = panel
        activeMenuID = menuID

        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { event in
            if event.type == .keyDown {
                if event.keyCode == AppKeyCode.escape {
                    dismiss()
                    return nil
                }
                return event
            }
            if let currentPanel = activePanel, !currentPanel.frame.contains(NSEvent.mouseLocation) {
                dismiss()
            }
            return event
        }

        globalEventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in
            Task { @MainActor in
                if let currentPanel = activePanel, !currentPanel.frame.contains(NSEvent.mouseLocation) {
                    dismiss()
                }
            }
        }

        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                dismiss()
            }
        }
    }
}

@MainActor
private final class FloatingPopupMenuPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 10)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct FloatingPopupMenuContentView: View {
    let entries: [ToolbarPopupMenuHelper.MenuEntry]
    let separatorIndices: Set<Int>
    let palette: ThemePalette
    let onSelect: (ToolbarPopupMenuHelper.MenuEntry) -> Void

    @State private var hoveredID: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(entries) { entry in
                if separatorIndices.contains(entry.id) {
                    Rectangle()
                        .fill(palette.subtleBorderColor)
                        .frame(height: 1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                }

                let isHovered = hoveredID == entry.id
                Button {
                    onSelect(entry)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(isHovered ? palette.accentForegroundColor : palette.accentInkColor)
                            .opacity(entry.isSelected ? 1 : 0)
                            .frame(width: 12)

                        Text(entry.title)
                            .font(entry.previewFont.map { Font($0) } ?? .system(size: 12.5, weight: entry.isSelected ? .semibold : .regular))
                            .foregroundStyle(isHovered ? palette.accentForegroundColor : palette.textPrimaryColor)
                            .lineLimit(1)

                        Spacer(minLength: 8)
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .frame(minWidth: 118, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: CompactPopoverTokens.itemCornerRadius, style: .continuous)
                            .fill(isHovered ? palette.accentPrimaryColor : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredID = hovering ? entry.id : (hoveredID == entry.id ? nil : hoveredID)
                }
            }
        }
        .padding(5)
        .background(ThemedPopoverSurfaceBackdrop(palette: palette))
        .clipShape(RoundedRectangle(cornerRadius: CompactPopoverTokens.cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: CompactPopoverTokens.cornerRadius, style: .continuous)
                .strokeBorder(ThemedPopoverSurfaceBackdrop(palette: palette).borderColor, lineWidth: 1)
        )
        .preferredColorScheme(palette.isDarkSurface ? .dark : .light)
        .fixedSize()
    }
}

/// Reusable tactile icon tile for annotation toolbars: displays a soft shaded pill backdrop
/// with subtle depth when hovered (while inactive & enabled).
struct ToolbarHoverIconTile<Content: View>: View {
    let width: CGFloat
    let height: CGFloat
    let cornerRadius: CGFloat
    let isActive: Bool
    let isDisabled: Bool
    let activeFill: Color
    var isDarkSurface: Bool = false
    let action: () -> Void
    @ViewBuilder let content: (Bool) -> Content

    @State private var isHovered: Bool = false

    private var showHoverBackdrop: Bool {
        isHovered && !isActive && !isDisabled
    }

    var body: some View {
        Button(action: action) {
            content(isHovered)
                .frame(width: width, height: height)
                .background(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            isActive
                                ? activeFill
                                : (showHoverBackdrop
                                    ? (isDarkSurface ? Color.white.opacity(0.15) : Color.black.opacity(0.085))
                                    : Color.clear)
                        )
                        .shadow(
                            color: showHoverBackdrop
                                ? (isDarkSurface ? Color.black.opacity(0.24) : Color.black.opacity(0.14))
                                : Color.clear,
                            radius: showHoverBackdrop ? 2.5 : 0,
                            x: 0,
                            y: showHoverBackdrop ? 1 : 0
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(
                            showHoverBackdrop
                                ? (isDarkSurface ? Color.white.opacity(0.22) : Color.black.opacity(0.08))
                                : Color.clear,
                            lineWidth: 0.75
                        )
                )
                .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.10)) {
                isHovered = hovering
            }
        }
    }
}

/// Minimalist open-tray download icon matching the clean line-icon style of the annotation toolbar.
private struct ToolbarSaveTrayIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let x: (CGFloat) -> CGFloat = { rect.minX + $0 * w }
        let y: (CGFloat) -> CGFloat = { rect.minY + $0 * h }

        var path = Path()
        // Open U-shaped bottom tray
        path.move(to: CGPoint(x: x(0.10), y: y(0.64)))
        path.addLine(to: CGPoint(x: x(0.10), y: y(0.79)))
        path.addQuadCurve(to: CGPoint(x: x(0.22), y: y(0.90)), control: CGPoint(x: x(0.10), y: y(0.90)))
        path.addLine(to: CGPoint(x: x(0.78), y: y(0.90)))
        path.addQuadCurve(to: CGPoint(x: x(0.90), y: y(0.79)), control: CGPoint(x: x(0.90), y: y(0.90)))
        path.addLine(to: CGPoint(x: x(0.90), y: y(0.64)))

        // Downward arrow shaft + chevron
        path.move(to: CGPoint(x: x(0.50), y: y(0.12)))
        path.addLine(to: CGPoint(x: x(0.50), y: y(0.67)))
        path.move(to: CGPoint(x: x(0.29), y: y(0.46)))
        path.addLine(to: CGPoint(x: x(0.50), y: y(0.68)))
        path.addLine(to: CGPoint(x: x(0.71), y: y(0.46)))
        return path
    }
}

/// Minimalist overlapping rounded-squares copy icon matching the clean line-icon style of the annotation toolbar.
private struct ToolbarCopySquaresIcon: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let x: (CGFloat) -> CGFloat = { rect.minX + $0 * w }
        let y: (CGFloat) -> CGFloat = { rect.minY + $0 * h }

        var path = Path()
        // Front rounded square (bottom-right)
        let front = CGRect(x: x(0.36), y: y(0.36), width: 0.56 * w, height: 0.56 * h)
        let corner = min(w, h) * 0.12
        path.addRoundedRect(in: front, cornerSize: CGSize(width: corner, height: corner))

        // Back peeking rounded square (top-left)
        path.move(to: CGPoint(x: x(0.22), y: y(0.64)))
        path.addLine(to: CGPoint(x: x(0.18), y: y(0.64)))
        path.addQuadCurve(to: CGPoint(x: x(0.08), y: y(0.52)), control: CGPoint(x: x(0.08), y: y(0.64)))
        path.addLine(to: CGPoint(x: x(0.08), y: y(0.20)))
        path.addQuadCurve(to: CGPoint(x: x(0.20), y: y(0.08)), control: CGPoint(x: x(0.08), y: y(0.08)))
        path.addLine(to: CGPoint(x: x(0.52), y: y(0.08)))
        path.addQuadCurve(to: CGPoint(x: x(0.64), y: y(0.18)), control: CGPoint(x: x(0.64), y: y(0.08)))
        path.addLine(to: CGPoint(x: x(0.64), y: y(0.22)))
        return path
    }
}
