# Issue 04: Zero-Dependency Native MCP Client & Pi-Style AgentLoop

Status: ready-for-agent
Spec: .scratch/sub-prd-03-ocr-ai-mcp/spec.md
Blocked by: 03

## Scope
- `AIEngine/MCP/`:
  - `MCPModels.swift`: JSON-RPC 2.0 request/response/notification types, `MCPServerConfig` (with `args`, `nonSecretEnv`, `secretEnvKeys`, `headers`, `secretHeaderKeys`, `transport`, `isEnabled`, `requiresWriteConfirmation`), `MCPToolDefinition` (with `inputSchemaJSON`, `readOnlyHint`, `destructiveHint`, `isMutating`), `MCPServerRuntimeStatus`.
  - `MCPToolSafetyClassifier.swift`: Classifies tools as read-only vs mutating using MCP annotations (`readOnlyHint == false`, `destructiveHint == true`) + verb heuristics (`write`, `create`, `update`, `delete`, `remove`, `edit`, `post`, `send`, `run`, `exec`, `commit`, `push`, etc.).
  - `MCPConfigStore.swift`: Persists non-secret server definitions to `~/Library/Application Support/ScreenMind/mcp-servers.json`; imports standard Claude Desktop / Cursor `mcp.json` (`mcpServers` dict supporting `command`+`args`+`env` and `url`+`headers`); automatically detects secret keys (`KEY`/`TOKEN`/`SECRET`/`PASSWORD`/`AUTH`) and moves their values exclusively to `KeychainStore`, injecting them back at runtime.
  - `StdioMCPTransport.swift`: `Foundation.Process` + `Pipe` newline-delimited JSON-RPC 2.0 client (`initialize`, `notifications/initialized`, `tools/list`, `tools/call`) with request timeouts and process-group teardown (`setpgid` / `kill(-pgid, SIGTERM/SIGKILL)`) so zero orphan/zombie processes remain on disconnect, cancel, or app exit.
  - `StreamableHTTPMCPTransport.swift`: `URLSession` JSON-RPC 2.0 POST client with `Mcp-Session-Id` header persistence and dual JSON / `text/event-stream` SSE response parsing (reusing `SSEParser`).
  - `MCPClientManager.swift`: Actor managing configured server lifecycle, connect/disconnect, cached tool registry, namespaced tool routing, and graceful `shutdownAll()`.
- `AIEngine/Agent/`:
  - `AgentEvents.swift` & `AgentLoop.swift`: Pi-style transparent async event stream state machine (`agentStart`, `turnStart`, `webSearchStart`, `webSearchCompleted`, `reasoningDelta`, `textDelta`, `toolCallRequested`, `toolApprovalRequired`, `toolExecutionFinished`, `turnEnd`, `agentEnd`), `transformContext` hook, bounded turns (max 8), cooperative `Task` cancellation, and explicit `ToolApprovalGate` (auto-run read-only MCP tools; invoke approval closure for mutating tools when `confirmBeforeWriteMCPTool` is enabled; pass structured denial back to model if rejected).
  - `TranslationService.swift`: Streaming bilingual/multi-language translation with style presets (`技术文档 · 精准直白`, `地道润色 · 自然流畅`, `学术严谨 · 专业规范`) and language swap.
  - `VLMOCRService.swift`: Streaming high-precision vision OCR prompt (LaTeX formulas, complex tables, code blocks -> clean Markdown) via `ProviderGateway`.
- `AIEngine/AIEngine.swift`: Clean high-level `AIEngineService` facade exposing model fetching, connection testing, streaming agent chat, translation, VLM OCR, and MCP lifecycle.

## Testing Seam (TDD)
- `AIEngineTests`:
  - `MCPConfigStore` standard `mcp.json` import + secret stripping into isolated temporary Keychain service + persistence round-trip.
  - Real subprocess `StdioMCPTransport` test (launching an inline `/usr/bin/python3` or `/bin/sh` JSON-RPC echo/mock MCP server): verifies `initialize` -> `tools/list` -> `tools/call` -> `disconnect` leaves zero live child PID.
  - `StreamableHTTPMCPTransport` test via `URLProtocol` for both JSON and SSE responses + `Mcp-Session-Id` propagation.
  - `AgentLoop` tests: read-only tool auto-executes and completes turn 2; write tool triggers `ToolApprovalGate` (denied -> tool skipped & denial returned to model; approved -> tool executes & turn 2 completes); task cancellation stops stream cleanly.
