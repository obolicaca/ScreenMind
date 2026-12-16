import Foundation
import ScreenMindCore

/// Built-in web search engines available from the OCR left-pane selection search menu.
public enum BuiltInSearchEngine: String, CaseIterable, Codable, Identifiable, Sendable {
    case google
    case bing
    case baidu
    case github
    case stackOverflow
    case zhihu
    case wikipedia

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .google: "Google"
        case .bing: "Bing"
        case .baidu: "百度"
        case .github: "GitHub"
        case .stackOverflow: "Stack Overflow"
        case .zhihu: "知乎"
        case .wikipedia: "Wikipedia"
        }
    }

    public var urlTemplate: String {
        switch self {
        case .google:
            "https://www.google.com/search?q={query}"
        case .bing:
            "https://www.bing.com/search?q={query}"
        case .baidu:
            "https://www.baidu.com/s?wd={query}"
        case .github:
            "https://github.com/search?q={query}"
        case .stackOverflow:
            "https://stackoverflow.com/search?q={query}"
        case .zhihu:
            "https://www.zhihu.com/search?type=content&q={query}"
        case .wikipedia:
            "https://zh.wikipedia.org/w/index.php?search={query}"
        }
    }
}

/// Pure-function text processing pipeline for OCR results:
/// paragraph line-break merging, whitespace cleanup, keyword extraction, and search URL construction.
public enum OCRTextProcessor: Sendable {

    // MARK: - Paragraph Line-Break Merging

    /// Joins broken wrapped lines within prose paragraphs while preserving structural Markdown elements:
    /// blank lines, headings (`# `), bullet/numbered lists (`- `, `* `, `1. `), blockquotes (`> `),
    /// Markdown tables (`|`), horizontal rules, and fenced code blocks (`` ``` `` / `~~~`).
    public static func mergeParagraphLineBreaks(_ text: String) -> String {
        guard !text.isEmpty else { return "" }

        let normalized = normalizeLineEndings(text)
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        var output: [String] = []
        var activeParagraph: String?
        var activeCodeFence: String?

        func flushParagraph() {
            if let paragraph = activeParagraph {
                output.append(paragraph)
                activeParagraph = nil
            }
        }

        for line in lines {
            if let fence = activeCodeFence {
                output.append(line)
                if isClosingFence(line, matching: fence) {
                    activeCodeFence = nil
                }
                continue
            }

            if let openingFence = openingFenceMarker(line) {
                flushParagraph()
                activeCodeFence = openingFence
                output.append(line)
                continue
            }

            if isBlankLine(line) {
                flushParagraph()
                output.append("")
                continue
            }

            if isStructuralLine(line) {
                flushParagraph()
                output.append(line)
                continue
            }

            if let existing = activeParagraph {
                activeParagraph = joinParagraphSegments(existing, line)
            } else {
                activeParagraph = line
            }
        }

        flushParagraph()
        return output.joined(separator: "\n")
    }

    // MARK: - Excess Whitespace Cleanup

    /// Collapses redundant inline spaces/tabs and strips trailing horizontal whitespace while
    /// preserving leading indentation inside fenced code blocks, nested list indentation, and paragraph blank lines.
    public static func cleanExtraWhitespace(_ text: String) -> String {
        guard !text.isEmpty else { return "" }

        let normalized = normalizeLineEndings(text)
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        var output: [String] = []
        var activeCodeFence: String?
        var previousWasBlank = false

        for line in lines {
            if let fence = activeCodeFence {
                let cleanedCodeLine = stripTrailingHorizontalWhitespace(line)
                output.append(cleanedCodeLine)
                previousWasBlank = false
                if isClosingFence(cleanedCodeLine, matching: fence) {
                    activeCodeFence = nil
                }
                continue
            }

            if let openingFence = openingFenceMarker(line) {
                activeCodeFence = openingFence
                output.append(stripTrailingHorizontalWhitespace(line))
                previousWasBlank = false
                continue
            }

            if isBlankLine(line) {
                if !output.isEmpty && !previousWasBlank {
                    output.append("")
                    previousWasBlank = true
                }
                continue
            }

            previousWasBlank = false
            let trimmedLeading = trimmedLeadingHorizontalWhitespace(line)
            if isBulletListItem(trimmedLeading) || isNumberedListItem(trimmedLeading) {
                let indent = String(line[..<trimmedLeading.startIndex])
                let cleanedBody = collapseInlineHorizontalWhitespace(String(trimmedLeading))
                output.append(indent + cleanedBody)
            } else {
                output.append(collapseInlineHorizontalWhitespace(line))
            }
        }

        while output.last == "" {
            output.removeLast()
        }

        return output.joined(separator: "\n")
    }

    // MARK: - Search Keyword Extraction & URL Builder

    /// Extracts a concise single-line search keyword:
    /// prefers trimmed `selectedText` when non-empty; otherwise falls back to the first meaningful line in `fullText`,
    /// capped cleanly to `maxLength` characters (default 120).
    public static func extractSearchKeyword(
        selectedText: String?,
        fullText: String,
        maxLength: Int = 120
    ) -> String {
        let cap = max(1, maxLength)

        if let selected = selectedText {
            let normalized = normalizeSingleLineQuery(selected)
            if !normalized.isEmpty {
                return capQueryLength(normalized, maxLength: cap)
            }
        }

        let lines = normalizeLineEndings(fullText)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)

        for line in lines {
            if isBlankLine(line) { continue }
            if openingFenceMarker(line) != nil { continue }

            let trimmed = trimmedHorizontalWhitespace(line)
            if isHorizontalRule(Substring(trimmed)) { continue }

            let stripped = stripLeadingMarkdownPrefix(trimmed)
            let normalized = normalizeSingleLineQuery(stripped)
            if !normalized.isEmpty {
                return capQueryLength(normalized, maxLength: cap)
            }
        }

        return ""
    }

    /// Builds a search URL from a `{query}` template using strict RFC 3986 query-value percent-encoding.
    public static func buildSearchURL(query: String, template: String) -> URL? {
        let trimmedQuery = normalizeSingleLineQuery(query)
        let trimmedTemplate = template.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty,
              !trimmedTemplate.isEmpty,
              trimmedTemplate.contains("{query}"),
              let encodedQuery = percentEncodeQueryValue(trimmedQuery) else {
            return nil
        }

        let urlString = trimmedTemplate.replacingOccurrences(of: "{query}", with: encodedQuery)
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return url
    }

    /// Builds a search URL for one of the built-in search engines.
    public static func buildSearchURL(query: String, engine: BuiltInSearchEngine) -> URL? {
        buildSearchURL(query: query, template: engine.urlTemplate)
    }

    /// Builds a search URL for a user-defined custom search engine template.
    public static func buildSearchURL(query: String, customEngine: CustomSearchEngineTemplate) -> URL? {
        buildSearchURL(query: query, template: customEngine.urlTemplate)
    }

    // MARK: - Internal Helpers

    private static let rfc3986UnreservedCharacterSet = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    private static func percentEncodeQueryValue(_ value: String) -> String? {
        value.addingPercentEncoding(withAllowedCharacters: rfc3986UnreservedCharacterSet)
    }

    private static func normalizeSingleLineQuery(_ raw: String) -> String {
        var result = ""
        result.reserveCapacity(raw.count)
        var inWhitespace = false

        for scalar in raw.unicodeScalars {
            if CharacterSet.whitespacesAndNewlines.contains(scalar) {
                if !result.isEmpty && !inWhitespace {
                    result.append(" ")
                }
                inWhitespace = true
            } else {
                result.unicodeScalars.append(scalar)
                inWhitespace = false
            }
        }

        if result.last == " " {
            result.removeLast()
        }
        return result
    }

    private static func capQueryLength(_ query: String, maxLength: Int) -> String {
        guard query.count > maxLength else { return query }
        return String(query.prefix(maxLength)).trimmingCharacters(in: .whitespaces)
    }

    private static func stripLeadingMarkdownPrefix(_ line: String) -> String {
        var current = Substring(line)

        // Strip leading blockquote markers (`> `)
        while current.first == ">" {
            current = current.dropFirst()
            while current.first == " " || current.first == "\t" {
                current = current.dropFirst()
            }
        }

        // Strip Markdown heading prefix (`# ` .. `###### `)
        if isMarkdownHeading(current) {
            let hashes = current.prefix(while: { $0 == "#" })
            current = current.dropFirst(hashes.count)
            while current.first == " " || current.first == "\t" {
                current = current.dropFirst()
            }
        }

        // Strip bullet list prefix (`- `, `* `, `+ `, `• `, `· `)
        if isBulletListItem(current) {
            current = current.dropFirst()
            while current.first == " " || current.first == "\t" {
                current = current.dropFirst()
            }
        } else if isNumberedListItem(current) {
            let digits = current.prefix(while: { $0.isASCII && $0.isNumber })
            current = current.dropFirst(digits.count + 1)
            while current.first == " " || current.first == "\t" {
                current = current.dropFirst()
            }
        }

        return String(current)
    }

    private static func stripTrailingHorizontalWhitespace(_ line: String) -> String {
        var end = line.endIndex
        while end > line.startIndex {
            let prev = line.index(before: end)
            if line[prev] == " " || line[prev] == "\t" || line[prev] == "\u{00A0}" {
                end = prev
            } else {
                break
            }
        }
        return String(line[..<end])
    }

    private static func collapseInlineHorizontalWhitespace(_ line: String) -> String {
        var result = ""
        result.reserveCapacity(line.count)
        var inWhitespace = false

        for scalar in line.unicodeScalars {
            if scalar == " " || scalar == "\t" || scalar == "\u{00A0}" {
                if !result.isEmpty && !inWhitespace {
                    result.append(" ")
                }
                inWhitespace = true
            } else {
                result.unicodeScalars.append(scalar)
                inWhitespace = false
            }
        }

        if result.last == " " {
            result.removeLast()
        }
        return result
    }

    private static func normalizeLineEndings(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    private static func isBlankLine(_ line: String) -> Bool {
        line.unicodeScalars.allSatisfy { $0 == " " || $0 == "\t" || $0 == "\u{00A0}" || $0 == "\u{3000}" }
    }

    private static func trimmedLeadingHorizontalWhitespace(_ line: String) -> Substring {
        var idx = line.startIndex
        while idx < line.endIndex, line[idx] == " " || line[idx] == "\t" {
            idx = line.index(after: idx)
        }
        return line[idx...]
    }

    private static func trimmedHorizontalWhitespace(_ line: String) -> String {
        let startTrimmed = trimmedLeadingHorizontalWhitespace(line)
        var end = startTrimmed.endIndex
        while end > startTrimmed.startIndex {
            let prev = startTrimmed.index(before: end)
            if startTrimmed[prev] == " " || startTrimmed[prev] == "\t" {
                end = prev
            } else {
                break
            }
        }
        return String(startTrimmed[..<end])
    }

    private static func openingFenceMarker(_ line: String) -> String? {
        let trimmed = trimmedLeadingHorizontalWhitespace(line)
        if trimmed.hasPrefix("```") {
            let count = trimmed.prefix(while: { $0 == "`" }).count
            return String(repeating: "`", count: count)
        }
        if trimmed.hasPrefix("~~~") {
            let count = trimmed.prefix(while: { $0 == "~" }).count
            return String(repeating: "~", count: count)
        }
        return nil
    }

    private static func isClosingFence(_ line: String, matching marker: String) -> Bool {
        let trimmed = trimmedHorizontalWhitespace(line)
        guard let fenceChar = marker.first else { return false }
        let count = trimmed.prefix(while: { $0 == fenceChar }).count
        return count >= marker.count && trimmed.dropFirst(count).isEmpty
    }

    private static func isStructuralLine(_ line: String) -> Bool {
        let trimmed = trimmedLeadingHorizontalWhitespace(line)
        guard !trimmed.isEmpty else { return false }

        if isMarkdownHeading(trimmed) { return true }
        if isBlockquote(trimmed) { return true }
        if isBulletListItem(trimmed) { return true }
        if isNumberedListItem(trimmed) { return true }
        if isHorizontalRule(trimmed) { return true }
        if isTableRow(trimmed) { return true }
        return false
    }

    private static func isMarkdownHeading(_ trimmed: Substring) -> Bool {
        let hashes = trimmed.prefix(while: { $0 == "#" })
        guard (1...6).contains(hashes.count) else { return false }
        let rest = trimmed.dropFirst(hashes.count)
        return rest.first == " " || rest.first == "\t"
    }

    private static func isBlockquote(_ trimmed: Substring) -> Bool {
        guard trimmed.first == ">" else { return false }
        let rest = trimmed.dropFirst()
        return rest.isEmpty || rest.first == " " || rest.first == "\t" || rest.first == ">"
    }

    private static func isBulletListItem(_ trimmed: Substring) -> Bool {
        guard let first = trimmed.first else { return false }
        guard first == "-" || first == "*" || first == "+" || first == "•" || first == "·" else {
            return false
        }
        let rest = trimmed.dropFirst()
        return rest.first == " " || rest.first == "\t"
    }

    private static func isNumberedListItem(_ trimmed: Substring) -> Bool {
        let digits = trimmed.prefix(while: { $0.isASCII && $0.isNumber })
        guard !digits.isEmpty else { return false }
        let afterDigits = trimmed.dropFirst(digits.count)
        guard let delimiter = afterDigits.first, delimiter == "." || delimiter == ")" else {
            return false
        }
        let afterDelimiter = afterDigits.dropFirst()
        return afterDelimiter.first == " " || afterDelimiter.first == "\t"
    }

    private static func isHorizontalRule(_ trimmed: Substring) -> Bool {
        let compact = trimmed.filter { $0 != " " && $0 != "\t" }
        guard compact.count >= 3, let marker = compact.first else { return false }
        guard marker == "-" || marker == "*" || marker == "_" else { return false }
        return compact.allSatisfy { $0 == marker }
    }

    private static func isTableRow(_ trimmed: Substring) -> Bool {
        trimmed.first == "|" && trimmed.dropFirst().contains("|")
    }

    private static func joinParagraphSegments(_ lhs: String, _ rhs: String) -> String {
        var lhsEnd = lhs.endIndex
        while lhsEnd > lhs.startIndex {
            let prev = lhs.index(before: lhsEnd)
            if lhs[prev] == " " || lhs[prev] == "\t" {
                lhsEnd = prev
            } else {
                break
            }
        }
        let leftPart = String(lhs[..<lhsEnd])
        let rightPart = String(trimmedLeadingHorizontalWhitespace(rhs))

        guard let lhsLast = leftPart.unicodeScalars.last,
              let rhsFirst = rightPart.unicodeScalars.first else {
            return leftPart + rightPart
        }

        if shouldJoinWithoutSpace(lhsLast: lhsLast, rhsFirst: rhsFirst) {
            return leftPart + rightPart
        }
        return leftPart + " " + rightPart
    }

    private static func shouldJoinWithoutSpace(lhsLast: Unicode.Scalar, rhsFirst: Unicode.Scalar) -> Bool {
        if isCJKNoSpacePunctuation(lhsLast) || isCJKNoSpacePunctuation(rhsFirst) {
            return true
        }
        return isCJKIdeographOrKana(lhsLast) && isCJKIdeographOrKana(rhsFirst)
    }

    private static func isCJKIdeographOrKana(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        return (0x4E00...0x9FFF).contains(v) ||
            (0x3400...0x4DBF).contains(v) ||
            (0xF900...0xFAFF).contains(v) ||
            (0x20000...0x2CEAF).contains(v) ||
            (0x3040...0x309F).contains(v) ||
            (0x30A0...0x30FF).contains(v) ||
            (0x31F0...0x31FF).contains(v)
    }

    private static func isCJKNoSpacePunctuation(_ scalar: Unicode.Scalar) -> Bool {
        let v = scalar.value
        return (0x3000...0x303F).contains(v) ||
            (0xFF01...0xFF0F).contains(v) ||
            (0xFF1A...0xFF20).contains(v) ||
            (0xFF3B...0xFF40).contains(v) ||
            (0xFF5B...0xFF65).contains(v) ||
            (0xFE30...0xFE4F).contains(v)
    }
}
