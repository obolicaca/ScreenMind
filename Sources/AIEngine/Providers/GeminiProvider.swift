import Foundation
import ScreenMindCore

/// Google Generative Language API (`v1beta/models/{model}:streamGenerateContent?alt=sse`) wire adapter.
/// Supports `inline_data` images, `thought: true` reasoning parts, text parts, and `functionCall` / `functionResponse`.
public struct GeminiProvider: AIProvider {
    public let supportedKinds: Set<AIProviderKind> = [.gemini]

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
        let trimmedModel = normalizedModelID(config.modelName)

        if trimmedModel.isEmpty {
            let models = try await fetchModels(config: config, session: session)
            let ms = ProviderHelpers.latencyMilliseconds(since: start)
            return "连接成功（发现 \(models.count) 个 Gemini 模型，\(ms) ms）"
        }

        let url = try generateContentURL(from: config, model: trimmedModel, streaming: false)
        var request = URLRequest(url: url, timeoutInterval: config.timeoutSeconds)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        applyHeaders(to: &request, apiKey: config.apiKey)

        let payload: [String: Any] = [
            "contents": [
                [
                    "role": "user",
                    "parts": [["text": "ping"]]
                ]
            ],
            "generationConfig": [
                "maxOutputTokens": 1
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
                    let trimmedModel = normalizedModelID(config.modelName)
                    guard !trimmedModel.isEmpty else {
                        throw ScreenMindError.aiConfigurationMissing("未配置 Gemini 模型名称。")
                    }

                    let url = try generateContentURL(from: config, model: trimmedModel, streaming: true)
                    var request = URLRequest(url: url, timeoutInterval: config.timeoutSeconds)
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    applyHeaders(to: &request, apiKey: config.apiKey)
                    request.httpBody = try Self.buildGenerateContentBody(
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
                    var accumulator = GeminiStreamAccumulator()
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
                            let events = try accumulator.processPayload(sseEvent.data)
                            for event in events {
                                continuation.yield(event)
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
        if let apiKey, !apiKey.isEmpty {
            request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        }
    }

    private func normalizedModelID(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("models/") {
            return String(trimmed.dropFirst("models/".count))
        }
        return trimmed
    }

    private func versionedRootURL(from config: AIProviderConfig) throws -> String {
        let base = try ProviderHelpers.normalizedBaseURL(
            from: config.baseURL,
            fallback: config.kind.defaultBaseURL
        )
        if base.hasSuffix("/v1beta") || base.hasSuffix("/v1") {
            return base
        }
        return "\(base)/v1beta"
    }

    private func modelsEndpointURL(from config: AIProviderConfig) throws -> URL {
        let root = try versionedRootURL(from: config)
        return try ProviderHelpers.makeURL("\(root)/models")
    }

    private func generateContentURL(
        from config: AIProviderConfig,
        model: String,
        streaming: Bool
    ) throws -> URL {
        let root = try versionedRootURL(from: config)
        let encodedModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        if streaming {
            return try ProviderHelpers.makeURL("\(root)/models/\(encodedModel):streamGenerateContent?alt=sse")
        }
        return try ProviderHelpers.makeURL("\(root)/models/\(encodedModel):generateContent")
    }

    static func buildGenerateContentBody(
        messages: [AIMessage],
        tools: [MCPToolDefinition]
    ) throws -> Data {
        let systemPrompt = messages
            .filter { $0.role == .system && !$0.content.isEmpty }
            .map(\.content)
            .joined(separator: "\n\n")

        var contents: [[String: Any]] = []

        for message in messages {
            switch message.role {
            case .system:
                continue
            case .user:
                var parts: [[String: Any]] = []
                if let imagePNGData = message.imagePNGData {
                    parts.append([
                        "inline_data": [
                            "mime_type": "image/png",
                            "data": imagePNGData.base64EncodedString()
                        ]
                    ])
                }
                if !message.content.isEmpty || parts.isEmpty {
                    parts.append(["text": message.content])
                }
                contents.append([
                    "role": "user",
                    "parts": parts
                ])
            case .assistant:
                var parts: [[String: Any]] = []
                if !message.content.isEmpty {
                    parts.append(["text": message.content])
                }
                for call in message.toolCalls {
                    parts.append([
                        "functionCall": [
                            "name": call.name,
                            "args": ProviderHelpers.parseJSONObjectOrEmpty(call.argumentsJSON)
                        ] as [String: Any]
                    ])
                }
                if parts.isEmpty {
                    parts.append(["text": ""])
                }
                contents.append([
                    "role": "model",
                    "parts": parts
                ])
            case .tool:
                let responsePart: [String: Any] = [
                    "functionResponse": [
                        "name": message.toolName ?? "tool",
                        "response": [
                            "content": message.content
                        ]
                    ] as [String: Any]
                ]
                contents.append([
                    "role": "user",
                    "parts": [responsePart]
                ])
            }
        }

        var payload: [String: Any] = [
            "contents": contents
        ]

        if !systemPrompt.isEmpty {
            payload["systemInstruction"] = [
                "parts": [["text": systemPrompt]]
            ]
        }

        if !tools.isEmpty {
            let declarations: [[String: Any]] = tools.map { tool in
                [
                    "name": tool.toolName,
                    "description": tool.description,
                    "parameters": ProviderHelpers.parseToolParametersSchema(tool.inputSchemaJSON)
                ]
            }
            payload["tools"] = [
                ["functionDeclarations": declarations]
            ]
        }

        return try JSONSerialization.data(withJSONObject: payload)
    }

    static func parseModelsResponse(_ data: Data) throws -> [AIModelInfo] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ScreenMindError.aiStreamParseFailed("Gemini 模型列表响应格式无效。")
        }
        let items = (root["models"] as? [[String: Any]]) ?? []
        var models: [AIModelInfo] = []

        for item in items {
            if let methods = item["supportedGenerationMethods"] as? [String],
               !methods.contains("generateContent") {
                continue
            }
            guard let rawName = item["name"] as? String, !rawName.isEmpty else { continue }
            let id = rawName.hasPrefix("models/") ? String(rawName.dropFirst("models/".count)) : rawName
            let displayName = (item["displayName"] as? String) ?? id
            let lower = id.lowercased()
            let supportsReasoning = lower.contains("2.5") || lower.contains("thinking") || lower.contains("3")

            models.append(AIModelInfo(
                id: id,
                displayName: displayName,
                capabilities: AIModelCapabilities(
                    supportsVision: true,
                    supportsReasoning: supportsReasoning,
                    supportsTools: true
                )
            ))
        }

        return models
    }
}

// MARK: - Gemini SSE Stream Accumulator

private struct GeminiStreamAccumulator {
    private var lastFinishReason: String?
    private var hasEmittedFinished = false
    private var callCounter = 0

    mutating func processPayload(_ rawData: String) throws -> [ProviderStreamEvent] {
        let trimmed = rawData.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            return []
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ScreenMindError.aiStreamParseFailed("无法解析 Gemini SSE JSON 帧。")
        }

        if let errorDict = json["error"] as? [String: Any] {
            let message = (errorDict["message"] as? String) ?? "Gemini 流式接口返回错误"
            throw ScreenMindError.aiNetworkFailed(message)
        }

        guard let candidates = json["candidates"] as? [[String: Any]], let first = candidates.first else {
            return []
        }

        var events: [ProviderStreamEvent] = []

        if let content = first["content"] as? [String: Any],
           let parts = content["parts"] as? [[String: Any]] {
            for part in parts {
                if let functionCall = part["functionCall"] as? [String: Any],
                   let name = functionCall["name"] as? String, !name.isEmpty {
                    callCounter += 1
                    let callID = (functionCall["id"] as? String) ?? "gemini_call_\(callCounter)"
                    let argsJSON = ProviderHelpers.serializeJSONString(functionCall["args"] ?? [String: Any]())
                    events.append(.toolCall(AIToolCallRequest(id: callID, name: name, argumentsJSON: argsJSON)))
                } else if let text = part["text"] as? String, !text.isEmpty {
                    if (part["thought"] as? Bool) == true {
                        events.append(.reasoningDelta(text))
                    } else {
                        events.append(.textDelta(text))
                    }
                }
            }
        }

        if let finishReason = first["finishReason"] as? String, !finishReason.isEmpty {
            lastFinishReason = finishReason
        }

        return events
    }

    mutating func finalize() -> [ProviderStreamEvent] {
        guard !hasEmittedFinished else { return [] }
        hasEmittedFinished = true
        return [.finished(stopReason: lastFinishReason)]
    }
}
