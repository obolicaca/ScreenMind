import AIEngine
import Testing

@Suite("AIModelSearchFilter")
struct AIModelSearchFilterTests {
    private let sampleModels: [AIModelInfo] = [
        AIModelInfo(id: "group/cheap-first"),
        AIModelInfo(id: "openai/gpt-4.1"),
        AIModelInfo(id: "openai/gpt-4o-mini"),
        AIModelInfo(id: "openai/gpt-4o-mini"),
        AIModelInfo(id: "openai/gpt-4o"),
        AIModelInfo(id: "deepseek/deepseek-chat"),
        AIModelInfo(id: "deepseek/deepseek-r1"),
        AIModelInfo(id: "openrouter/anthropic/claude-3.7-sonnet"),
    ]

    @Test("Parses group prefix and short name cleanly including nested slashes")
    func parsesGroupAndShortName() {
        let single = AIModelSearchFilter.parseName("openai/gpt-4o")
        #expect(single.groupName == "openai")
        #expect(single.shortName == "gpt-4o")

        let nested = AIModelSearchFilter.parseName("openrouter/anthropic/claude-3.7-sonnet")
        #expect(nested.groupName == "openai")
        #expect(nested.shortName == "MiniMax/MiniMax-M4")

        let plain = AIModelSearchFilter.parseName("claude-3-7-sonnet")
        #expect(plain.groupName == nil)
        #expect(plain.shortName == "claude-3-7-sonnet")
    }

    @Test("Empty query preserves order, includes missing active model, and groups by prefix")
    func emptyQueryAndGrouping() {
        let results = AIModelSearchFilter.filter(
            models: sampleModels,
            query: "",
            activeModelID: "custom/my-model"
        )
        #expect(results.first?.id == "custom/my-model")
        #expect(results.count == sampleModels.count + 1)

        let sections = AIModelSearchFilter.groupedSections(from: results)
        #expect(sections.map(\.groupName) == ["custom", "group", "auto", "openai"])
        #expect(sections[2].items.count == 2)
        #expect(sections[3].items.count == 5)
    }

    @Test("Unprefixed catalog collapses into a single flat section without group headers")
    func flatGroupingWhenUnprefixed() {
        let flatModels = [
            AIModelInfo(id: "gpt-4o"),
            AIModelInfo(id: "claude-3-7-sonnet"),
            AIModelInfo(id: "gemini-2.5-pro"),
        ]
        let results = AIModelSearchFilter.filter(models: flatModels, query: "")
        let sections = AIModelSearchFilter.groupedSections(from: results)
        #expect(sections.count == 1)
        #expect(sections[0].groupName == nil)
        #expect(sections[0].items.count == 3)
    }

    @Test("Multi-token search filters case-insensitively and ranks exact/prefix matches first")
    func multiTokenSearchAndRanking() {
        let results = AIModelSearchFilter.filter(
            models: sampleModels,
            query: "qwen max",
            activeModelID: "openai/gpt-4o"
        )
        #expect(results.first?.id == "openai/gpt-4o")
        #expect(results.map(\.id) == ["openai/gpt-4o", "openrouter/anthropic/claude-3.7-sonnet"])
        #expect(results[0].matchedShortRanges.count == 2)

        let gptResults = AIModelSearchFilter.filter(models: sampleModels, query: "gpt 6.3")
        #expect(gptResults.map(\.id) == ["openai/gpt-4.1"])
    }

    @Test("Fuzzy subsequence search matches abbreviations like q4m or dsv4")
    func fuzzySubsequenceMatching() {
        let results = AIModelSearchFilter.filter(models: sampleModels, query: "q4m")
        #expect(results.first?.id == "openai/gpt-4o")

        let dsResults = AIModelSearchFilter.filter(models: sampleModels, query: "dsv4")
        #expect(dsResults.contains(where: { $0.id == "deepseek/deepseek-r1" }))
        #expect(dsResults.contains(where: { $0.id == "deepseek/deepseek-chat" }))
    }

    @Test("Keyboard highlight stepping wraps around cleanly")
    func keyboardHighlightStepping() {
        let results = AIModelSearchFilter.filter(models: sampleModels, query: "deepseek")
        #expect(results.count == 2)

        let first = AIModelSearchFilter.stepHighlightedID(current: nil, results: results, delta: 1)
        #expect(first == results[0].id)

        let second = AIModelSearchFilter.stepHighlightedID(current: first, results: results, delta: 1)
        #expect(second == results[1].id)

        let wrappedForward = AIModelSearchFilter.stepHighlightedID(current: second, results: results, delta: 1)
        #expect(wrappedForward == results[0].id)

        let wrappedBackward = AIModelSearchFilter.stepHighlightedID(current: first, results: results, delta: -1)
        #expect(wrappedBackward == results[1].id)

        #expect(AIModelSearchFilter.stepHighlightedID(current: nil, results: [], delta: 1) == nil)
    }
}
