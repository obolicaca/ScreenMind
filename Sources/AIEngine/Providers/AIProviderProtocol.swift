import Foundation
import ScreenMindCore

/// Unified Layer-1 provider contract (Pi `pi-ai` equivalent) implemented by each native wire adapter.
public protocol AIProvider: Sendable {
    var supportedKinds: Set<AIProviderKind> { get }

    func fetchModels(
        config: AIProviderConfig,
        session: URLSession
    ) async throws -> [AIModelInfo]

    func testConnection(
        config: AIProviderConfig,
        session: URLSession
    ) async throws -> String

    func streamChat(
        config: AIProviderConfig,
        messages: [AIMessage],
        tools: [MCPToolDefinition],
        session: URLSession
    ) -> AsyncThrowingStream<ProviderStreamEvent, Error>
}

// MARK: - Shared Internal Provider Helpers

enum ProviderHelpers {
    static func normalizedBaseURL(from raw: String, fallback: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let effective = trimmed.isEmpty ? fallback : trimmed
        guard !effective.isEmpty else {
            throw ScreenMindError.aiConfigurationMissing("未配置服务商 Base URL。")
        }
        return effective.replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
    }

    static func makeURL(_ string: String) throws -> URL {
        guard let url = URL(string: string), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw ScreenMindError.aiConfigurationMissing("无效的服务端 URL：\(string)")
        }
        return url
    }

    static func isLocalEndpoint(baseURL: String, kind: AIProviderKind) -> Bool {
        if kind.isLocalByDefault {
            return true
        }
        guard let host = URL(string: baseURL)?.host?.lowercased() else {
            return false
        }
        let cleaned = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return cleaned == "localhost"
            || cleaned == "127.0.0.1"
            || cleaned == "::1"
            || cleaned == "0.0.0.0"
            || cleaned.hasSuffix(".local")
    }

    static func parseToolParametersSchema(_ schemaJSON: String?) -> [String: Any] {
        if let schemaJSON,
           let data = schemaJSON.data(using: .utf8),
           let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return parsed
        }
        return [
            "type": "object",
            "properties": [String: Any]()
        ]
    }

    static func parseJSONObjectOrEmpty(_ rawJSON: String) -> [String: Any] {
        guard let data = rawJSON.data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return parsed
    }

    static func serializeJSONString(_ object: Any) -> String {
        if let str = object as? String {
            return str
        }
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let string = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return string
    }

    static func extractErrorMessage(from data: Data, statusCode: Int) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let errorDict = json["error"] as? [String: Any],
               let message = errorDict["message"] as? String, !message.isEmpty {
                return "HTTP \(statusCode): \(message)"
            }
            if let errorStr = json["error"] as? String, !errorStr.isEmpty {
                return "HTTP \(statusCode): \(errorStr)"
            }
            if let message = json["message"] as? String, !message.isEmpty {
                return "HTTP \(statusCode): \(message)"
            }
            if let detail = json["detail"] as? String, !detail.isEmpty {
                return "HTTP \(statusCode): \(detail)"
            }
        }
        let rawText = String(decoding: data.prefix(512), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawText.isEmpty {
            return "HTTP \(statusCode): \(rawText)"
        }
        return "HTTP \(statusCode)"
    }

    static func validateHTTPResponse(_ response: URLResponse, data: Data) throws -> HTTPURLResponse {
        guard let http = response as? HTTPURLResponse else {
            throw ScreenMindError.aiNetworkFailed("服务端返回了非 HTTP 响应。")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw ScreenMindError.aiNetworkFailed(extractErrorMessage(from: data, statusCode: http.statusCode))
        }
        return http
    }

    static func readErrorBody(from bytes: URLSession.AsyncBytes, maxBytes: Int = 8192) async -> Data {
        var buffer = Data()
        buffer.reserveCapacity(min(maxBytes, 1024))
        do {
            for try await byte in bytes {
                buffer.append(byte)
                if buffer.count >= maxBytes {
                    break
                }
            }
        } catch {
            // Best-effort error body reading.
        }
        return buffer
    }

    static func mapTransportError(_ error: Error) -> Error {
        if error is CancellationError {
            return error
        }
        if let domainError = error as? ScreenMindError {
            return domainError
        }
        if let urlError = error as? URLError, urlError.code == .cancelled {
            return CancellationError()
        }
        return ScreenMindError.aiNetworkFailed(error.localizedDescription)
    }

    static func latencyMilliseconds(since start: ContinuousClock.Instant) -> Int {
        let elapsed = start.duration(to: .now)
        let ms = Int(elapsed.components.seconds * 1000) + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
        return max(1, ms)
    }
}
