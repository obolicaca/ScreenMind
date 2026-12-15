# Spec: 子 PRD 03 完整闭环 — 双栏离线/VLM OCR、Pi 风格纯 Swift 6 多模态 AI 问答、翻译对照、联网检索、MCP 扩展与抓窗口问 AI

Status: ready-for-agent
Spec-ID: sub-prd-03-ocr-ai-mcp
Related-PRD: docs/features/prd-ocr-and-ai-split.md
Related-ADRs: ADR-0001, ADR-0002, ADR-0003, ADR-0004, ADR-0005

---

## Problem Statement

在完成菜单栏壳层（子 PRD 01）与截图/标注/贴图（子 PRD 02）之后，ScreenMind 已经打通了「所见即所捕获」的前半程，但用户捕获屏幕内容后的核心消费闭环仍然断裂：

1. **无法毫秒级提取屏幕文字并高效二次加工**：用户在阅读论文 PDF、报错日志、加密网页、视频画面或图片文档时，截完图仍需要手动抄写或借助外部工具做 OCR，且常规 OCR 产出的文本常带有断行碎裂、多余空格、缺少 Markdown/代码视图与快捷搜索出口的问题。
2. **截图/文字与 AI 理解割裂**：用户想基于刚截取的画面、代码报错或当前正在看的软件窗口向大模型提问或翻译时，必须反复经历「截图 → 切浏览器 → 粘贴图片 → 打提示词 → 切回原软件」的高摩擦流程，且很多模型中转/本地代理（如本机 LocalProxy、Ollama、Claude、OpenAI、Gemini）难以在统一原生界面里无缝切换并流式展示思考过程。
3. **AI 缺少实时外部知识与受控工具执行能力**：面对最新 API 变更、报错排查或本地笔记/仓库查询，纯离线大模型容易产生幻觉；而市面上重型 Agent 往往黑盒注入提示词、体积动辄上百 MB（Node/Electron Sidecar），或缺少对写入类工具的安全审批门禁。

---

## Solution

在保持 ScreenMind **~4–5 MB 极致小巧、零第三方依赖、纯 Swift 6 原生 macOS 菜单栏应用**的前提下，一次性完整交付子 PRD 03 的端到端智能工作台，包含五大协同体验：

1. **毫秒级双轨 OCR 与 1:1 严格等宽双栏工作台（`⇧⌘O` 及截图/贴图联动直达）**：
   - 复用子 PRD 02 已落地的全屏多屏选区与窗口吸附能力，框选后在 ≤ 150ms 内通过 Apple Vision 离线引擎完成中/英/日/韩文字识别并打开严格 50%/50% 等宽双栏主窗（支持 32%–68% 拖拽中线，顶栏 `AI 问答 | 翻译对照` 分段器中缝像素级锁死在分割线正上方并同步跟随）；
   - 左栏提供纯文本 / Markdown 渲染 / 代码块三视图、合并断行/恢复换行、清理空格、字号切换、系统 TTS 朗读、页内查找（`⌘F`）、原图对照抽屉、划词多搜索引擎直达、双模式导出（`.md` / `.txt`），以及一键升级 **VLM 视觉增强识别** 精准还原公式/表格/代码；
   - 顶栏与菜单栏/设置页联动，支持点击齿轮平滑切换设置并在返回时恢复窗口宽度。
2. **「Pi 风格」纯 Swift 6 极简双层 AI Harness（遵循 ADR-0005）**：
   - 底层 **`ProviderGateway`（对标 `pi-ai`）** 基于原生 `URLSession.bytes` + 通用容错 `SSEParser`，统一支持 OpenAI Chat Completions（完美适配本机 **LocalProxy** `http://127.0.0.1:8000/v1` + `openai/gpt-4o` 推理+多模态、DeepSeek、OpenRouter）、Anthropic Claude、Google Gemini、Ollama 与 LM Studio，并支持 `GET /v1/models` 自动拉取模型列表与真实连通性测试；
   - 上层 **`AgentLoop`（对标 `pi-agent-core`）** 作为透明事件流状态机（发出推理增量 `reasoningDelta`、正文增量 `textDelta`、工具调用请求、工具执行结果、轮次与结束事件），零黑盒提示词注入，内置可中断取消与显式上下文装配钩子。
3. **右栏双模式：多模态流式 AI 问答 & 全高翻译对照**：
   - **AI 问答模式**：实时流式渲染思考链（可折叠）与 Markdown（标题、列表、表格、带一键复制的代码块）、快捷指令栏（总结要点/解释代码/诊断报错/提取表格，支持持久化自定义）、重新生成/停止/清空，以及追问输入框左侧「引用剪贴板历史（最近 5 条）」轻量入口；
   - **翻译对照模式**：一键切换翻译引擎、源/目标语种互换、翻译风格（技术文档/地道润色/学术严谨）、一键重译、朗读与复制译文。
4. **联网融合检索 + 零依赖原生 MCP 客户端与写入确认门禁**：
   - 支持 Tavily / Perplexity Sonar / Brave Search API / SearXNG（及经由已启用 MCP 搜索）实时检索，将检索摘要注入模型上下文并在回答末尾渲染可点击来源引用角标 `[1][2]`；
   - 原生实现零外部依赖 JSON-RPC 2.0 MCP 客户端，同时支持 **`STDIO` 本地子进程**（带超时与退出强回收防孤儿进程）与 **`Streamable HTTP / SSE`** 远程服务、兼容导入标准 `mcp.json`、敏感 Token/环境变量强制托管 macOS Keychain，并通过显式审批门禁做到 **只读工具自动执行、写入/副作用工具调用前弹窗确认**。
5. **抓取当前活动窗口并问 AI（`⌥⌘A` / 菜单栏特色条）**：
   - 静默捕获当前前台活跃窗口（遵循「仅发当前活动窗口」隐私开关）并同步执行本地 Vision OCR，直接在桌面弹出紧凑悬浮流式 AI 问答卡片，支持随时点击「展开至双栏问答 ↗」无损承接全部上下文与历史消息进入双栏主窗继续深挖。

---

## User Stories

### A. 触发入口、双栏布局与窗口交互
1. 作为 macOS 效率用户，我希望按下全局快捷键 `⇧⌘O` 或点击菜单栏「OCR 与翻译」时立即进入熟悉的多屏框选界面，以便无需学习第二套选区交互即可截取任意屏幕文字。
2. 作为截图/贴图用户，我希望在截图工具条或贴图右键点击「OCR」或「问 AI」时直接携带当前 2x Retina 合成图进入双栏工作台（分别聚焦左栏 OCR 或右栏 AI），以便无需重复框选即可衔接问答。
3. 作为双栏工作台用户，我希望主窗默认以 `1080pt`（最小 `920pt`）严格 50% / 50% 左右等宽展开，且左栏与右栏顶置单行工具栏高度完全一致，以便阅读原文与 AI/译文时视线水平对齐无视觉干扰。
4. 作为双栏工作台用户，我希望顶栏正中的 `AI 问答 | 翻译对照` 二选一分段器中缝像素级锁死在下方竖向分割线正上方，并在我左右拖拽中线（`32%–68%` 范围内）时同步平滑跟随，以便界面比例始终协调。
5. 作为桌面多任务用户，我希望双栏窗口右上角提供 `⚙️ 偏好设置 (⌘,)` 与 `📌 置顶窗口` 按钮，以便随时将问答窗置顶在 IDE 或浏览器旁对照参考。
6. 作为偏好设置用户，我希望双栏窗口完整响应「苹果极简黑白灰」与「柑橘冰霜」双主题配色 Token，所有右边缘弹出浮层均向左展开防裁切，以便视觉风格全应用统一。

### B. 左栏离线 OCR、VLM 增强与文本加工
7. 作为隐私敏感用户，我希望 `⇧⌘O` 框选后默认在本地完全离线调用 Apple Vision（支持简/繁中文、英文、日文、韩文自动检测）并于 ≤ 150ms 内呈现识别结果，以便无需联网或消耗 Token 即可极速提取文字。
8. 作为高频复制用户，我希望开启「识别完成后自动复制到剪贴板」时，Vision OCR 出字后自动写入系统剪贴板并记录入剪贴板接缝，以便直接去目标软件按 `⌘V` 粘贴。
9. 作为阅读 PDF/代码截图的用户，我希望在左栏一键切换「纯文本 / Markdown 渲染 / 代码块等宽」三种视图，以便按内容类型获得最清晰的阅读与编辑体验。
10. 作为处理断行论文截图的用户，我希望点击「合并段落断行 / 恢复原换行」与「智能清理多余空格」快速规整 OCR 文本，并随时可通过底部「还原初始识别原文」撤销手工修改。
11. 作为长文本校对用户，我希望使用页内查找抽屉（`⌘F`）高亮并跳转匹配关键词、循环调节字号、以及调用 macOS 原生系统 TTS 朗读当前文本。
12. 作为需要核对识别准确度的用户，我希望一键展开/折叠「原始截图对照抽屉」在左栏内比对原图，或点击「重新框选识别 (`⇧⌘O`)」立即重抓新区域更新识别结果。
13. 作为需要查资料的用户，我希望在左栏划选关键词（未划选时自动取首行关键词）后点击放大镜，一键跳转 Google / Bing / 百度 / GitHub / Stack Overflow / 知乎 / 维基百科或自定义 URL 模板搜索。
14. 作为文档归档用户，我希望左栏「导出文本」遵循全站双模式导出规范——支持一键存至默认目录（`~/Documents/ScreenMind/` 或用户自定义目录）或通过 `▾` / 弹窗模式唤起原生 `NSSavePanel` 另存为 `.md` 或 `.txt`。
15. 作为处理复杂公式、多栏表格或手写笔记的用户，我希望点击左栏深墨黑主按钮「AI 增强识别（VLM）」，将当前原始截图发给已配置的多模态模型（如 `openai/gpt-4o` / Claude / GPT-4o / Gemini）精校为干净 Markdown 并流式回填至左栏，同时在底部状态条清晰标明当前引擎与耗时。

### C. 右栏 Pi 风格多模态流式 AI 问答与持久化
16. 作为 BYOK 用户，我希望在右栏顶栏下拉动态切换 OpenAI 兼容（含本机 LocalProxy `http://127.0.0.1:8000/v1`）、Anthropic Claude、Google Gemini、OpenAI、Ollama、LM Studio 及其模型，并支持在设置页点击「自动获取模型（`GET /v1/models`）」与「真实测试连通性」。
17. 作为推理模型用户（如 `openai/gpt-4o` / DeepSeek-R1 / Claude Thinking），我希望流式回答能清晰区分并可折叠展示模型的思考过程（`reasoningDelta`）与正式回答正文（`textDelta`），且随时可以点击停止按钮中断生成。
18. 作为开发与学习用户，我希望 AI 回答支持原生 Markdown 渲染（标题、粗斜体、列表、表格、引用块及带语言标识与一键复制按钮的代码块），并支持复制最新回答、重新生成与清空当前对话。
19. 作为截图/OCR 问答用户，我希望右栏每次发送提问时自动携带左栏最新编辑后的 OCR 文本以及当前关联截图（当所选模型支持多模态时），以便不用重复粘贴就能直接追问细节。
20. 作为高频场景用户，我希望通过右栏单行快捷指令按钮一键触发「总结要点」「解释代码」「诊断报错」「提取表格」，并能在本地 SQLite 中持久化自定义或修改快捷指令。
21. 作为上下文复用用户，我希望点击追问输入框左侧的「引用剪贴板历史」图标，向上弹出最近 5 条带来源应用图标的剪贴板记录，点选即插入提问上下文，且底部可直达超级剪贴板入口。
22. 作为长期知识沉淀用户，我希望所有 AI 对话会话、消息正文、附件元信息及联网引用角标均通过 `ScreenMindStorage` 落盘至 SQLite3 WAL 数据库，并可在历史会话间回看或删除。

### D. 右栏双栏翻译对照
23. 作为双语阅读与写作用户，我希望点击顶栏「翻译对照」无缝切换右栏为全高译文区，选择翻译引擎（默认走当前大模型）、互换「源语种 ↔ 目标语种」、切换「技术文档 / 地道润色 / 学术严谨」翻译风格，流式生成段落清晰的高质量译文。
24. 作为反复校译用户，我希望在左栏修改原文、合并断行或点击「送去右侧翻译」后可一键触发重新翻译，并支持对译文执行系统朗读与一键复制。

### E. 联网融合检索与零依赖原生 MCP 工具扩展
25. 作为需要最新事实答案的用户，我希望在右栏一键开启「AI 联网融合搜索」（支持 Tavily / Perplexity Sonar / Brave Search API / SearXNG 及通过已启用 MCP 搜索），模型基于实时检索结果作答并在回答末尾展示可点击跳转原网页的来源引用角标 `[1][2]`。
26. 作为效率工具进阶用户，我希望在「偏好设置 → MCP 扩展」中可视化添加、启停、编辑或一键导入标准 `mcp.json`（同时支持 `STDIO` 本地子进程和 `Streamable HTTP / SSE` 远程服务），且所有 MCP 鉴权 Token 与敏感环境变量仅存入 macOS Keychain。
27. 作为右栏对话用户，我希望通过右栏「MCP 工具挂载」快捷开关与浮层，灵活勾选本次对话允许启用的已连接 MCP 服务器，并能实时在对话流中看到工具调用状态与结果摘要。
28. 作为安全敏感用户，我希望当模型尝试调用只读检索类 MCP 工具时自动执行无打扰，而当模型尝试调用被标注或判定为写入/修改/删除/外部副作用的 MCP 工具时，在执行前弹出原生 macOS 确认弹窗展示工具名、所属服务器与完整 JSON 参数，仅在我明确允许后才执行，拒绝则将拒绝原因安全回传模型。
29. 作为系统稳定性敏感用户，我希望当对话取消、超时或 ScreenMind 退出时，所有 `STDIO` MCP 子进程组被彻底清理回收，绝不残留僵尸/孤儿进程。

### F. 抓取当前活动窗口并问 AI（`⌥⌘A`）
30. 作为桌面高频用户，我希望在任何软件中按下 `⌥⌘A` 或点击菜单栏特色条「抓取当前窗口并问 AI」时，ScreenMind 静默捕获当前前台活动窗口（遵循「仅发当前活动窗口」隐私策略）并同步做轻量 Vision OCR，直接在鼠标/窗口旁弹出紧凑悬浮 AI 问答卡片。
31. 作为悬浮问答用户，我希望在紧凑卡片中看到已捕获窗口来源与微缩预览、选择快捷指令或直接输入问题获得流式多模态回答，并可随时点击「展开至双栏问答 ↗」将原图、OCR 原文与已有对话无缝迁移至完整 `1080pt` 双栏工作台继续深入追问。

### G. 安全、环境隔离与降级容错
32. 作为普通终端用户，我希望本机联调默认端点（LocalProxy `http://127.0.0.1:8000/v1`）仅在 `DEBUG` 调试构建下自动预填，正式 `Release` 构建默认空白并清晰引导配置 Keychain 密钥，避免打向不存在的本地端口；同时无 API Key、断网、MCP 启动失败或搜索超时时都能收到清晰中文可读错误与恢复建议，绝不卡死或静默吞错。

---

## Implementation Decisions

### 1. 模块边界与依赖方向（严格遵守 ADR-0003 & ADR-0005）
- **`ScreenMindCore`**：
  - 保留并完善 `AppSettings` / `SettingsStore`：补充 `#if DEBUG` 与 `Release` 的默认端点/模型隔离（遵循 ADR-0004）；新增搜索引擎自定义模板、翻译源/目标语言与默认风格、联网搜索开关与 SearXNG Base URL、MCP 非敏感配置路径约定；在 `ScreenMindError` 中补充 AI 网络/鉴权/流解析、联网检索、MCP 握手与工具执行错误分支。
  - `KeychainStore` 扩展支持按 MCP 服务器名称存取多组敏感环境变量/Bearer Token（仍 100% 走 `Security.framework`，绝不落盘明文）。
- **`OCREngine`（保持 100% 离线零网络依赖）**：
  - 实现基于 Apple `Vision` 框架（`VNRecognizeTextRequest`，`.accurate` 级别、语言自动检测 + `preferredLanguages` 覆盖简繁中/英/日/韩）的本地高精度异步识别，返回文本、识别耗时（ms）、主检测语种与带行坐标的块结果；
  - 新增纯函数文本清洗管线 `OCRTextProcessor`：智能段落断行合并（区分中英文无缝拼接与空格拼接、保留列表项/代码块/标题空行结构）、多余空白规整、以及用于划词搜索的关键词抽取与多引擎 URL 模板构造器；
  - **严格维持依赖纯净度**：移除此前骨架中 `OCRRecognizing.recognizeWithVLM` 对网络/AI 的语义耦合，VLM 视觉增强由 `AIEngine` 提供专用视觉识别方法并由 `AppCoordinator` 编排回填左栏（防止 `ClipboardEngine → OCREngine` 传递污染）。
- **`ScreenMindStorage`（落地 SQLite3 WAL 持久化引擎，遵循 ADR-0002）**：
  - 实现完整的 `SQLite3` C API 封装（WAL 模式、`PRAGMA foreign_keys = ON`、`PRAGMA synchronous = NORMAL`）与基于 `PRAGMA user_version` 的事务化线性迁移器（v1 基线一次性建好 `clipboard_items` + `clipboard_fts` (`trigram`) + 同步触发器 + `ai_conversations` + `ai_messages` + `ai_prompts` 五张完整表，保证后续子 PRD 04 零迁移破坏！）；
  - 实现 `ai_conversations`、`ai_messages`（含 `attachments_json` 与 `citations_json`）、`ai_prompts`（预置 4 条内置快捷指令：总结要点/解释代码/诊断报错/提取表格）的完整 CRUD，同时落地基础 `clipboard_items` 写入与最近 N 条查询（供子 PRD 03 轻剪贴板引用与截图入库闭环立即生效，完整剪贴板监听与浮窗留给子 PRD 04）；
  - 实现 `~/Library/Application Support/ScreenMind/media/ai/` 截图附件原子落盘与关联会话级联清理。
- **`AIEngine`（「Pi 风格」纯 Swift 6 零第三方依赖双层架构，遵循 ADR-0005）**：
  - **Layer 1 — `ProviderGateway`（对标 `pi-ai`）**：
    - 统一 `AIProvider` 协议与 `AIProviderRequest` / `AIModelCapabilities`（支持 `supportsVision`、`supportsReasoning`、`supportsTools`）；
    - 共用零依赖 `SSEParser`（支持跨 chunk 拆包缓冲、`\r\n` 与 `\n` 兼容、`data: [DONE]` 与多行事件帧）；
    - 实现 4 套真实原生适配器（均使用 `URLSession.bytes` 并支持 `Task` 协作取消）：
      1. `OpenAICompatibleProvider`：覆盖 OpenAI 官方、本机 **LocalProxy（`http://127.0.0.1:8000/v1`）**、DeepSeek、OpenRouter、LM Studio；完整支持 `GET /v1/models` 模型拉取、多模态 `image_url`（`data:image/png;base64,...`）、`reasoning_content` / `reasoning` 字段实时提取为 `reasoningDelta`、以及流式 `tool_calls` 增量拼装；
      2. `AnthropicProvider`：覆盖 Claude Messages API（`x-api-key`、`anthropic-version`、多模态 base64 `image` 块、`thinking_delta` + `text_delta`、`tool_use` 块解析）；
      3. `GeminiProvider`：覆盖 Google Generative Language `streamGenerateContent?alt=sse`（`inline_data` 图片、`thought` 块与 `functionCall` 解析）；
      4. `OllamaProvider`：覆盖本地 `/api/tags` 模型拉取与 `/api/chat` NDJSON 流式多模态/工具响应。
  - **Layer 2 — `AgentLoop`（对标 `pi-agent-core`）**：
    - 透明异步事件流状态机（单次运行有最大工具轮次上限如 `8` 轮防死循环）：
      ```text
      agentStart
        → turnStart(turnIndex)
        → [可选] webSearchStart → webSearchCompleted(citations)
        → modelStream: reasoningDelta(String) | textDelta(String) | toolCallAssembled(ToolCallRequest)
        → 若有 toolCalls:
             对每个 toolCall:
               - 只读工具 → 自动放行
               - 写入/副作用工具 → 挂起等待 ToolApprovalGate(request) -> Bool
               - 允许 → 执行 MCP / 工具并产出 toolExecutionEnd(result)
               - 拒绝 → 回填结构化拒绝消息给模型
             进入下一 turnStart 直到模型不再请求工具
        → turnEnd
      → agentEnd(finalMessage, citations)
      ```
    - 内置 `transformContext` 钩子：在发送给模型前透明组装系统角色、左栏 OCR 原文、截图多模态附件、剪贴板引用片段、以及联网搜索注入片段，不塞任何隐蔽指令；
    - 专门封装 `TranslationService`（构建风格化对照翻译 Prompt 走流式输出）与 `VLMOCRService`（构建无废话高精度 Markdown/LaTeX/表格视觉还原 Prompt）。
  - **Layer 3 — 联网搜索聚合器（`WebSearchService`）**：
    - 统一 `WebSearchProvider` 协议，实现 Tavily、Perplexity Sonar、Brave Search API、SearXNG 四种原生 `URLSession` 适配器，以及通过已启用 MCP 搜索工具的适配路径；返回结构化 `[SearchCitation]`（`index`、`title`、`url`、`snippet`），注入模型上下文并回传 UI 渲染可点击 `[1][2]` 角标。
  - **Layer 4 — 零依赖原生 MCP 客户端（`MCPClientManager`）**：
    - 严格遵守 JSON-RPC 2.0 规范（`initialize` → `notifications/initialized` → `tools/list` → `tools/call`）；
    - `StdioMCPTransport`：基于 `Foundation.Process` + `Pipe` 行分隔 JSON-RPC 通信，启动独立进程组并注册超时与退出清理钩子，应用关闭或服务器停用时强制回收全部子进程；
    - `StreamableHTTPMCPTransport`：基于 `URLSession` HTTP POST + `Mcp-Session-Id` 追踪，兼容纯 JSON 响应与 `text/event-stream` SSE 响应（复用 `SSEParser`）；
    - **配置与安全**：非敏感服务器清单持久化至 `~/Library/Application Support/ScreenMind/mcp-servers.json`，支持导入标准 Claude Desktop / Cursor `mcp.json` 格式；导入时自动识别含 `KEY` / `TOKEN` / `SECRET` / `PASSWORD` / `AUTH` 键名的环境变量或 Header，剥离后转存入 `KeychainStore` 并在运行时动态注入；
    - **写入工具判定规则**：同时支持 MCP 工具注解（`annotations.readOnlyHint == false` / `destructiveHint == true`）与名称启发式白/黑名单（如包含 `write` / `create` / `update` / `delete` / `remove` / `edit` / `post` / `send` / `run` / `exec` / `commit` / `push` 等动词），并受全局设置 `confirmBeforeWriteMCPTool` 开关控制。
- **`ScreenMindApp`（UI 壳层与协调器）**：
  - **1:1 等宽双栏主窗（`OCRAISplitWindowController`）**：
    - `NSWindow`（默认 `1080 × 700pt`，最小 `920 × 560pt`，支持记忆窗口几何尺寸）；
    - 自定义单行 `44pt` 顶栏 + 可拖拽分割线（`splitRatio` 范围 `0.32...0.68`，初始严格 `0.50`），顶栏 `AI 问答 | 翻译对照` 分段器中心点实时绑定 `splitRatio * windowWidth`，实现像素级中轴对齐且拖拽实时跟随；
    - 右上角固定 `⚙️ 偏好设置 (⌘,)` 与 `📌 置顶窗口`（切换 `.floating` / `.normal`）；
    - 左栏与右栏各自拥有完全等高（`38pt`）的单行圆角工具条，使主文本区与对话/译文区 100% 顶边水平对齐；
    - 所有靠右按钮的 Popover / 下拉菜单右对齐向左展开，杜绝越界裁切；
    - 实现轻量原生 SwiftUI Markdown 渲染视图（支持标题、段落、行内代码、无序/有序列表、表格、带语言标签与一键复制的等宽代码块、以及可折叠思考过程块）。
  - **紧凑悬浮抓窗口问 AI 卡片（`ActiveWindowAIPanel`）**：
    - `NSPanel`（`.floating`、圆角 `16pt`、宽 `440pt`、高度随流式回复自适应上限 `560pt`），展示来源应用名与微缩窗口图、4 枚高频快捷指令、流式问答与追问输入框，顶栏提供「展开至双栏问答 ↗」一键无损升级至双栏主窗。
  - **设置页真实联调升级（`SettingsWindowView`）**：
    - 升级「大模型」页：接入真实的「自动获取模型列表（`/v1/models`）」与「测试连通性」、API Key 状态回显；
    - 升级「MCP 扩展」页：新增服务器列表（连接状态圆点、启停开关、已发现工具数量、删除）、新增/编辑表单、以及一键「导入 `mcp.json`…」文件选择入口；
    - 升级「搜索与联网」页：补充 SearXNG URL 配置与划词自定义搜索引擎模板列表；
    - 升级「OCR 与翻译」页：补充默认翻译目标语言与翻译风格选择。
  - **跨模块协调升级（`AppCoordinator`）**：
    - `⇧⌘O`：复用 `CaptureService` + `SelectionOverlayController`（新增 `.ocrCapture` 轻量选区模式：框选松手即刻截取并关闭选区，无需多点一次 `✓`！），随后调用 `OCREngine.recognizeLocal` 打开双栏主窗；
    - 截图工具条与贴图右键的「OCR / 问 AI」：彻底替换当前 stub，真实携带 2x 合成图进入双栏主窗（分别聚焦左栏 OCR 或自动触发右栏 AI 问答）；
    - `⌥⌘A`（非聚焦贴图时）：调用已就绪的 `CaptureService.captureFrontmostWindow()` + 轻量 Vision OCR，弹出 `ActiveWindowAIPanel`。

### 2. 数据结构与 Schema 决策
- `ScreenMindStorage` v1 Schema 与 [docs/architecture/data-model.md](../../docs/architecture/data-model.md) 保持 100% 一致，新增核心领域 DTO：
  - `AIConversationRecord`、`AIMessageRecord`（含 `reasoningContent` 可选持久化在 `attachments_json` 或正文结构化元数据中，确保历史回看完整保留思考过程与引用角标）、`AIPromptTemplate`；
  - `AgentEvent`（对标 `pi-agent-core`）：`agentStart` / `turnStart` / `webSearchCompleted` / `reasoningDelta` / `textDelta` / `toolCallRequested` / `toolApprovalRequired` / `toolExecutionFinished` / `turnEnd` / `agentEnd`。

### 3. 本机 LocalProxy 联调策略（遵循 ADR-0004）
- 保持 `DEBUG` 构建下 `AppSettings` 自动预填 `http://127.0.0.1:8000/v1` + `openai/gpt-4o`、`Release` 构建默认空白（严格用 `#if DEBUG` 隔离）；
- 在功能实现验收阶段，除离线自动化测试外，还将通过真实网络请求直连您本机运行的 **LocalProxy**（`http://127.0.0.1:8000/v1`，API Key 运行时走 `KeychainStore` 不入代码）验证 `/v1/models` 自动拉取、流式思考+正文输出、截图多模态问答、VLM 精校与翻译对照！

---

## Testing Decisions

### 好测试的原则
- **只测公共接缝的外部行为，不测私有实现细节**；预期值来自独立事实来源（协议规范、真实样例图像、明确手算结果），杜绝同义反复断言；
- 全部测试使用 Swift 6 原生 `Testing` 框架（`@Suite` / `@Test` / `#expect`），通过既有 `./scripts/test.sh` 在纯 Command Line Tools 环境下秒级运行，延续 `CaptureEngineTests` 的高质量先例。

### 核心测试接缝（5 个高阶接缝，最小化测试面）
1. **`OCRRecognizing` + `OCRTextProcessor` 接缝（`OCREngineTests`）**：
   - 合成清晰中英文 PNG 测试图，真实调用 Apple Vision 离线识别，验证准确出字、耗时与语种检测；
   - 测试段落断行合并（中文无空格拼接、英文补空格、保留代码块与列表空行、恢复原文）、多余空格清理、划词搜索 URL 模板编码。
2. **`AIEngine` — `ProviderGateway` + `SSEParser` + `AgentLoop` 接缝（`AIEngineTests`）**：
   - 使用 `URLProtocol` Mock 传输层，喂入真实格式的跨 chunk 拆包 SSE 数据流，端到端验证：
     - OpenAI 兼容（含 LocalProxy `reasoning_content` + `text_delta` + 流式 `tool_calls` 增量拼装 + `/v1/models` 解析）；
     - Anthropic Messages（`thinking_delta` + `text_delta` + `tool_use`）；
     - Gemini SSE 与 Ollama NDJSON；
   - 端到端测试 `AgentLoop`：只读 MCP 工具自动执行并回喂模型完成第二轮输出；写入类 MCP 工具触发 `ToolApprovalGate`——用户「拒绝」时不执行且模型收到拒绝结果、用户「允许」时正常执行并继续循环；取消 `Task` 时立即中止流式任务；
   - 测试 `WebSearchService` 响应解析与 `[1][2]` 引用角标生成。
3. **`MCPClientManaging` 接缝（`AIEngineTests`）**：
   - 测试标准 `mcp.json` 导入解析与敏感 Key 自动剥离转存 `KeychainStore`（使用独立临时测试 Service 名避免污染用户正式钥匙串）；
   - 通过本机极简子进程脚本运行真实 `StdioMCPTransport` JSON-RPC 2.0 握手（`initialize` → `tools/list` → `tools/call`），并验证断开后子进程彻底退出无残留；
   - 通过 `URLProtocol` Mock 验证 `StreamableHTTPMCPTransport` 的 JSON 与 SSE 双响应模式及 `Mcp-Session-Id` 传递。
4. **`StorageManaging` 接缝（`ScreenMindStorageTests`）**：
   - 使用临时路径 SQLite 数据库验证 `PRAGMA user_version` 迁移、WAL 开启、内置快捷指令种子、`ai_conversations` / `ai_messages` 读写与 `ON DELETE CASCADE` 级联删除、以及 `clipboard_items` + `FTS5` 触发器基础写入与检索。
5. **本机 LocalProxy 实机集成验证（开发验收期，不写入固定 CI 单测）**：
   - 直连 `http://127.0.0.1:8000/v1` 验证 `/v1/models` 拉取与 `openai/gpt-4o` 真实多模态流式问答、推理链与 VLM 精校；
   - 执行 `./scripts/test.sh` 全量回归 + `./scripts/bundle-app.sh release` 打包至 `.output/ScreenMind.app` + 实机启动冒烟测试。

---

## Out of Scope

以下内容明确不在本 Spec 范围内，留待对应后续子 PRD 完成：
1. **超级剪贴板独立浮窗与后台剪贴板轮询守护（子 PRD 04 / Phase 3）**：本次仅落地 SQLite v1 表结构与右栏输入框的轻量 5 条剪贴板引用弹窗（优先读取已有存储记录及当前系统剪贴板），完整的 `0.35s` 轮询、密码管理器黑名单过滤、图片后台 OCR 队列与 `480pt / 960pt` 独立剪贴板窗口归属子 PRD 04。
2. **屏幕录制、多段拼接与视频/GIF 编码（子 PRD 05 / Phase 5）**：保持现有选区直传接缝不变。
3. **Node / Bun Sidecar 或外部 SwiftPM 第三方依赖**：按 ADR-0005 坚持零外部包、纯 Swift 6 实现；`pi --mode rpc` 外部扩展保留协议扩展位，不纳入本次实现。
4. **私有云端账号、登录同步与计费系统**：坚持 100% 本地优先与 BYOK。
5. **多语言国际化和 Sparkle 自动更新**：归属 C 级远期能力。

---

## Further Notes

- **为何合并实施 Phase 2C + Phase 4**：用户明确指示一次性完整交付子 PRD 03 全部能力（含 OCR、双栏主窗、Pi 风格 AI、翻译、联网、MCP 与抓窗口问 AI），一次成型避免双栏主窗右栏先做壳再大改的返工成本，同时顺势把 `ScreenMindStorage` v1 SQLite 底座建牢，使下一个阶段（子 PRD 04 超级剪贴板）可以直接复用成熟数据库层，整体推进更快更稳。
- **性能与内存底线**：Apple Vision 离线识别目标 ≤ 80ms（含选区关闭到双栏出字 ≤ 150ms）；所有网络流与子进程 I/O 均运行于非主线程 `actor` / 异步任务，主线程仅负责高频节流后的 UI 状态更新，保持 60fps 流畅滚动。
- **建议实现任务拆解方向（待您确认 Spec 与测试接缝后即可进入 `/implement`）**：
  - `T1`：`ScreenMindCore` 配置/密钥/错误扩展（含 `#if DEBUG` LocalProxy 隔离）+ `ScreenMindStorage` SQLite3 WAL v1 迁移与 AI/剪贴板持久化
  - `T2`：`OCREngine` Apple Vision 离线识别 + 文本清洗管线 + 多搜索引擎 URL 构造 + 单测
  - `T3`：`AIEngine` Layer 1（`SSEParser` + OpenAI 兼容/LocalProxy、Claude、Gemini、Ollama 适配器）+ `WebSearchService` + 单测
  - `T4`：`AIEngine` Layer 4 零依赖原生 MCP 客户端（`STDIO` + `Streamable HTTP` + `mcp.json` 导入 + Keychain 敏感剥离）+ Layer 2 Pi 风格 `AgentLoop`（含写入确认门禁、翻译、VLM 服务）+ 单测
  - `T5`：`ScreenMindApp` 1:1 严格等宽可拖拽双栏主窗 + 中轴锁死顶栏 + 左栏全套 OCR 工具栏/原图抽屉/查找/双模式导出
  - `T6`：`ScreenMindApp` 右栏流式 Markdown/思考链 AI 问答 + 轻剪贴板引用 + 联网/MCP 浮层 + 写入确认弹窗 + 翻译对照模式 + 设置页升级（模型拉取/连通性/MCP `mcp.json` 管理）
  - `T7`：`⌥⌘A` 紧凑悬浮抓窗口问 AI 卡片 + `AppCoordinator` 全链路联动（`⇧⌘O` 选区直识、截图/贴图直达 OCR/AI）+ 本机 LocalProxy 实测 + 双轴 Code Review + Release 打包输出 `.output/ScreenMind.app`
