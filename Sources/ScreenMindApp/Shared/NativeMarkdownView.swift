import AIEngine
import AppKit
import ScreenMindCore
import SwiftUI

/// Zero-dependency native SwiftUI Markdown renderer supporting headings, paragraphs,
/// inline formatting/links, lists, blockquotes, tables, horizontal rules, and fenced
/// code blocks with language badges and one-click copy buttons.
struct NativeMarkdownView: View {
    let markdown: String
    let palette: ThemePalette
    var baseFontSize: CGFloat = 13.5
    var language: AppLanguage = .zhHans

    var body: some View {
        let blocks = MarkdownBlockParser.parse(markdown)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                renderBlock(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
        .tint(palette.readAccentColor)
    }

    @ViewBuilder
    private func renderBlock(_ block: MarkdownBlock) -> some View {
        switch block {
        case let .heading(level, text):
            inlineText(text)
                .font(.system(size: headingSize(for: level), weight: .semibold))
                .foregroundStyle(palette.readTextPrimaryColor)
                .padding(.top, level <= 2 ? 6 : 3)

        case let .paragraph(text):
            inlineText(text)
                .font(.system(size: baseFontSize))
                .lineSpacing(4)
                .foregroundStyle(palette.readTextPrimaryColor)

        case let .codeBlock(codeLang, code):
            MarkdownCodeBlockView(
                language: codeLang,
                code: code,
                palette: palette,
                fontSize: max(11.5, baseFontSize - 1.2),
                uiLanguage: language
            )

        case let .blockquote(text):
            HStack(alignment: .top, spacing: 9) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(palette.readAccentColor.opacity(0.65))
                    .frame(width: 3)
                inlineText(text)
                    .font(.system(size: baseFontSize - 0.5))
                    .lineSpacing(3.5)
                    .foregroundStyle(palette.readTextSecondaryColor)
            }
            .padding(.vertical, 3)

        case let .unorderedList(items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 7) {
                        Text("•")
                            .font(.system(size: baseFontSize, weight: .semibold))
                            .foregroundStyle(palette.readTextSecondaryColor)
                        inlineText(item)
                            .font(.system(size: baseFontSize))
                            .lineSpacing(3.5)
                            .foregroundStyle(palette.readTextPrimaryColor)
                    }
                }
            }

        case let .orderedList(items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    HStack(alignment: .top, spacing: 7) {
                        Text("\(idx + 1).")
                            .font(.system(size: baseFontSize - 0.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(palette.readTextSecondaryColor)
                            .frame(minWidth: 20, alignment: .trailing)
                        inlineText(item)
                            .font(.system(size: baseFontSize))
                            .lineSpacing(3.5)
                            .foregroundStyle(palette.readTextPrimaryColor)
                    }
                }
            }

        case let .table(headers, rows):
            MarkdownTableView(headers: headers, rows: rows, palette: palette, fontSize: max(11.5, baseFontSize - 1), uiLanguage: language)

        case .horizontalRule:
            Rectangle()
                .fill(palette.readSubtleBorderColor)
                .frame(height: 1)
                .padding(.vertical, 4)
        }
    }

    private func headingSize(for level: Int) -> CGFloat {
        switch level {
        case 1: baseFontSize + 5.5
        case 2: baseFontSize + 3.5
        case 3: baseFontSize + 1.8
        default: baseFontSize + 0.5
        }
    }

    private func inlineText(_ raw: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            return Text(attributed)
        }
        return Text(raw)
    }
}

private struct MarkdownCodeBlockView: View {
    let language: String
    let code: String
    let palette: ThemePalette
    let fontSize: CGFloat
    var uiLanguage: AppLanguage = .zhHans
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "code" : language)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.readTextSecondaryColor)
                Spacer()
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copied = false
                    }
                } label: {
                    HStack(spacing: 4) {
                        if copied {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10.5, weight: .medium))
                        } else {
                            CopySquaresIcon()
                                .stroke(
                                    palette.readTextSecondaryColor,
                                    style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round)
                                )
                                .frame(width: 11.5, height: 11.5)
                        }
                        Text(
                            copied
                                ? L10n.text("已复制", "Copied", language: uiLanguage)
                                : L10n.text("复制代码", "Copy", language: uiLanguage)
                        )
                            .font(.system(size: 10.5, weight: .medium))
                    }
                    .foregroundStyle(copied ? palette.readStatusSuccessColor : palette.readTextSecondaryColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(palette.surfaceReadColor)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .stroke(palette.readSubtleBorderColor, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(palette.isReadSurfaceDark ? Color.white.opacity(0.05) : Color.black.opacity(0.03))

            Rectangle()
                .fill(palette.readSubtleBorderColor)
                .frame(height: 1)

            ScrollView(.horizontal, showsIndicators: true) {
                Text(code)
                    .font(.system(size: fontSize, design: .monospaced))
                    .foregroundStyle(palette.readTextPrimaryColor)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .themedReadingSlimScrollbar(palette: palette)
            }
        }
        .background(palette.codeBlockColor)
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(palette.readSubtleBorderColor, lineWidth: 1)
        )
    }
}

private struct MarkdownTableView: View {
    let headers: [String]
    let rows: [[String]]
    let palette: ThemePalette
    let fontSize: CGFloat
    var uiLanguage: AppLanguage = .zhHans
    @State private var copiedMode: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(L10n.text("表格（\(rows.count) 行）", "Table (\(rows.count) rows)", language: uiLanguage))
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.readTextSecondaryColor)
                Spacer()
                tableCopyButton(
                    mode: "tsv",
                    title: L10n.text("复制表格", "Copy TSV", language: uiLanguage),
                    tooltip: L10n.text("复制为制表符格式（可直接粘贴到 Excel / 飞书）", "Copy as TSV for Excel / Sheets", language: uiLanguage)
                ) {
                    let tsv = MarkdownTableExporter.toTSV(headers: headers, rows: rows)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(tsv, forType: .string)
                }
                tableCopyButton(
                    mode: "md",
                    title: "Markdown",
                    tooltip: L10n.text("复制为 Markdown 表格", "Copy as Markdown table", language: uiLanguage)
                ) {
                    let md = MarkdownTableExporter.toMarkdown(headers: headers, rows: rows)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(md, forType: .string)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(palette.isReadSurfaceDark ? Color.white.opacity(0.05) : Color.black.opacity(0.03))

            Rectangle().fill(palette.readSubtleBorderColor).frame(height: 1)

            ScrollView(.horizontal, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        ForEach(Array(headers.enumerated()), id: \.offset) { idx, header in
                            Text(header)
                                .font(.system(size: fontSize, weight: .semibold))
                                .foregroundStyle(palette.readTextPrimaryColor)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(minWidth: 96, alignment: .leading)
                            if idx < headers.count - 1 {
                                Rectangle().fill(palette.readSubtleBorderColor).frame(width: 1)
                            }
                        }
                    }
                    .background(palette.codeBlockColor)

                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        Rectangle().fill(palette.readSubtleBorderColor).frame(height: 1)
                        HStack(spacing: 0) {
                            ForEach(0..<headers.count, id: \.self) { col in
                                let value = col < row.count ? row[col] : ""
                                Text(value)
                                    .font(.system(size: fontSize))
                                    .foregroundStyle(palette.readTextPrimaryColor)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5.5)
                                    .frame(minWidth: 96, alignment: .leading)
                                if col < headers.count - 1 {
                                    Rectangle().fill(palette.readSubtleBorderColor).frame(width: 1)
                                }
                            }
                        }
                    }
                }
                .themedReadingSlimScrollbar(palette: palette)
            }
        }
        .background(palette.surfaceReadColor)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(palette.readSubtleBorderColor, lineWidth: 1)
        )
    }

    private func tableCopyButton(
        mode: String,
        title: String,
        tooltip: String,
        copyAction: @escaping () -> Void
    ) -> some View {
        let isCopied = copiedMode == mode
        return Button {
            copyAction()
            copiedMode = mode
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if copiedMode == mode { copiedMode = nil }
            }
        } label: {
            HStack(spacing: 3.5) {
                if isCopied {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .medium))
                } else {
                    CopySquaresIcon()
                        .stroke(
                            palette.readTextSecondaryColor,
                            style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round)
                        )
                        .frame(width: 11, height: 11)
                }
                Text(isCopied ? L10n.text("已复制", "Copied", language: uiLanguage) : title)
                    .font(.system(size: 10.2, weight: .medium))
            }
            .foregroundStyle(isCopied ? palette.readStatusSuccessColor : palette.readTextSecondaryColor)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .background(palette.surfaceReadColor)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(palette.readSubtleBorderColor, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .darkTooltip(tooltip, edge: .top)
    }
}

enum MarkdownBlock: Equatable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case codeBlock(language: String, code: String)
    case blockquote(String)
    case unorderedList([String])
    case orderedList([String])
    case table(headers: [String], rows: [[String]])
    case horizontalRule
}

enum MarkdownBlockParser {
    static func parse(_ source: String) -> [MarkdownBlock] {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var blocks: [MarkdownBlock] = []
        var i = 0

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                i += 1
                continue
            }

            // Fenced code block
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let marker = trimmed.hasPrefix("```") ? "```" : "~~~"
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                i += 1
                var codeLines: [String] = []
                while i < lines.count {
                    if lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(marker) {
                        i += 1
                        break
                    }
                    codeLines.append(lines[i])
                    i += 1
                }
                blocks.append(.codeBlock(language: lang, code: codeLines.joined(separator: "\n")))
                continue
            }

            // Horizontal rule
            if isHorizontalRule(trimmed) {
                blocks.append(.horizontalRule)
                i += 1
                continue
            }

            // Heading
            if let (level, text) = parseHeading(trimmed) {
                blocks.append(.heading(level: level, text: text))
                i += 1
                continue
            }

            // Markdown table (header line + |---| separator line)
            if trimmed.contains("|"),
               i + 1 < lines.count,
               isTableSeparator(lines[i + 1]) {
                let headers = splitTableRow(trimmed)
                i += 2
                var rows: [[String]] = []
                while i < lines.count {
                    let rowTrimmed = lines[i].trimmingCharacters(in: .whitespaces)
                    if rowTrimmed.isEmpty || !rowTrimmed.contains("|") { break }
                    rows.append(splitTableRow(rowTrimmed))
                    i += 1
                }
                if !headers.isEmpty {
                    blocks.append(.table(headers: headers, rows: rows))
                    continue
                }
            }

            // Blockquote
            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while i < lines.count {
                    let qt = lines[i].trimmingCharacters(in: .whitespaces)
                    guard qt.hasPrefix(">") else { break }
                    let stripped = String(qt.dropFirst()).trimmingCharacters(in: .whitespaces)
                    quoteLines.append(stripped)
                    i += 1
                }
                blocks.append(.blockquote(quoteLines.joined(separator: "\n")))
                continue
            }

            // Unordered list
            if let firstItem = stripUnorderedBullet(trimmed) {
                var items = [firstItem]
                i += 1
                while i < lines.count, let next = stripUnorderedBullet(lines[i].trimmingCharacters(in: .whitespaces)) {
                    items.append(next)
                    i += 1
                }
                blocks.append(.unorderedList(items))
                continue
            }

            // Ordered list
            if let firstItem = stripOrderedPrefix(trimmed) {
                var items = [firstItem]
                i += 1
                while i < lines.count, let next = stripOrderedPrefix(lines[i].trimmingCharacters(in: .whitespaces)) {
                    items.append(next)
                    i += 1
                }
                blocks.append(.orderedList(items))
                continue
            }

            // Regular paragraph
            var paraLines = [line]
            i += 1
            while i < lines.count {
                let nextLine = lines[i]
                let nt = nextLine.trimmingCharacters(in: .whitespaces)
                if nt.isEmpty || nt.hasPrefix("```") || nt.hasPrefix("~~~") || nt.hasPrefix(">")
                    || parseHeading(nt) != nil || isHorizontalRule(nt)
                    || stripUnorderedBullet(nt) != nil || stripOrderedPrefix(nt) != nil {
                    break
                }
                if nt.contains("|"), i + 1 < lines.count, isTableSeparator(lines[i + 1]) {
                    break
                }
                paraLines.append(nextLine)
                i += 1
            }
            blocks.append(.paragraph(paraLines.joined(separator: "\n")))
        }

        return blocks
    }

    private static func isHorizontalRule(_ trimmed: String) -> Bool {
        let compact = trimmed.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3 else { return false }
        return compact.allSatisfy { $0 == "-" } || compact.allSatisfy { $0 == "*" } || compact.allSatisfy { $0 == "_" }
    }

    private static func parseHeading(_ trimmed: String) -> (Int, String)? {
        var level = 0
        for ch in trimmed {
            if ch == "#" { level += 1 } else { break }
        }
        guard level >= 1, level <= 6 else { return nil }
        let rest = trimmed.dropFirst(level)
        guard rest.first == " " else { return nil }
        return (level, String(rest).trimmingCharacters(in: .whitespaces))
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|"), trimmed.contains("-") else { return false }
        return trimmed.allSatisfy { $0 == "|" || $0 == "-" || $0 == ":" || $0 == " " }
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") { s.removeLast() }
        return s.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func stripUnorderedBullet(_ trimmed: String) -> String? {
        for prefix in ["- ", "* ", "+ ", "• "] {
            if trimmed.hasPrefix(prefix) {
                return String(trimmed.dropFirst(prefix.count))
            }
        }
        return nil
    }

    private static func stripOrderedPrefix(_ trimmed: String) -> String? {
        var idx = trimmed.startIndex
        var digits = 0
        while idx < trimmed.endIndex, trimmed[idx].isNumber {
            digits += 1
            idx = trimmed.index(after: idx)
        }
        guard digits > 0, idx < trimmed.endIndex, (trimmed[idx] == "." || trimmed[idx] == ")") else { return nil }
        let afterDot = trimmed.index(after: idx)
        guard afterDot < trimmed.endIndex, trimmed[afterDot] == " " else { return nil }
        return String(trimmed[trimmed.index(after: afterDot)...])
    }
}
