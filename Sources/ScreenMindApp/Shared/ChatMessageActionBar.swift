import AIEngine
import AppKit
import ScreenMindCore
import SwiftUI

/// Action callbacks bound to a single `ChatBubbleView` message row.
struct ChatMessageActionHandlers {
    var onCopyPlainText: (() -> Void)?
    var onCopyMarkdown: (() -> Void)?
    var onRetry: (() -> Void)?
    var onSwitchModelRetry: (() -> Void)?
    var onQuote: (() -> Void)?
    var onToggleSpeak: (() -> Void)?
    var onPinToClipboard: (() -> Void)?
    var onExportMarkdown: (() -> Void)?
    var onSendToTranslation: (() -> Void)?
    var onEditResend: (() -> Void)?
    var onDelete: (() -> Void)?
}

// MARK: - Plan A: Refined Minimal Message Action Bar

/// Refined Minimal (Plan A) action bar rendered directly beneath user or assistant chat bubbles.
/// Uses custom-crafted 1.4pt vector glyphs, theme-adaptive hover wash, dark tooltips,
/// compact dark HUD usage popover, and Super Clipboard–integrated actions.
struct ChatMessageActionBar: View {
    let role: AIMessageRole
    let usage: AIResponseUsage?
    let completedAt: Date
    let isSpeaking: Bool
    let palette: ThemePalette
    let language: AppLanguage
    let handlers: ChatMessageActionHandlers

    @State private var copiedKind: CopiedKind?
    @State private var retrySpinAngle: Double = 0
    @State private var isHoveringUsage = false
    @State private var showMorePopover = false

    private enum CopiedKind {
        case plain
        case markdown
    }

    private func t(_ zh: String, _ en: String) -> String {
        L10n.text(zh, en, language: language)
    }

    var body: some View {
        if role == .user {
            userActionBar
        } else {
            assistantActionBar
        }
    }

    // MARK: - User Message Bar (Right-Aligned, 4 Non-Duplicate Actions)

    private var userActionBar: some View {
        HStack(spacing: 3) {
            Spacer(minLength: 0)

            if let onCopy = handlers.onCopyPlainText {
                PlanAActionIconButton(
                    isCopied: copiedKind == .plain,
                    palette: palette,
                    tooltip: t("复制", "Copy")
                ) {
                    triggerCopyFeedback(.plain)
                    onCopy()
                } glyph: {
                    CopyPlainGlyph()
                }
            }

            if let onQuote = handlers.onQuote {
                PlanAActionIconButton(
                    palette: palette,
                    tooltip: t("引用", "Quote")
                ) {
                    onQuote()
                } glyph: {
                    QuoteMarksGlyph()
                }
            }

            if let onEdit = handlers.onEditResend {
                PlanAActionIconButton(
                    palette: palette,
                    tooltip: t("编辑", "Edit")
                ) {
                    onEdit()
                } glyph: {
                    EditPencilGlyph()
                }
            }

            if handlers.onPinToClipboard != nil || handlers.onSendToTranslation != nil || handlers.onDelete != nil {
                PlanAActionIconButton(
                    isActive: showMorePopover,
                    palette: palette,
                    tooltip: t("更多", "More")
                ) {
                    showMorePopover.toggle()
                } glyph: {
                    MoreDotsGlyph()
                }
                .compactPopover(isPresented: $showMorePopover, palette: palette, edge: .bottom) {
                    moreActionsPopover(isAssistant: false)
                }
            }
        }
        .padding(.top, 2)
        .padding(.trailing, 2)
    }

    // MARK: - Assistant Message Bar (Left-Aligned, 7 Actions + Timestamp)

    private var assistantActionBar: some View {
        HStack(spacing: 3) {
            if let onCopyPlain = handlers.onCopyPlainText {
                PlanAActionIconButton(
                    isCopied: copiedKind == .plain,
                    palette: palette,
                    tooltip: t("复制纯文本", "Copy Text")
                ) {
                    triggerCopyFeedback(.plain)
                    onCopyPlain()
                } glyph: {
                    CopyPlainGlyph()
                }
            }

            if let onCopyMD = handlers.onCopyMarkdown {
                PlanAActionIconButton(
                    isCopied: copiedKind == .markdown,
                    palette: palette,
                    tooltip: t("复制 Markdown", "Copy Markdown")
                ) {
                    triggerCopyFeedback(.markdown)
                    onCopyMD()
                } glyph: {
                    CopyMarkdownGlyph()
                }
            }

            if let onRetry = handlers.onRetry {
                PlanAActionIconButton(
                    palette: palette,
                    tooltip: t("重试", "Retry")
                ) {
                    withAnimation(.easeInOut(duration: 0.42)) {
                        retrySpinAngle -= 360
                    }
                    onRetry()
                } glyph: {
                    RetryArcGlyph()
                        .rotationEffect(.degrees(retrySpinAngle))
                }
            }

            if let onQuote = handlers.onQuote {
                PlanAActionIconButton(
                    palette: palette,
                    tooltip: t("引用", "Quote")
                ) {
                    onQuote()
                } glyph: {
                    QuoteMarksGlyph()
                }
            }

            if let onToggleSpeak = handlers.onToggleSpeak {
                PlanAActionIconButton(
                    isActive: isSpeaking,
                    palette: palette,
                    tooltip: isSpeaking ? t("停止", "Stop") : t("朗读", "Speak")
                ) {
                    onToggleSpeak()
                } glyph: {
                    SpeakerWaveGlyph(isSpeaking: isSpeaking)
                }
            }

            if let usage {
                UsageWaveformTrigger(
                    usage: usage,
                    palette: palette,
                    language: language,
                    isHovering: $isHoveringUsage
                )
            }

            if handlers.onPinToClipboard != nil || handlers.onExportMarkdown != nil || handlers.onDelete != nil {
                PlanAActionIconButton(
                    isActive: showMorePopover,
                    palette: palette,
                    tooltip: t("更多", "More")
                ) {
                    showMorePopover.toggle()
                } glyph: {
                    MoreDotsGlyph()
                }
                .compactPopover(isPresented: $showMorePopover, palette: palette, edge: .top) {
                    moreActionsPopover(isAssistant: true)
                }
            }

            Text(ChatTimestampFormatter.format(completedAt, language: language))
                .font(.system(size: 10.8, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(palette.textSecondaryColor.opacity(0.72))
                .padding(.leading, 5)
                .lineLimit(1)

            Spacer(minLength: 0)
        }
        .padding(.top, 2)
        .padding(.leading, 2)
    }

    // MARK: - More Actions Popover (Clean, Compact, Opaque-Readable Across All 6 Themes)

    private func moreActionsPopover(isAssistant: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let onPin = handlers.onPinToClipboard {
                PopoverMenuHoverRow(
                    title: t("置顶收藏", "Pin"),
                    isDanger: false,
                    palette: palette
                ) {
                    showMorePopover = false
                    onPin()
                } glyph: {
                    BookmarkPinGlyph()
                }
            }

            if isAssistant, let onExport = handlers.onExportMarkdown {
                PopoverMenuHoverRow(
                    title: t("导出 Markdown", "Export .md"),
                    isDanger: false,
                    palette: palette
                ) {
                    showMorePopover = false
                    onExport()
                } glyph: {
                    ExportTrayGlyph()
                }
            }

            if isAssistant, let onSwitchModel = handlers.onSwitchModelRetry {
                PopoverMenuHoverRow(
                    title: t("换模型重答", "Switch Model & Retry"),
                    isDanger: false,
                    palette: palette
                ) {
                    showMorePopover = false
                    onSwitchModel()
                } glyph: {
                    RetryArcGlyph()
                }
            }

            if !isAssistant, let onTranslate = handlers.onSendToTranslation {
                PopoverMenuHoverRow(
                    title: t("翻译", "Translate"),
                    isDanger: false,
                    palette: palette
                ) {
                    showMorePopover = false
                    onTranslate()
                } glyph: {
                    TranslateSwapGlyph()
                }
            }

            if let onDelete = handlers.onDelete {
                Rectangle()
                    .fill(palette.subtleBorderColor.opacity(palette.isDarkSurface ? 0.7 : 0.9))
                    .frame(height: 1)
                    .padding(.vertical, 3)
                    .padding(.horizontal, 4)

                PopoverMenuHoverRow(
                    title: t("删除", "Delete"),
                    isDanger: true,
                    palette: palette
                ) {
                    showMorePopover = false
                    onDelete()
                } glyph: {
                    MinimalTrashGlyph()
                }
            }
        }
        .padding(5)
        .frame(minWidth: 132)
    }

    private func triggerCopyFeedback(_ kind: CopiedKind) {
        copiedKind = kind
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.15) {
            if copiedKind == kind {
                copiedKind = nil
            }
        }
    }
}

// MARK: - Plan A Minimal Action Button

private struct PlanAActionIconButton<Glyph: View>: View {
    var isActive: Bool = false
    var isCopied: Bool = false
    let palette: ThemePalette
    let tooltip: String
    let action: () -> Void
    @ViewBuilder let glyph: () -> Glyph

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if isCopied {
                    Image(systemName: "checkmark")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.statusSuccessHex))
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                } else {
                    glyph()
                        .frame(width: 13.5, height: 13.5)
                        .foregroundStyle(foregroundColor)
                }
            }
            .frame(width: 25, height: 25)
            .background(backgroundColor)
            .clipShape(RoundedRectangle(cornerRadius: CompactPopoverTokens.itemCornerRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
        .darkTooltip(tooltip, edge: .top)
    }

    private var foregroundColor: Color {
        if isActive || isHovering {
            return palette.accentInkColor
        }
        return palette.textSecondaryColor.opacity(0.80)
    }

    private var backgroundColor: Color {
        if isActive || isHovering {
            return palette.accentPrimaryColor.opacity(palette.isDarkSurface ? 0.18 : 0.14)
        }
        return Color.clear
    }
}

private struct PopoverMenuHoverRow<Glyph: View>: View {
    let title: String
    let isDanger: Bool
    let palette: ThemePalette
    let action: () -> Void
    @ViewBuilder let glyph: () -> Glyph

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                glyph()
                    .frame(width: 13.5, height: 13.5)
                    .foregroundStyle(iconColor)
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(textColor)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5.5)
            .background(
                isHovering
                    ? (isDanger ? Color(hex: palette.statusDangerHex).opacity(0.12) : palette.accentPrimaryColor.opacity(palette.isDarkSurface ? 0.22 : 0.14))
                    : Color.clear
            )
            .clipShape(RoundedRectangle(cornerRadius: CompactPopoverTokens.itemCornerRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.10)) {
                isHovering = hovering
            }
        }
    }

    private var iconColor: Color {
        if isDanger {
            return Color(hex: palette.statusDangerHex)
        }
        return isHovering ? palette.accentInkColor : palette.textSecondaryColor
    }

    private var textColor: Color {
        if isDanger {
            return Color(hex: palette.statusDangerHex)
        }
        return isHovering ? palette.accentInkColor : palette.textPrimaryColor
    }
}

// MARK: - Compact Dark HUD Usage Hover Card

private struct UsageWaveformTrigger: View {
    let usage: AIResponseUsage
    let palette: ThemePalette
    let language: AppLanguage
    @Binding var isHovering: Bool

    @State private var showPopover = false
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        Button {
            showPopover.toggle()
        } label: {
            PulseWaveformGlyph()
                .frame(width: 14, height: 14)
                .foregroundStyle((isHovering || showPopover) ? palette.accentInkColor : palette.textSecondaryColor.opacity(0.80))
                .frame(width: 25, height: 25)
                .background((isHovering || showPopover) ? palette.accentPrimaryColor.opacity(palette.isDarkSurface ? 0.18 : 0.14) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: CompactPopoverTokens.itemCornerRadius, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
            hideTask?.cancel()
            if hovering {
                hideTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 120_000_000)
                    guard !Task.isCancelled, isHovering else { return }
                    showPopover = true
                }
            } else {
                hideTask = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 180_000_000)
                    guard !Task.isCancelled, !isHovering else { return }
                    showPopover = false
                }
            }
        }
        .compactPopover(
            isPresented: $showPopover,
            palette: palette,
            edge: .top,
            darkSurfaceOverride: true
        ) {
            CompactUsageHUDCard(usage: usage, language: language)
                .onHover { hovering in
                    if hovering {
                        hideTask?.cancel()
                    } else if !isHovering {
                        showPopover = false
                    }
                }
        }
    }
}

private struct CompactUsageHUDCard: View {
    let usage: AIResponseUsage
    let language: AppLanguage

    private func t(_ zh: String, _ en: String) -> String {
        L10n.text(zh, en, language: language)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            // Row 1: Model
            usageRow(
                label: t("模型", "Model"),
                value: usage.modelName.isEmpty ? "—" : usage.modelName
            )

            // Row 2: Input / Output on a single compact line
            if usage.inputTokens != nil || usage.outputTokens != nil {
                let inStr = usage.inputTokens.map { AIResponseUsage.formatCount($0) } ?? "—"
                let outStr = usage.outputTokens.map { AIResponseUsage.formatCount($0) } ?? "—"
                usageRow(
                    label: t("输入/输出", "In / Out"),
                    value: "\(inStr) / \(outStr)"
                )
            }

            // Row 3: Cache (only shown when provider returned cache metrics)
            if usage.hasCacheMetrics {
                let cached = usage.cachedInputTokens ?? 0
                let uncached = usage.uncachedInputTokens ?? (usage.cacheWriteTokens ?? 0)
                let cacheText = t(
                    "\(AIResponseUsage.formatCount(cached)) 命中 · \(AIResponseUsage.formatCount(uncached)) 未中",
                    "\(AIResponseUsage.formatCount(cached)) hit · \(AIResponseUsage.formatCount(uncached)) miss"
                )
                usageRow(
                    label: t("缓存", "Cache"),
                    value: cacheText
                )
            }

            Rectangle()
                .fill(Color.white.opacity(0.13))
                .frame(height: 1)
                .padding(.vertical, 1)

            // Row 4: Duration + Speed on a single compact line
            usageRow(
                label: t("耗时/速率", "Time / Speed"),
                value: formattedDurationAndSpeed
            )
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(minWidth: 204)
    }

    private var formattedDurationAndSpeed: String {
        let durText = String(format: "%.1fs", max(0.1, usage.durationSeconds))
        if let speed = usage.tokensPerSecond {
            return String(format: "%@ · %.1f t/s", durText, speed)
        }
        return durText
    }

    private func usageRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.66))
                .fixedSize()
            Spacer(minLength: 4)
            Text(value)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(Color.white)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}

// MARK: - Custom-Crafted 1.4pt Vector Glyphs (Plan A)

/// Overlapping rounded squares — Copy Plain Text.
private struct CopyPlainGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 16.0
            let front = Path(roundedRect: CGRect(x: 5.4 * s, y: 5.4 * s, width: 7.8 * s, height: 7.8 * s), cornerRadius: 1.8 * s)
            ctx.stroke(front, with: .foreground, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))

            var back = Path()
            back.move(to: CGPoint(x: 10.6 * s, y: 5.4 * s))
            back.addLine(to: CGPoint(x: 10.6 * s, y: 3.8 * s))
            back.addQuadCurve(to: CGPoint(x: 9.0 * s, y: 2.2 * s), control: CGPoint(x: 10.6 * s, y: 2.2 * s))
            back.addLine(to: CGPoint(x: 3.8 * s, y: 2.2 * s))
            back.addQuadCurve(to: CGPoint(x: 2.2 * s, y: 3.8 * s), control: CGPoint(x: 2.2 * s, y: 2.2 * s))
            back.addLine(to: CGPoint(x: 2.2 * s, y: 9.0 * s))
            back.addQuadCurve(to: CGPoint(x: 3.8 * s, y: 10.6 * s), control: CGPoint(x: 2.2 * s, y: 10.6 * s))
            back.addLine(to: CGPoint(x: 5.4 * s, y: 10.6 * s))
            ctx.stroke(back, with: .foreground, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        }
    }
}

/// Stacked folded-corner pages — Copy Markdown.
private struct CopyMarkdownGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 16.0
            var front = Path()
            front.move(to: CGPoint(x: 5.6 * s, y: 4.3 * s))
            front.addLine(to: CGPoint(x: 9.8 * s, y: 4.3 * s))
            front.addLine(to: CGPoint(x: 12.8 * s, y: 7.3 * s))
            front.addLine(to: CGPoint(x: 12.8 * s, y: 12.4 * s))
            front.addQuadCurve(to: CGPoint(x: 11.4 * s, y: 13.8 * s), control: CGPoint(x: 12.8 * s, y: 13.8 * s))
            front.addLine(to: CGPoint(x: 5.8 * s, y: 13.8 * s))
            front.addQuadCurve(to: CGPoint(x: 4.4 * s, y: 12.4 * s), control: CGPoint(x: 4.4 * s, y: 13.8 * s))
            front.addLine(to: CGPoint(x: 4.4 * s, y: 5.6 * s))
            front.addQuadCurve(to: CGPoint(x: 5.6 * s, y: 4.3 * s), control: CGPoint(x: 4.4 * s, y: 4.3 * s))
            ctx.stroke(front, with: .foreground, style: StrokeStyle(lineWidth: 1.38, lineCap: .round, lineJoin: .round))

            var fold = Path()
            fold.move(to: CGPoint(x: 9.6 * s, y: 4.3 * s))
            fold.addLine(to: CGPoint(x: 9.6 * s, y: 7.4 * s))
            fold.addLine(to: CGPoint(x: 12.7 * s, y: 7.4 * s))
            ctx.stroke(fold, with: .foreground, style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))

            var back = Path()
            back.move(to: CGPoint(x: 4.4 * s, y: 11.2 * s))
            back.addLine(to: CGPoint(x: 3.4 * s, y: 11.2 * s))
            back.addQuadCurve(to: CGPoint(x: 2.2 * s, y: 10.0 * s), control: CGPoint(x: 2.2 * s, y: 11.2 * s))
            back.addLine(to: CGPoint(x: 2.2 * s, y: 3.4 * s))
            back.addQuadCurve(to: CGPoint(x: 3.4 * s, y: 2.2 * s), control: CGPoint(x: 2.2 * s, y: 2.2 * s))
            back.addLine(to: CGPoint(x: 8.8 * s, y: 2.2 * s))
            ctx.stroke(back, with: .foreground, style: StrokeStyle(lineWidth: 1.38, lineCap: .round, lineJoin: .round))
        }
    }
}

/// Counter-clockwise circular arrow — Retry / Regenerate.
private struct RetryArcGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 16.0
            let center = CGPoint(x: 8.2 * s, y: 8.2 * s)
            var arc = Path()
            arc.addArc(
                center: center,
                radius: 4.9 * s,
                startAngle: .degrees(-142),
                endAngle: .degrees(170),
                clockwise: false
            )
            ctx.stroke(arc, with: .foreground, style: StrokeStyle(lineWidth: 1.42, lineCap: .round))

            var head = Path()
            head.move(to: CGPoint(x: 3.2 * s, y: 2.9 * s))
            head.addLine(to: CGPoint(x: 3.2 * s, y: 6.1 * s))
            head.addLine(to: CGPoint(x: 6.4 * s, y: 6.1 * s))
            ctx.stroke(head, with: .foreground, style: StrokeStyle(lineWidth: 1.42, lineCap: .round, lineJoin: .round))
        }
    }
}

/// Refined typographic double quote — Quote message into composer.
private struct QuoteMarksGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 16.0
            for dx in [0.0, 6.2] {
                var p = Path()
                p.move(to: CGPoint(x: (2.8 + dx) * s, y: 8.2 * s))
                p.addCurve(
                    to: CGPoint(x: (6.0 + dx) * s, y: 3.8 * s),
                    control1: CGPoint(x: (2.8 + dx) * s, y: 5.7 * s),
                    control2: CGPoint(x: (4.1 + dx) * s, y: 4.3 * s)
                )
                p.addLine(to: CGPoint(x: (6.4 + dx) * s, y: 5.0 * s))
                p.addCurve(
                    to: CGPoint(x: (4.7 + dx) * s, y: 7.2 * s),
                    control1: CGPoint(x: (5.3 + dx) * s, y: 5.4 * s),
                    control2: CGPoint(x: (4.7 + dx) * s, y: 6.2 * s)
                )
                p.addLine(to: CGPoint(x: (6.1 + dx) * s, y: 7.2 * s))
                p.addQuadCurve(to: CGPoint(x: (7.1 + dx) * s, y: 8.2 * s), control: CGPoint(x: (7.1 + dx) * s, y: 7.2 * s))
                p.addLine(to: CGPoint(x: (7.1 + dx) * s, y: 11.1 * s))
                p.addQuadCurve(to: CGPoint(x: (6.1 + dx) * s, y: 12.1 * s), control: CGPoint(x: (7.1 + dx) * s, y: 12.1 * s))
                p.addLine(to: CGPoint(x: (3.8 + dx) * s, y: 12.1 * s))
                p.addQuadCurve(to: CGPoint(x: (2.8 + dx) * s, y: 11.1 * s), control: CGPoint(x: (2.8 + dx) * s, y: 12.1 * s))
                p.closeSubpath()
                ctx.stroke(p, with: .foreground, style: StrokeStyle(lineWidth: 1.32, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

/// Speaker with acoustic arcs (or stop slash when active) — TTS Speak / Stop.
private struct SpeakerWaveGlyph: View {
    let isSpeaking: Bool

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 16.0
            var bodyPath = Path()
            bodyPath.move(to: CGPoint(x: 2.3 * s, y: 6.4 * s))
            bodyPath.addLine(to: CGPoint(x: 5.1 * s, y: 6.4 * s))
            bodyPath.addLine(to: CGPoint(x: 8.3 * s, y: 3.5 * s))
            bodyPath.addLine(to: CGPoint(x: 8.3 * s, y: 12.5 * s))
            bodyPath.addLine(to: CGPoint(x: 5.1 * s, y: 9.6 * s))
            bodyPath.addLine(to: CGPoint(x: 2.3 * s, y: 9.6 * s))
            bodyPath.closeSubpath()
            ctx.stroke(bodyPath, with: .foreground, style: StrokeStyle(lineWidth: 1.38, lineCap: .round, lineJoin: .round))

            if isSpeaking {
                var stopX1 = Path()
                stopX1.move(to: CGPoint(x: 10.6 * s, y: 6.1 * s))
                stopX1.addLine(to: CGPoint(x: 14.0 * s, y: 9.9 * s))
                ctx.stroke(stopX1, with: .foreground, style: StrokeStyle(lineWidth: 1.45, lineCap: .round))

                var stopX2 = Path()
                stopX2.move(to: CGPoint(x: 14.0 * s, y: 6.1 * s))
                stopX2.addLine(to: CGPoint(x: 10.6 * s, y: 9.9 * s))
                ctx.stroke(stopX2, with: .foreground, style: StrokeStyle(lineWidth: 1.45, lineCap: .round))
            } else {
                var wave1 = Path()
                wave1.move(to: CGPoint(x: 10.7 * s, y: 5.8 * s))
                wave1.addQuadCurve(to: CGPoint(x: 10.7 * s, y: 10.2 * s), control: CGPoint(x: 12.0 * s, y: 8.0 * s))
                ctx.stroke(wave1, with: .foreground, style: StrokeStyle(lineWidth: 1.38, lineCap: .round))

                var wave2 = Path()
                wave2.move(to: CGPoint(x: 12.6 * s, y: 4.1 * s))
                wave2.addQuadCurve(to: CGPoint(x: 12.6 * s, y: 11.9 * s), control: CGPoint(x: 14.6 * s, y: 8.0 * s))
                ctx.stroke(wave2, with: .foreground, style: StrokeStyle(lineWidth: 1.38, lineCap: .round))
            }
        }
    }
}

/// Crisp heartbeat / pulse waveform — Model & Token Usage.
private struct PulseWaveformGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 16.0
            var p = Path()
            p.move(to: CGPoint(x: 1.6 * s, y: 8.3 * s))
            p.addLine(to: CGPoint(x: 4.3 * s, y: 8.3 * s))
            p.addLine(to: CGPoint(x: 6.1 * s, y: 3.3 * s))
            p.addLine(to: CGPoint(x: 8.7 * s, y: 12.7 * s))
            p.addLine(to: CGPoint(x: 10.7 * s, y: 7.0 * s))
            p.addLine(to: CGPoint(x: 11.9 * s, y: 8.3 * s))
            p.addLine(to: CGPoint(x: 14.4 * s, y: 8.3 * s))
            ctx.stroke(p, with: .foreground, style: StrokeStyle(lineWidth: 1.45, lineCap: .round, lineJoin: .round))
        }
    }
}

/// Slanted fine pencil — Edit & Resend user prompt.
private struct EditPencilGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 16.0
            var p = Path()
            p.move(to: CGPoint(x: 10.9 * s, y: 2.6 * s))
            p.addLine(to: CGPoint(x: 13.4 * s, y: 5.1 * s))
            p.addLine(to: CGPoint(x: 6.0 * s, y: 12.5 * s))
            p.addLine(to: CGPoint(x: 2.8 * s, y: 13.2 * s))
            p.addLine(to: CGPoint(x: 3.5 * s, y: 10.0 * s))
            p.closeSubpath()
            ctx.stroke(p, with: .foreground, style: StrokeStyle(lineWidth: 1.38, lineCap: .round, lineJoin: .round))

            var nib = Path()
            nib.move(to: CGPoint(x: 9.2 * s, y: 4.3 * s))
            nib.addLine(to: CGPoint(x: 11.7 * s, y: 6.8 * s))
            ctx.stroke(nib, with: .foreground, style: StrokeStyle(lineWidth: 1.32, lineCap: .round))
        }
    }
}

/// Three crisp horizontal dots — More Actions.
private struct MoreDotsGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 16.0
            for cx in [3.4, 8.0, 12.6] {
                let rect = CGRect(x: (cx - 1.15) * s, y: (8.0 - 1.15) * s, width: 2.3 * s, height: 2.3 * s)
                ctx.fill(Path(ellipseIn: rect), with: .foreground)
            }
        }
    }
}

/// Refined ribbon bookmark with crisp notch — Pin to Super Clipboard.
private struct BookmarkPinGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 16.0
            var p = Path()
            p.move(to: CGPoint(x: 4.1 * s, y: 2.5 * s))
            p.addLine(to: CGPoint(x: 11.9 * s, y: 2.5 * s))
            p.addQuadCurve(to: CGPoint(x: 12.9 * s, y: 3.6 * s), control: CGPoint(x: 12.9 * s, y: 2.5 * s))
            p.addLine(to: CGPoint(x: 12.9 * s, y: 13.5 * s))
            p.addLine(to: CGPoint(x: 8.0 * s, y: 10.6 * s))
            p.addLine(to: CGPoint(x: 3.1 * s, y: 13.5 * s))
            p.addLine(to: CGPoint(x: 3.1 * s, y: 3.6 * s))
            p.addQuadCurve(to: CGPoint(x: 4.1 * s, y: 2.5 * s), control: CGPoint(x: 3.1 * s, y: 2.5 * s))
            p.closeSubpath()
            ctx.stroke(p, with: .foreground, style: StrokeStyle(lineWidth: 1.38, lineCap: .round, lineJoin: .round))
        }
    }
}

/// Minimal export tray with smooth downward arrow — Export Markdown.
private struct ExportTrayGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 16.0
            var arrow = Path()
            arrow.move(to: CGPoint(x: 8.0 * s, y: 2.3 * s))
            arrow.addLine(to: CGPoint(x: 8.0 * s, y: 9.8 * s))
            ctx.stroke(arrow, with: .foreground, style: StrokeStyle(lineWidth: 1.4, lineCap: .round))

            var head = Path()
            head.move(to: CGPoint(x: 5.2 * s, y: 7.2 * s))
            head.addLine(to: CGPoint(x: 8.0 * s, y: 10.1 * s))
            head.addLine(to: CGPoint(x: 10.8 * s, y: 7.2 * s))
            ctx.stroke(head, with: .foreground, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))

            var tray = Path()
            tray.move(to: CGPoint(x: 2.6 * s, y: 10.4 * s))
            tray.addLine(to: CGPoint(x: 2.6 * s, y: 12.1 * s))
            tray.addQuadCurve(to: CGPoint(x: 4.2 * s, y: 13.5 * s), control: CGPoint(x: 2.6 * s, y: 13.5 * s))
            tray.addLine(to: CGPoint(x: 11.8 * s, y: 13.5 * s))
            tray.addQuadCurve(to: CGPoint(x: 13.4 * s, y: 12.1 * s), control: CGPoint(x: 13.4 * s, y: 13.5 * s))
            tray.addLine(to: CGPoint(x: 13.4 * s, y: 10.4 * s))
            ctx.stroke(tray, with: .foreground, style: StrokeStyle(lineWidth: 1.38, lineCap: .round, lineJoin: .round))
        }
    }
}

/// Clean bilingual globe/swap glyph — Translate.
private struct TranslateSwapGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 16.0
            // Crisp stylized "A" on top-left
            var letterA = Path()
            letterA.move(to: CGPoint(x: 2.4 * s, y: 8.8 * s))
            letterA.addLine(to: CGPoint(x: 4.9 * s, y: 2.8 * s))
            letterA.addLine(to: CGPoint(x: 7.4 * s, y: 8.8 * s))
            ctx.stroke(letterA, with: .foreground, style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round))

            var barA = Path()
            barA.move(to: CGPoint(x: 3.3 * s, y: 6.9 * s))
            barA.addLine(to: CGPoint(x: 6.5 * s, y: 6.9 * s))
            ctx.stroke(barA, with: .foreground, style: StrokeStyle(lineWidth: 1.25, lineCap: .round))

            // Clean directional bridge arc + target glyph on bottom-right
            var bridge = Path()
            bridge.move(to: CGPoint(x: 9.2 * s, y: 4.2 * s))
            bridge.addQuadCurve(to: CGPoint(x: 12.8 * s, y: 6.4 * s), control: CGPoint(x: 12.2 * s, y: 4.2 * s))
            ctx.stroke(bridge, with: .foreground, style: StrokeStyle(lineWidth: 1.3, lineCap: .round))

            var target = Path()
            target.move(to: CGPoint(x: 8.2 * s, y: 9.4 * s))
            target.addLine(to: CGPoint(x: 13.8 * s, y: 9.4 * s))
            target.move(to: CGPoint(x: 11.0 * s, y: 7.8 * s))
            target.addLine(to: CGPoint(x: 11.0 * s, y: 9.4 * s))
            target.move(to: CGPoint(x: 12.7 * s, y: 9.4 * s))
            target.addQuadCurve(to: CGPoint(x: 8.6 * s, y: 13.6 * s), control: CGPoint(x: 11.4 * s, y: 12.4 * s))
            target.move(to: CGPoint(x: 9.4 * s, y: 10.6 * s))
            target.addQuadCurve(to: CGPoint(x: 13.5 * s, y: 13.6 * s), control: CGPoint(x: 11.1 * s, y: 12.6 * s))
            ctx.stroke(target, with: .foreground, style: StrokeStyle(lineWidth: 1.32, lineCap: .round, lineJoin: .round))
        }
    }
}

/// Ultra-clean minimal trash bin — Delete message.
private struct MinimalTrashGlyph: View {
    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 16.0
            var lid = Path()
            lid.move(to: CGPoint(x: 2.8 * s, y: 4.4 * s))
            lid.addLine(to: CGPoint(x: 13.2 * s, y: 4.4 * s))
            lid.move(to: CGPoint(x: 6.0 * s, y: 4.4 * s))
            lid.addLine(to: CGPoint(x: 6.4 * s, y: 2.6 * s))
            lid.addLine(to: CGPoint(x: 9.6 * s, y: 2.6 * s))
            lid.addLine(to: CGPoint(x: 10.0 * s, y: 4.4 * s))
            ctx.stroke(lid, with: .foreground, style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round))

            var bin = Path()
            bin.move(to: CGPoint(x: 4.2 * s, y: 4.4 * s))
            bin.addLine(to: CGPoint(x: 4.9 * s, y: 12.4 * s))
            bin.addQuadCurve(to: CGPoint(x: 6.2 * s, y: 13.6 * s), control: CGPoint(x: 5.0 * s, y: 13.6 * s))
            bin.addLine(to: CGPoint(x: 9.8 * s, y: 13.6 * s))
            bin.addQuadCurve(to: CGPoint(x: 11.1 * s, y: 12.4 * s), control: CGPoint(x: 11.0 * s, y: 13.6 * s))
            bin.addLine(to: CGPoint(x: 11.8 * s, y: 4.4 * s))
            ctx.stroke(bin, with: .foreground, style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round))

            var lines = Path()
            lines.move(to: CGPoint(x: 6.8 * s, y: 7.2 * s))
            lines.addLine(to: CGPoint(x: 6.8 * s, y: 10.8 * s))
            lines.move(to: CGPoint(x: 9.2 * s, y: 7.2 * s))
            lines.addLine(to: CGPoint(x: 9.2 * s, y: 10.8 * s))
            ctx.stroke(lines, with: .foreground, style: StrokeStyle(lineWidth: 1.25, lineCap: .round))
        }
    }
}
