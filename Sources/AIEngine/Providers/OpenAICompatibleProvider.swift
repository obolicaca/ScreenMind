import Foundation
import ScreenMindCore

/// OpenAI Chat Completions wire adapter covering OpenAI official, local LocalProxy (`http://127.0.0.1:8000/v1`),
/// DeepSeek, OpenRouter, and LM Studio.
public struct OpenAICompatibleProvider: AIProvider {
    public let supportedKinds: Set<AIProviderKind> = [.openAICompatible, .openAI, .lmStudio]

    public init() {}

    public func fetchModels(
        config: AIProviderConfig,
        session: URLSession
    ) async throws -> [AIModelInfo] {
        let url = try modelsEndpointURL(from: config)
        var request = URLRequest(url: url, timeoutInterval: config.timeoutSeconds)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        applyAuthHeader(to: &request, apiKey: config.apiKey)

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
            return "连接成功（发现 \(models.count) 个可用模型，\(ms) ms）"
        }

        let url = try chatCompletionsURL(from: config)
        var request = URLRequest(url: url, timeoutInterval: config.timeoutSeconds)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        applyAuthHeader(to: &request, apiKey: config.apiKey)

        let payload: [String: Any] = [
            "model": trimmedModel,
            "stream": false,
            "max_tokens": 1,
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
                        throw ScreenMindError.aiConfigurationMissing("未配置对话模型名称。")
                    }

                    let url = try chatCompletionsURL(from: config)
                    var request = URLRequest(url: url, timeoutInterval: config.timeoutSeconds)
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    applyAuthHeader(to: &request, apiKey: config.apiKey)
                    request.httpBody = try Self.buildChatRequestBody(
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
                    var accumulator = OpenAIStreamAccumulator()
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
                            let parsedEvents = try accumulator.processPayload(sseEvent.data)
                            for event in parsedEvents {
                                continuation.yield(event)
                            }
                        }
                        return false
                    }

                    var finishedViaDone = false
                    for try await byte in bytes {
                        try Task.checkCancellation()
                        chunkBuffer.append(byte)
                        if byte == 0x0A || chunkBuffer.count >= 1024 {
                            let sseEvents = sseParser.feed(Data(chunkBuffer))
                            chunkBuffer.removeAll(keepingCapacity: true)
                            if try handleSSEEvents(sseEvents) {
                                finishedViaDone = true
                                break
                            }
                        }
                    }

                    if !finishedViaDone {
                        if !chunkBuffer.isEmpty {
                            let sseEvents = sseParser.feed(Data(chunkBuffer))
                            chunkBuffer.removeAll(keepingCapacity: true)
                            finishedViaDone = try handleSSEEvents(sseEvents)
                        }
                        if !finishedViaDone {
                            let trailingEvents = sseParser.finish()
                            finishedViaDone = try handleSSEEvents(trailingEvents)
                        }
                        if !finishedViaDone {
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

    // MARK: - Endpoint & Payload Construction

    private func applyAuthHeader(to request: inout URLRequest, apiKey: String?) {
        if let apiKey, !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
    }

    private func resolvedRootBaseURL(from config: AIProviderConfig) throws -> String {
        let base = try ProviderHelpers.normalizedBaseURL(
            from: config.baseURL,
            fallback: config.kind.defaultBaseURL
        )
        if base.hasSuffix("/chat/completions") {
            return String(base.dropLast("/chat/completions".count))
        }
        return base
    }

    private func modelsEndpointURL(from config: AIProviderConfig) throws -> URL {
        let root = try resolvedRootBaseURL(from: config)
        let parsed = try ProviderHelpers.makeURL(root)
        let path = parsed.path
        if path.isEmpty || path == "/" {
            return try ProviderHelpers.makeURL("\(root)/v1/models")
        }
        return try ProviderHelpers.makeURL("\(root)/models")
    }

    private func chatCompletionsURL(from config: AIProviderConfig) throws -> URL {
        let base = try ProviderHelpers.normalizedBaseURL(
            from: config.baseURL,
            fallback: config.kind.defaultBaseURL
        )
        if base.hasSuffix("/chat/completions") {
            return try ProviderHelpers.makeURL(base)
        }
        let parsed = try ProviderHelpers.makeURL(base)
        let path = parsed.path
        if path.isEmpty || path == "/" {
            return try ProviderHelpers.makeURL("\(base)/v1/chat/completions")
        }
        return try ProviderHelpers.makeURL("\(base)/chat/completions")
    }

    static func buildChatRequestBody(
        model: String,
        messages: [AIMessage],
        tools: [MCPToolDefinition]
    ) throws -> Data {
        var encodedMessages: [[String: Any]] = []
        encodedMessages.reserveCapacity(messages.count)

        for message in messages {
            switch message.role {
            case .system:
                encodedMessages.append([
                    "role": "system",
                    "content": message.content
                ])
            case .user:
                if let imagePNGData = message.imagePNGData {
                    var parts: [[String: Any]] = []
                    if !message.content.isEmpty {
                        parts.append([
                            "type": "text",
                            "text": message.content
                        ])
                    }
                    parts.append([
                        "type": "image_url",
                        "image_url": [
                            "url": "data:image/png;base64,\(imagePNGData.base64EncodedString())"
                        ]
                    ])
                    encodedMessages.append([
                        "role": "user",
                        "content": parts
                    ])
                } else {
                    encodedMessages.append([
                        "role": "user",
                        "content": message.content
                    ])
                }
            case .assistant:
                var dict: [String: Any] = ["role": "assistant"]
                if message.toolCalls.isEmpty {
                    dict["content"] = message.content
                } else {
                    dict["content"] = message.content.isEmpty ? NSNull() : message.content
                    dict["tool_calls"] = message.toolCalls.map { call in
                        [
                            "id": call.id,
                            "type": "function",
                            "function": [
                                "name": call.name,
                                "arguments": call.argumentsJSON
                            ]
                        ] as [String: Any]
                    }
                }
                encodedMessages.append(dict)
            case .tool:
                var dict: [String: Any] = [
                    "role": "tool",
                    "tool_call_id": message.toolCallID ?? "",
                    "content": message.content
                ]
                if let toolName = message.toolName, !toolName.isEmpty {
                    dict["name"] = toolName
                }
                encodedMessages.append(dict)
            }
        }

        var payload: [String: Any] = [
            "model": model,
            "stream": true,
            "messages": encodedMessages
        ]

        if !tools.isEmpty {
            payload["tools"] = tools.map { tool in
                [
                    "type": "function",
                    "function": [
                        "name": tool.toolName,
                        "description": tool.description,
                        "parameters": ProviderHelpers.parseToolParametersSchema(tool.inputSchemaJSON)
                    ] as [String: Any]
                ] as [String: Any]
            }
        }

        return try JSONSerialization.data(withJSONObject: payload)
    }

    static func parseModelsResponse(_ data: Data) throws -> [AIModelInfo] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ScreenMindError.aiStreamParseFailed("模型列表响应不是有效的 JSON 对象。")
        }
        let items = (root["data"] as? [[String: Any]]) ?? (root["models"] as? [[String: Any]]) ?? []
        var models: [AIModelInfo] = []
        models.reserveCapacity(items.count)

        for item in items {
            guard let id = item["id"] as? String, !id.isEmpty else { continue }
            let displayName = (item["display_name"] as? String)
                ?? (item["name"] as? String)
                ?? id

            let capabilities = inferCapabilities(id: id, metadata: item)
            models.append(AIModelInfo(id: id, displayName: displayName, capabilities: capabilities))
        }

        return models
    }

    private static func inferCapabilities(id: String, metadata: [String: Any]) -> AIModelCapabilities {
        let lowerID = id.lowercased()

        // Vision detection: honor explicit metadata first (e.g. LocalProxy `modalities.input` or OpenRouter `architecture`).
        let supportsVision: Bool
        if let modalities = metadata["modalities"] as? [String: Any],
           let inputs = modalities["input"] as? [String] {
            supportsVision = inputs.contains { $0.lowercased() == "image" }
        } else if let architecture = metadata["architecture"] as? [String: Any],
                  let inputs = architecture["input_modalities"] as? [String] {
            supportsVision = inputs.contains { $0.lowercased() == "image" }
        } else if let architecture = metadata["architecture"] as? [String: Any],
                  let modality = architecture["modality"] as? String {
            supportsVision = modality.lowercased().contains("image")
        } else if let capabilities = metadata["capabilities"] as? [String: Any],
                  let vision = capabilities["vision"] as? Bool {
            supportsVision = vision
        } else if let vision = metadata["vision"] as? Bool {
            supportsVision = vision
        } else {
            supportsVision = lowerID.contains("vision")
                || lowerID.contains("-vl")
                || lowerID.contains("gpt-4o")
                || lowerID.contains("gpt-4.1")
                || lowerID.contains("gpt-5")
                || lowerID.contains("claude-3")
                || lowerID.contains("claude-4")
                || lowerID.contains("gemini-")
                || lowerID.contains("gpt-4o")
        }

        // Reasoning detection
        let supportsReasoning: Bool
        if let capabilities = metadata["capabilities"] as? [String: Any],
           let reasoning = capabilities["reasoning"] as? Bool {
            supportsReasoning = reasoning
        } else if let params = metadata["supported_parameters"] as? [String] {
            supportsReasoning = params.contains { $0 == "reasoning" || $0 == "include_reasoning" }
        } else {
            supportsReasoning = lowerID.contains("reason")
                || lowerID.contains("thinking")
                || lowerID.contains("r1")
                || lowerID.contains("qwq")
                || lowerID.contains("gpt-4o")
                || lowerID.contains("qwen3")
                || lowerID.hasPrefix("o1")
                || lowerID.hasPrefix("o3")
                || lowerID.hasPrefix("o4")
        }

        let supportsTools: Bool
        if let capabilities = metadata["capabilities"] as? [String: Any],
           let tools = capabilities["tools"] as? Bool {
            supportsTools = tools
        } else {
            supportsTools = true
        }

        return AIModelCapabilities(
            supportsVision: supportsVision,
            supportsReasoning: supportsReasoning,
            supportsTools: supportsTools
        )
    }
}

// MARK: - OpenAI Stream Event Accumulator

private struct OpenAIStreamAccumulator {
    struct PendingToolCall {
        var id: String = ""
        var name: String = ""
        var arguments: String = ""
    }

    private var pendingToolCalls: [Int: PendingToolCall] = [:]
    private var lastFinishReason: String?
    private var hasEmittedFinished = false
    private var syntheticCallCounter = 0

    mutating func processPayload(_ rawData: String) throws -> [ProviderStreamEvent] {
        let trimmed = rawData.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            return []
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ScreenMindError.aiStreamParseFailed("无法解析 OpenAI SSE JSON 帧：\(String(trimmed.prefix(120)))")
        }

        if let errorDict = json["error"] as? [String: Any] {
            let message = (errorDict["message"] as? String) ?? "未知流式错误"
            throw ScreenMindError.aiNetworkFailed(message)
        }

        guard let choices = json["choices"] as? [[String: Any]], let first = choices.first else {
            return []
        }

        var events: [ProviderStreamEvent] = []

        if let delta = first["delta"] as? [String: Any] {
            if let reasoning = delta["reasoning_content"] as? String, !reasoning.isEmpty {
                events.append(.reasoningDelta(reasoning))
            } else if let reasoning = delta["reasoning"] as? String, !reasoning.isEmpty {
                events.append(.reasoningDelta(reasoning))
            }

            if let content = delta["content"] as? String, !content.isEmpty {
                events.append(.textDelta(content))
            }

            if let toolCalls = delta["tool_calls"] as? [[String: Any]] {
                for callDelta in toolCalls {
                    let index = (callDelta["index"] as? Int) ?? 0
                    var entry = pendingToolCalls[index] ?? PendingToolCall()

                    if let id = callDelta["id"] as? String, !id.isEmpty {
                        entry.id = id
                    }
                    if let function = callDelta["function"] as? [String: Any] {
                        if let nameChunk = function["name"] as? String, !nameChunk.isEmpty {
                            if entry.name.isEmpty {
                                entry.name = nameChunk
                            } else if entry.name != nameChunk {
                                entry.name.append(nameChunk)
                            }
                        }
                        if let argChunk = function["arguments"] as? String, !argChunk.isEmpty {
                            entry.arguments.append(argChunk)
                        }
                    }

                    pendingToolCalls[index] = entry
                }
            }
        }

        if let finishReason = first["finish_reason"] as? String, !finishReason.isEmpty {
            lastFinishReason = finishReason
            events.append(contentsOf: flushPendingToolCalls())
        }

        return events
    }

    mutating func finalize() -> [ProviderStreamEvent] {
        var events = flushPendingToolCalls()
        if !hasEmittedFinished {
            hasEmittedFinished = true
            events.append(.finished(stopReason: lastFinishReason))
        }
        return events
    }

    private mutating func flushPendingToolCalls() -> [ProviderStreamEvent] {
        guard !pendingToolCalls.isEmpty else { return [] }
        let sortedIndices = pendingToolCalls.keys.sorted()
        var events: [ProviderStreamEvent] = []
        events.reserveCapacity(sortedIndices.count)

        for index in sortedIndices {
            guard let entry = pendingToolCalls[index], !entry.name.isEmpty else { continue }
            let callID: String
            if !entry.id.isEmpty {
                callID = entry.id
            } else {
                syntheticCallCounter += 1
                callID = "call_\(syntheticCallCounter)"
            }
            let args = entry.arguments.isEmpty ? "{}" : entry.arguments
            events.append(.toolCall(AIToolCallRequest(id: callID, name: entry.name, argumentsJSON: args)))
        }

        pendingToolCalls.removeAll()
        return events
    }
}
