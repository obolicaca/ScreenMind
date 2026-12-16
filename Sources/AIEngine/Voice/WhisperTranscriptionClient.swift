import Foundation
import ScreenMindCore

/// Zero-dependency HTTP multipart client for OpenAI-compatible `/audio/transcriptions` endpoints
/// (OpenAI Whisper, Groq Whisper, LocalProxy, local whisper.cpp / faster-whisper servers).
public struct WhisperTranscriptionClient: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Resolves a user-configured Base URL to the `/audio/transcriptions` endpoint URL.
    public static func resolveEndpointURL(baseURL: String) throws -> URL {
        let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let initial = URL(string: trimmed), initial.scheme != nil, initial.host != nil else {
            throw ScreenMindError.voiceInputFailed("Whisper 接口 Base URL 无效，请前往「偏好设置 → 语音输入」检查配置。")
        }

        var normalized = trimmed
        while normalized.hasSuffix("/") {
            normalized.removeLast()
        }

        let lower = normalized.lowercased()
        let finalString: String
        if lower.hasSuffix("/audio/transcriptions") {
            finalString = normalized
        } else if lower.hasSuffix("/v1") || lower.contains("/v1/") {
            finalString = normalized + "/audio/transcriptions"
        } else {
            finalString = normalized + "/v1/audio/transcriptions"
        }

        guard let url = URL(string: finalString) else {
            throw ScreenMindError.voiceInputFailed("无法构造 Whisper 接口地址：\(finalString)")
        }
        return url
    }

    /// Builds a valid `multipart/form-data` payload for `/audio/transcriptions`.
    public static func buildMultipartBody(
        boundary: String,
        audioData: Data,
        filename: String,
        mimeType: String,
        model: String,
        languageCode: String?
    ) -> Data {
        var body = Data()

        func appendField(name: String, value: String) {
            body.append(Data("--\(boundary)\r\n".utf8))
            body.append(Data("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8))
            body.append(Data("\(value)\r\n".utf8))
        }

        appendField(name: "model", value: model)
        appendField(name: "response_format", value: "json")
        if let languageCode, !languageCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            appendField(name: "language", value: languageCode.trimmingCharacters(in: .whitespacesAndNewlines))
        }

        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(audioData)
        body.append(Data("\r\n".utf8))
        body.append(Data("--\(boundary)--\r\n".utf8))
        return body
    }

    /// Parses either `{"text": "..."}` JSON or raw text responses.
    public static func parseTranscriptionResponse(_ data: Data) throws -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let text = json["text"] as? String {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let raw = String(data: data, encoding: .utf8) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !trimmed.hasPrefix("{") {
                return trimmed
            }
        }
        throw ScreenMindError.voiceInputFailed("Whisper 接口返回内容缺少 `text` 字段。")
    }

    /// Uploads a recorded audio file and returns transcribed text.
    public func transcribe(
        audioFileURL: URL,
        baseURL: String,
        model: String,
        apiKey: String?,
        languageCode: String?,
        timeoutSeconds: TimeInterval = 45
    ) async throws -> String {
        let endpoint = try Self.resolveEndpointURL(baseURL: baseURL)
        let audioData: Data
        do {
            audioData = try Data(contentsOf: audioFileURL)
        } catch {
            throw ScreenMindError.voiceInputFailed("读取录音文件失败：\(error.localizedDescription)")
        }

        guard !audioData.isEmpty else {
            throw ScreenMindError.voiceInputFailed("未采集到有效音频数据，请检查麦克风后重试。")
        }

        let trimmedModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedModel.isEmpty else {
            throw ScreenMindError.voiceInputFailed("Whisper 模型名称不能为空（如 whisper-1）。")
        }

        let isLocal = isLoopbackHost(endpoint.host)
        let trimmedKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !isLocal && trimmedKey.isEmpty {
            throw ScreenMindError.voiceInputFailed("远程 Whisper 接口需要配置 API Key，请前往「偏好设置 → 语音输入」或「大模型」设置密钥。")
        }

        let boundary = "ScreenMindBoundary-\(UUID().uuidString)"
        let ext = audioFileURL.pathExtension.lowercased()
        let mimeType = ext == "m4a" ? "audio/mp4" : "audio/wav"
        let filename = ext.isEmpty ? "voice.wav" : "voice.\(ext)"

        let payload = Self.buildMultipartBody(
            boundary: boundary,
            audioData: audioData,
            filename: filename,
            mimeType: mimeType,
            model: trimmedModel,
            languageCode: languageCode
        )

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = timeoutSeconds
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        if !trimmedKey.isEmpty {
            request.setValue("Bearer \(trimmedKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = payload

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ScreenMindError.voiceInputFailed("请求 Whisper 接口失败：\(error.localizedDescription)")
        }

        guard let http = response as? HTTPURLResponse else {
            throw ScreenMindError.voiceInputFailed("Whisper 接口返回了非 HTTP 响应。")
        }

        guard (200..<300).contains(http.statusCode) else {
            let serverDetail = extractErrorDetail(from: data)
            throw ScreenMindError.voiceInputFailed("Whisper 接口 HTTP \(http.statusCode)：\(serverDetail)")
        }

        return try Self.parseTranscriptionResponse(data)
    }

    private func isLoopbackHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return host == "127.0.0.1" || host == "localhost" || host == "::1"
    }

    private func extractErrorDetail(from data: Data) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let err = json["error"] as? [String: Any], let msg = err["message"] as? String {
                return msg
            }
            if let msg = json["message"] as? String {
                return msg
            }
        }
        if let text = String(data: data, encoding: .utf8), !text.isEmpty {
            return String(text.prefix(180))
        }
        return "服务端拒绝请求"
    }
}
