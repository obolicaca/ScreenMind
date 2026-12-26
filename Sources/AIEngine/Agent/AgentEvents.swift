import Foundation
import ScreenMindCore

/// Transparent Pi-style event stream emitted by `AgentLoop` (对标 `pi-agent-core`).
public enum AgentEvent: Equatable, Sendable {
    case agentStart
    case turnStart(Int)
    case webSearchStart(query: String, backend: WebSearchBackend)
    case webSearchCompleted([SearchCitation])
    case webSearchFailed(String)
    case reasoningDelta(String)
    case textDelta(String)
    case replaceText(String)
    case toolCallRequested(serverName: String, toolCall: AIToolCallRequest, isMutating: Bool)
    case toolApprovalRequired(MCPToolApprovalRequest)
    case toolExecutionFinished(serverName: String, toolCallID: String, toolName: String, result: MCPToolCallResult)
    case usage(AIResponseUsage)
    case turnEnd(Int)
    case agentEnd(finalText: String, reasoningText: String, citations: [SearchCitation])
}

/// Asynchronous approval hook invoked before executing any mutating MCP tool when confirmation is enabled.
/// Returning `true` permits execution; returning `false` skips execution and feeds a structured denial to the model.
public typealias ToolApprovalGate = @Sendable (MCPToolApprovalRequest) async -> Bool

/// Explicit, transparent context inputs supplied to `AgentLoop` without hidden prompt bloat.
public struct AgentContextInput: Equatable, Sendable {
    public var ocrText: String?
    public var imagePNGData: Data?
    public var clipboardSnippets: [String]
    public var webSearchEnabled: Bool
    public var webSearchBackend: WebSearchBackend
    public var searxngBaseURL: String
    public var includeCitations: Bool
    public var webSearchEngines: [WebSearchEngineItem]
    public var verticalSearchEngines: [WebSearchEngineItem]
    public var enableChineseVerticalSearchRouting: Bool
    public var useNativeWebSearchTool: Bool
    public var enabledMCPServers: [String]
    public var confirmBeforeWriteMCPTool: Bool
    public var maxTurns: Int
    public var sessionSystemPrompt: String?

    public init(
        ocrText: String? = nil,
        imagePNGData: Data? = nil,
        clipboardSnippets: [String] = [],
        webSearchEnabled: Bool = false,
        webSearchBackend: WebSearchBackend = .builtInBrowser,
        searxngBaseURL: String = "http://127.0.0.1:8080",
        includeCitations: Bool = true,
        webSearchEngines: [WebSearchEngineItem] = WebSearchEngineItem.defaultGeneralEngines,
        verticalSearchEngines: [WebSearchEngineItem] = WebSearchEngineItem.defaultVerticalEngines,
        enableChineseVerticalSearchRouting: Bool = true,
        useNativeWebSearchTool: Bool = true,
        enabledMCPServers: [String] = [],
        confirmBeforeWriteMCPTool: Bool = true,
        maxTurns: Int = 8,
        sessionSystemPrompt: String? = nil
    ) {
        self.ocrText = ocrText
        self.imagePNGData = imagePNGData
        self.clipboardSnippets = clipboardSnippets
        self.webSearchEnabled = webSearchEnabled
        self.webSearchBackend = webSearchBackend
        self.searxngBaseURL = searxngBaseURL
        self.includeCitations = includeCitations
        self.webSearchEngines = webSearchEngines
        self.verticalSearchEngines = verticalSearchEngines
        self.enableChineseVerticalSearchRouting = enableChineseVerticalSearchRouting
        self.useNativeWebSearchTool = useNativeWebSearchTool
        self.enabledMCPServers = enabledMCPServers
        self.confirmBeforeWriteMCPTool = confirmBeforeWriteMCPTool
        self.maxTurns = max(1, maxTurns)
        self.sessionSystemPrompt = sessionSystemPrompt
    }
}
