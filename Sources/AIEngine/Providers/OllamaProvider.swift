import Foundation
import ScreenMindCore

/// Ollama native wire adapter (`GET /api/tags` + `POST /api/chat` NDJSON streaming with
/// `message.thinking`, `message.content`, `message.tool_calls`, and base64 `images`).
public struct OllamaProvider: AIProvider {
    public let supportedKinds: Set<AIProviderKind> = [.ollama]

    public init() {}

    public func fetchModels(
        config: AIProviderConfig,
        session: URLSession
    ) async throws -> [AIModelInfo] {
        let url = try tagsEndpointURL(from: config)
        var request = URLRequest(url: url, timeoutInterval: config.timeoutSeconds)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        applyAuthHeader(to: &request, apiKey: config.apiKey)

        do {
            let (data, response) = try await session.data(for: request)
            _ = try ProviderHelpers.validateHTTPResponse(response, data: data)
            return try Self.parseTagsResponse(data)
        } catch {
            throw ProviderHelpers.mapTransportError(error)
        }
    }

    public func testConnection(
        config: AIProviderConfig,
        session: URLSession
    ) async throws -> String {
        let start = ContinuousClock.now
        let models = try await fetchModels(config: config, session: session)
        let ms = ProviderHelpers.latencyMilliseconds(since: start)
        let trimmedModel = config.modelName.trimmingCharacters(in: .whitespacesAndNewlines)

        if !trimmedModel.isEmpty {
            let found = models.contains { $0.id == trimmedModel || $0.id.hasPrefix("\(trimmedModel):") }
            if found {
                return "连接成功（Ollama 已就绪，模型 \(trimmedModel) 可用，\(ms) ms）"
            }
            return "连接成功（Ollama 已就绪，共 \(models.count) 个本地模型，未找到 \(trimmedModel)，\(ms) ms）"
        }
        return "连接成功（Ollama 已就绪，共 \(models.count) 个本地模型，\(ms) ms）"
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
                        throw ScreenMindError.aiConfigurationMissing("未配置 Ollama 模型名称。")
                    }

                    let url = try chatEndpointURL(from: config)
                    var request = URLRequest(url: url, timeoutInterval: config.timeoutSeconds)
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("application/x-ndjson", forHTTPHeaderField: "Accept")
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

                    var lineBytes: [UInt8] = []
                    lineBytes.reserveCapacity(512)
                    var accumulator = OllamaStreamAccumulator()
                    var stopped = false

                    func processBufferedLine() throws -> Bool {
                        var slice = lineBytes
                        if slice.last == 0x0D {
                            slice.removeLast()
                        }
                        lineBytes.removeAll(keepingCapacity: true)
                        guard !slice.isEmpty else { return false }

                        let line = String(decoding: slice, as: UTF8.self)
                        let (events, didFinish) = try accumulator.processLine(line)
                        for event in events {
                            continuation.yield(event)
                        }
                        return didFinish
                    }

                    for try await byte in bytes {
                        try Task.checkCancellation()
                        if byte == 0x0A {
                            if try processBufferedLine() {
                                stopped = true
                                break
                            }
                        } else {
                            lineBytes.append(byte)
                        }
                    }

                    if !stopped {
                        if !lineBytes.isEmpty {
                            stopped = try processBufferedLine()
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

    private func applyAuthHeader(to request: inout URLRequest, apiKey: String?) {
        if let apiKey, !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
    }

    private func normalizedRootURL(from config: AIProviderConfig) throws -> String {
        var base = try ProviderHelpers.normalizedBaseURL(
            from: config.baseURL,
            fallback: config.kind.defaultBaseURL
        )
        for suffix in ["/api/chat", "/api/tags", "/api", "/v1"] {
            if base.hasSuffix(suffix) {
                base = String(base.dropLast(suffix.count))
                break
            }
        }
        return base
    }

    private func tagsEndpointURL(from config: AIProviderConfig) throws -> URL {
        let root = try normalizedRootURL(from: config)
        return try ProviderHelpers.makeURL("\(root)/api/tags")
    }

    private func chatEndpointURL(from config: AIProviderConfig) throws -> URL {
        let root = try normalizedRootURL(from: config)
        return try ProviderHelpers.makeURL("\(root)/api/chat")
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
                var dict: [String: Any] = [
                    "role": "user",
                    "content": message.content
                ]
                if let imagePNGData = message.imagePNGData {
                    dict["images"] = [imagePNGData.base64EncodedString()]
                }
                encodedMessages.append(dict)
            case .assistant:
                var dict: [String: Any] = [
                    "role": "assistant",
                    "content": message.content
                ]
                if !message.toolCalls.isEmpty {
                    dict["tool_calls"] = message.toolCalls.map { call in
                        [
                            "function": [
                                "name": call.name,
                                "arguments": ProviderHelpers.parseJSONObjectOrEmpty(call.argumentsJSON)
                            ] as [String: Any]
                        ] as [String: Any]
                    }
                }
                encodedMessages.append(dict)
            case .tool:
                var dict: [String: Any] = [
                    "role": "tool",
                    "content": message.content
                ]
                if let toolName = message.toolName, !toolName.isEmpty {
                    dict["tool_name"] = toolName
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

    static func parseTagsResponse(_ data: Data) throws -> [AIModelInfo] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ScreenMindError.aiStreamParseFailed("Ollama /api/tags 响应不是有效的 JSON 对象。")
        }
        let items = (root["models"] as? [[String: Any]]) ?? []
        return items.compactMap { item in
            guard let name = (item["name"] as? String) ?? (item["model"] as? String), !name.isEmpty else {
                return nil
            }
            let lowerName = name.lowercased()
            let details = item["details"] as? [String: Any]
            let families = (details?["families"] as? [String])?.map { $0.lowercased() } ?? []
            let family = (details?["family"] as? String)?.lowercased() ?? ""

            let supportsVision = lowerName.contains("vl")
                || lowerName.contains("vision")
                || lowerName.contains("llava")
                || lowerName.contains("minicpm-v")
                || lowerName.contains("gemma3")
                || family.contains("vl")
                || family.contains("clip")
                || families.contains { $0.contains("clip") || $0.contains("vl") || $0.contains("vision") }

            let supportsReasoning = lowerName.contains("r1")
                || lowerName.contains("qwq")
                || lowerName.contains("qwen3")
                || lowerName.contains("thinking")
                || lowerName.contains("reason")

            return AIModelInfo(
                id: name,
                displayName: name,
                capabilities: AIModelCapabilities(
                    supportsVision: supportsVision,
                    supportsReasoning: supportsReasoning,
                    supportsTools: true
                )
            )
        }
    }
}

// MARK: - Ollama NDJSON Accumulator

private struct OllamaStreamAccumulator {
    private var hasEmittedFinished = false
    private var callCounter = 0

    mutating func processLine(_ rawLine: String) throws -> ([ProviderStreamEvent], Bool) {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            return ([], false)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ScreenMindError.aiStreamParseFailed("无法解析 Ollama NDJSON 帧：\(String(trimmed.prefix(120)))")
        }

        if let errorMessage = json["error"] as? String, !errorMessage.isEmpty {
            throw ScreenMindError.aiNetworkFailed(errorMessage)
        }

        var events: [ProviderStreamEvent] = []

        if let message = json["message"] as? [String: Any] {
            if let thinking = message["thinking"] as? String, !thinking.isEmpty {
                events.append(.reasoningDelta(thinking))
            }

            if let content = message["content"] as? String, !content.isEmpty {
                events.append(.textDelta(content))
            }

            if let toolCalls = message["tool_calls"] as? [[String: Any]] {
                for call in toolCalls {
                    guard let function = call["function"] as? [String: Any],
                          let name = function["name"] as? String, !name.isEmpty else {
                        continue
                    }
                    callCounter += 1
                    let callID = (call["id"] as? String) ?? "ollama_call_\(callCounter)"
                    let argsJSON = ProviderHelpers.serializeJSONString(function["arguments"] ?? [String: Any]())
                    events.append(.toolCall(AIToolCallRequest(id: callID, name: name, argumentsJSON: argsJSON)))
                }
            }
        }

        if (json["done"] as? Bool) == true {
            hasEmittedFinished = true
            let doneReason = (json["done_reason"] as? String) ?? "stop"
            events.append(.finished(stopReason: doneReason))
            return (events, true)
        }

        return (events, false)
    }

    mutating func finalize() -> [ProviderStreamEvent] {
        guard !hasEmittedFinished else { return [] }
        hasEmittedFinished = true
        return [.finished(stopReason: nil)]
    }
}
