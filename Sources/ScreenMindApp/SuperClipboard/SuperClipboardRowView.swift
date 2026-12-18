import AppKit
import ClipboardEngine
import ScreenMindCore
import ScreenMindStorage
import SwiftUI

/// Single compact history row for the Super Clipboard left list (`FR-02.5` & `FR-02.6`).
/// Checkbox and Pin controls sit outside the row-body click/double-click target so button presses
/// never accidentally trigger copy or overwrite the system pasteboard.
struct SuperClipboardRowView: View {
    let record: ClipboardRecord
    let isSelected: Bool
    let isChecked: Bool
    let hasAnyMultiSelection: Bool
    let isCopiedFlash: Bool
    let shortcutLabel: String?
    let searchQuery: String
    let didMatchOCR: Bool
    let sourceAppIcon: NSImage?
    let thumbnail: NSImage?
    let palette: ThemePalette
    var language: AppLanguage = .zhHans

    let onSingleClick: (Bool) -> Void
    let onDoubleClick: () -> Void
    let onCopy: () -> Void
    let onToggleCheck: () -> Void
    let onTogglePin: () -> Void
    let onCopyPlainText: () -> Void
    let onPaste: () -> Void
    let onPinImage: () -> Void
    let onOCRorTranslate: () -> Void
    let onSendToAI: () -> Void
    let defaultExportMode: ExportSaveMode
    let onExport: (ClipboardExportFormat, ExportSaveMode) -> Void
    let onDelete: () -> Void

    @State private var isHovered = false
    @State private var lastTapUptime: TimeInterval = 0

    private var isImage: Bool { record.isImageRecord }

    var body: some View {
        HStack(spacing: 8) {
            if isHovered || isChecked || hasAnyMultiSelection {
                Button(action: onToggleCheck) {
                    Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                        .font(.system(size: 12.5))
                        .foregroundStyle(
                            isChecked ? palette.accentInkColor : palette.textSecondaryColor
                        )
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.plain)
                .darkTooltip(
                    isChecked
                        ? L10n.text("取消勾选", "Deselect item", language: language)
                        : L10n.text("勾选用于批量清理或多选送入 AI", "Select for batch delete or Send to AI", language: language),
                    edge: .top
                )
            }

            // Main interactive body: cleanly owns single-click and double-click without colliding with Checkbox / Pin buttons
            HStack(spacing: 8) {
                sourceAppIconView

                if isImage {
                    inlineThumbnailView
                }

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 5) {
                        contentTitleView
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if isImage {
                            if didMatchOCR {
                                ocrBadge(text: L10n.text("OCR 命中", "OCR Match", language: language), highlighted: true)
                            } else if !(record.ocrText?.isEmpty ?? true) {
                                ocrBadge(text: "OCR", highlighted: false)
                            }
                        }
                    }

                    HStack(spacing: 5) {
                        Text(record.sourceAppName.isEmpty ? L10n.text("系统", "System", language: language) : record.sourceAppName)
                            .font(.system(size: 10.4, weight: .medium))
                            .foregroundStyle(palette.textSecondaryColor)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if !record.metaSummary.isEmpty {
                            Text("· \(record.metaSummary)")
                                .font(.system(size: 10.2, design: .monospaced))
                                .foregroundStyle(palette.textSecondaryColor.opacity(0.85))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        Text("· \(SuperClipboardViewModel.formatRelativeTime(record.firstCopiedAt, language: language))")
                            .font(.system(size: 10.2))
                            .foregroundStyle(palette.textSecondaryColor.opacity(0.75))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        if record.copyCount > 1 {
                            Text("×\(record.copyCount)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(palette.accentInkColor)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }

                Spacer(minLength: 4)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                // Single tap fires immediately (0ms latency instead of SwiftUI's 350–500ms
                // dual-gesture disambiguation wait). A rapid second tap within the system
                // double-click interval promotes cleanly to double-click detail expand.
                let now = ProcessInfo.processInfo.systemUptime
                let clickCount = NSApp.currentEvent?.clickCount ?? 1
                let isDouble = clickCount >= 2 || (now - lastTapUptime) <= NSEvent.doubleClickInterval
                if isDouble {
                    lastTapUptime = 0
                    onDoubleClick()
                } else {
                    lastTapUptime = now
                    let cmdHeld = NSEvent.modifierFlags.contains(.command)
                    onSingleClick(cmdHeld)
                }
            }

            if isCopiedFlash {
                HStack(spacing: 3) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9.5, weight: .bold))
                    Text(L10n.text("已复制", "Copied", language: language))
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(Color(hex: palette.statusSuccessHex))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Color(hex: palette.statusSuccessHex).opacity(0.12))
                .clipShape(Capsule())
            } else {
                HStack(spacing: 4) {
                    if isHovered || record.isPinned {
                        Button(action: onTogglePin) {
                            Image(systemName: record.isPinned ? "pin.fill" : "pin")
                                .font(.system(size: 10.5))
                                .foregroundStyle(
                                    record.isPinned
                                        ? palette.accentInkColor
                                        : palette.textSecondaryColor.opacity(0.75)
                                )
                                .frame(width: 20, height: 20)
                        }
                        .buttonStyle(.plain)
                        .darkTooltip(
                            record.isPinned
                                ? L10n.text("取消置顶收藏", "Unpin item", language: language)
                                : L10n.text("置顶收藏（免受自动清理）", "Pin item (exempt from auto-cleanup)", language: language),
                            edge: .top
                        )
                    }

                    if let shortcutLabel {
                        Text(shortcutLabel)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(palette.textSecondaryColor.opacity(0.85))
                            .lineLimit(1)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(palette.controlFillColor)
                            .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                            .fixedSize(horizontal: true, vertical: false)
                    }
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(rowBackgroundColor)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(
                    isSelected
                        ? palette.accentPrimaryColor.opacity(0.60)
                        : (isHovered ? palette.cardBorderColor : palette.subtleBorderColor),
                    lineWidth: isSelected ? 1.2 : 0.85
                )
        )
        .onHover { hovering in
            isHovered = hovering
        }
        .contextMenu {
            Button(L10n.text("复制到剪贴板", "Copy to Clipboard", language: language)) { onCopy() }
            Button(L10n.text("复制纯文本", "Copy as Plain Text", language: language)) { onCopyPlainText() }
            Button(L10n.text("直接粘贴至前一个应用 (↵)", "Paste into Previous App (↵)", language: language)) { onPaste() }
            Divider()
            Button(L10n.text("下载到本地", "Download to Disk", language: language)) {
                if isImage {
                    onExport(.imagePNG, defaultExportMode)
                } else if record.contentKind == .file {
                    onExport(.fileCopy, defaultExportMode)
                } else {
                    onExport(.textPlainText, defaultExportMode)
                }
            }
            Menu(L10n.text("另存为…", "Save As…", language: language)) {
                if isImage {
                    Button(L10n.text("原始图片 (.png)…", "Image (.png)…", language: language)) {
                        onExport(.imagePNG, .askEveryTime)
                    }
                    Button(L10n.text("压缩图片 (.jpg)…", "JPEG (.jpg)…", language: language)) {
                        onExport(.imageJPEG, .askEveryTime)
                    }
                    if let ocr = record.ocrText, !ocr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Divider()
                        Button(L10n.text("图内 OCR (.md)…", "OCR (.md)…", language: language)) {
                            onExport(.ocrMarkdown, .askEveryTime)
                        }
                        Button(L10n.text("图内 OCR (.txt)…", "OCR (.txt)…", language: language)) {
                            onExport(.ocrPlainText, .askEveryTime)
                        }
                    }
                } else if record.contentKind == .file {
                    Button(L10n.text("保存文件…", "Save File…", language: language)) {
                        onExport(.fileCopy, .askEveryTime)
                    }
                    Button(L10n.text("路径文本 (.txt)…", "Path List (.txt)…", language: language)) {
                        onExport(.textPlainText, .askEveryTime)
                    }
                } else {
                    Button("Markdown (.md)…") {
                        onExport(.textMarkdown, .askEveryTime)
                    }
                    Button(L10n.text("纯文本 (.txt)…", "Plain Text (.txt)…", language: language)) {
                        onExport(.textPlainText, .askEveryTime)
                    }
                }
            }
            Divider()
            Button(
                record.isPinned
                    ? L10n.text("取消置顶收藏", "Unpin Item", language: language)
                    : L10n.text("置顶收藏", "Pin Item", language: language)
            ) { onTogglePin() }
            if isImage {
                Button(L10n.text("贴图置顶到桌面 (Pin)", "Pin Image to Desktop", language: language)) { onPinImage() }
            }
            Button(L10n.text("送入双栏 OCR / 翻译", "Send to OCR / Translate", language: language)) { onOCRorTranslate() }
            Button(L10n.text("送入双栏 AI 问答", "Send to AI Chat", language: language)) { onSendToAI() }
            Divider()
            Button(L10n.text("删除此条记录", "Delete Entry", language: language), role: .destructive) { onDelete() }
        }
    }

    private var rowBackgroundColor: Color {
        if isSelected {
            return palette.accentSoftColor
        }
        if palette.isGlass {
            return isHovered ? palette.cardHoverColor : palette.cardSurfaceColor
        }
        return isHovered ? Color(hex: palette.bgWindowHex) : Color(hex: palette.bgWindowHex).opacity(0.72)
    }

    private var sourceAppIconView: some View {
        Group {
            if let sourceAppIcon {
                Image(nsImage: sourceAppIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 20, height: 20)
                    .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
            } else {
                Image(systemName: record.contentKind.symbolName)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.textSecondaryColor)
                    .frame(width: 20, height: 20)
                    .background(palette.controlFillColor)
                    .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
            }
        }
    }

    private var inlineThumbnailView: some View {
        Group {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 44, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(palette.cardBorderColor, lineWidth: 0.7)
                    )
            } else {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(palette.controlFillColor)
                    .frame(width: 44, height: 28)
                    .overlay(
                        Image(systemName: "photo")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.textSecondaryColor.opacity(0.6))
                    )
            }
        }
    }

    private var contentTitleView: some View {
        let rawLine: String = {
            if isImage {
                if let ocr = record.ocrText?.trimmingCharacters(in: .whitespacesAndNewlines), !ocr.isEmpty {
                    return ocr.replacingOccurrences(of: "\n", with: " ")
                }
                return L10n.text("图片截图 · \(record.metaSummary)", "Screenshot · \(record.metaSummary)", language: language)
            }
            let raw = (record.textContent ?? record.ocrText ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ")
            return raw.isEmpty ? L10n.text("（空内容）", "(Empty)", language: language) : raw
        }()

        let font: Font = record.contentKind == .code
            ? .system(size: 11.8, weight: .medium, design: .monospaced)
            : .system(size: 12.2, weight: .medium)

        return Text(SuperClipboardViewModel.highlightedAttributedString(rawLine, query: searchQuery, palette: palette))
            .font(font)
            .foregroundStyle(Color(hex: palette.textPrimaryHex))
    }

    private func ocrBadge(text: String, highlighted: Bool) -> some View {
        Text(text)
            .font(.system(size: 9.2, weight: .semibold))
            .foregroundStyle(highlighted ? palette.accentForegroundColor : palette.accentInkColor)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(highlighted ? palette.accentPrimaryColor : palette.accentSoftColor)
            .clipShape(Capsule())
    }
}
