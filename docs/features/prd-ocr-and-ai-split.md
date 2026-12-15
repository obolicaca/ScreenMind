# 子 PRD 03：双栏 OCR 识字、AI 问答、翻译对照与 MCP 扩展

> **所属总纲**：[docs/PRD.md](../PRD.md)  
> **对应模块**：`OCREngine`、`AIEngine`、`ScreenMindStorage`、`ScreenMindApp`  
> **开发阶段**：Phase 2（M1-B 本地 Vision OCR）→ Phase 4（M3 多模型 AI / 翻译 / 联网搜索 / MCP / 抓窗口问 AI）

---

## 1. 模块目标与边界

### 1.1 目标
打通 ScreenMind「所捕获即所问答」的核心智能工作台：
- **1:1 严格等宽双栏窗口（`⇧⌘O`）**：左栏负责高精度离线 OCR 识字、文本清洗、多视图预览与划词搜索；右栏无缝切换「AI 问答」与「翻译对照」；
- **多模型 BYOK 与本地离线模型**：原生支持 Claude / OpenAI / Gemini / OpenAI 兼容端点 / Ollama & LM Studio，全量 SSE 流式输出；
- **联网融合搜索 + MCP 工具扩展**：让 AI 问答既可联网输出带来源角标的实时答案，也能通过 `STDIO` / `Streamable HTTP` 调用外部 MCP 工具；
- **抓取当前活动窗口并问 AI（`⌥⌘A`）**：一键静默抓取前台活跃窗口弹出悬浮 AI 问答卡片，支持无缝展开至双栏完整对话。

### 1.2 范围边界
- 不内置私有云端账号或中转计费；完全 BYOK（Bring Your Own Key）与本地离线优先，密钥仅存 macOS Keychain。

---

## 2. 窗口布局与视觉铁律（`FR-01`）

- **FR-01.1 1:1 严格等宽左右分栏 + 可拖拽中线**：
  - 主窗默认宽 `1080pt`（最小 `920pt`），左栏与右栏初始严格 `50% / 50%` 等宽（各自 `min-width: 430pt`），中间提供 `5pt` 可拖拽竖向分割线（拖动范围 `32%–68%`）。
  - 顶栏（`44pt`）：左侧 macOS 交通灯 + `识别结果` 标题；**正中 2 选 1 等宽分段切换器（`AI 问答 | 翻译对照`）的中缝像素级锁定在下方竖向分割线正上方，拖拽中线时同步平滑跟随**；右侧统一放置 `⚙️ 偏好设置 (⌘,)` 与 `📌 置顶窗口 (Pin)`。
  - 点击右上角 `⚙️` 进入偏好设置时，主窗平滑收敛至 `790pt`（见子 PRD 01），返回识别结果时恢复 `1080pt`。
- **FR-01.2 左右等高单行顶置工具栏**：
  - 左栏与右栏主体内容上方各放置一条完全等高的纯白 `12pt` 圆角单行图标工具栏，使左右主编辑/对话区域顶部 100% 水平对齐。

---

## 3. 左栏：OCR 识别与文本工作台（`FR-02`）

### 3.1 识别引擎双轨能力
- **FR-02.1 默认本地离线 Apple Vision（M1）**：
  - 使用 `VNRecognizeTextRequest`（`recognitionLevel = .accurate`、`usesLanguageCorrection = true`、`automaticallyDetectsLanguage = true`，覆盖简/繁中文、英文、日文、韩文）；
  - 常规屏幕截图识别耗时目标 ≤ `80ms`（Apple Silicon），按设置决定是否自动写入系统剪贴板并同步记录到超级剪贴板。
- **FR-02.2 一键 AI 视觉增强识别（VLM，M3）**：
  - 左栏工具栏最右侧设深墨黑主按钮「AI 增强识别」：将原始裁剪图发送至用户配置的 VLM（Claude / GPT-4o / Gemini 等），精准还原 LaTeX 数学公式、多栏复杂表格、带缩进代码块与手写笔记，并输出干净 Markdown。

### 3.2 左栏单行图标工具栏（全图标化 + 悬停 Tooltip）
1. **视图模式组**：`纯文本` / `Markdown 实时渲染` / `代码块等宽视图`；
2. **文本清洗与辅助组**：`合并段落断行 / 恢复原换行`、`智能清理多余空格`、`字号循环切换`、`系统 TTS 语音朗读`、`页内查找抽屉 (⌘F)`；
3. **原图与重识组**：`展开/折叠原始截图对照抽屉`、`重新框选识别 (⇧⌘O)`；
4. **划词多搜索引擎组**：点击放大镜弹出引擎列表（Google / Bing / 百度 / GitHub / Stack Overflow / 知乎 / Wikipedia + 自定义 URL 模板），优先搜索当前鼠标选中的文本，无选中时取首行关键词；
5. **输出与联动组**：`复制全部 (⌘C)`、`送去右侧翻译`、`送去右侧 AI 问答`、**`导出文本`（双模式：一键存 `~/Documents/ScreenMind/` 或弹出 macOS `NSSavePanel` 另存为 `.md` / `.txt`）**；
6. **AI 增强主按钮**：一键触发 VLM 精校识别。

### 3.3 左栏底部状态条
- 展示：当前引擎与耗时（如 `Vision · 22ms`）、检测语种、实时字符数与行数，以及右侧一键「还原初始识别原文」按钮。

---

## 4. 右栏：AI 问答与翻译对照（`FR-03`）

### 4.1 `AI 问答` 模式
- **FR-03.1 单行顶置工具栏**：
  - 模型选择下拉（动态读取已配置提供商与模型）
  - `AI 联网融合搜索` 开关与配置浮层（Tavily / Perplexity Sonar / Brave Search API / SearXNG / MCP 搜索；开启后回答附带可点击来源引用角标 `[1][2]`）
  - `MCP 工具挂载` 开关与快捷浮层（一键勾选本次对话启用的已连接 MCP 服务器，底部直达设置页 MCP 管理）
  - 图标化快捷指令（`总结要点`、`解释代码`、`诊断报错`、`提取表格`，支持用户在设置/本地表增删改）
  - 会话操作：`复制最新回答`、`重新生成`、`清空对话`
- **FR-03.2 多轮流式对话与轻剪贴板引用**：
  - 基于 `AsyncThrowingStream<AIStreamChunk, Error>` 实时流式渲染 Markdown（标题、列表、表格、带一键复制的代码块）；支持随时停止生成；
  - **追问输入框左侧集成「引用剪贴板历史」轻量图标**：点击向上弹出最近 5 条带来源软件图标的剪贴板记录，点选即插入提问上下文，底部提供「打开完整超级剪贴板」直达第 4 页；
  - 对话上下文自动关联左栏最新 OCR 原文及当前截图附件（多模态）。

### 4.2 `翻译对照` 模式
- **FR-03.1 顶栏切换**：一键切换至翻译单行工具栏——`翻译引擎选择`（大模型翻译 / 轻量接口）、`源语种 ↔ 目标语种` 互换按钮、`翻译风格`（技术文档 / 地道润色 / 学术严谨）、`朗读 / 复制译文 / 重新翻译`。
- **FR-03.2 全高对照体验**：左栏原文编辑或重新框选后支持一键同步重译，支持段落级清晰对照阅读。

---

## 5. MCP 工具扩展与抓当前窗口问 AI（`FR-04`）

- **FR-04.1 MCP 客户端（`AIEngine`）**：
  - 支持 `STDIO`（本地子进程 JSON-RPC）与 `Streamable HTTP / SSE` 远程端点；支持导入标准 `mcp.json`；
  - 环境变量与鉴权 Token 强制托管于 `KeychainStore`；
  - **写入类工具安全门禁**：只读检索工具自动执行；标注或判定为写入/修改/外部副作用的工具调用前弹出原生确认提示，用户确认后方可执行。
- **FR-04.2 抓取当前活动窗口并问 AI（`⌥⌘A` / 菜单栏特色条）**：
  - 通过 `NSWorkspace.shared.frontmostApplication` + `SCShareableContent` 定位前台活动窗口，静默截取该窗口（遵循设置「仅发当前活动窗口」隐私开关）并同步做轻量 Vision OCR；
  - 直接在桌面弹出紧凑悬浮问答卡片（展示已捕获窗口来源与流式回答），并支持点击「展开至双栏问答 ↗」无缝转入第 1 页继续深度多轮追问。

---

## 6. 数据持久化与协议边界

- **本地对话与快捷指令存储**：使用 `ScreenMindStorage` 中的 `ai_conversations`、`ai_messages`、`ai_prompts` 表（见 [ARCHITECTURE.md](../ARCHITECTURE.md) §5.2）。
- **统一 AI 提供商协议**：
  ```swift
  public protocol AIProvider: Sendable {
      var id: String { get }
      func fetchModels() async throws -> [String] // OpenAI 兼容端点支持 GET /v1/models 自动获取模型列表
      func streamChat(
          messages: [AIMessage],
          model: String,
          tools: [MCPToolDefinition]
      ) -> AsyncThrowingStream<AIStreamChunk, Error>
  }
  ```
- **本地联调测试环境约定（开发验证用，不硬编码进正式发行包）**：
  - 本机联调 AI 对话、流式输出、翻译对照、VLM 增强识别与抓窗口多模态问答时，可直接通过「OpenAI 兼容（OpenAI Chat Completions）」接入用户本机 **LocalProxy** 代理：
    - Base URL：`http://127.0.0.1:8000/v1`
    - 推荐多模态/推理联调模型：`openai/gpt-4o`（支持自动拉取 `/v1/models` 模型列表）
    - 联调 API Key 同样在运行时通过 `KeychainStore` 写入（严禁明文硬编码至源码或配置文件）。

---

## 7. 验收标准（Acceptance Criteria）

- [ ] 按 `⇧⌘O` 框选文字后 ≤ `150ms` 内在双栏左栏呈现 Apple Vision 识别结果，顶栏 `AI 问答 | 翻译对照` 中缝与 50% 分割线像素级对齐，拖拽中线时同步跟随。
- [ ] 左栏视图切换（纯文本/Markdown/代码）、合并断行、页内查找（`⌘F`）、原图对照抽屉、划词多搜索引擎跳转、双模式本地导出 `.md/.txt` 全部工作正常。
- [ ] 右栏支持在 OpenAI / Claude / Gemini / OpenAI 兼容 / Ollama 之间切换，流式输出 Markdown 且代码块可一键复制，支持中断生成与重新生成。
- [ ] 追问输入框左侧可弹出最近 5 条带来源图标的剪贴板记录并插入提问；翻译对照模式可正常互译与一键复制。
- [ ] 联网检索开启后输出带来源角标的回答；MCP 写入类工具调用前触发用户确认弹窗。
- [ ] 按 `⌥⌘A` 可静默抓取当前前台活动窗口弹出悬浮 AI 回答，并可一键展开至双栏窗口继续追问。
