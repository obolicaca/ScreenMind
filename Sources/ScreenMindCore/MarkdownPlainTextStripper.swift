import Foundation

/// Converts Markdown-formatted AI responses into clean, readable plain text
/// suitable for pasting into chat apps, emails, or plain text editors.
public enum MarkdownPlainTextStripper {
    public static func strip(_ markdown: String) -> String {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let lines = normalized.components(separatedBy: "\n")
        var output: [String] = []
        var inCodeFence = false

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)

            // Toggle fenced code blocks (drop ```lang fence markers, keep code lines verbatim)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inCodeFence.toggle()
                continue
            }
            if inCodeFence {
                output.append(rawLine)
                continue
            }

            // Drop pure horizontal rules
            if isHorizontalRule(trimmed) {
                continue
            }

            var line = rawLine

            // Strip leading blockquote markers (`> `)
            while line.hasPrefix(">") {
                line = String(line.dropFirst())
                if line.hasPrefix(" ") {
                    line = String(line.dropFirst())
                }
            }

            // Strip ATX heading prefix (`# `, `## `, ...)
            if let headingRange = line.range(of: #"^\s*#{1,6}\s+"#, options: .regularExpression) {
                line.removeSubrange(headingRange)
            }

            // Normalize unordered list markers (`- `, `* `, `+ `) into clean bullet `• `
            if let bulletRange = line.range(of: #"^(\s*)[-*+]\s+"#, options: .regularExpression) {
                let prefix = String(line[bulletRange])
                let indent = prefix.prefix(while: { $0 == " " || $0 == "\t" })
                line.replaceSubrange(bulletRange, with: "\(indent)• ")
            }

            // Strip Markdown images `![alt](url)` -> `alt`
            line = replacingRegex(in: line, pattern: #"!\[([^\]]*)\]\([^)]+\)"#, template: "$1")
            // Strip Markdown links `[label](url)` -> `label`
            line = replacingRegex(in: line, pattern: #"\[([^\]]+)\]\([^)]+\)"#, template: "$1")
            // Strip inline code backticks `` `code` `` -> `code`
            line = replacingRegex(in: line, pattern: #"`([^`]+)`"#, template: "$1")
            // Strip bold/italic/strikethrough delimiters
            line = replacingRegex(in: line, pattern: #"\*\*([^*]+)\*\*"#, template: "$1")
            line = replacingRegex(in: line, pattern: #"__([^_]+)__"#, template: "$1")
            line = replacingRegex(in: line, pattern: #"~~([^~]+)~~"#, template: "$1")
            line = replacingRegex(in: line, pattern: #"(?<!\*)\*([^*\n]+)\*(?!\*)"#, template: "$1")
            line = replacingRegex(in: line, pattern: #"(?<!_)_([^_\n]+)_(?!_)"#, template: "$1")

            output.append(line)
        }

        // Collapse runs of 3+ consecutive blank lines down to a single blank line
        var collapsed: [String] = []
        var blankStreak = 0
        for line in output {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                blankStreak += 1
                if blankStreak <= 1 {
                    collapsed.append("")
                }
            } else {
                blankStreak = 0
                collapsed.append(line)
            }
        }

        return collapsed.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isHorizontalRule(_ trimmed: String) -> Bool {
        guard trimmed.count >= 3 else { return false }
        let stripped = trimmed.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3 else { return false }
        return stripped.allSatisfy({ $0 == "-" })
            || stripped.allSatisfy({ $0 == "*" })
            || stripped.allSatisfy({ $0 == "_" })
    }

    private static func replacingRegex(in input: String, pattern: String, template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return input }
        let range = NSRange(input.startIndex..<input.endIndex, in: input)
        return regex.stringByReplacingMatches(in: input, options: [], range: range, withTemplate: template)
    }
}

/// Formats assistant reply completion timestamps concisely (`今天 11:38` / `昨天 16:57` / `12/16 09:42`).
public enum ChatTimestampFormatter {
    public static func format(
        _ date: Date,
        relativeTo now: Date = Date(),
        calendar: Calendar = .current,
        language: AppLanguage = .zhHans
    ) -> String {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let hh = String(format: "%02d", comps.hour ?? 0)
        let mm = String(format: "%02d", comps.minute ?? 0)
        let timeStr = "\(hh):\(mm)"

        if calendar.isDate(date, inSameDayAs: now) {
            return L10n.text("今天 \(timeStr)", "Today \(timeStr)", language: language)
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return L10n.text("昨天 \(timeStr)", "Yesterday \(timeStr)", language: language)
        }
        let md = calendar.dateComponents([.month, .day], from: date)
        return String(format: "%02d/%02d %@", md.month ?? 1, md.day ?? 1, timeStr)
    }
}
