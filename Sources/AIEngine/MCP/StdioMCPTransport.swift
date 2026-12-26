import Darwin
import Foundation
import ScreenMindCore

/// Process-wide synchronous teardown registry so `applicationWillTerminate` can deterministically
/// reap all running STDIO MCP child processes before the app exits (`Spec #29`).
public final class StdioMCPProcessRegistry: @unchecked Sendable {
    public static let shared = StdioMCPProcessRegistry()

    private let lock = NSLock()
    private var entries: [ObjectIdentifier: () -> Void] = [:]

    private init() {}

    func register(key: ObjectIdentifier, terminate: @escaping () -> Void) {
        lock.lock()
        entries[key] = terminate
        lock.unlock()
    }

    func unregister(key: ObjectIdentifier) {
        lock.lock()
        entries.removeValue(forKey: key)
        lock.unlock()
    }

    public func terminateAllSynchronously() {
        lock.lock()
        let snapshot = Array(entries.values)
        entries.removeAll()
        lock.unlock()
        for terminate in snapshot {
            terminate()
        }
    }
}

/// Zero-dependency native STDIO MCP JSON-RPC 2.0 transport built on `Foundation.Process` + `Pipe`.
/// Guarantees deterministic child process-group teardown on `disconnect()`, `deinit`, and synchronous app quit.
public actor StdioMCPTransport: MCPTransport {
    private enum ReadEvent: Sendable {
        case line(Data)
        case eof
    }

    private final class LineBufferBox: @unchecked Sendable {
        private let lock = NSLock()
        private var buffer = Data()

        func appendAndDrainLines(_ chunk: Data) -> [Data] {
            lock.lock()
            defer { lock.unlock() }
            buffer.append(chunk)
            var lines: [Data] = []
            while let newlineIndex = buffer.firstIndex(of: 0x0A) {
                var line = buffer.prefix(upTo: newlineIndex)
                if line.last == 0x0D {
                    line = line.dropLast()
                }
                lines.append(Data(line))
                let nextIndex = buffer.index(after: newlineIndex)
                buffer.removeSubrange(buffer.startIndex..<nextIndex)
            }
            return lines
        }

        func flushRemainder() -> Data? {
            lock.lock()
            defer { lock.unlock() }
            guard !buffer.isEmpty else { return nil }
            let remainder = buffer
            buffer.removeAll(keepingCapacity: false)
            return remainder
        }
    }

    private final class StderrBufferBox: @unchecked Sendable {
        private let lock = NSLock()
        private var storage = Data()
        private let maxBytes = 4096

        func append(_ chunk: Data) {
            lock.lock()
            defer { lock.unlock() }
            storage.append(chunk)
            if storage.count > maxBytes {
                storage = storage.suffix(maxBytes)
            }
        }

        func text() -> String {
            lock.lock()
            defer { lock.unlock() }
            return String(decoding: storage, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    /// Holds live `Process` and `Pipe` references so both `disconnect()` and nonisolated `deinit`
    /// can safely terminate and reap the child process without Swift 6 isolation violations.
    private final class ProcessHandleBox: @unchecked Sendable {
        private let lock = NSLock()
        private var process: Process?
        private var stdinPipe: Pipe?
        private var stdoutPipe: Pipe?
        private var stderrPipe: Pipe?
        private var childPID: Int32?

        func store(process: Process, stdin: Pipe, stdout: Pipe, stderr: Pipe) {
            lock.lock()
            self.process = process
            self.stdinPipe = stdin
            self.stdoutPipe = stdout
            self.stderrPipe = stderr
            self.childPID = process.processIdentifier
            lock.unlock()
            StdioMCPProcessRegistry.shared.register(key: ObjectIdentifier(self)) { [weak self] in
                self?.terminateSynchronouslyForDeinit()
            }
        }

        func pid() -> Int32? {
            lock.lock()
            defer { lock.unlock() }
            guard let process, process.isRunning else { return nil }
            return childPID
        }

        func writeToStdin(_ data: Data) throws {
            let handle: FileHandle? = lock.withLock { stdinPipe?.fileHandleForWriting }
            guard let handle else {
                throw ScreenMindError.mcpConnectionFailed("MCP STDIO 进程未运行。")
            }
            try handle.write(contentsOf: data)
        }

        func detach() -> (process: Process?, stdin: Pipe?, stdout: Pipe?, stderr: Pipe?, pid: Int32?) {
            StdioMCPProcessRegistry.shared.unregister(key: ObjectIdentifier(self))
            lock.lock()
            defer { lock.unlock() }
            let snapshot = (process, stdinPipe, stdoutPipe, stderrPipe, childPID)
            process = nil
            stdinPipe = nil
            stdoutPipe = nil
            stderrPipe = nil
            childPID = nil
            return snapshot
        }

        func terminateSynchronouslyForDeinit() {
            let snapshot = detach()
            Self.closePipes(stdin: snapshot.stdin, stdout: snapshot.stdout, stderr: snapshot.stderr)
            guard let process = snapshot.process else { return }
            let pid = snapshot.pid ?? process.processIdentifier
            if process.isRunning {
                Self.sendSignal(SIGTERM, toChildPID: pid)
                let deadline = Date().addingTimeInterval(0.2)
                while process.isRunning && Date() < deadline {
                    usleep(10_000)
                }
                if process.isRunning {
                    Self.sendSignal(SIGKILL, toChildPID: pid)
                }
            }
            process.waitUntilExit()
        }

        static func closePipes(stdin: Pipe?, stdout: Pipe?, stderr: Pipe?) {
            stdout?.fileHandleForReading.readabilityHandler = nil
            stderr?.fileHandleForReading.readabilityHandler = nil
            try? stdin?.fileHandleForWriting.close()
            try? stdout?.fileHandleForReading.close()
            try? stderr?.fileHandleForReading.close()
        }

        static func sendSignal(_ signalNumber: Int32, toChildPID pid: Int32) {
            guard pid > 0 else { return }
            let selfPGID = getpgrp()
            let childPGID = getpgid(pid)
            // Only signal the child's process group when it is genuinely separate from our own group.
            if childPGID > 0 && childPGID == pid && childPGID != selfPGID {
                _ = Darwin.kill(-childPGID, signalNumber)
            }
            _ = Darwin.kill(pid, signalNumber)
        }
    }

    public let serverName: String
    public let command: String
    public let args: [String]
    public let environment: [String: String]
    public let timeoutSeconds: TimeInterval

    private let processBox = ProcessHandleBox()
    private let stderrBox = StderrBufferBox()
    private var readerTask: Task<Void, Never>?
    private var streamContinuation: AsyncStream<ReadEvent>.Continuation?
    private var nextRequestID: Int64 = 0
    private var pendingRequests: [JSONRPCID: CheckedContinuation<JSONValue, Error>] = [:]
    private var isConnected = false

    public init(
        serverName: String,
        command: String,
        args: [String] = [],
        environment: [String: String] = [:],
        timeoutSeconds: TimeInterval = 20
    ) {
        self.serverName = serverName
        self.command = command
        self.args = args
        self.environment = environment
        self.timeoutSeconds = max(0.1, timeoutSeconds)
    }

    deinit {
        readerTask?.cancel()
        processBox.terminateSynchronouslyForDeinit()
    }

    public func activeProcessIdentifier() -> Int32? {
        processBox.pid()
    }

    public func connect() async throws {
        await disconnect()

        let trimmedCommand = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedCommand.isEmpty else {
            throw ScreenMindError.mcpConnectionFailed("MCP STDIO 服务「\(serverName)」未配置启动命令。")
        }

        let process = Process()
        if trimmedCommand.hasPrefix("/") {
            process.executableURL = URL(fileURLWithPath: trimmedCommand)
            process.arguments = args
        } else if trimmedCommand.hasPrefix("~") {
            let expanded = (trimmedCommand as NSString).expandingTildeInPath
            process.executableURL = URL(fileURLWithPath: expanded)
            process.arguments = args
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = [trimmedCommand] + args
        }

        process.environment = Self.buildChildEnvironment(overrides: environment)

        let stdinPipe = Pipe()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        // Prevent SIGPIPE crashes if child closes stdin unexpectedly.
        _ = fcntl(stdinPipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)

        let (stream, continuation) = AsyncStream<ReadEvent>.makeStream()
        self.streamContinuation = continuation
        let lineBuffer = LineBufferBox()
        let stderrBuffer = stderrBox

        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                if let remainder = lineBuffer.flushRemainder() {
                    continuation.yield(.line(remainder))
                }
                continuation.yield(.eof)
                continuation.finish()
                return
            }
            for line in lineBuffer.appendAndDrainLines(data) {
                continuation.yield(.line(line))
            }
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            stderrBuffer.append(data)
        }

        do {
            try process.run()
        } catch {
            ProcessHandleBox.closePipes(stdin: stdinPipe, stdout: stdoutPipe, stderr: stderrPipe)
            continuation.finish()
            throw ScreenMindError.mcpConnectionFailed(
                "启动 MCP 进程失败（\(trimmedCommand)）：\(error.localizedDescription)"
            )
        }

        // Put child into its own process group if possible before exec completes so group teardown isolates descendants.
        let pid = process.processIdentifier
        _ = setpgid(pid, pid)

        processBox.store(process: process, stdin: stdinPipe, stdout: stdoutPipe, stderr: stderrPipe)

        readerTask = Task { [weak self] in
            for await event in stream {
                guard let self else { break }
                await self.handleReadEvent(event)
            }
        }

        do {
            let initID = allocateRequestID()
            let initReq = MCPProtocolCodec.makeInitializeRequest(id: initID)
            _ = try await sendRequest(initReq, requestID: initID)
            try sendNotification(MCPProtocolCodec.makeInitializedNotification())
            isConnected = true
        } catch {
            await disconnect()
            throw error
        }
    }

    public func listTools() async throws -> [MCPToolDefinition] {
        guard isConnected else {
            throw ScreenMindError.mcpConnectionFailed("MCP STDIO 服务「\(serverName)」尚未连接。")
        }

        var collected: [MCPToolDefinition] = []
        var cursor: String?
        let maxPages = 20

        for _ in 0..<maxPages {
            let id = allocateRequestID()
            let request = MCPProtocolCodec.makeToolsListRequest(id: id, cursor: cursor)
            let result = try await sendRequest(request, requestID: id)
            let page = MCPProtocolCodec.parseToolsListResult(result, serverName: serverName)
            collected.append(contentsOf: page.tools)
            guard let nextCursor = page.nextCursor, !nextCursor.isEmpty else {
                break
            }
            cursor = nextCursor
        }

        return collected
    }

    public func callTool(name: String, argumentsJSON: String) async throws -> MCPToolCallResult {
        guard isConnected else {
            throw ScreenMindError.mcpConnectionFailed("MCP STDIO 服务「\(serverName)」尚未连接。")
        }

        let id = allocateRequestID()
        let request = MCPProtocolCodec.makeToolsCallRequest(
            id: id,
            name: name,
            argumentsJSON: argumentsJSON
        )
        do {
            let result = try await sendRequest(request, requestID: id)
            return MCPProtocolCodec.parseToolCallResult(result)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as ScreenMindError {
            throw error
        } catch {
            throw ScreenMindError.mcpToolExecutionFailed(error.localizedDescription)
        }
    }

    public func disconnect() async {
        isConnected = false
        readerTask?.cancel()
        readerTask = nil
        streamContinuation?.finish()
        streamContinuation = nil

        failAllPending(with: ScreenMindError.mcpConnectionFailed("MCP STDIO 连接已断开。"))

        let snapshot = processBox.detach()
        ProcessHandleBox.closePipes(stdin: snapshot.stdin, stdout: snapshot.stdout, stderr: snapshot.stderr)

        guard let process = snapshot.process else { return }
        let pid = snapshot.pid ?? process.processIdentifier

        if process.isRunning {
            ProcessHandleBox.sendSignal(SIGTERM, toChildPID: pid)

            // Allow a brief grace period for clean exit before escalating to SIGKILL.
            for _ in 0..<12 {
                if !process.isRunning {
                    break
                }
                try? await Task.sleep(for: .milliseconds(25))
            }

            if process.isRunning {
                ProcessHandleBox.sendSignal(SIGKILL, toChildPID: pid)
                for _ in 0..<10 {
                    if !process.isRunning {
                        break
                    }
                    try? await Task.sleep(for: .milliseconds(10))
                }
            }
        }

        // Reap the exited/killed child so no zombie PID remains.
        process.waitUntilExit()
    }

    // MARK: - JSON-RPC Framing

    private func allocateRequestID() -> JSONRPCID {
        nextRequestID += 1
        return .int(nextRequestID)
    }

    private func sendNotification(_ request: JSONRPCRequest) throws {
        var payload = try MCPProtocolCodec.encodeCompact(request)
        payload.append(0x0A)
        do {
            try processBox.writeToStdin(payload)
        } catch {
            throw ScreenMindError.mcpConnectionFailed(
                "向 MCP 进程写入通知失败：\(error.localizedDescription)"
            )
        }
    }

    private func sendRequest(_ request: JSONRPCRequest, requestID: JSONRPCID) async throws -> JSONValue {
        try Task.checkCancellation()

        var payload = try MCPProtocolCodec.encodeCompact(request)
        payload.append(0x0A)

        let timeoutDuration = timeoutSeconds
        let timeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(timeoutDuration))
            guard !Task.isCancelled, let self else { return }
            await self.failPending(
                id: requestID,
                error: ScreenMindError.mcpConnectionFailed(
                    "MCP 服务「\(self.serverName)」请求超时（\(String(format: "%.1f", timeoutDuration))s）。"
                )
            )
        }

        defer { timeoutTask.cancel() }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<JSONValue, Error>) in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                pendingRequests[requestID] = continuation
                do {
                    try processBox.writeToStdin(payload)
                } catch {
                    if let pending = pendingRequests.removeValue(forKey: requestID) {
                        pending.resume(throwing: ScreenMindError.mcpConnectionFailed(
                            "向 MCP 服务「\(serverName)」发送请求失败：\(error.localizedDescription)"
                        ))
                    }
                }
            }
        } onCancel: {
            Task { [weak self] in
                await self?.failPending(id: requestID, error: CancellationError())
            }
        }
    }

    private func handleReadEvent(_ event: ReadEvent) {
        switch event {
        case let .line(lineData):
            handleStdoutLine(lineData)
        case .eof:
            isConnected = false
            let stderrSummary = stderrBox.text()
            let detail = stderrSummary.isEmpty
                ? "MCP 服务「\(serverName)」进程已意外退出。"
                : "MCP 服务「\(serverName)」进程已退出：\(stderrSummary)"
            failAllPending(with: ScreenMindError.mcpConnectionFailed(detail))
        }
    }

    private func handleStdoutLine(_ lineData: Data) {
        guard !lineData.isEmpty else { return }
        // Ignore stray non-JSON diagnostic lines emitted to stdout by misbehaving servers.
        let trimmed = String(decoding: lineData, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              let cleanData = trimmed.data(using: .utf8),
              let message = try? JSONDecoder().decode(JSONRPCResponse.self, from: cleanData) else {
            return
        }

        // Handle server-initiated JSON-RPC requests (e.g. ping) so server doesn't stall.
        if let id = message.id, let method = message.method, message.result == nil && message.error == nil {
            handleServerRequest(id: id, method: method)
            return
        }

        guard let id = message.id, let continuation = pendingRequests.removeValue(forKey: id) else {
            return
        }

        if let rpcError = message.error {
            continuation.resume(throwing: ScreenMindError.mcpToolExecutionFailed(
                "[\(rpcError.code)] \(rpcError.message)"
            ))
        } else {
            continuation.resume(returning: message.result ?? .object([:]))
        }
    }

    private func handleServerRequest(id: JSONRPCID, method: String) {
        let reply: JSONRPCResponse
        if method == "ping" {
            reply = JSONRPCResponse(id: id, result: .object([:]))
        } else {
            reply = JSONRPCResponse(
                id: id,
                error: JSONRPCErrorObject(code: -32601, message: "Method not supported by client: \(method)")
            )
        }
        let encoder = JSONEncoder()
        if var data = try? encoder.encode(reply) {
            data.append(0x0A)
            try? processBox.writeToStdin(data)
        }
    }

    private func failPending(id: JSONRPCID, error: Error) {
        if let continuation = pendingRequests.removeValue(forKey: id) {
            continuation.resume(throwing: error)
        }
    }

    private func failAllPending(with error: Error) {
        let remaining = pendingRequests
        pendingRequests.removeAll()
        for (_, continuation) in remaining {
            continuation.resume(throwing: error)
        }
    }

    static func buildChildEnvironment(overrides: [String: String]) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        var candidatePaths: [String] = [
            "/opt/homebrew/bin",
            "/opt/homebrew/sbin",
            "/usr/local/bin",
            "/usr/local/sbin",
            "\(home)/.volta/bin",
            "\(home)/.local/bin",
            "\(home)/.bun/bin",
            "\(home)/.cargo/bin"
        ]

        // Discover latest nvm / fnm Node bin directories so `npx` / `node` resolve when launched from .app bundle.
        let nvmRoot = "\(home)/.nvm/versions/node"
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: nvmRoot) {
            for v in versions.sorted().reversed() {
                candidatePaths.append("\(nvmRoot)/\(v)/bin")
            }
        }
        let fnmRoot = "\(home)/.fnm/node-versions"
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: fnmRoot) {
            for v in versions.sorted().reversed() {
                candidatePaths.append("\(fnmRoot)/\(v)/installation/bin")
            }
        }
        candidatePaths.append(contentsOf: ["/usr/bin", "/bin", "/usr/sbin", "/sbin"])

        let currentPath = env["PATH"] ?? ""
        var segments = currentPath.split(separator: ":").map(String.init)
        for path in candidatePaths where !segments.contains(path) {
            if path.hasPrefix("/usr") || path == "/bin" || path == "/sbin" || FileManager.default.fileExists(atPath: path) {
                segments.append(path)
            }
        }
        env["PATH"] = segments.joined(separator: ":")

        for (key, value) in overrides {
            env[key] = value
        }
        return env
    }
}
