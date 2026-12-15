import Foundation
import ScreenMindCore

/// Anthropic Claude Messages API wire adapter (`x-api-key`, `anthropic-version: 2023-06-01`,
/// Base64 image blocks, `thinking_delta`, `text_delta`, and `tool_use` / `input_json_delta` assembly).
public struct AnthropicProvider: AIProvider {
    public static let apiVersion = "2023-06-01"
    public let supportedKinds: Set<AIProviderKind> = [.claude]

    public init() {}

    public func fetchModels(
        config: AIProviderConfig,
        session: URLSession
    ) async throws -> [AIModelInfo] {
        let url = try modelsEndpointURL(from: config)
        var request = URLRequest(url: url, timeoutInterval: config.timeoutSeconds)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        applyHeaders(to: &request, apiKey: config.apiKey)

        do {
            let (data, response) = try await session.data(for: request)
            _ = try ProviderHelpers.validateHTTPResponse(response, data: data)
            return try Self.parseModelsResponse(data)
        } catch {
            throw ProviderHelpers.mapTransportError(error)
        }
    }

    public func testConnection(
        config: AIProviderConfig,
        session: URLSession
    ) async throws -> String {
        let start = ContinuousClock.now
        let trimmedModel = config.modelName.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmedModel.isEmpty {
            let models = try await fetchModels(config: config, session: session)
            let ms = ProviderHelpers.latencyMilliseconds(since: start)
            return "连接成功（发现 \(models.count) 个 Claude 模型，\(ms) ms）"
        }

        let url = try messagesEndpointURL(from: config)
        var request = URLRequest(url: url, timeoutInterval: config.timeoutSeconds)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        applyHeaders(to: &request, apiKey: config.apiKey)

        let payload: [String: Any] = [
            "model": trimmedModel,
            "max_tokens": 1,
            "stream": false,
            "messages": [
                ["role": "user", "content": "ping"]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        do {
            let (data, response) = try await session.data(for: request)
            _ = try ProviderHelpers.validateHTTPResponse(response, data: data)
            let ms = ProviderHelpers.latencyMilliseconds(since: start)
            return "连接成功（\(trimmedModel)，\(ms) ms）"
        } catch {
            throw ProviderHelpers.mapTransportError(error)
        }
    }

    public func streamChat(
        config: AIProviderConfig,
        messages: [AIMessage],
        tools: [MCPToolDefinition],
        session: URLSession
    ) -> AsyncThrowingStream<ProviderStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let trimmedModel = config.modelName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmedModel.isEmpty else {
                        throw ScreenMindError.aiConfigurationMissing("未配置 Claude 模型名称。")
                    }

                    let url = try messagesEndpointURL(from: config)
                    var request = URLRequest(url: url, timeoutInterval: config.timeoutSeconds)
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    applyHeaders(to: &request, apiKey: config.apiKey)
                    request.httpBody = try Self.buildMessagesRequestBody(
                        model: trimmedModel,
                        messages: messages,
                        tools: tools
                    )

                    let (bytes, response) = try await session.bytes(for: request)
                    guard let http = response as? HTTPURLResponse else {
                        throw ScreenMindError.aiNetworkFailed("服务端返回了非 HTTP 响应。")
                    }
                    guard (200..<300).contains(http.statusCode) else {
                        let errorBody = await ProviderHelpers.readErrorBody(from: bytes)
                        throw ScreenMindError.aiNetworkFailed(
                            ProviderHelpers.extractErrorMessage(from: errorBody, statusCode: http.statusCode)
                        )
                    }

                    var sseParser = SSEParser()
                    var accumulator = AnthropicStreamAccumulator()
                    var chunkBuffer: [UInt8] = []
                    chunkBuffer.reserveCapacity(512)

                    func handleSSEEvents(_ sseEvents: [SSEEvent]) throws -> Bool {
                        for sseEvent in sseEvents {
                            if sseEvent.isDone {
                                for event in accumulator.finalize() {
                                    continuation.yield(event)
                                }
                                return true
                            }
                            let (events, didStop) = try accumulator.processEvent(sseEvent)
                            for event in events {
                                continuation.yield(event)
                            }
                            if didStop {
                                return true
                            }
                        }
                        return false
                    }

                    var stopped = false
                    for try await byte in bytes {
                        try Task.checkCancellation()
                        chunkBuffer.append(byte)
                        if byte == 0x0A || chunkBuffer.count >= 1024 {
                            let sseEvents = sseParser.feed(Data(chunkBuffer))
                            chunkBuffer.removeAll(keepingCapacity: true)
                            if try handleSSEEvents(sseEvents) {
                                stopped = true
                                break
                            }
                        }
                    }

                    if !stopped {
                        if !chunkBuffer.isEmpty {
                            let sseEvents = sseParser.feed(Data(chunkBuffer))
                            chunkBuffer.removeAll(keepingCapacity: true)
                            stopped = try handleSSEEvents(sseEvents)
                        }
                        if !stopped {
                            let trailing = sseParser.finish()
                            stopped = try handleSSEEvents(trailing)
                        }
                        if !stopped {
                            for event in accumulator.finalize() {
                                continuation.yield(event)
                            }
                        }
                    }

                    continuation.finish()
                } catch {
                    continuation.finish(throwing: ProviderHelpers.mapTransportError(error))
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    // MARK: - Helpers

    private func applyHeaders(to request: inout URLRequest, apiKey: String?) {
        request.setValue(Self.apiVersion, forHTTPHeaderField: "anthropic-version")
        if let apiKey, !apiKey.isEmpty {
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        }
    }

    private func messagesEndpointURL(from config: AIProviderConfig) throws -> URL {
        let base = try ProviderHelpers.normalizedBaseURL(
            from: config.baseURL,
            fallback: config.kind.defaultBaseURL
        )
        if base.hasSuffix("/messages") {
            return try ProviderHelpers.makeURL(base)
        }
        if base.hasSuffix("/v1") {
            return try ProviderHelpers.makeURL("\(base)/messages")
        }
        return try ProviderHelpers.makeURL("\(base)/v1/messages")
    }

    private func modelsEndpointURL(from config: AIProviderConfig) throws -> URL {
        let base = try ProviderHelpers.normalizedBaseURL(
            from: config.baseURL,
            fallback: config.kind.defaultBaseURL
        )
        let root = base.hasSuffix("/messages") ? String(base.dropLast("/messages".count)) : base
        if root.hasSuffix("/v1") {
            return try ProviderHelpers.makeURL("\(root)/models")
        }
        return try ProviderHelpers.makeURL("\(root)/v1/models")
    }

    static func buildMessagesRequestBody(
        model: String,
        messages: [AIMessage],
        tools: [MCPToolDefinition],
        maxTokens: Int = 4096
    ) throws -> Data {
        let systemPrompt = messages
            .filter { $0.role == .system && !$0.content.isEmpty }
            .map(\.content)
            .joined(separator: "\n\n")

        var encodedMessages: [[String: Any]] = []
        var pendingToolResultBlocks: [[String: Any]] = []

        func flushToolResults() {
            guard !pendingToolResultBlocks.isEmpty else { return }
            encodedMessages.append([
                "role": "user",
                "content": pendingToolResultBlocks
            ])
            pendingToolResultBlocks.removeAll()
        }

        for message in messages {
            switch message.role {
            case .system:
                continue
            case .tool:
                pendingToolResultBlocks.append([
                    "type": "tool_result",
                    "tool_use_id": message.toolCallID ?? "",
                    "content": message.content
                ])
            case .user:
                flushToolResults()
                if let imagePNGData = message.imagePNGData {
                    var blocks: [[String: Any]] = [
                        [
                            "type": "image",
                            "source": [
                                "type": "base64",
                                "media_type": "image/png",
                                "data": imagePNGData.base64EncodedString()
                            ]
                        ]
                    ]
                    if !message.content.isEmpty {
                        blocks.append([
                            "type": "text",
                            "text": message.content
                        ])
                    }
                    encodedMessages.append([
                        "role": "user",
                        "content": blocks
                    ])
                } else {
                    encodedMessages.append([
                        "role": "user",
                        "content": message.content
                    ])
                }
            case .assistant:
                flushToolResults()
                if message.toolCalls.isEmpty {
                    encodedMessages.append([
                        "role": "assistant",
                        "content": message.content
                    ])
                } else {
                    var blocks: [[String: Any]] = []
                    if !message.content.isEmpty {
                        blocks.append([
                            "type": "text",
                            "text": message.content
                        ])
                    }
                    for call in message.toolCalls {
                        blocks.append([
                            "type": "tool_use",
                            "id": call.id,
                            "name": call.name,
                            "input": ProviderHelpers.parseJSONObjectOrEmpty(call.argumentsJSON)
                        ])
                    }
                    encodedMessages.append([
                        "role": "assistant",
                        "content": blocks
                    ])
                }
            }
        }
        flushToolResults()

        var payload: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "stream": true,
            "messages": encodedMessages
        ]

        if !systemPrompt.isEmpty {
            payload["system"] = systemPrompt
        }

        if !tools.isEmpty {
            payload["tools"] = tools.map { tool in
                [
                    "name": tool.toolName,
                    "description": tool.description,
                    "input_schema": ProviderHelpers.parseToolParametersSchema(tool.inputSchemaJSON)
                ] as [String: Any]
            }
        }

        return try JSONSerialization.data(withJSONObject: payload)
    }

    static func parseModelsResponse(_ data: Data) throws -> [AIModelInfo] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ScreenMindError.aiStreamParseFailed("Claude 模型列表响应格式无效。")
        }
        let items = (root["data"] as? [[String: Any]]) ?? []
        return items.compactMap { item in
            guard let id = item["id"] as? String, !id.isEmpty else { return nil }
            let displayName = (item["display_name"] as? String) ?? id
            let lower = id.lowercased()
            let supportsReasoning = lower.contains("3-7")
                || lower.contains("3.7")
                || lower.contains("sonnet-4")
                || lower.contains("opus-4")
                || lower.contains("haiku-4")
                || lower.contains("claude-4")
            return AIModelInfo(
                id: id,
                displayName: displayName,
                capabilities: AIModelCapabilities(
                    supportsVision: true,
                    supportsReasoning: supportsReasoning,
                    supportsTools: true
                )
            )
        }
    }
}

// MARK: - Anthropic Stream Accumulator

private struct AnthropicStreamAccumulator {
    struct ActiveToolBlock {
        let id: String
        let name: String
        var partialJSON: String
        let fallbackInput: [String: Any]
    }

    private var activeToolBlocks: [Int: ActiveToolBlock] = [:]
    private var lastStopReason: String?
    private var hasEmittedFinished = false

    mutating func processEvent(_ sseEvent: SSEEvent) throws -> ([ProviderStreamEvent], Bool) {
        let trimmed = sseEvent.data.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            return ([], false)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ScreenMindError.aiStreamParseFailed("无法解析 Anthropic SSE JSON 帧。")
        }

        let eventType = (json["type"] as? String) ?? sseEvent.event ?? ""

        switch eventType {
        case "content_block_start":
            let index = (json["index"] as? Int) ?? 0
            if let block = json["content_block"] as? [String: Any],
               (block["type"] as? String) == "tool_use" {
                let id = (block["id"] as? String) ?? "toolu_\(index)"
                let name = (block["name"] as? String) ?? ""
                let initialInput = (block["input"] as? [String: Any]) ?? [:]
                activeToolBlocks[index] = ActiveToolBlock(
                    id: id,
                    name: name,
                    partialJSON: "",
                    fallbackInput: initialInput
                )
            }
            return ([], false)

        case "content_block_delta":
            let index = (json["index"] as? Int) ?? 0
            guard let delta = json["delta"] as? [String: Any],
                  let deltaType = delta["type"] as? String else {
                return ([], false)
            }

            switch deltaType {
            case "thinking_delta":
                if let thinking = delta["thinking"] as? String, !thinking.isEmpty {
                    return ([.reasoningDelta(thinking)], false)
                }
            case "text_delta":
                if let text = delta["text"] as? String, !text.isEmpty {
                    return ([.textDelta(text)], false)
                }
            case "input_json_delta":
                if let partial = delta["partial_json"] as? String {
                    activeToolBlocks[index]?.partialJSON.append(partial)
                }
            default:
                break
            }
            return ([], false)

        case "content_block_stop":
            let index = (json["index"] as? Int) ?? 0
            if let block = activeToolBlocks.removeValue(forKey: index), !block.name.isEmpty {
                let argsJSON: String
                if !block.partialJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    argsJSON = block.partialJSON
                } else {
                    argsJSON = ProviderHelpers.serializeJSONString(block.fallbackInput)
                }
                return ([.toolCall(AIToolCallRequest(id: block.id, name: block.name, argumentsJSON: argsJSON))], false)
            }
            return ([], false)

        case "message_delta":
            if let delta = json["delta"] as? [String: Any],
               let stopReason = delta["stop_reason"] as? String, !stopReason.isEmpty {
                lastStopReason = stopReason
            }
            return ([], false)

        case "message_stop":
            return (finalize(), true)

        case "error":
            if let errorDict = json["error"] as? [String: Any],
               let message = errorDict["message"] as? String {
                throw ScreenMindError.aiNetworkFailed(message)
            }
            throw ScreenMindError.aiNetworkFailed("Anthropic 流式接口返回错误事件。")

        default:
            return ([], false)
        }
    }

    mutating func finalize() -> [ProviderStreamEvent] {
        var events: [ProviderStreamEvent] = []
        for index in activeToolBlocks.keys.sorted() {
            if let block = activeToolBlocks.removeValue(forKey: index), !block.name.isEmpty {
                let argsJSON = block.partialJSON.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? ProviderHelpers.serializeJSONString(block.fallbackInput)
                    : block.partialJSON
                events.append(.toolCall(AIToolCallRequest(id: block.id, name: block.name, argumentsJSON: argsJSON)))
            }
        }
        if !hasEmittedFinished {
            hasEmittedFinished = true
            events.append(.finished(stopReason: lastStopReason))
        }
        return events
    }
}
