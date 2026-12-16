import Foundation

/// Pure safety classifier determining whether an MCP tool mutates external state or causes side effects.
/// Honors explicit MCP annotations first (`destructiveHint`, `readOnlyHint`), falling back to tokenized verb heuristics.
public enum MCPToolSafetyClassifier {
    private static let unambiguousMutatingVerbs: Set<String> = [
        "write", "create", "update", "delete", "remove", "edit", "modify",
        "append", "insert", "patch", "put", "send", "exec", "execute",
        "bash", "deploy", "drop", "truncate", "rename", "move", "mkdir",
        "rm", "set", "overwrite", "upsert", "reset", "revert", "kill",
        "terminate", "install", "uninstall", "publish", "upload"
    ]

    /// Verbs that are mutating when acting as the primary action (e.g. `git_commit`, `http_post`,
    /// `run_command`, `shell`, `git_push`, `merge_pr`), but commonly appear as nouns after a strict
    /// read-only leading verb (e.g. `get_commit`, `get_post`, `list_run`, `read_shell_history`).
    private static let contextSensitiveMutatingVerbs: Set<String> = [
        "post", "run", "shell", "commit", "push", "merge"
    ]

    private static let allMutatingVerbs: Set<String> = unambiguousMutatingVerbs.union(contextSensitiveMutatingVerbs)

    private static let readOnlyVerbs: Set<String> = [
        "read", "get", "list", "search", "find", "query", "fetch",
        "show", "view", "describe", "inspect", "lookup", "check",
        "count", "stat", "info", "status", "head", "cat", "grep",
        "resolve", "browse", "ls"
    ]

    public static func isMutatingTool(
        name: String,
        description: String = "",
        readOnlyHint: Bool? = nil,
        destructiveHint: Bool? = nil
    ) -> Bool {
        if destructiveHint == true {
            return true
        }
        if readOnlyHint == true {
            return false
        }
        if readOnlyHint == false {
            return true
        }

        let nameTokens = tokenizeIdentifier(name)
        if let first = nameTokens.first {
            if allMutatingVerbs.contains(first) {
                return true
            }
            if readOnlyVerbs.contains(first) {
                if nameTokens.dropFirst().contains(where: { unambiguousMutatingVerbs.contains($0) }) {
                    return true
                }
                if nameTokens.contains("and") && nameTokens.dropFirst().contains(where: { allMutatingVerbs.contains($0) }) {
                    return true
                }
                return false
            }
        }

        if nameTokens.contains(where: { allMutatingVerbs.contains($0) }) {
            return true
        }
        if nameTokens.contains(where: { readOnlyVerbs.contains($0) }) {
            return false
        }

        // Opaque tool name: inspect the leading verb of description if present.
        if let leadVerb = tokenizeIdentifier(description).first {
            let stemmed = stemThirdPersonSingular(leadVerb)
            if allMutatingVerbs.contains(leadVerb) || allMutatingVerbs.contains(stemmed) {
                return true
            }
            if readOnlyVerbs.contains(leadVerb) || readOnlyVerbs.contains(stemmed) {
                return false
            }
        }

        return false
    }

    /// Splits snake_case, kebab-case, dot/slash paths, and camelCase/PascalCase identifiers into lowercase tokens.
    static func tokenizeIdentifier(_ raw: String) -> [String] {
        var tokens: [String] = []
        var current: [Character] = []
        let chars = Array(raw)

        func flush() {
            if !current.isEmpty {
                tokens.append(String(current).lowercased())
                current.removeAll(keepingCapacity: true)
            }
        }

        for i in chars.indices {
            let ch = chars[i]
            guard ch.isLetter || ch.isNumber else {
                flush()
                continue
            }

            if !current.isEmpty, ch.isUppercase {
                let prev = chars[i - 1]
                let nextIsLower = (i + 1 < chars.count) && chars[i + 1].isLowercase
                if prev.isLowercase || prev.isNumber || (prev.isUppercase && nextIsLower) {
                    flush()
                }
            }
            current.append(ch)
        }
        flush()
        return tokens
    }

    private static func stemThirdPersonSingular(_ word: String) -> String {
        if word.hasSuffix("ies"), word.count > 4 {
            return String(word.dropLast(3)) + "y"
        }
        if word.hasSuffix("es"), word.count > 3 {
            let withoutES = String(word.dropLast(2))
            if allMutatingVerbs.contains(withoutES) || readOnlyVerbs.contains(withoutES) {
                return withoutES
            }
        }
        if word.hasSuffix("s"), word.count > 2 {
            return String(word.dropLast())
        }
        return word
    }
}
