# ADR-0005：采用「Pi 风格」纯 Swift 6 轻量 AI Harness 与零依赖原生 MCP 客户端

- **状态**：已采纳（经用户确认）
- **日期**：2026-12-15
- **关联模块**：`AIEngine`、`ScreenMindCore`、`ScreenMindApp`

## 上下文
子 PRD 03（双栏 OCR、AI 问答、翻译对照与 MCP 扩展）需要实现：
1. 多模型多模态流式对话（覆盖 OpenAI 兼容 / 本机 LocalProxy `openai/gpt-4o` 推理+多模态、Anthropic Claude、Google Gemini、Ollama）；
2. 双栏翻译对照与联网融合搜索（带 `[1][2]` 引用角标）；
3. MCP 工具扩展（支持 `STDIO` 本地子进程与 `Streamable HTTP / SSE` 远程服务、`mcp.json` 导入、Keychain 托管 Token、只读自动执行与写入工具调用前弹窗确认门禁）。

在技术选型中评估了三类主流方案：
- **A. 直接集成 TypeScript Harness（`@mariozechner/pi-agent-core` + `pi-ai` + `@modelcontextprotocol/sdk`）作为 Bun 编译 Sidecar**
- **B. 纯 Swift 6 复刻 Pi 极简双层架构 + 引入官方 `modelcontextprotocol/swift-sdk`**
- **C. 纯 Swift 6 复刻 Pi 极简双层架构 + 自研轻量原生 MCP JSON-RPC 2.0 客户端（零第三方依赖）**

## 实测证据（本机纯 CLT 环境验证）
在 `.tmp/experiments/mcp-sdk-clt-check/` 中对官方 `modelcontextprotocol/swift-sdk` 做了真实依赖与编译探针，发现两个关键工程事实：
1. `swift-sdk` 即将发布的 `1.0.0-rc.2` 将最低平台提升至 **macOS 15.0+**，与 ScreenMind 承诺的 **macOS 14.0+** 冲突；
2. 即使锁在 `0.12.1`（macOS 13+），其根 `Package.swift` 因包含服务端示例目标，会强制拉取 `apple/swift-nio`、`swift-docc-plugin`、`swift-system`、`swift-log`、`eventsource`（1.0 还增加 `swift-crypto` 与 `Yams`），显著拖慢首次克隆/编译并引入大量与菜单栏客户端无关的传递依赖。

## 决策
采用 **「纯 Swift 6 复刻 Pi 极简双层架构」** 建设 `Sources/AIEngine/`，并在 MCP 协议层默认采用 **零外部依赖的原生 Swift 6 JSON-RPC 2.0 客户端**（保持 `MCPClientManaging` 协议接缝，未来如官方 SDK 拆分轻量化 Client 包且支持目标平台时可无痛替换）：

1. **底层 `ProviderGateway`（对标 `pi-ai`）**：
   - 基于系统原生 `URLSession.bytes` 统一封装 OpenAI Chat Completions（兼容 LocalProxy `reasoning_content` + `tool_calls` + Base64 图片多模态 + `/v1/models`）、Anthropic Messages、Google Gemini、Ollama；
   - 共用一套容错 `SSEParser` 流式解析器。
2. **上层 `AgentLoop`（对标 `pi-agent-core`）**：
   - 约 150–200 行纯 Swift 6 透明事件流状态机（`agentStart` / `turnStart` / `reasoningDelta` / `textDelta` / `toolCallRequested` / `toolResult` / `turnEnd` / `agentEnd`）；
   - 无黑盒提示词注入，通过显式 `ToolApprovalGate` 钩子实现「只读 MCP 自动执行、写入类 MCP 弹窗确认」；
   - `transformContext` 钩子清晰隔离 UI 展示消息与模型上下文消息（适配截图/OCR/剪贴板引用与联网搜索结果注入）。
3. **原生轻量 MCP 客户端（`AIEngine/MCP/`）**：
   - 协议面覆盖 `initialize`、`notifications/initialized`、`tools/list`、`tools/call`；
   - `StdioMCPTransport`：基于 `Foundation.Process` + `Pipe` 换行 JSON-RPC 2.0，退出/超时强制回收子进程组防止孤儿进程；
   - `StreamableHTTPMCPTransport`：基于 `URLSession` + `Mcp-Session-Id` + 复用 `SSEParser`；
   - 兼容标准 `mcp.json` 导入，敏感 Token/Env 全部通过 `KeychainStore` 读写。

## 后果与权衡
- **收益**：
  - 延续 ADR-0001 的 **零第三方依赖纯 SwiftPM 单栈**，Release 成品保持在 `~4–5 MB`、冷启动零额外进程与内存开销；
  - 完全兼容 **macOS 14.0+** 及当前无 `Xcode.app` 的纯 CLT 构建/测试工作流（`./scripts/test.sh`）；
  - 密钥仅在 Swift 同进程直读 Keychain，无跨进程传递面；
  - 全部流式事件、工具门禁与 JSON-RPC 传输均可 100% 本地 Swift Testing 单元测试覆盖。
- **代价与缓解**：
  - 需自行维护约 350 行 MCP JSON-RPC 传输代码与 4 家模型适配器；因对外封装了 `AIProvider` 与 `MCPClientManaging` 协议接缝，且客户端仅需核心 Tools 能力，长期维护成本极低；若未来确有强 Agent 需求，也可按需在接缝后挂载 `pi --mode rpc` 可选扩展。
