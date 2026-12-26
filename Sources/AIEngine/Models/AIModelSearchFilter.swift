import Foundation

/// Parsed and scored match entry for interactive AI model search popovers.
public struct AIModelSearchResult: Identifiable, Equatable, Sendable {
    public let model: AIModelInfo
    public let groupName: String?
    public let shortName: String
    public let matchedShortRanges: [Range<String.Index>]
    public let matchedGroupRanges: [Range<String.Index>]
    public let score: Int

    public var id: String { model.id }

    public init(
        model: AIModelInfo,
        groupName: String?,
        shortName: String,
        matchedShortRanges: [Range<String.Index>] = [],
        matchedGroupRanges: [Range<String.Index>] = [],
        score: Int = 0
    ) {
        self.model = model
        self.groupName = groupName
        self.shortName = shortName
        self.matchedShortRanges = matchedShortRanges
        self.matchedGroupRanges = matchedGroupRanges
        self.score = score
    }
}

/// Prefix-grouped section for browsing long provider model catalogs.
public struct AIModelSearchSection: Identifiable, Equatable, Sendable {
    public let id: String
    public let groupName: String?
    public let items: [AIModelSearchResult]

    public init(id: String, groupName: String?, items: [AIModelSearchResult]) {
        self.id = id
        self.groupName = groupName
        self.items = items
    }
}

/// Pure, deterministic model search, ranking, prefix grouping, and keyboard stepping helpers.
public enum AIModelSearchFilter {
    /// Splits `"openai/gpt-4o"` into `("openai", "gpt-4o")` and keeps unprefixed IDs intact.
    public static func parseName(_ id: String) -> (groupName: String?, shortName: String) {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let slashIndex = trimmed.firstIndex(of: "/") else {
            return (nil, trimmed)
        }
        let prefix = String(trimmed[..<slashIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
        let suffixStart = trimmed.index(after: slashIndex)
        let suffix = String(trimmed[suffixStart...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prefix.isEmpty, !suffix.isEmpty else {
            return (nil, trimmed)
        }
        return (prefix, suffix)
    }

    /// Normalizes a provider's model list by deduplicating IDs and ensuring a non-empty `activeModelID` is present.
    public static func normalizedModels(_ models: [AIModelInfo], activeModelID: String?) -> [AIModelInfo] {
        var seen = Set<String>()
        var result: [AIModelInfo] = []

        let trimmedActive = activeModelID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedActive.isEmpty && !models.contains(where: { $0.id == trimmedActive }) {
            seen.insert(trimmedActive)
            result.append(AIModelInfo(id: trimmedActive))
        }

        for model in models {
            let trimmedID = model.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedID.isEmpty, seen.insert(trimmedID).inserted else { continue }
            result.append(model)
        }
        return result
    }

    /// Filters and ranks models against a free-text query (multi-token case-insensitive substring + fuzzy subsequence).
    public static func filter(
        models: [AIModelInfo],
        query: String,
        activeModelID: String? = nil
    ) -> [AIModelSearchResult] {
        let catalog = normalizedModels(models, activeModelID: activeModelID)
        let tokens = query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)
            .map { String($0) }

        guard !tokens.isEmpty else {
            return catalog.map { model in
                let parsed = parseName(model.id)
                return AIModelSearchResult(
                    model: model,
                    groupName: parsed.groupName,
                    shortName: parsed.shortName,
                    score: 0
                )
            }
        }

        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let trimmedActive = activeModelID?.trimmingCharacters(in: .whitespacesAndNewlines)

        var scored: [(index: Int, result: AIModelSearchResult)] = []
        scored.reserveCapacity(catalog.count)

        for (index, model) in catalog.enumerated() {
            let parsed = parseName(model.id)
            let shortLower = parsed.shortName.lowercased()
            let groupLower = parsed.groupName?.lowercased() ?? ""
            let fullLower = model.id.lowercased()

            var totalScore = 0
            var shortRanges: [Range<String.Index>] = []
            var groupRanges: [Range<String.Index>] = []
            var allMatched = true

            if fullLower == trimmedQuery || shortLower == trimmedQuery {
                totalScore += 1200
            }

            for token in tokens {
                guard let tokenMatch = matchToken(
                    token,
                    shortName: parsed.shortName,
                    groupName: parsed.groupName,
                    fullID: model.id,
                    displayName: model.displayName
                ) else {
                    allMatched = false
                    break
                }
                totalScore += tokenMatch.score
                if let range = tokenMatch.shortRange {
                    shortRanges.append(range)
                }
                if let range = tokenMatch.groupRange {
                    groupRanges.append(range)
                }
            }

            guard allMatched else { continue }

            // Prefer exact-prefix and compact short names on ties, with subtle boost for active model.
            if shortLower.hasPrefix(trimmedQuery) {
                totalScore += 220
            } else if !groupLower.isEmpty, fullLower.hasPrefix(trimmedQuery) {
                totalScore += 120
            }
            if let trimmedActive, model.id == trimmedActive {
                totalScore += 8
            }
            totalScore -= min(parsed.shortName.count, 40)

            let mergedShort = mergeRanges(shortRanges)
            let mergedGroup = mergeRanges(groupRanges)

            scored.append((
                index,
                AIModelSearchResult(
                    model: model,
                    groupName: parsed.groupName,
                    shortName: parsed.shortName,
                    matchedShortRanges: mergedShort,
                    matchedGroupRanges: mergedGroup,
                    score: totalScore
                )
            ))
        }

        return scored
            .sorted { lhs, rhs in
                if lhs.result.score != rhs.result.score {
                    return lhs.result.score > rhs.result.score
                }
                return lhs.index < rhs.index
            }
            .map(\.result)
    }

    /// Groups results by prefix while preserving first-seen group order.
    /// If no item carries a prefix, returns a single flat section with `groupName == nil`.
    public static func groupedSections(from results: [AIModelSearchResult]) -> [AIModelSearchSection] {
        guard !results.isEmpty else { return [] }
        let hasAnyGroup = results.contains { $0.groupName != nil }
        guard hasAnyGroup else {
            return [AIModelSearchSection(id: "__flat__", groupName: nil, items: results)]
        }

        var order: [String] = []
        var buckets: [String: (groupName: String?, items: [AIModelSearchResult])] = [:]

        for item in results {
            let key = item.groupName ?? "__other__"
            if buckets[key] == nil {
                order.append(key)
                buckets[key] = (item.groupName, [])
            }
            buckets[key]?.items.append(item)
        }

        return order.compactMap { key in
            guard let entry = buckets[key] else { return nil }
            return AIModelSearchSection(id: key, groupName: entry.groupName, items: entry.items)
        }
    }

    /// Steps keyboard highlight through visible results with wrap-around.
    public static func stepHighlightedID(
        current: String?,
        results: [AIModelSearchResult],
        delta: Int
    ) -> String? {
        guard !results.isEmpty else { return nil }
        guard delta != 0 else { return current ?? results.first?.id }
        guard let current, let idx = results.firstIndex(where: { $0.id == current }) else {
            return delta > 0 ? results.first?.id : results.last?.id
        }
        let count = results.count
        let nextIndex = ((idx + delta) % count + count) % count
        return results[nextIndex].id
    }

    // MARK: - Private Matching Helpers

    private struct TokenMatch {
        let score: Int
        let shortRange: Range<String.Index>?
        let groupRange: Range<String.Index>?
    }

    private static func matchToken(
        _ token: String,
        shortName: String,
        groupName: String?,
        fullID: String,
        displayName: String
    ) -> TokenMatch? {
        if let shortRange = shortName.range(of: token, options: [.caseInsensitive, .diacriticInsensitive]) {
            let bonus: Int
            if shortRange.lowerBound == shortName.startIndex {
                bonus = 420
            } else if isBoundary(before: shortRange.lowerBound, in: shortName) {
                bonus = 280
            } else {
                bonus = 180
            }
            return TokenMatch(score: bonus, shortRange: shortRange, groupRange: nil)
        }

        if let groupName,
           let groupRange = groupName.range(of: token, options: [.caseInsensitive, .diacriticInsensitive]) {
            let bonus = groupRange.lowerBound == groupName.startIndex ? 150 : 110
            return TokenMatch(score: bonus, shortRange: nil, groupRange: groupRange)
        }

        if fullID.range(of: token, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            || displayName.range(of: token, options: [.caseInsensitive, .diacriticInsensitive]) != nil {
            return TokenMatch(score: 95, shortRange: nil, groupRange: nil)
        }

        // Ordered subsequence fallback (e.g. "g4o" -> "gpt-4o", "dsr1" -> "deepseek-r1")
        if let subseqScore = subsequenceScore(token: token, in: shortName) {
            return TokenMatch(score: subseqScore, shortRange: nil, groupRange: nil)
        }
        if let subseqScore = subsequenceScore(token: token, in: fullID) {
            return TokenMatch(score: max(15, subseqScore - 20), shortRange: nil, groupRange: nil)
        }

        return nil
    }

    private static func isBoundary(before index: String.Index, in text: String) -> Bool {
        guard index > text.startIndex else { return true }
        let prev = text[text.index(before: index)]
        return prev == "-" || prev == "_" || prev == "." || prev == "/" || prev == " "
    }

    private static func subsequenceScore(token: String, in candidate: String) -> Int? {
        let needle = Array(token.lowercased())
        let haystack = Array(candidate.lowercased())
        guard !needle.isEmpty, needle.count <= haystack.count else { return nil }

        var nIdx = 0
        var firstMatch = -1
        var lastMatch = -1
        var boundaryHits = 0

        for hIdx in haystack.indices {
            if haystack[hIdx] == needle[nIdx] {
                if firstMatch == -1 { firstMatch = hIdx }
                lastMatch = hIdx
                if hIdx == 0 || isSeparator(haystack[hIdx - 1]) {
                    boundaryHits += 1
                }
                nIdx += 1
                if nIdx == needle.count {
                    let span = (lastMatch - firstMatch) + 1
                    let compactnessPenalty = max(0, span - needle.count) * 2
                    return max(20, 70 + boundaryHits * 12 - compactnessPenalty)
                }
            }
        }
        return nil
    }

    private static func isSeparator(_ ch: Character) -> Bool {
        ch == "-" || ch == "_" || ch == "." || ch == "/" || ch == " "
    }

    private static func mergeRanges(_ ranges: [Range<String.Index>]) -> [Range<String.Index>] {
        guard ranges.count > 1 else { return ranges }
        let sorted = ranges.sorted { $0.lowerBound < $1.lowerBound }
        var merged: [Range<String.Index>] = [sorted[0]]
        for range in sorted.dropFirst() {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                let upper = max(last.upperBound, range.upperBound)
                merged[merged.count - 1] = last.lowerBound..<upper
            } else {
                merged.append(range)
            }
        }
        return merged
    }
}
