import AppKit
import CaptureEngine
import ScreenMindCore
import SwiftUI

/// Strictly single-row dynamic secondary property bar (`FR-02.2`).
/// Features a fixed `68pt × 24pt` anti-jitter single-dot scroll indicator, slender `3pt` opacity slider,
/// 5 high-frequency color presets + curated color palette popover, and obsidian-ink eraser controls.
struct AnnotationPropertyBarView: View {
    @ObservedObject var editorState: AnnotationEditorState
    var floatingCapsuleMode: Bool = false
    @State private var didRecordOpacityUndo: Bool = false

    private var palette: ThemePalette { editorState.palette }
    private var lang: AppLanguage { editorState.language }
    private func t(_ zh: String, _ en: String) -> String { L10n.text(zh, en, language: lang) }

    private var tooltipEdge: Edge { floatingCapsuleMode ? .top : .bottom }
    private var popoverEdge: Edge { floatingCapsuleMode ? .top : .bottom }
    private var groupSpacing: CGFloat { floatingCapsuleMode ? 6 : 8 }
    private var itemSpacing: CGFloat { floatingCapsuleMode ? 4 : 3 }
    private var horizontalPadding: CGFloat { floatingCapsuleMode ? 8 : 10 }
    private var iconTileWidth: CGFloat { floatingCapsuleMode ? 26 : 24 }
    private var iconTileHeight: CGFloat { floatingCapsuleMode ? 26 : 22 }
    private var iconFontSize: CGFloat { floatingCapsuleMode ? 12 : 11.5 }
    private var controlRowHeight: CGFloat { floatingCapsuleMode ? 26 : 22 }
    private var fontControlHeight: CGFloat { floatingCapsuleMode ? 26 : 24 }
    private var dividerHeight: CGFloat { floatingCapsuleMode ? 14 : 16 }

    var body: some View {
        if let tool = editorState.activeTool, editorState.isPropertyBarExpanded {
            HStack(spacing: groupSpacing) {
                switch tool {
                case .shape:
                    singleDotIndicator(
                        value: editorState.style.lineWidth,
                        minVal: 1,
                        maxVal: 18,
                        color: editorState.style.color,
                        tooltip: t("滚轮调节线宽：\(Int(editorState.style.lineWidth))px", "Scroll to resize stroke: \(Int(editorState.style.lineWidth))px")
                    )
                    barDivider
                    shapeGeometrySegment
                    barDivider
                    shapeFillModeSegment
                    barDivider
                    slenderOpacitySlider
                    barDivider
                    colorPresetsGroup

                case .lineArrow:
                    singleDotIndicator(
                        value: editorState.style.lineWidth,
                        minVal: 1,
                        maxVal: 18,
                        color: editorState.style.color,
                        tooltip: t("滚轮调节线宽：\(Int(editorState.style.lineWidth))px", "Scroll to resize stroke: \(Int(editorState.style.lineWidth))px")
                    )
                    barDivider
                    lineStyleSegment
                    barDivider
                    slenderOpacitySlider
                    barDivider
                    colorPresetsGroup

                case .pen, .highlighter:
                    singleDotIndicator(
                        value: editorState.style.lineWidth,
                        minVal: 1,
                        maxVal: 18,
                        color: editorState.style.color,
                        tooltip: t("滚轮调节笔触：\(Int(editorState.style.lineWidth))px", "Scroll to resize brush: \(Int(editorState.style.lineWidth))px")
                    )
                    barDivider
                    slenderOpacitySlider
                    barDivider
                    colorPresetsGroup

                case .gaussianBlur:
                    blurGeometrySegment
                    barDivider
                    blurIntensitySegment
                    barDivider
                    singleDotIndicator(
                        value: editorState.style.blurRadius,
                        minVal: 4,
                        maxVal: 42,
                        color: AnnotationRGBA(hex: palette.textPrimaryHex),
                        tooltip: t("滚轮微调模糊强度：\(Int(editorState.style.blurRadius))", "Scroll to adjust blur: \(Int(editorState.style.blurRadius))")
                    )

                case .stepCounter:
                    stepCounterControls
                    barDivider
                    stepSizeControls
                    barDivider
                    colorPresetsGroup

                case .text:
                    fontFamilyPickerButton
                    barDivider
                    fontSizeControls
                    barDivider
                    textFormattingSegment
                    barDivider
                    slenderOpacitySlider
                    barDivider
                    colorPresetsGroup

                case .eraser:
                    eraserModeSegment
                    barDivider
                    singleDotIndicator(
                        value: editorState.style.eraserDiameter,
                        minVal: 3,
                        maxVal: 48,
                        color: palette.isDarkSurface ? AnnotationRGBA(hex: palette.textPrimaryHex) : AnnotationPalette.eraserInk,
                        isDashedRing: editorState.style.eraserMode == .wholeObject,
                        tooltip: t("滚轮调节橡皮范围：\(Int(editorState.style.eraserDiameter))px", "Scroll to resize eraser: \(Int(editorState.style.eraserDiameter))px")
                    )
                }
            }
            .padding(.horizontal, horizontalPadding)
            .frame(height: 36)
            .background(
                Group {
                    if floatingCapsuleMode {
                        if palette.isDarkSurface {
                            Color(hex: 0x26292E, opacity: 0.90)
                        } else {
                            Color.white.opacity(0.92)
                        }
                    } else if palette.isGlass {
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
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        floatingCapsuleMode
                            ? (palette.isDarkSurface ? Color.white.opacity(0.24) : Color.black.opacity(0.14))
                            : (palette.isGlass ? palette.outerBorderColor : Color.black.opacity(0.14)),
                        lineWidth: floatingCapsuleMode ? 1 : (palette.hasLuminousRim ? 1.25 : 1)
                    )
            )
            .shadow(
                color: floatingCapsuleMode ? Color.black.opacity(palette.isDarkSurface ? 0.35 : 0.14) : .clear,
                radius: floatingCapsuleMode ? 8 : 0,
                x: 0,
                y: floatingCapsuleMode ? 2 : 0
            )
            .fixedSize()
            .environment(\.locale, lang.locale)
        }
    }

    // MARK: - Fixed 68pt x 24pt Anti-Jitter Single-Dot Scroll Indicator (FR-02.2 Iron Rule)

    private func singleDotIndicator(
        value: CGFloat,
        minVal: CGFloat,
        maxVal: CGFloat,
        color: AnnotationRGBA,
        isDashedRing: Bool = false,
        tooltip: String
    ) -> some View {
        let ratio = min(1, max(0, (value - minVal) / max(1, maxVal - minVal)))
        let dotDiameter = 4.0 + ratio * 14.0

        return ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(palette.controlFillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(palette.cardBorderColor, lineWidth: 1)
                )

            // Strictly ONE centered proportional dot inside the fixed 68pt x 24pt container (FR-02.2)
            if isDashedRing {
                Circle()
                    .stroke(
                        Color(nsColor: color.nsColor),
                        style: StrokeStyle(lineWidth: 1.4, dash: [2.5, 2])
                    )
                    .frame(width: dotDiameter, height: dotDiameter)
            } else {
                Circle()
                    .fill(Color(nsColor: color.nsColor))
                    .frame(width: dotDiameter, height: dotDiameter)
            }

            // Captures mouse/trackpad scroll directly over the fixed indicator box without any scale bounce
            ScrollWheelCatcherView { deltaY, isPrecise, isMomentum in
                editorState.handleScrollWheel(deltaY: deltaY, isPrecise: isPrecise, isMomentum: isMomentum)
            }
        }
        .frame(width: 26, height: 26)
        .darkTooltip(tooltip, edge: tooltipEdge)
    }

    // MARK: - Shape Sub-Controls

    private var shapeGeometrySegment: some View {
        HStack(spacing: 3) {
            iconChoiceButton(symbol: "square", active: editorState.style.shapeGeometry == .rectangle, help: t("矩形", "Rectangle")) {
                editorState.updateStyle { $0.shapeGeometry = .rectangle }
            }
            iconChoiceButton(symbol: "circle", active: editorState.style.shapeGeometry == .ellipse, help: t("圆形 / 椭圆", "Circle / Ellipse")) {
                editorState.updateStyle { $0.shapeGeometry = .ellipse }
            }
        }
    }

    private var shapeFillModeSegment: some View {
        HStack(spacing: 3) {
            iconChoiceButton(symbol: "square", active: editorState.style.shapeFillMode == .solidStroke, help: t("实线描边", "Solid Stroke")) {
                editorState.updateStyle { $0.shapeFillMode = .solidStroke }
            }
            iconChoiceButton(symbol: "square.dashed", active: editorState.style.shapeFillMode == .dashedStroke, help: t("虚线描边", "Dashed Stroke")) {
                editorState.updateStyle { $0.shapeFillMode = .dashedStroke }
            }
            iconChoiceButton(symbol: "square.fill", active: editorState.style.shapeFillMode == .filled, help: t("纯色填充", "Solid Fill")) {
                editorState.updateStyle { $0.shapeFillMode = .filled }
            }
        }
    }

    // MARK: - Line & Arrow 5-Style Selector

    private var lineStyleSegment: some View {
        HStack(spacing: 3) {
            lineChoice(.solidArrow, symbol: "arrow.up.right", help: t("实线箭头", "Solid Arrow"))
            customLineChoice(.dashedArrow, help: t("虚线箭头", "Dashed Arrow")) { isActive in
                DashedArrowIconView(color: isActive ? palette.accentForegroundColor : palette.textPrimaryColor)
            }
            lineChoice(.solidLine, symbol: "line.diagonal", help: t("纯实线", "Solid Line"))
            customLineChoice(.dashedLine, help: t("纯虚线", "Dashed Line")) { isActive in
                DashedDiagonalLineIconView(color: isActive ? palette.accentForegroundColor : palette.textPrimaryColor)
            }
            lineChoice(.doubleArrow, symbol: "arrow.up.left.and.arrow.down.right", help: t("双向箭头", "Double Arrow"))
        }
    }

    private func lineChoice(_ style: LineArrowStyle, symbol: String, help: String) -> some View {
        iconChoiceButton(symbol: symbol, active: editorState.style.lineArrowStyle == style, help: help) {
            editorState.updateStyle { $0.lineArrowStyle = style }
        }
    }

    private func customLineChoice<Icon: View>(
        _ style: LineArrowStyle,
        help: String,
        @ViewBuilder icon: @escaping (Bool) -> Icon
    ) -> some View {
        let active = editorState.style.lineArrowStyle == style
        return ToolbarHoverIconTile(
            width: iconTileWidth,
            height: floatingCapsuleMode ? 26 : 24,
            cornerRadius: 6,
            isActive: active,
            isDisabled: false,
            activeFill: palette.accentPrimaryColor,
            isDarkSurface: palette.isDarkSurface,
            action: { editorState.updateStyle { $0.lineArrowStyle = style } }
        ) { _ in
            icon(active)
        }
        .darkTooltip(help, edge: tooltipEdge)
    }

    // MARK: - Blur Controls

    private var blurGeometrySegment: some View {
        HStack(spacing: 3) {
            iconChoiceButton(symbol: "square", active: editorState.style.blurGeometry == .rectangle, help: t("矩形 / 正方形模糊", "Rectangle Blur")) {
                editorState.updateStyle { $0.blurGeometry = .rectangle }
            }
            iconChoiceButton(symbol: "circle", active: editorState.style.blurGeometry == .ellipse, help: t("圆形 / 椭圆模糊", "Circle / Ellipse Blur")) {
                editorState.updateStyle { $0.blurGeometry = .ellipse }
            }
        }
    }

    private func localizedBlurPresetName(_ preset: BlurIntensityPreset) -> String {
        switch preset {
        case .light: t("轻度", "Light")
        case .standard: t("标准", "Standard")
        case .strong: t("强模糊", "Strong")
        }
    }

    private var blurIntensitySegment: some View {
        HStack(spacing: 4) {
            ForEach(BlurIntensityPreset.allCases, id: \.self) { preset in
                let isSelected = abs(editorState.style.blurRadius - preset.radius) <= 2.5
                Button {
                    editorState.updateStyle { $0.blurRadius = preset.radius }
                } label: {
                    Text(localizedBlurPresetName(preset))
                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? palette.accentForegroundColor : palette.textPrimaryColor)
                        .padding(.horizontal, 7)
                        .frame(height: controlRowHeight)
                        .background(isSelected ? palette.accentPrimaryColor : palette.controlFillColor)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Step Counter & Text Controls

    private var stepCounterControls: some View {
        let badgeColor = editorState.style.color
        let badgeLuminance = 0.2126 * badgeColor.red + 0.7152 * badgeColor.green + 0.0722 * badgeColor.blue
        let badgeDigitColor: Color = badgeLuminance > 0.62 ? Color(hex: 0x1D1D1F) : .white
        return HStack(spacing: 6) {
            Text(L10n.text("下一序号", "Next", language: editorState.language))
                .font(.system(size: 11))
                .foregroundStyle(palette.textSecondaryColor)

            Text("\(editorState.document.nextStepNumber)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(badgeDigitColor)
                .frame(width: 20, height: 20)
                .background(Color(nsColor: badgeColor.nsColor))
                .clipShape(Circle())
                .overlay(Circle().stroke(palette.subtleBorderColor, lineWidth: 0.75))

            Button(L10n.text("重置为 1", "Reset 1", language: editorState.language)) {
                editorState.resetStepCounter()
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(palette.textPrimaryColor)
            .padding(.horizontal, 7)
            .frame(height: controlRowHeight)
            .background(palette.controlFillColor)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .buttonStyle(.plain)
        }
    }

    private var stepSizeControls: some View {
        let activePresetPt = AnnotationStyle.nearestStepBadgeFontSize(for: editorState.style.fontSize)
        return HStack(spacing: 3) {
            ForEach([(label: t("小", "S"), pt: 14), (label: t("中", "M"), pt: 18), (label: t("大", "L"), pt: 23)], id: \.pt) { item in
                let isSelected = activePresetPt == item.pt
                Button {
                    editorState.updateStyle { $0.fontSize = CGFloat(item.pt) }
                } label: {
                    Text(item.label)
                        .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? palette.accentForegroundColor : palette.textPrimaryColor)
                        .frame(width: floatingCapsuleMode ? 26 : 24, height: controlRowHeight)
                        .background(isSelected ? palette.accentPrimaryColor : palette.controlFillColor)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var fontFamilyPickerButton: some View {
        let currentFontTitle = editorState.style.textStyle.fontFamily.localizedDisplayName(for: lang)
        return Button {
            presentFontFamilyMenu()
        } label: {
            HStack(spacing: 4) {
                Text(currentFontTitle)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.textPrimaryColor)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(palette.textSecondaryColor)
            }
            .padding(.horizontal, 7)
            .frame(width: lang == .en ? 104 : 92, height: fontControlHeight)
            .background(palette.controlFillColor)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(palette.cardBorderColor, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .darkTooltip(t("切换字体：\(currentFontTitle)", "Font: \(currentFontTitle)"), edge: tooltipEdge)
    }

    private func presentFontFamilyMenu() {
        let current = editorState.style.textStyle.fontFamily
        let entries = AnnotationFontFamily.allCases.map { family in
            let previewFont = family.resolvedBaseFont(size: 13, preferBold: false)
            return ToolbarPopupMenuHelper.MenuEntry(
                title: family.localizedDisplayName(for: lang),
                previewFont: previewFont,
                isSelected: family == current
            ) { [editorState] in
                editorState.updateStyle { $0.textStyle.fontFamily = family }
            }
        }
        ToolbarPopupMenuHelper.popUp(
            entries: entries,
            separatorIndices: [1, 7],
            menuID: "fontFamily",
            palette: palette
        )
    }

    private static let fontSizePresets: [Int] = [12, 14, 16, 18, 20, 24, 28, 32, 36, 42, 48, 64]

    private var fontSizeControls: some View {
        let currentPt = Int(editorState.style.fontSize.rounded())
        return HStack(spacing: 0) {
            Button {
                editorState.updateStyle { $0.fontSize = max(10, $0.fontSize - 2) }
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex).opacity(currentPt <= 10 ? 0.3 : 0.85))
                    .frame(width: 20, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(currentPt <= 10)
            .darkTooltip(t("减小字号", "Decrease Font Size"), edge: tooltipEdge)

            Rectangle()
                .fill(palette.subtleBorderColor)
                .frame(width: 1, height: 14)

            HStack(spacing: 2) {
                Text("\(currentPt)")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(palette.textPrimaryColor)
                    .monospacedDigit()
                Image(systemName: "chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(palette.textSecondaryColor)
            }
            .frame(width: 40, height: 24)
            .contentShape(Rectangle())
            .overlay(
                ScrollWheelOverlayPassthrough { deltaY, isPrecise, isMomentum in
                    editorState.handleScrollWheel(deltaY: deltaY, isPrecise: isPrecise, isMomentum: isMomentum)
                } onClick: {
                    presentFontSizeMenu()
                }
            )
            .darkTooltip(t("字号：\(currentPt)pt（点击选择或滚轮微调）", "Font Size: \(currentPt)pt (Click or Scroll)"), edge: tooltipEdge)

            Rectangle()
                .fill(palette.subtleBorderColor)
                .frame(width: 1, height: 14)

            Button {
                editorState.updateStyle { $0.fontSize = min(72, $0.fontSize + 2) }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(palette.textPrimaryColor.opacity(currentPt >= 72 ? 0.3 : 0.85))
                    .frame(width: 20, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(currentPt >= 72)
            .darkTooltip(t("增大字号", "Increase Font Size"), edge: tooltipEdge)
        }
        .background(palette.controlFillColor)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(palette.cardBorderColor, lineWidth: 1)
        )
    }

    private func presentFontSizeMenu() {
        let currentPt = Int(editorState.style.fontSize.rounded())
        let entries = Self.fontSizePresets.map { pt in
            ToolbarPopupMenuHelper.MenuEntry(
                title: "\(pt) pt",
                isSelected: currentPt == pt
            ) { [editorState] in
                editorState.updateStyle { $0.fontSize = CGFloat(pt) }
            }
        }
        ToolbarPopupMenuHelper.popUp(entries: entries, menuID: "fontSize", palette: palette)
    }

    private var textFormattingSegment: some View {
        let textStyle = editorState.style.textStyle
        return HStack(spacing: 3) {
            textStyleToggleButton(
                label: Text("B").font(.system(size: 12.5, weight: .bold, design: .serif)),
                active: textStyle.isBold,
                help: t("加粗", "Bold")
            ) {
                editorState.updateStyle { $0.textStyle.isBold.toggle() }
            }

            textStyleToggleButton(
                label: Text("I").font(.system(size: 12.5, weight: .medium, design: .serif)).italic(),
                active: textStyle.isItalic,
                help: t("倾斜", "Italic")
            ) {
                editorState.updateStyle { $0.textStyle.isItalic.toggle() }
            }

            textStyleToggleButton(
                label: Text("U").font(.system(size: 12.5, weight: .medium, design: .serif)).underline(),
                active: textStyle.isUnderline,
                help: t("下划线", "Underline")
            ) {
                editorState.updateStyle { $0.textStyle.isUnderline.toggle() }
            }
        }
    }

    private func textStyleToggleButton<Label: View>(
        label: Label,
        active: Bool,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        ToolbarHoverIconTile(
            width: 24,
            height: 24,
            cornerRadius: 6,
            isActive: active,
            isDisabled: false,
            activeFill: palette.accentPrimaryColor,
            isDarkSurface: palette.isDarkSurface,
            action: action
        ) { _ in
            label
                .foregroundStyle(active ? palette.accentForegroundColor : palette.textPrimaryColor)
        }
        .darkTooltip(help, edge: .bottom)
    }

    // MARK: - Eraser Dual-Mode Controls

    private func localizedEraserModeName(_ mode: EraserMode) -> String {
        switch mode {
        case .partial: t("局部擦除", "Partial")
        case .wholeObject: t("整条擦除", "Whole")
        }
    }

    private var eraserModeSegment: some View {
        HStack(spacing: 4) {
            ForEach(EraserMode.allCases, id: \.self) { mode in
                let isSelected = editorState.style.eraserMode == mode
                Button {
                    editorState.updateStyle { $0.eraserMode = mode }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: mode == .partial ? "circle" : "circle.dashed")
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(localizedEraserModeName(mode))
                            .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(
                        isSelected
                            ? (palette.isDarkSurface ? palette.accentForegroundColor : .white)
                            : palette.textPrimaryColor
                    )
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(
                        isSelected
                            ? (palette.isDarkSurface ? palette.accentPrimaryColor : Color(nsColor: AnnotationPalette.eraserInk.nsColor))
                            : palette.controlFillColor
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Slender Opacity Slider (3pt track + 10pt white-center thumb)

    private var slenderOpacitySlider: some View {
        HStack(spacing: 5) {
            Image(systemName: "circle.lefthalf.filled")
                .font(.system(size: 10.5))
                .foregroundStyle(palette.textSecondaryColor)

            GeometryReader { geo in
                let minOp: CGFloat = 0.2
                let maxOp: CGFloat = 1.0
                let progress = min(1, max(0, (editorState.style.opacity - minOp) / (maxOp - minOp)))
                let thumbX = progress * max(1, geo.size.width - 10)

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(palette.isDarkSurface ? Color.white.opacity(0.22) : Color.black.opacity(0.12))
                        .frame(height: 3)
                    Capsule()
                        .fill(palette.accentPrimaryColor)
                        .frame(width: thumbX + 5, height: 3)
                    Circle()
                        .fill(.white)
                        .frame(width: 10, height: 10)
                        .overlay(
                            Circle().stroke(palette.accentPrimaryColor, lineWidth: 1.5)
                        )
                        .offset(x: thumbX)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let ratio = min(1, max(0, value.location.x / max(1, geo.size.width)))
                            let nextOpacity = minOp + ratio * (maxOp - minOp)
                            let shouldPushUndo = !didRecordOpacityUndo
                            didRecordOpacityUndo = true
                            editorState.updateStyle(recordUndo: shouldPushUndo) { $0.opacity = nextOpacity }
                        }
                        .onEnded { _ in
                            didRecordOpacityUndo = false
                        }
                )
            }
            .frame(width: 58, height: 22)
        }
        .darkTooltip(t("不透明度：\(Int((editorState.style.opacity * 100).rounded()))%", "Opacity: \(Int((editorState.style.opacity * 100).rounded()))%"), edge: tooltipEdge)
    }

    // MARK: - 5 High-Frequency Colors + Curated Palette Trigger

    private var colorPresetsGroup: some View {
        let unselectedSwatchStroke = palette.isDarkSurface ? Color.white.opacity(0.28) : Color.black.opacity(0.16)
        return HStack(spacing: 5) {
            ForEach(AnnotationPalette.quickPresets, id: \.self) { color in
                let isSelected = color.hexString == editorState.style.color.hexString
                Button {
                    editorState.updateStyle { $0.color = color }
                } label: {
                    Circle()
                        .fill(Color(nsColor: color.nsColor))
                        .frame(width: 15, height: 15)
                        .overlay(
                            Circle().stroke(
                                isSelected ? palette.accentPrimaryColor : unselectedSwatchStroke,
                                lineWidth: isSelected ? 2 : 1
                            )
                        )
                }
                .buttonStyle(.plain)
                .darkTooltip(t("颜色 \(color.hexString)", "Color \(color.hexString)"), edge: tooltipEdge)
            }

            Button {
                editorState.colorPopoverVisible.toggle()
            } label: {
                ZStack {
                    Circle()
                        .fill(
                            AngularGradient(
                                colors: [.red, .orange, .yellow, .green, .blue, .purple, .red],
                                center: .center
                            )
                        )
                        .frame(width: 16, height: 16)
                    Circle()
                        .fill(.white)
                        .frame(width: 6, height: 6)
                }
                .overlay(
                    Circle().stroke(unselectedSwatchStroke, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .darkTooltip(t("更多颜色、系统取色器与 HEX 输入", "More Colors, System Picker & HEX"), edge: tooltipEdge)
            .compactPopover(isPresented: $editorState.colorPopoverVisible, palette: palette, edge: popoverEdge, allowsKeyboardFocus: true) {
                ColorPalettePopoverView(
                    selectedColor: editorState.style.color,
                    palette: palette,
                    language: editorState.language,
                    onSelect: { picked in
                        editorState.updateStyle { $0.color = picked }
                    },
                    onDismiss: {
                        editorState.colorPopoverVisible = false
                    }
                )
            }
        }
    }

    // MARK: - Reusable Micro-Controls

    private var barDivider: some View {
        Rectangle()
            .fill(palette.subtleBorderColor)
            .frame(width: 1, height: dividerHeight)
    }

    private func iconChoiceButton(
        symbol: String,
        active: Bool,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        ToolbarHoverIconTile(
            width: iconTileWidth,
            height: iconTileHeight,
            cornerRadius: 6,
            isActive: active,
            isDisabled: false,
            activeFill: palette.accentPrimaryColor,
            isDarkSurface: palette.isDarkSurface,
            action: action
        ) { _ in
            Image(systemName: symbol)
                .font(.system(size: iconFontSize, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? palette.accentForegroundColor : palette.textPrimaryColor)
        }
        .darkTooltip(help, edge: tooltipEdge)
    }
}

/// AppKit bridge catching raw `scrollWheel` events (including `hasPreciseScrollingDeltas` & `momentumPhase`)
/// directly on the `68pt × 24pt` single-dot indicator.
private struct ScrollWheelCatcherView: NSViewRepresentable {
    let onScroll: (CGFloat, Bool, Bool) -> Void

    func makeNSView(context: Context) -> ScrollCatcherNSView {
        let view = ScrollCatcherNSView()
        view.onScroll = onScroll
        return view
    }

    func updateNSView(_ nsView: ScrollCatcherNSView, context: Context) {
        nsView.onScroll = onScroll
    }

    final class ScrollCatcherNSView: NSView {
        var onScroll: ((CGFloat, Bool, Bool) -> Void)?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func scrollWheel(with event: NSEvent) {
            onScroll?(event.scrollingDeltaY, event.hasPreciseScrollingDeltas, event.momentumPhase != [])
        }
    }
}

/// AppKit bridge handling both direct click (popup menu) and mouse-wheel scroll on the compact font-size pill.
private struct ScrollWheelOverlayPassthrough: NSViewRepresentable {
    let onScroll: (CGFloat, Bool, Bool) -> Void
    let onClick: () -> Void

    func makeNSView(context: Context) -> InteractiveSizePillNSView {
        let view = InteractiveSizePillNSView()
        view.onScroll = onScroll
        view.onClick = onClick
        return view
    }

    func updateNSView(_ nsView: InteractiveSizePillNSView, context: Context) {
        nsView.onScroll = onScroll
        nsView.onClick = onClick
    }

    final class InteractiveSizePillNSView: NSView {
        var onScroll: ((CGFloat, Bool, Bool) -> Void)?
        var onClick: (() -> Void)?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func scrollWheel(with event: NSEvent) {
            onScroll?(event.scrollingDeltaY, event.hasPreciseScrollingDeltas, event.momentumPhase != [])
        }

        override func mouseDown(with event: NSEvent) {
            onClick?()
        }
    }
}

/// Crisp custom vector icon for dashed arrow (`虚线箭头`), guaranteed crisp on all macOS versions.
private struct DashedArrowIconView: View {
    let color: Color

    var body: some View {
        ZStack {
            // Dashed diagonal shaft (bottom-left -> top-right)
            Path { p in
                p.move(to: CGPoint(x: 2.5, y: 11.5))
                p.addLine(to: CGPoint(x: 11.0, y: 3.0))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2.2, 2.2]))

            // Crisp solid arrowhead chevron at top-right
            Path { p in
                p.move(to: CGPoint(x: 6.8, y: 2.6))
                p.addLine(to: CGPoint(x: 11.4, y: 2.6))
                p.addLine(to: CGPoint(x: 11.4, y: 7.2))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 14, height: 14)
    }
}

/// Crisp custom vector icon for diagonal dashed line (`纯虚线`), matching `line.diagonal` proportions.
private struct DashedDiagonalLineIconView: View {
    let color: Color

    var body: some View {
        Path { p in
            p.move(to: CGPoint(x: 2.5, y: 11.5))
            p.addLine(to: CGPoint(x: 11.5, y: 2.5))
        }
        .stroke(color, style: StrokeStyle(lineWidth: 1.55, lineCap: .round, dash: [2.5, 2.3]))
        .frame(width: 14, height: 14)
    }
}
