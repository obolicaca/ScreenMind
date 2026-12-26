# ScreenMind Windows 版技术架构与分阶段实施方案

> **状态**：**已批准（待启动 Phase 0 实现）**  
> **适用分支**：`feat/windows-version`  
> **目标系统**：Windows 10 1903+（`Build 18362`）与 Windows 11（主支持 `x64`，可选 `ARM64`）  
> **对齐基准**：以当前仓库 macOS 最新 `Sources/` 全部 8 个 SwiftPM 模块（154 个文件）实际代码实现为唯一对齐真相源  
> **关联决策**：[ADR-0006：Windows 版采用 Tauri 2 + Rust 引擎 + 双层离线 OCR 与 Ctrl+Shift 热键体系](../adr/0006-windows-tauri2-rust-architecture.md)

---

## 1. 已拍板核心决策总览

| 决策项 | 最终结论 | 关键说明 |
| :--- | :--- | :--- |
| **技术栈** | **Tauri 2（Rust 7-crate 业务引擎 + React 19 / TypeScript + Vite 前端）** | 镜像 macOS 8 模块四层单向依赖 DAG；直接复用 6 套主题精确 CSS Token 与 `website/` 风格；系统自带 WebView2，安装包轻、常驻内存低。 |
| **离线 OCR 策略** | **系统自带 `Windows.Media.Ocr` 为默认 + 设置页可选下载离线增强 ONNX 模型** | 开箱即用、零额外安装包体积；在「偏好设置 → OCR 与翻译」提供 **PaddleOCR / RapidOCR 精简 ONNX 模型** 的按需下载、缓存、一键切换、校验与删除管理。 |
| **最低系统版本** | **Windows 10 1903+ (`Build 18362`) & Windows 11** | Win10 2004+ / Win11 启用原生 `WDA_EXCLUDEFROMCAPTURE` 完全不入画与无黄框 WGC；Win10 1903 自动降级为录制期间避让/收起选区红框与 HUD，并在能力状态页清晰提示。 |
| **默认全局快捷键** | **镜像 macOS `⌘ → Ctrl`，以 `Ctrl + Shift` 组合为主 + 冲突主动提醒** | 保留肌肉记忆；通过 Win32 `RegisterHotKey` 检测系统占用（`ERROR_HOTKEY_ALREADY_REGISTERED`）与内部重复绑定，发生冲突时**主动弹窗/Toast 提醒并在设置页高亮标红**，由用户一键重录解决。 |

---

## 2. 对齐基准盘点（以最新 macOS `Sources/` 为准）

以下能力均已在最新 macOS 源码落地，Windows 版必须 1:1 完整复刻（不遗漏文档滞后的新增功能）：

1. **6 套内置主题**（同步 `Sources/ScreenMindCore/ScreenMindCore.swift` 与 `website/styles/tokens.css`）：
   - `apple_monochrome`（苹果极简黑白灰 / Apple Monochrome，纯色浅色，零系统蓝）
   - `citrus_frost`（柑橘冰霜 / Citrus Frost，纯色浅色）
   - `liquid_crystal`（液态冰晶玻璃 / Liquid Crystal，深色毛玻璃 + 高光描边 + 玻璃文字投影）
   - `mist_frosted`（云雾亮玻璃 / Mist Frosted，浅色毛玻璃）
   - `obsidian_smoked`（深邃烟熏玻璃 / Obsidian Smoked，深色烟熏玻璃）
   - `sakura_mist`（樱雾粉玻璃 / Sakura Mist，浅色粉雾玻璃，`accentInk: #B83264`）
   - 统一自定义 **`38×22` 主题胶囊开关**、**单杠细滑滚动条**（静默 `7px` / 悬停 `8.5px`）、**`10pt` 圆角紧凑浮层**与**零裁切炭黑 Tooltip**。
2. **2 套灵焰矢量 Logo & 图标同步**：
   - `s_flow_flame`（灵流 S 焰）与 `capture_flame`（取景灵焰）；
   - 系统托盘与任务栏图标随主题与 Logo 实时同步；双栏 OCR、超级剪贴板与抓当前窗口 AI 支持**最小化至任务栏并精确还原**。
3. **11 个偏好设置标签页**（4 分组）：
   - 基础：外观与主题
   - 智能与检索：大模型、MCP 扩展、OCR 与翻译、搜索与联网、**语音输入**（新增）
   - 捕获与效率：截图与录制、剪贴板、快捷键
   - 系统：关于、系统权限与能力状态
4. **双语切换**：`zh-Hans`（简体中文，默认）与 `en`（English），运行中无重启实时切换。
5. **捕获、标注、滚动长图与置顶贴图（Pin）**：
   - 多屏高 DPI 冻结抓屏、智能窗口吸附、像素取色放大镜（`11×11` 格、`HEX/RGB`）；
   - 8 种矢量标注工具（矩形/椭圆、线/箭头、画笔、荧光笔、毛玻璃/马赛克、步骤序号、原地富文本、双模橡皮擦）+ 60 步撤销重做 + **10 种字体与合成粗斜体** + **防抖滚轮智能分流**；
   - 横/纵向滚动长截图去重拼接 + **Long Image Studio**（二次标注/旋转/翻转/裁剪 + 智能断缝/等分/定距切割 + 批量 PNG & 多页 PDF 导出）；
   - 无边框置顶贴图（缩放 `35%–200%`、透明度 `25%–100%`、旋转/翻转/灰度/缩略/穿透/分组、**`Space` 原地无遮罩二次标注**与截图工具条 9 动作 100% 对齐）。
6. **1:1 双栏 OCR、翻译对照、多模态 AI、联网搜索、MCP 与语音**：
   - 离线 OCR + 断行合并/空白清理/7 选词搜索 + VLM 视觉增强识别；
   - 6 类 AI 提供商（Claude / OpenAI / Gemini / OpenAI 兼容 / Ollama NDJSON / LM Studio）、`/v1/models` 自动拉取、流式思考计时折叠、**Qwen3 XML / Hermes JSON 内联 `<tool_call>` 回退解析**；
   - `/` 斜杠指令、拖拽图片与 35+ 代码/文档文件、编辑重发、换模型重答、Markdown 表格一键复制（TSV/Markdown）、会话级人设、历史搜索/置顶/导出 `.md`、排队任务托盘、智能暂停滚底；
   - 3 风格翻译对照（技术 / 自然 / 学术）+ 一键互换语种；
   - **免 API Key 9 引擎统一联网搜索**（5 通用：Bing / Google / 百度 / DuckDuckGo / Brave；4 中文垂直：360 搜索 / 搜狗微信 / 知乎 / 今日头条）+ 中文垂直意图路由 + 自动回退 + 可选 Tavily / Perplexity / Brave API / SearXNG / MCP 搜索；
   - **原生 MCP 三协议客户端**（STDIO 进程树强回收 + Streamable HTTP + SSE）+ **浏览器 OAuth 2.1 PKCE** + 两步 `mcp.json` 导入并剥离敏感字段 + 写入确认安全门禁；
   - 双引擎语音输入（系统离线 / Whisper `16kHz` 单声道 WAV，含静音自动停止 `2.5s` 与音量电平）；
   - **`Ctrl+Alt+A` 抓当前活动窗口悬浮 AI 卡片**（`440×370..560` 自适应高度 + 一键无损展开至双栏）。
7. **超级剪贴板（SQLite WAL + FTS5）**：
   - 5 张表 100% 对齐 macOS `SchemaMigration.swift`（`clipboard_items`、`clipboard_fts` trigram + 3 触发器、`ai_conversations`、`ai_messages`、`ai_prompts` + 4 条内置指令种子）；
   - SHA-256 去重与 `copy_count`、`<3` 字符 `LIKE` 回退、单并发串行后台图片离线 OCR 队列、隐私格式与黑名单过滤、非激活浮窗单击直贴不抢焦点、加入时间/最近使用双排序、`480↔960↔全屏` 零跳动切换、多选送入 AI、6 小时定时清理 + 30s TOCTOU 孤立媒体保护。
8. **3 阶段屏幕录制与剪辑工作台**：
   - 阶段一：区域/8 比例预设/全屏录前设置条 + 截图/贴图免重框直录；
   - 阶段二：3-2-1 倒计时 + 不入画红框与悬浮 HUD + 可入画临时画笔圈注 + 点击波纹/按键气泡 + 托盘红点计时 + 暂停零漂移；
   - 阶段三：`1120×680` 1:1 回放剪辑导出工作台（无损切分 `S`、最小 `0.15s`、剔除/恢复、**9 档倍速 `[0.5–4.0x]`**、4 档画框美化、H.264/HEVC/MOV 硬件导出 + 静态帧去重 GIF、全屏影院回放、单帧送 Pin/OCR/AI、两档回收站删除与导出自动入库超级剪贴板）。

---

## 3. 默认全局快捷键映射（`⌘ → Ctrl` + 冲突检测提醒）

| 动作 | macOS 默认 | Windows 默认 | 冲突处理策略 |
| :--- | :--- | :--- | :--- |
| 区域截图与贴图 | `⇧⌘A` | **`Ctrl + Shift + A`** | 启动与保存热键时调用 Win32 `RegisterHotKey` 实时检测；若返回 `ERROR_HOTKEY_ALREADY_REGISTERED` 或与软件内其他热键重复，立即弹出非阻塞提醒 Toast / Banner，并在「偏好设置 → 快捷键」对应行显示红色冲突徽标与「重新录制」按钮，绝不静默失效。 |
| 区域 OCR 与双栏 AI/翻译 | `⇧⌘O` | **`Ctrl + Shift + O`** | 同上（焦点在 Pin 上时直接将当前 Pin 送入 OCR）。 |
| 区域 / 全屏录屏（兼停止） | `⇧⌘R` | **`Ctrl + Shift + R`** | 同上。 |
| 超级剪贴板 | `⇧⌘V` | **`Ctrl + Shift + V`** | 同上。 |
| 抓当前窗口问 AI | `⌥⌘A` | **`Ctrl + Alt + A`** | 同上（焦点在 Pin 上时直接将当前 Pin 送入 AI）。 |
| 显示 / 隐藏全部贴图 | `⌥⌘P` | **`Ctrl + Alt + P`** | 同上。 |
| 重复上次选区截图 | `⌃⇧⌘A` | **`Ctrl + Shift + Alt + A`** | 同上。 |
| 屏幕像素取色 | `⌃⌘C` | **`Ctrl + Alt + C`** | 同上（避免覆盖终端 `Ctrl+C` 与普通复制）。 |

---

## 4. macOS → Windows 底层系统 API 逐项映射表

| 子系统 | macOS 现有实现 | Windows 10 1903+ / 11 等价实现 | 关键差异与防坑对策 |
| :--- | :--- | :--- | :--- |
| **1. 多屏冻结抓屏与窗口吸附** | `ScreenCaptureKit` (`SCScreenshotManager`) + `WindowHitDetector` | **DXGI Desktop Duplication** 为主（≤30ms）+ **WGC / GDI BitBlt** 兜底；`EnumWindows` + `DwmGetWindowAttribute(DWMWA_EXTENDED_FRAME_BOUNDS)` | 过滤 `DWMWA_CLOAKED != 0` 幽灵窗口、`WS_EX_TOOLWINDOW` 与自身 PID；双显卡失败自动降级；窗口矩形使用 Extended Frame Bounds 消除不可见阴影偏移。 |
| **2. 高 DPI 多屏坐标换算** | AppKit 左下 ↔ Quartz 左上 | Manifest 声明 **`PerMonitorV2`**；后端统一使用**虚拟桌面物理像素坐标系**（支持负坐标），按每屏 `GetDpiForMonitor` 独立换算逻辑像素 | 为每台物理显示器创建独立全屏选区窗口，彻底规避混合 DPI（如 200% + 100%）跨屏缩放模糊与错位。 |
| **3. 双层离线 OCR** | Apple Vision (`VNRecognizeTextRequest`) | **默认：`Windows.Media.Ocr`**（零额外包体、系统语言包识别）；**可选增强：设置页下载缓存离线 ONNX 模型（PaddleOCR / RapidOCR 精简中英日韩，通过 Rust `ort` 推理）** | 在「偏好设置 → OCR 与翻译」提供：引擎切换（系统内置 / 离线增强 ONNX）、已安装语言包检测与缺失提示、ONNX 模型下载进度/SHA-256 校验/本地磁盘占用/一键删除与回退。模型目录位于 `%LOCALAPPDATA%\ScreenMind\models\ocr\`。 |
| **4. 全局热键** | Carbon `RegisterEventHotKey` | Win32 **`RegisterHotKey`**（独立隐藏消息窗口线程） | 无需管理员权限；冲突返回 `ERROR_HOTKEY_ALREADY_REGISTERED` 精准告警用户；普通权限进程面对管理员提权窗口时热键仍有效，模拟粘贴走 UIPI 降级提示。 |
| **5. 非激活浮窗 & 焦点还原** | `NSPanel (.nonactivatingPanel)` | `WS_EX_NOACTIVATE \| WS_EX_TOPMOST \| WS_EX_TOOLWINDOW` + `SetWinEventHook(EVENT_SYSTEM_FOREGROUND)` 追踪上一前台 `HWND` | 列表区点击不抢焦点；点击搜索框时按需激活输入；粘贴前 `SetForegroundWindow(prevHwnd)`（必要时 `AttachThreadInput`）。 |
| **6. 剪贴板监听、隐私与直贴** | `0.35s` 轮询 `NSPasteboard` + `CGEvent ⌘V` | 事件驱动 **`AddClipboardFormatListener` (`WM_CLIPBOARDUPDATE`)** + 隐私格式检测 + **`SendInput` 合成 `Ctrl+V`** | 拦截 `ExcludeClipboardContentFromMonitorProcessing`、`CanIncludeInClipboardHistory`、`Clipboard Viewer Ignore` 及黑名单 `.exe`；用 `GetClipboardSequenceNumber()` 防自写回环；UIPI 拦截提权窗口粘贴时降级为复制 + Toast 提示。 |
| **7. 密钥与令牌安全存储** | macOS Keychain (`v2` 静默读写) | **Windows Credential Manager (`CredWriteW` / `CredReadW` / `CredDeleteW`)** + 大体积 OAuth JSON 走 **DPAPI (`CryptProtectData`)** | 无弹窗静默读写、当前用户加密隔离；严禁任何密钥进入配置 JSON、SQLite 或日志。 |
| **8. 6 套主题毛玻璃材质** | `NSVisualEffectView` | **Win11 22H2+**：`DWMWA_SYSTEMBACKDROP_TYPE`（Acrylic / Mica）+ `DWMWA_WINDOW_CORNER_PREFERENCE`；<br>**Win10 1903–Win11 21H2**：`SetWindowCompositionAttribute(ACCENT_ENABLE_ACRYLICBLURBEHIND)` | 4 套玻璃主题叠加上层精确 RGBA Tint 与 `1px` 高光描边；低版本或系统关闭透明效果时自动回退高对比度半透明纯色底。 |
| **9. 屏幕录制 & 系统内录** | `SCStream` + `AVAudioEngine` + `RecordingTimestampRetimer` | **WGC (`Direct3D11CaptureFramePool`)** + **WASAPI Loopback（零驱动系统内录）** + **WASAPI Capture（麦克风）** + `QueryPerformanceCounter` 三轨零漂移重定时 | **Win10 2004+**：`IsBorderRequired = false` 去黄框、`WDA_EXCLUDEFROMCAPTURE` 红框/HUD 完全不入画；<br>**Win10 1903 兼容降级**：自动将红框收窄/外扩或录制期隐藏，HUD 避让录制选区并提示系统限制；实时画笔与波纹窗口不设排除标志以自然入画。 |
| **10. 视频编码、美化与 GIF** | `AVMutableComposition` + `VideoToolbox` + `CoreImage` + `CGImageDestination` | **Media Foundation (`IMFSinkWriter` 硬件 H.264/HEVC MFT，自动回退软件 MFT)** + **Direct2D / `wgpu` 画框圆角阴影** + **Rust `gif` 静态帧去重编码** | 零 FFmpeg 体积与 GPL 风险；探测 HEVC MFT/系统扩展可用性，缺失时灰显并引导使用 H.264 MP4。 |
| **11. 免 Key 9 引擎联网搜索** | `WKWebViewSearchExecutor` | **隐藏 `WebView2` 独立无痕工作窗口**，直接复用 9 引擎 JS `extract()` 提取脚本 | 100% 沿用中文垂直路由（360/搜狗微信/知乎/头条），`25s` 单引擎 / `45s` 总超时控制。 |
| **12. 托盘、任务栏图标与最小化** | `NSStatusItem` + `312pt NSPopover` + `dockTile` | **Tauri Tray (`Shell_NotifyIconW`)** + 动态 `HICON` + 无边框 `312px` 托盘弹层（智能适配任务栏四边定位）+ `WM_SETICON` 动态任务栏图标 | OCR、超级剪贴板、抓窗口 AI 支持最小化至任务栏并在点击图标时精确还原尺寸与状态。 |
| **13. 语音输入** | `SFSpeechRecognizer` + Whisper | **WASAPI `16kHz` 单声道 PCM16 WAV** + Whisper 兼容接口 + 系统语音识别（可选） | 静音自动停止（`2.5s`）、设备枚举与 RMS/峰值电平统一在 Rust 音频层实现。 |
| **14. 开机自启 & 能力检测** | `SMAppService` + 4 项 TCC | `HKCU\...\Run`（NSIS/便携）或 `StartupTask`（MSIX）；能力页检测 WebView2、麦克风权限、Windows OCR 语言包、ONNX 模型状态、硬件编码器与 UIPI 状态 | 无需反复重新授权屏幕录制；面对管理员提权窗口提供清晰说明。 |

---

## 5. Tauri 2 关键工程护栏

1. **预热隐藏窗口池**：常驻隐藏（`visible: false`）的选区遮罩、超级剪贴板与抓窗口 AI 窗口，按热键时只更新载荷并显示，杜绝 WebView2 冷启白屏，保证弹出延迟 **≤ 80–120ms**。
2. **Rust 直控 Win32 `HWND`**：集中封装于 `windows/src-tauri/src/win32_window.rs`，统一管理 `WS_EX_NOACTIVATE`、`WS_EX_TRANSPARENT`、`WDA_EXCLUDEFROMCAPTURE`、Acrylic/Mica、动态 `HICON` 与任务栏最小化/还原。
3. **零 Base64 大图传输**：通过 Tauri 自定义协议 `screenmind-asset://` / 本地流式通道向 Canvas 与 `<video>` 传递高分截图、长图与视频帧，避免 IPC JSON 序列化卡顿。
4. **子进程强回收**：退出应用时同步终止所有 STDIO MCP 子进程树（使用 Win32 **Job Object** `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`，确保崩溃也绝不留孤儿进程）。

---

## 6. 仓库目录结构（与 macOS 工程完全隔离共存）

```text
ScreenMind/
├── Package.swift / Sources/ / Tests/ / Resources/ / scripts/  # 现有 macOS 版（零修改）
├── website/                                                    # 官方展示站
├── docs/
│   ├── PROJECT_STRUCTURE.md                                    # 已登记 windows/ 一级目录
│   ├── architecture/windows-architecture.md                    # 本文档
│   └── adr/0006-windows-tauri2-rust-architecture.md            # 已采纳决策记录
└── windows/                                                    # Windows 版独立工程（feat/windows-version）
    ├── Cargo.toml                                              # Rust Workspace 根配置
    ├── crates/                                                 # 7 个单向 DAG 业务引擎 crate
    │   ├── screenmind-core/                                    # 主题/Logo/设置/热键/Credential+DPAPI/导出/双语/布局数学
    │   ├── screenmind-storage/                                 # rusqlite WAL + FTS5 trigram（5 表对齐 macOS）
    │   ├── screenmind-capture/                                 # DXGI/WGC 抓屏、窗口吸附、标注、长图拼接/分割/PDF、Pin
    │   ├── screenmind-ocr/                                     # Windows.Media.Ocr 默认 + 可选下载 ONNX OCR 管理与推理
    │   ├── screenmind-clipboard/                               # WM_CLIPBOARDUPDATE、隐私过滤、后台 OCR、SendInput 粘贴
    │   ├── screenmind-ai/                                      # 6 Provider、AgentLoop、9 引擎路由、MCP+OAuth 2.1、语音
    │   └── screenmind-recorder/                                # WGC+WASAPI、QPC 重定时、时间轴、画框美化、MF/GIF 导出
    ├── src-tauri/                                              # Tauri 2 宿主（coordinator / win32_window / tray / search_webview / commands）
    ├── ui/                                                     # React 19 + TypeScript + Vite（6 主题 CSS + 9 窗口模块 + Vitest）
    └── scripts/                                                # Windows 构建、测试、NSIS & 便携版打包与 SHA-256 脚本
```

### 双端目录隔离与同步开发验证契约（强制执行，详见 [AGENTS.md](../../AGENTS.md)）
- **合并零冲突隔离**：Windows 全部工程文件仅允许置于 `windows/` 目录下，禁止向 macOS `Sources/`、`Resources/`、`Tests/`、`scripts/` 或根目录混放 Windows 产物。
- **变更同步**：凡涉及公共功能、UI/交互、6 套主题 Token、2 套 Logo、双语 Copy、SQLite Schema、AI/搜索/MCP 或偏好设置项的调整，macOS 与 Windows **必须同步更新**，保持 1:1 对齐。
- **验证同步**：双端变更须同步验证两端编译与测试；受限于当前宿主机 OS 无法运行另一端工具链时，必须做静态一致性检查并明确列出另一端待补跑命令，严禁未测报通过。

---

## 7. 分阶段开发路线图、验收标准与分发方案

### Phase 0：工具链就绪与空壳脚手架
- 前置工具：安装 **Rust (`rustup`, MSVC)** 与 **Visual Studio 2022 C++ Build Tools（含 Windows 10/11 SDK）**（本机已检测到 `Node.js v24.14.0`、`Python` 与 `Edge WebView2 Runtime`）。
- 交付：7-crate Cargo Workspace + Tauri 2 `src-tauri` + React/TS `ui/` 最小可运行工程。
- 验收：`cargo check --workspace`、`cargo test --workspace`、`npm --prefix windows/ui run build` 全绿，空壳托盘应用可在 Windows 11 启动。

### Phase 1：基础底座、6 主题/毛玻璃、托盘中心与 11 项设置
- 交付：`screenmind-core` 全量（6 主题/2 Logo/双语/配置持久化/Credential+DPAPI/`RegisterHotKey` + 冲突提醒/三类双模式导出）、Acrylic/Mica、动态托盘与任务栏图标、`312px` 托盘控制中心、`760×540` 11 标签设置页、自定义 `38×22` 开关与细滑滚动条、开机自启与能力检测页。
- 自动化：`cargo test -p screenmind-core` + `vitest`。
- 实机：6 主题/2 Logo 实时热切换、热键冲突明确弹出告警并支持重录、密钥确认仅存于 Windows 凭据管理器。

### Phase 2：多屏高 DPI 截图、双层矢量标注、滚动长图与置顶贴图（Pin）
- 交付：`screenmind-capture` + `SelectionOverlay` + `PinWindow` + `LongImageStudio`。
- 自动化：`cargo test -p screenmind-capture`（坐标换算、窗口过滤、60 步撤销重做、滚轮路由、长图条带拼接、智能切割与 PDF 生成）。
- 实机：混合 DPI 无偏移、窗口吸附精准、毛玻璃/双模橡皮擦/10 字体原地编辑流畅、`Space` 原地二次编辑与截图工具条 1:1 对齐。

### Phase 3：SQLite FTS5 超级剪贴板 + 双层离线 OCR
- 交付：`screenmind-storage`（5 表 + FTS5 trigram + `<3` 字符 LIKE 回退）+ `screenmind-ocr`（`Windows.Media.Ocr` 默认 + 设置页 ONNX 模型下载/校验/切换/删除管理）+ `screenmind-clipboard` + `SuperClipboard`。
- 自动化：`cargo test -p screenmind-storage -p screenmind-ocr -p screenmind-clipboard`。
- 实机：`480↔960↔全屏` 切换零跳动、截屏后图内搜字秒中、单击直贴不抢焦点且提权窗口优雅降级、设置页可按需下载/删除离线 ONNX 模型。

### Phase 4：1:1 双栏 OCR/翻译/AI 工作台 + 免 Key 9 引擎 + 原生 MCP + 语音 + 抓窗口 AI
- 交付：`screenmind-ai`（6 Provider、AgentLoop + Qwen3/Hermes 内联 `<tool_call>` 解析、9 引擎隐藏 WebView2 搜索、MCP 三协议 + OAuth 2.1 PKCE + 写入门禁、Job Object 子进程回收、双引擎语音）+ `OCRAISplit` + `ActiveWindowAI`。
- 自动化：`cargo test -p screenmind-ai`。
- 实机：系统 OCR + ONNX + VLM 精校、多模型流式思考折叠、联网引用 `[1][2]`、MCP 工具审批、`Ctrl+Alt+A` 抓窗口无损展开至双栏。

### Phase 5：WGC + WASAPI 录屏、实时圈注、1:1 多段剪辑工作台与分发打包
- 交付：`screenmind-recorder` + `Recorder` 3 阶段 UI + Windows 分发脚本。
- **分发产物**：
  1. **主推**：NSIS 安装包（`ScreenMind-0.1.0-x64-setup.exe`，单用户免管理员安装、自动引导 WebView2）；
  2. **同步提供**：免安装便携版（`ScreenMind-0.1.0-x64-portable.zip`）；
  3. **可选**：MSIX（后续上架 Microsoft Store）；均附 `.sha256` 校验文件。
- 实机：1080p@60fps 流畅、Win10 2004+/Win11 红框与 HUD 不入画（1903 降级正常）、实时画笔入画、多段剔除/4 档画框/H.264/GIF 导出音画同步、干净环境安装运行通过。
