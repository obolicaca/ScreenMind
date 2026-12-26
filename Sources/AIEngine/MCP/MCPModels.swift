import Foundation

public enum MCPTransportKind: String, CaseIterable, Codable, Sendable {
    case stdio
    case streamableHTTP
    case sse

    public var badgeLabel: String {
        switch self {
        case .streamableHTTP: "STREAMABLE-HTTP"
        case .sse: "SSE"
        case .stdio: "STDIO"
        }
    }

    public var protocolChipLabel: String {
        switch self {
        case .streamableHTTP: "streamable-http"
        case .sse: "sse"
        case .stdio: "stdio"
        }
    }
}

public enum MCPAuthMode: String, CaseIterable, Codable, Sendable {
    case none
    case bearerToken = "bearer_token"
    case oauth
}

public struct MCPServerConfig: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public var name: String
    public var transport: MCPTransportKind
    public var commandOrURL: String
    public var args: [String]
    public var nonSecretEnv: [String: String]
    public var secretEnvKeys: [String]
    public var headers: [String: String]
    public var secretHeaderKeys: [String]
    public var authMode: MCPAuthMode
    public var isEnabled: Bool
    public var requiresWriteConfirmation: Bool
    public var lastVerifiedAt: Date?
    public var cachedTools: [MCPToolDefinition]
    public var disabledToolNames: [String]

    public init(
        id: UUID = UUID(),
        name: String,
        transport: MCPTransportKind,
        commandOrURL: String,
        args: [String] = [],
        nonSecretEnv: [String: String] = [:],
        secretEnvKeys: [String] = [],
        headers: [String: String] = [:],
        secretHeaderKeys: [String] = [],
        authMode: MCPAuthMode = .none,
        isEnabled: Bool = true,
        requiresWriteConfirmation: Bool = true,
        lastVerifiedAt: Date? = nil,
        cachedTools: [MCPToolDefinition] = [],
        disabledToolNames: [String] = []
    ) {
        self.id = id
        self.name = name
        self.transport = transport
        self.commandOrURL = commandOrURL
        self.args = args
        self.nonSecretEnv = nonSecretEnv
        self.secretEnvKeys = secretEnvKeys
        self.headers = headers
        self.secretHeaderKeys = secretHeaderKeys
        self.authMode = authMode
        self.isEnabled = isEnabled
        self.requiresWriteConfirmation = requiresWriteConfirmation
        self.lastVerifiedAt = lastVerifiedAt
        self.cachedTools = cachedTools
        self.disabledToolNames = disabledToolNames
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case transport
        case commandOrURL
        case args
        case nonSecretEnv
        case secretEnvKeys
        case headers
        case secretHeaderKeys
        case authMode
        case isEnabled
        case requiresWriteConfirmation
        case lastVerifiedAt
        case cachedTools
        case disabledToolNames
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try container.decode(String.self, forKey: .name)
        self.transport = try container.decode(MCPTransportKind.self, forKey: .transport)
        self.commandOrURL = try container.decode(String.self, forKey: .commandOrURL)
        self.args = try container.decodeIfPresent([String].self, forKey: .args) ?? []
        self.nonSecretEnv = try container.decodeIfPresent([String: String].self, forKey: .nonSecretEnv) ?? [:]
        self.secretEnvKeys = try container.decodeIfPresent([String].self, forKey: .secretEnvKeys) ?? []
        self.headers = try container.decodeIfPresent([String: String].self, forKey: .headers) ?? [:]
        self.secretHeaderKeys = try container.decodeIfPresent([String].self, forKey: .secretHeaderKeys) ?? []
        let decodedAuth = try container.decodeIfPresent(MCPAuthMode.self, forKey: .authMode)
        if let decodedAuth {
            self.authMode = decodedAuth
        } else if self.secretHeaderKeys.contains(where: { $0.caseInsensitiveCompare("Authorization") == .orderedSame }) {
            self.authMode = .bearerToken
        } else {
            self.authMode = .none
        }
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.requiresWriteConfirmation = try container.decodeIfPresent(Bool.self, forKey: .requiresWriteConfirmation) ?? true
        self.lastVerifiedAt = try container.decodeIfPresent(Date.self, forKey: .lastVerifiedAt)
        self.cachedTools = try container.decodeIfPresent([MCPToolDefinition].self, forKey: .cachedTools) ?? []
        self.disabledToolNames = try container.decodeIfPresent([String].self, forKey: .disabledToolNames) ?? []
    }
}

public struct MCPImportPreviewItem: Identifiable, Equatable, Sendable {
    public var id: String { name }
    public let name: String
    public let transport: MCPTransportKind
    public let commandOrURL: String
    public let args: [String]
    public let secretCount: Int
    public let willOverwrite: Bool
    public let authMode: MCPAuthMode

    public init(
        name: String,
        transport: MCPTransportKind,
        commandOrURL: String,
        args: [String],
        secretCount: Int,
        willOverwrite: Bool,
        authMode: MCPAuthMode
    ) {
        self.name = name
        self.transport = transport
        self.commandOrURL = commandOrURL
        self.args = args
        self.secretCount = secretCount
        self.willOverwrite = willOverwrite
        self.authMode = authMode
    }
}

public struct MCPToolDefinition: Identifiable, Equatable, Codable, Sendable {
    public var id: String { "\(serverName)::\(toolName)" }

    public let serverName: String
    public let toolName: String
    public let description: String
    public let isMutating: Bool
    public let readOnlyHint: Bool?
    public let destructiveHint: Bool?
    public let inputSchemaJSON: String?

    public init(
        serverName: String,
        toolName: String,
        description: String,
        isMutating: Bool? = nil,
        readOnlyHint: Bool? = nil,
        destructiveHint: Bool? = nil,
        inputSchemaJSON: String? = nil
    ) {
        self.serverName = serverName
        self.toolName = toolName
        self.description = description
        self.readOnlyHint = readOnlyHint
        self.destructiveHint = destructiveHint
        self.inputSchemaJSON = inputSchemaJSON
        if let explicitMutating = isMutating {
            self.isMutating = explicitMutating
        } else {
            self.isMutating = MCPToolSafetyClassifier.isMutatingTool(
                name: toolName,
                description: description,
                readOnlyHint: readOnlyHint,
                destructiveHint: destructiveHint
            )
        }
    }

    private enum CodingKeys: String, CodingKey {
        case serverName
        case toolName
        case description
        case isMutating
        case readOnlyHint
        case destructiveHint
        case inputSchemaJSON
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let serverName = try container.decode(String.self, forKey: .serverName)
        let toolName = try container.decode(String.self, forKey: .toolName)
        let description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        let readOnlyHint = try container.decodeIfPresent(Bool.self, forKey: .readOnlyHint)
        let destructiveHint = try container.decodeIfPresent(Bool.self, forKey: .destructiveHint)
        let inputSchemaJSON = try container.decodeIfPresent(String.self, forKey: .inputSchemaJSON)
        let explicitMutating = try container.decodeIfPresent(Bool.self, forKey: .isMutating)

        self.init(
            serverName: serverName,
            toolName: toolName,
            description: description,
            isMutating: explicitMutating,
            readOnlyHint: readOnlyHint,
            destructiveHint: destructiveHint,
            inputSchemaJSON: inputSchemaJSON
        )
    }
}

public enum MCPServerConnectionState: Equatable, Sendable {
    case disconnected
    case connecting
    case authenticating
    case connected(toolCount: Int)
    case authRequired(String)
    case failed(String)

    public var isAuthRequired: Bool {
        if case .authRequired = self { return true }
        return false
    }

    public var errorMessage: String? {
        switch self {
        case let .authRequired(msg), let .failed(msg):
            return msg
        default:
            return nil
        }
    }
}

public typealias MCPServerRuntimeStatus = MCPServerConnectionState

public struct MCPToolCallResult: Equatable, Codable, Sendable {
    public let content: String
    public let isError: Bool

    public init(content: String, isError: Bool = false) {
        self.content = content
        self.isError = isError
    }
}

public struct MCPToolApprovalRequest: Identifiable, Equatable, Codable, Sendable {
    public var id: String { "\(serverName)::\(toolName)::\(argumentsJSON)" }

    public let serverName: String
    public let toolName: String
    public let argumentsJSON: String
    public let description: String

    public init(
        serverName: String,
        toolName: String,
        argumentsJSON: String,
        description: String
    ) {
        self.serverName = serverName
        self.toolName = toolName
        self.argumentsJSON = argumentsJSON
        self.description = description
    }
}

// MARK: - Swift 6 Sendable JSON Value & JSON-RPC 2.0 Wire Models

public enum JSONValue: Equatable, Codable, Sendable {
    case null
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let boolValue = try? container.decode(Bool.self) {
            self = .bool(boolValue)
        } else if let intValue = try? container.decode(Int64.self) {
            self = .int(intValue)
        } else if let doubleValue = try? container.decode(Double.self) {
            self = .double(doubleValue)
        } else if let stringValue = try? container.decode(String.self) {
            self = .string(stringValue)
        } else if let arrayValue = try? container.decode([JSONValue].self) {
            self = .array(arrayValue)
        } else if let objectValue = try? container.decode([String: JSONValue].self) {
            self = .object(objectValue)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case let .bool(value):
            try container.encode(value)
        case let .int(value):
            try container.encode(value)
        case let .double(value):
            try container.encode(value)
        case let .string(value):
            try container.encode(value)
        case let .array(value):
            try container.encode(value)
        case let .object(value):
            try container.encode(value)
        }
    }

    public var stringValue: String? {
        if case let .string(value) = self { return value }
        return nil
    }

    public var boolValue: Bool? {
        if case let .bool(value) = self { return value }
        return nil
    }

    public var intValue: Int64? {
        if case let .int(value) = self { return value }
        return nil
    }

    public var objectValue: [String: JSONValue]? {
        if case let .object(value) = self { return value }
        return nil
    }

    public var arrayValue: [JSONValue]? {
        if case let .array(value) = self { return value }
        return nil
    }

    public func canonicalJSONString() -> String? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

public enum JSONRPCID: Hashable, Equatable, Codable, Sendable {
    case int(Int64)
    case string(String)

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let intValue = try? container.decode(Int64.self) {
            self = .int(intValue)
        } else if let stringValue = try? container.decode(String.self) {
            self = .string(stringValue)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid JSON-RPC id")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .int(value):
            try container.encode(value)
        case let .string(value):
            try container.encode(value)
        }
    }
}

public struct JSONRPCRequest: Equatable, Codable, Sendable {
    public let jsonrpc: String
    public let id: JSONRPCID?
    public let method: String
    public let params: JSONValue?

    public init(
        id: JSONRPCID? = nil,
        method: String,
        params: JSONValue? = nil
    ) {
        self.jsonrpc = "2.0"
        self.id = id
        self.method = method
        self.params = params
    }
}

public struct JSONRPCErrorObject: Equatable, Codable, Sendable {
    public let code: Int
    public let message: String
    public let data: JSONValue?

    public init(code: Int, message: String, data: JSONValue? = nil) {
        self.code = code
        self.message = message
        self.data = data
    }
}

public struct JSONRPCResponse: Equatable, Codable, Sendable {
    public let jsonrpc: String?
    public let id: JSONRPCID?
    public let result: JSONValue?
    public let error: JSONRPCErrorObject?
    public let method: String?
    public let params: JSONValue?

    public init(
        jsonrpc: String? = "2.0",
        id: JSONRPCID? = nil,
        result: JSONValue? = nil,
        error: JSONRPCErrorObject? = nil,
        method: String? = nil,
        params: JSONValue? = nil
    ) {
        self.jsonrpc = jsonrpc
        self.id = id
        self.result = result
        self.error = error
        self.method = method
        self.params = params
    }
}
