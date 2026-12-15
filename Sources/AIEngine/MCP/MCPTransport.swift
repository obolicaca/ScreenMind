import Foundation
import ScreenMindCore

/// Unified MCP transport contract implemented by STDIO subprocess and Streamable HTTP/SSE clients.
public protocol MCPTransport: Sendable {
    func connect() async throws
    func listTools() async throws -> [MCPToolDefinition]
    func callTool(name: String, argumentsJSON: String) async throws -> MCPToolCallResult
    func disconnect() async
}

// MARK: - Shared MCP JSON-RPC 2.0 Codec

enum MCPProtocolCodec {
    static let protocolVersion = "2024-11-05"

    static func makeInitializeRequest(id: JSONRPCID) -> JSONRPCRequest {
        JSONRPCRequest(
            id: id,
            method: "initialize",
            params: .object([
                "protocolVersion": .string(protocolVersion),
                "capabilities": .object([:]),
                "clientInfo": .object([
                    "name": .string("ScreenMind"),
                    "version": .string("1.0.0")
                ])
            ])
        )
    }

    static func makeInitializedNotification() -> JSONRPCRequest {
        JSONRPCRequest(
            id: nil,
            method: "notifications/initialized",
            params: nil
        )
    }

    static func makeToolsListRequest(id: JSONRPCID, cursor: String? = nil) -> JSONRPCRequest {
        let params: JSONValue
        if let cursor, !cursor.isEmpty {
            params = .object(["cursor": .string(cursor)])
        } else {
            params = .object([:])
        }
        return JSONRPCRequest(id: id, method: "tools/list", params: params)
    }

    static func makeToolsCallRequest(
        id: JSONRPCID,
        name: String,
        argumentsJSON: String
    ) -> JSONRPCRequest {
        let parsedArgs = parseArgumentsJSON(argumentsJSON)
        return JSONRPCRequest(
            id: id,
            method: "tools/call",
            params: .object([
                "name": .string(name),
                "arguments": parsedArgs
            ])
        )
    }

    static func encodeCompact(_ request: JSONRPCRequest) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(request)
    }

    static func parseArgumentsJSON(_ raw: String) -> JSONValue {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .object = decoded else {
            return .object([:])
        }
        return decoded
    }

    static func parseToolsListResult(
        _ result: JSONValue,
        serverName: String
    ) -> (tools: [MCPToolDefinition], nextCursor: String?) {
        guard let root = result.objectValue else {
            return ([], nil)
        }
        let nextCursor = root["nextCursor"]?.stringValue
        guard let rawTools = root["tools"]?.arrayValue else {
            return ([], nextCursor)
        }

        var definitions: [MCPToolDefinition] = []
        definitions.reserveCapacity(rawTools.count)

        for item in rawTools {
            guard let obj = item.objectValue,
                  let name = obj["name"]?.stringValue,
                  !name.isEmpty else {
                continue
            }
            let description = obj["description"]?.stringValue ?? ""
            let annotations = obj["annotations"]?.objectValue
            let readOnlyHint = annotations?["readOnlyHint"]?.boolValue
            let destructiveHint = annotations?["destructiveHint"]?.boolValue
            let inputSchemaJSON = obj["inputSchema"]?.canonicalJSONString()

            let isMutating = MCPToolSafetyClassifier.isMutatingTool(
                name: name,
                description: description,
                readOnlyHint: readOnlyHint,
                destructiveHint: destructiveHint
            )

            definitions.append(MCPToolDefinition(
                serverName: serverName,
                toolName: name,
                description: description,
                isMutating: isMutating,
                readOnlyHint: readOnlyHint,
                destructiveHint: destructiveHint,
                inputSchemaJSON: inputSchemaJSON
            ))
        }

        return (definitions, nextCursor)
    }

    static func parseToolCallResult(_ result: JSONValue) -> MCPToolCallResult {
        guard let obj = result.objectValue else {
            return MCPToolCallResult(content: result.canonicalJSONString() ?? "", isError: false)
        }

        let isError = obj["isError"]?.boolValue ?? false

        if let contentBlocks = obj["content"]?.arrayValue {
            var parts: [String] = []
            for block in contentBlocks {
                guard let blockObj = block.objectValue else {
                    if let text = block.stringValue {
                        parts.append(text)
                    }
                    continue
                }
                let type = blockObj["type"]?.stringValue ?? ""
                if type == "text", let text = blockObj["text"]?.stringValue {
                    parts.append(text)
                } else if type == "resource", let resource = blockObj["resource"]?.objectValue {
                    if let text = resource["text"]?.stringValue {
                        parts.append(text)
                    } else if let uri = resource["uri"]?.stringValue {
                        parts.append("[resource: \(uri)]")
                    }
                } else if type == "image" {
                    let mime = blockObj["mimeType"]?.stringValue ?? "image"
                    parts.append("[image: \(mime)]")
                } else if let text = blockObj["text"]?.stringValue {
                    parts.append(text)
                } else if let serialized = block.canonicalJSONString() {
                    parts.append(serialized)
                }
            }
            return MCPToolCallResult(content: parts.joined(separator: "\n"), isError: isError)
        }

        if let text = obj["text"]?.stringValue {
            return MCPToolCallResult(content: text, isError: isError)
        }

        return MCPToolCallResult(content: result.canonicalJSONString() ?? "", isError: isError)
    }
}
