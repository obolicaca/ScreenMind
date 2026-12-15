# ScreenMind 依赖驱动开发路线图（Development Roadmap）

> **状态**：待评审确认（与 [系统总架构](ARCHITECTURE.md)、[产品总纲](PRD.md) 及 5 份子 PRD 严格对齐）  
> **排期原则**：不机械按 PRD 编号顺排，而是综合**核心业务闭环验证、公共能力依赖、技术风险前置、可独立测试性与返工成本最小化**制定阶段顺序。当前细粒度勾选进度见 [TASKS.md](TASKS.md)。

---

## 1. 功能依赖拓扑图（Feature Dependencies）

```mermaid
flowchart LR
    P1["Phase 1 (M1-A)\n基础底座 + 菜单栏 + 10项设置\n(子 PRD 01)"]
    P2A["Phase 2A (M1-B1)\n多屏截图选区 + 窗口吸附 + 贴图 Pin\n(子 PRD 02 核心)"]
    P2B["Phase 2B (M1-B2)\n双层矢量标注 + Space 原地编辑 + 右键菜单\n(子 PRD 02 完整)"]
    P2C["Phase 2C (M1-C)\nApple Vision 离线 OCR + 1:1 双栏左栏\n(子 PRD 03 前半)"]
    P3["Phase 3 (M2)\nSQLite FTS5 + 超级剪贴板 + 后台图片 OCR\n(子 PRD 04)"]
    P4A["Phase 4A (M3-A)\n多模型 SSE(LocalProxy 实测) + 双栏 AI/翻译 + 抓窗口 AI\n(子 PRD 03 核心 AI)"]
    P4B["Phase 4B (M3-B)\n联网融合搜索 + MCP 工具扩展 + VLM 精校\n(子 PRD 03 完整)"]
    P5A["Phase 5A (M4-A)\nSCStream 区域/全屏录屏 + 音频 + 回放剪辑\n(子 PRD 05 核心)"]
    P5B["Phase 5B (M4-B)\n多段拼接 + GIF/MP4 导出 + 删除 + DMG 分发\n(子 PRD 05 完整)"]

    P1 --> P2A
    P1 --> P2C
    P2A --> P2B
    P2A --> P2C
    P1 --> P3
    P2C --> P3
    P2A -.->|"✓ 截图入库"| P3
    P1 --> P4A
    P2C --> P4A
    P3 -.->|"轻引用/多选问 AI"| P4A
    P4A --> P4B
    P1 --> P5A
    P2A -.->|"截图直达录屏"| P5A
    P5A --> P5B
```

### 为什么按此顺序推进？
1. **先打通 `ScreenMindCore` 底座（Phase 1）**：主题、热键、Keychain、权限、双模式导出是所有 5 个子 PRD 的共同前置依赖，必须最先就位避免返工。
2. **先做 Vision 本地 OCR 与截图核心（Phase 2）**：`ClipboardEngine` 依赖 `OCREngine` 实现图片后台 OCR，且截图 + OCR 即可形成首个高频日常可用的闭环，同时尽早暴露 `ScreenCaptureKit` 多屏坐标与权限风险。
3. **在 AI 之前完成超级剪贴板（Phase 3）**：让「截图/OCR → 入库剪贴板 → 剪贴板引用/多选送入 AI」的数据底座就绪，且本地 FTS5 零外部网络依赖、极易独立验收。
4. **集中攻坚 AI / 翻译 / 联网 / MCP（Phase 4）**：利用本机 **LocalProxy**（`http://127.0.0.1:8000/v1` / `openai/gpt-4o`）一次性把流式对话、多模态识图、VLM 精校、抓窗口问 AI 与 MCP 全链路打通。
5. **最后收官屏幕录制与分发（Phase 5）**：音视频采集、多段拼接与硬件编码属于独立且计算密集型子域，放在最后可复用前面沉淀的全部公共壳层（1:1 双栏、中轴分段器、双模式导出、截图直录、剪贴板入库）。

---

## 2. 分阶段开发计划（含大子 PRD 拆分）

### Phase 1（M1-A）：全局底座、菜单栏面板与 10 项偏好设置 *(骨架已完成，待评审确认)*
1. **阶段目标**：搭建可编译打包运行的 `LSUIElement` 菜单栏应用框架，完成全部 A 级公共能力与全引擎协议接缝预留。
2. **对应子 PRD**：[子 PRD 01](features/prd-menubar-and-settings.md)
3. **前置依赖**：无（M0 工程基线已完成）。
4. **需要实现的功能**：`18pt` 模板图标 + `312pt` Control Center `NSPopover`、双主题与 G1/S3 图标联动、`790pt` 10 项分组偏好设置、Carbon 全局热键中心、`KeychainStore`、`PermissionChecker`、`ExportDestinationManager`、6 大底层引擎接口预留；评审确认后补齐 `AppLogger`、`#if DEBUG` 环境隔离与静态 `AppIcon.icns`。
5. **涉及公共能力**：A 级全部公共基础设施。
6. **预计涉及模块**：`ScreenMindCore`、`ScreenMindApp` 及 6 个底层 Target 接口文件。
7. **验收标准**：`swift build` 与 `./scripts/bundle-app.sh` 零错误通过；菜单栏弹出无重复项；偏好设置 10 项顺序准确、主题切换联动图标、Keychain 读写正常、默认导出目录可弹窗更改与重置。
8. **潜在风险**：ad-hoc 重签导致系统权限提示重复出现；`Carbon` 热键与其他常用工具冲突时需给出提示。
9. **完成后可运行效果**：可启动常驻菜单栏的真实 `.app`，全局快捷键与面板按钮均可响应并唤出设置或模块预留浮窗。

---

### Phase 2（M1-B / M1-C）：截图选区、双层标注、无边框贴图 + 本地离线 OCR
> 因「子 PRD 02」体量较大，拆分为 **2A（捕获与贴图骨架）→ 2B（完整矢量标注与右键菜单）→ 2C（本地 Vision OCR 双栏左栏）** 三个可独立验收的子阶段：

#### Phase 2A：多屏选区覆盖层、窗口吸附与基础无边框贴图
1. **阶段目标**：打通 `ScreenCaptureKit` 截屏全链路，尽早验证多显示器、Retina 缩放与权限引导。
2. **对应子 PRD**：[子 PRD 02](features/prd-screenshot-and-pin.md)（§3.1、§3.3 基础部分）
3. **前置依赖**：Phase 1（`HotKeyManager`、`PermissionChecker`、`ExportDestinationManager`）。
4. **需要实现的功能**：全屏透明无边框选区 `NSPanel`、窗口 z-order 自动吸附高亮、8 控制点缩放与尺寸气泡、像素放大镜与取色（`C` 复制、`⌃⌘C`）、重复上次选区（`⌃⇧⌘A`）、基础无边框 `PinnedImageWindow`（拖拽、滚轮缩放、双击关闭、`⌥⌘P` 显隐）、复制与双模式本地保存（默认目录 / `NSSavePanel`）。
5. **涉及公共能力**：`PermissionChecker`、`ExportDestinationManager`、公共 Toast。
6. **预计涉及模块**：`CaptureEngine`、`ScreenMindApp`（`Overlay/`、`Pin/`、`Shared/`）。
7. **验收标准**：`⇧⌘A` ≤ 120ms 弹出选区，可准确吸附窗口、复制、双模式保存、贴图置顶并滚轮缩放。
8. **潜在风险**：多显示器不同 DPI/负坐标映射偏差；全屏应用 Space 下覆盖层层级问题（需 `canJoinAllSpaces` + `fullScreenAuxiliary`）。
9. **完成后可运行效果**：日常可用的极速截图 + 贴图工具，支持双模式本地保存。

#### Phase 2B：Snipaste 双层矢量标注工具条、`Space` 原地编辑与右键菜单
1. **阶段目标**：补齐完整高质感标注体验与贴图专业右键交互。
2. **对应子 PRD**：[子 PRD 02](features/prd-screenshot-and-pin.md)（§3.2、§3.3 完整部分）
3. **前置依赖**：Phase 2A。
4. **需要实现的功能**：8 种标注工具（合并形状、合并直线/箭头、画笔、荧光笔、`CIGaussianBlur` 毛玻璃高斯模糊、步骤序号标、原地行内文字、双模式黑墨橡皮擦 `8px` 默认）、单圆点滚轮防抖指示器、调色板弹出器、矢量暂态二次编辑与 `⌘Z/⇧⌘Z` 撤销栈、2x Retina 合成、`✓` 同时贴图+复制、贴图 `Space` 原地无遮罩二次标注、5 组级联右键上下文菜单。
5. **涉及公共能力**：主题 Token、右对齐 Tooltip/Popover 壳层。
6. **预计涉及模块**：`CaptureEngine`、`ScreenMindApp`。
7. **验收标准**：高斯模糊无灰块、局部擦除不伤底图、触控板滚轮调粗细无抖动、`Space` 原地标注无全屏暗色遮罩。
8. **潜在风险**：矢量图层 + `CIGaussianBlur` 实时重绘在 4K/5K 屏上的帧率控制（需离屏缓存背景模糊图）。
9. **完成后可运行效果**：完整达到 Snipaste Pro 级别的原生截图、标注与桌面贴图体验。

#### Phase 2C：Apple Vision 离线 OCR 与 1:1 等宽双栏主窗（左栏 + 右栏壳层）
1. **阶段目标**：交付毫秒级离线 OCR 并建立 1:1 等宽双栏窗口壳层（供 Phase 3/4 直接复用）。
2. **对应子 PRD**：[子 PRD 03](features/prd-ocr-and-ai-split.md)（§2、§3 本地部分）
3. **前置依赖**：Phase 2A（复用框选能力）。
4. **需要实现的功能**：`OCREngine` `VNRecognizeTextRequest`（多语种离线识别 + 智能断行合并纯函数）、1:1 等宽可拖拽双栏窗口（顶栏 `AI 问答 | 翻译对照` 中缝像素级锁定 50% 分割线并随拖拽跟随）、左栏单行工具条（视图切换、合并断行、页内查找 `⌘F`、原图对照抽屉、划词多搜索引擎直达、复制与双模式导出 `.md/.txt`）、截图工具条「OCR」直达联动。
5. **涉及公共能力**：公共单行顶栏 + 中轴对齐分段器组件、`ExportDestinationManager`。
6. **预计涉及模块**：`OCREngine`、`ScreenMindApp`（`OCRWindow/`、`Shared/`）。
7. **验收标准**：`⇧⌘O` 框选后 ≤ 150ms 出字，双栏比例与中轴对齐严格准确，双模式导出 `.md/.txt` 可用。
8. **潜在风险**：极小字号/暗底截图识别精度偏低（通过预处理放大优化）。
9. **完成后可运行效果**：M1 完整里程碑达成——截图/标注/贴图 + 离线 OCR 全部日常可用。

---

### Phase 3（M2）：SQLite FTS5 与超级剪贴板隐私记忆库
1. **阶段目标**：落盘本地持久化与 FTS5 搜索引擎，交付 Maccy 风格可折叠/展开超级剪贴板与图片后台 OCR 闭环。
2. **对应子 PRD**：[子 PRD 04](features/prd-super-clipboard.md)
3. **前置依赖**：Phase 1（权限/配置）、Phase 2C（`OCREngine` 离线识字）。
4. **需要实现的功能**：`ScreenMindStorage` SQLite3 WAL + `PRAGMA user_version` 迁移 + FTS5（`trigram` + 短词 `LIKE` 降级）+ 同步触发器 + 媒体落盘与 6 小时定时清理器；`ClipboardEngine` `0.35s` 轮询监听、密码管理器隐私过滤、SHA-256 去重与 `copy_count` 累加、低优先级单并发图片后台 OCR 队列、模拟 `⌘V` 粘贴（无辅助功能优雅降级）；`480pt` 默认折叠 ↔ `⌘I` / 顶栏 `[◫]` 展开 `960pt` 1:1 等宽双栏浮窗（全条目来源软件图标、左键单击即自动复制、Maccy 来源元信息卡、多选清空/一键清空）；打通截图 `✓` / `⌘C` 自动入库闭环。
5. **涉及公共能力**：`StorageManaging`、后台清理调度器、权限降级提示。
6. **预计涉及模块**：`ScreenMindStorage`、`ClipboardEngine`、`ScreenMindApp`（`Clipboard/`）。
7. **验收标准**：1Password 等密码管理器零入库；复制截图后 2 秒内可用图内中英文词秒搜命中；单击复制实时累加 `copy_count` 与刷新时间；展开/折叠左栏宽度零跳动。
8. **潜在风险**：大体积图片连续复制导致内存峰值（需流式压缩落盘 + 限制并发 OCR 为 1）；辅助功能未授权时需确保绝不崩溃且清晰提示降级。
9. **完成后可运行效果**：完整的本地知识记忆库，文字与截图全部秒级检索复用。

---

### Phase 4（M3）：多模型 AI 问答、双栏翻译、联网检索与 MCP 扩展
> 按核心链路与扩展能力拆分为 **4A（核心 AI/翻译/抓窗口 + LocalProxy 实测）→ 4B（联网融合搜索 + MCP + VLM 精校）**：

#### Phase 4A：统一 AI 流式引擎、双栏问答/翻译与抓当前窗口问 AI
1. **阶段目标**：打通全站「所捕获即所问答」核心多模态闭环，并用本机 **LocalProxy**（`http://127.0.0.1:8000/v1` / `openai/gpt-4o`）完成真实端到端联调。
2. **对应子 PRD**：[子 PRD 03](features/prd-ocr-and-ai-split.md)（§4、§5.2）
3. **前置依赖**：Phase 1（`KeychainStore`）、Phase 2C（双栏窗口）、Phase 3（剪贴板引用与会话表）。
4. **需要实现的功能**：`AIEngine` 统一 `AIProvider` 协议、SSE 流式解析器与取消机制、OpenAI 兼容（含 `GET /v1/models` 自动拉取与 LocalProxy 实测）、Claude、Gemini、Ollama 适配器；右栏流式 Markdown 渲染 + 代码块一键复制 + 快捷指令 + 输入框轻剪贴板引用；右栏「翻译对照」完整实现；`⌥⌘A` 抓取当前活动窗口并弹出悬浮 AI 卡片（支持展开至双栏）；打通截图/贴图/OCR/剪贴板单选与多选全部送入 AI 入口。
5. **涉及公共能力**：统一 SSE 网络层、原生 Markdown 渲染组件、`KeychainStore`。
6. **预计涉及模块**：`AIEngine`、`ScreenMindStorage`、`ScreenMindApp`（`OCRWindow/`、`AI/`、`Shared/`）。
7. **验收标准**：对接 LocalProxy `openai/gpt-4o` 可稳定完成文字与截图多模态流式问答、中断生成、翻译对照及 `⌥⌘A` 抓窗口问答；对话历史正确落盘 SQLite。
8. **潜在风险**：各家兼容代理 SSE 字段差异（如 `reasoning_content` / 错误体），需健壮容错解析。
9. **完成后可运行效果**：所有捕获内容均可一键流式多模态问答与双栏对照翻译。

#### Phase 4B：联网融合搜索、MCP 工具扩展与 VLM 增强 OCR
1. **阶段目标**：赋予 AI 问答实时外部知识与工具执行能力，同时补齐复杂公式/表格的 VLM 识字精校。
2. **对应子 PRD**：[子 PRD 03](features/prd-ocr-and-ai-split.md)（§3.1 VLM、§4.1 联网、§5.1 MCP）
3. **前置依赖**：Phase 4A。
4. **需要实现的功能**：AI 联网搜索适配器（Tavily / Perplexity / Brave / SearXNG）与可点击引用角标 `[1][2]`；MCP 客户端（`STDIO` 子进程管理 + `Streamable HTTP/SSE` + `mcp.json` 导入 + Keychain Token 托管 + 写入类工具弹窗确认门禁）；左栏一键「AI 增强识别（VLM）」精校公式/表格/代码。
5. **涉及公共能力**：`KeychainStore`、确认门禁弹窗。
6. **预计涉及模块**：`AIEngine`、`ScreenMindApp`。
7. **验收标准**：MCP 只读工具自动调用、写入工具调用前弹窗确认；联网回答附带可点击来源引用；VLM 精校准确回填左栏 Markdown。
8. **潜在风险**：`STDIO` 子进程孤儿泄漏（需在应用退出与超时后强制回收进程组）。
9. **完成后可运行效果**：具备外脑工具链与精准视觉识字能力的完整 AI 效率工作台。

---

### Phase 5（M4）：区域/全屏录屏、多段剪辑拼接与开源分发打包
> 拆分为 **5A（录屏采集与回放工作台）→ 5B（多段拼接导出、删除与 DMG 发布）**：

#### Phase 5A：区域/全屏录屏采集与 1:1 等宽回放剪辑界面
1. **阶段目标**：实现基于 `ScreenCaptureKit` 的流畅低占用录屏与可交互时间轴回放界面。
2. **对应子 PRD**：[子 PRD 05](features/prd-screen-recording.md)（§3.1、§3.2、§3.3 左栏）
3. **前置依赖**：Phase 1（权限）、Phase 2A（截图直录选区交接）。
4. **需要实现的功能**：截图选区免重框选直录 + `⇧⌘R` 独立录前配置（全屏/自由/比例、60/30fps、系统音频内录、按需麦克风）；录制中红框 + 悬浮控制条（暂停/继续/丢弃/停止）；1:1 等宽回放剪辑工作台（中轴对齐 `转为 GIF 动图 | 导出视频` 分段器、实时回放、全屏影院模态层 `F`/`Esc`、多段 `分割(S)` / 裁剪手柄 / 双击剔除与无损恢复时间轴）。
5. **涉及公共能力**：公共 1:1 双栏与中轴分段器、`PermissionChecker`。
6. **预计涉及模块**：`RecorderEngine`、`ScreenMindApp`（`Recorder/`）。
7. **验收标准**：1080p@60fps 录屏 CPU ≤ 18%，音画同步；回放与全屏影院自动跳过已剔除片段。
8. **潜在风险**：macOS 14 与 macOS 15 麦克风采集 API 差异（需条件分支兼容 `SCStream` 麦克风与 `AVCaptureSession`）；录屏全局按键气泡权限边界。
9. **完成后可运行效果**：可流畅录制带声音的区域/全屏视频并在 1:1 工作台完成多段剪辑预览。

#### Phase 5B：多段拼接硬件编码导出、删除清理与 DMG/Homebrew 打包
1. **阶段目标**：完成高质量多格式导出、导出文件清理与独立开源分发流水线。
2. **对应子 PRD**：[子 PRD 05](features/prd-screen-recording.md)（§3.3 右栏）、M4 分发任务
3. **前置依赖**：Phase 5A、Phase 3（导出后自动入库剪贴板）。
4. **需要实现的功能**：`AVMutableComposition` 无损多段拼接、`AVAssetWriter` (`VideoToolbox` H.264 / HEVC / MOV) 与 `CGImageDestination` 优化 GIF 编码、画面美化底框/留白合成、实时体积预估、右栏工具条 **🗑️ 删除已导出文件 / 彻底放弃本次录屏**、双模式拆分导出按钮与路径更改、`scripts/package-dmg.sh` 与 Homebrew Cask 模板。
5. **涉及公共能力**：`ExportDestinationManager`、`FileManager.trashItem`。
6. **预计涉及模块**：`RecorderEngine`、`ScreenMindApp`、`scripts/`。
7. **验收标准**：多段剔除后导出文件无缝拼接无黑帧；双模式保存与一键删导出文件均生效；可一键打包独立分发的 `ScreenMind.dmg`。
8. **潜在风险**：长时长高分辨率 GIF 编码内存占用（需流式逐帧写入 + 帧率/缩放上限提示）。
9. **完成后可运行效果**：ScreenMind v1.0 全五大核心能力闭环 + 可独立安装分发的完整 macOS 正式版应用。
