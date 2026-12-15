# ScreenMind 技术选型与架构权衡（Tech Stack）

> **状态**：待评审确认  
> **配套文档**：[系统总架构](../ARCHITECTURE.md) · [模块与契约设计](module-design.md) · [数据模型与持久化](data-model.md) · [架构决策记录](../adr/README.md)

---

## 1. 选型总原则

ScreenMind 是一款常驻 macOS 菜单栏（`LSUIElement`）的高频桌面效率工具，核心诉求是 **极低常驻内存（< 60 MB 静态）、毫秒级热键响应（< 120 ms）、零外部运行时依赖（无需用户预装 Python / Node / FFmpeg）、高系统原生质感与强隐私安全**。因此选型严格遵循：

1. **System-First（系统框架优先）**：macOS 14+ 原生框架可干净解决的问题，不引入重型第三方依赖。
2. **SwiftPM Pure（纯 SwiftPM 无 Xcode 强依赖）**：全工程可在仅安装 Swift 6 Command Line Tools 的 Apple Silicon 机器上通过 `swift build` 与 `scripts/bundle-app.sh` 独立编译打包。
3. **长期维护成本最小化**：避免引入大体积 C/C++ 跨平台胶水或易腐烂的 UI 桥接层。

---

## 2. 关键技术选型矩阵与权衡分析

### 2.1 开发语言与并发模型

| 维度 | 内容 |
| :--- | :--- |
| **推荐方案** | **Swift 6.0+（Strict Concurrency Checking 全面开启）** |
| **选择理由** | 编译期捕获跨线程数据竞争，天然契合本产品大量异步并发场景（后台剪贴板轮询 + Vision OCR 队列 + SSE 流式对话 + `SCStream` 60fps 音视频帧回调）；直接无缝调用 AppKit、SwiftUI、ScreenCaptureKit、Vision、Security。 |
| **主要备选** | Swift 5.x（宽松并发）/ Electron + TypeScript / Tauri (Rust + WebView) |
| **方案对比** | Electron 常驻内存 180–350 MB，且无边框多屏透明 `NSPanel`、窗口吸附、`ScreenCaptureKit` 均需编写大量原生桥接插件；Tauri 虽较轻但 macOS 多屏覆盖层、贴图滚轮缩放、原生 `NSPopover` 与 `AVAssetWriter` 仍需编写大量 Objective-C/Swift FFI，双向维护成本高。 |
| **长期维护成本** | **低**。单一语言栈统一 UI、引擎与系统调用，Apple 一方工具链长期演进。 |
| **技术风险** | Swift 6 对旧 C API（`Carbon`、`libsqlite3`、`ScreenCaptureKit` 回调）的 `Sendable` 约束较严，需通过 `actor` / `@MainActor` 与薄适配层隔离。 |

### 2.2 界面框架与窗口体系

| 维度 | 内容 |
| :--- | :--- |
| **推荐方案** | **SwiftUI（业务视图）+ AppKit（窗口壳层、系统集成与高性能画布）混合架构** |
| **选择理由** | SwiftUI 高效构建声明式界面（菜单栏 `NSPopover`、10 项设置页、双栏 OCR/AI、剪贴板列表、录屏参数卡）；AppKit 精确掌控 `NSStatusItem`、`NSPanel`（`.screenSaver` / `.floating` / `.nonactivatingPanel`）、无边框贴图窗口、多屏坐标系、`NSSavePanel`/`NSOpenPanel` 与低延迟矢量标注画布（`NSView` / CoreGraphics / CoreImage）。 |
| **主要备选** | 纯 SwiftUI（macOS 14 `MenuBarExtra` + `Window`）/ 纯 AppKit |
| **方案对比** | 纯 SwiftUI 无法精确控制多屏非激活覆盖层、`Space` 原地无遮罩编辑、`ignoresMouseEvents` 鼠标穿透与精准像素放大镜；纯 AppKit 编写复杂设置页与流式消息列表样板代码过多。 |
| **长期维护成本** | **中低**。通过清晰分层（AppKit 管 Window/Panel/Canvas，SwiftUI 管 View/Form）避免双向状态混乱。 |
| **技术风险** | `NSHostingController` 动态尺寸与 `NSPopover` / `NSPanel` 焦点管理需注意生命周期回收，避免循环引用与内存泄漏。 |

### 2.3 屏幕捕获、窗口检测与录制编码

| 维度 | 内容 |
| :--- | :--- |
| **推荐方案** | **ScreenCaptureKit（`SCScreenshotManager` + `SCStream`）+ `AVAssetWriter` (`VideoToolbox` H.264/HEVC) + `ImageIO` (`CGImageDestination` GIF) + `AVMutableComposition`（多段拼接）** |
| **选择理由** | Apple 官方现代 API（取代已废弃的 `CGWindowListCreateImage`），支持 Retina 原生清晰度、`SCWindow` 窗口精确列表、macOS 13+ 原生系统内录音频（免 BlackHole 虚拟声卡）、macOS 15+ 原生麦克风流（macOS 14 辅以 `AVCaptureSession` 兼容）与 `VideoToolbox` 硬件加速低 CPU 编码。 |
| **主要备选** | 内置 `ffmpeg` 二进制 / `CGDisplayStream`（已废弃） |
| **方案对比** | 打包 `ffmpeg` 会导致安装包膨胀 35–80 MB 且引入 LGPL/GPL 许可合规负担；系统原生组合包体可控制在 10 MB 内且功耗显著更低。 |
| **长期维护成本** | **低**。完全对齐 Apple 官方路线。 |
| **技术风险** | **① `WebM` 编码缺口**：`AVAssetWriter` 不原生支持 VP9/AV1 WebM（见待决策项 #1）；**② 权限重授权**：ad-hoc 签名在二进制重编译后可能导致 macOS 要求重新勾选屏幕录制权限，开发期建议使用固定本地开发证书或规范引导。 |

### 2.4 OCR 文字识别

| 维度 | 内容 |
| :--- | :--- |
| **推荐方案** | **Apple Vision（`VNRecognizeTextRequest` `.accurate`）默认离线 + VLM 视觉大模型按需精校** |
| **选择理由** | Apple Silicon 神经引擎（ANE）毫秒级离线识字，内置中/英/日/韩语言校正，零模型下载体积、零隐私外泄；复杂公式、跨栏表格与缩进代码由用户主动点击切换 VLM 增强。 |
| **主要备选** | PaddleOCR / Tesseract 本地模型 |
| **方案对比** | 本地推理框架需打包几十至数百 MB 权重及 ONNX/NCNN 运行时，增加构建复杂度；Vision 免费内置且精度在 macOS 14+ 已达一线水准。 |
| **长期维护成本** | **极低**。 |
| **技术风险** | 极小字号或低对比度暗色终端截图识别率可能略降，可通过 2x 放大预处理与一键 VLM 精校兜底。 |

### 2.5 数据持久化与全文检索

| 维度 | 内容 |
| :--- | :--- |
| **推荐方案** | **系统内置 `libsqlite3`（WAL 模式 + FTS5 全文检索 + `PRAGMA user_version` 迁移）+ 本地文件系统（媒体与缩略图）+ `UserDefaults`（非敏感配置）** |
| **选择理由** | macOS 系统自带 `libsqlite3` 且默认编译启用 FTS5，零第三方 Swift 包编译成本；1,000–10,000 条剪贴板记录及图片 OCR 文本查询耗时 < 10 ms；大体积 PNG 原图与缩略图存文件系统、数据库仅存相对路径，避免数据库膨胀。 |
| **主要备选** | CoreData / SwiftData / GRDB.swift |
| **方案对比** | SwiftData / CoreData 不原生支持 FTS5 全文倒排索引，且在纯 SwiftPM 非 Xcode 环境下调试模型迁移体验较弱；GRDB 优秀但会引入外部依赖，对于 4 张结构清晰的表，自封装薄 `SQLiteStore`（actor 隔离）完全可控。 |
| **长期维护成本** | **低**。仅 4 张核心表，迁移脚本线性递增。 |
| **技术风险** | C API 指针与绑定需集中封装在 `ScreenMindStorage` 内部，严禁裸 SQL 泄漏到业务层；中文分词在 `unicode61` 下对连续无空格中文词组匹配需采用 `trigram` tokenizer 或 LIKE/FTS 混合策略（已在数据模型文档明确）。 |

### 2.6 网络通信、AI 流式与 MCP 扩展

| 维度 | 内容 |
| :--- | :--- |
| **推荐方案** | **原生 `URLSession` (`bytes(for:)`) 流式 SSE 解析 + `Foundation.Process`（MCP STDIO）+ `URLSession`（MCP Streamable HTTP / SSE）** |
| **选择理由** | 无需 Alamofire 等第三方 HTTP 库，`URLSession.AsyncBytes` 原生支持 Swift Concurrency 取消（`Task.cancel()` 即刻中断生成）与流式行解析；统一适配 OpenAI Chat Completions（含本机 LocalProxy `http://127.0.0.1:8000/v1` / DeepSeek / OpenRouter）、Anthropic Messages、Gemini、Ollama。 |
| **主要备选** | 第三方 Swift OpenAI / Anthropic SDK |
| **方案对比** | 第三方 SDK 往往落后于最新多模态/Reasoning/MCP 协议字段，且同时接入 5 家提供商需引入多个风格不一的依赖；自研统一 `AIProvider` 协议仅 ~300–500 行清晰代码，可控性极高。 |
| **长期维护成本** | **中低**。各提供商独立为轻量 Adapter，互不干扰。 |
| **技术风险** | 不同 OpenAI 兼容代理的 SSE 边界格式（如 `reasoning_content`、非标准空行、错误 JSON）存在差异，需通过录制夹具测试覆盖容错解析器。 |

### 2.7 全局热键、安全与权限

| 维度 | 内容 |
| :--- | :--- |
| **推荐方案** | **`Carbon` (`RegisterEventHotKey`) + `Security.framework` Keychain + `SMAppService`（开机自启）** |
| **选择理由** | `Carbon` 是 macOS 上**唯一无需辅助功能权限即可稳定监听全局快捷键**的原生机制（主流工具 Raycast / Maccy / Snipaste 均采用此方案）；Keychain 保障密钥系统级加密；`SMAppService.mainApp` 为 macOS 13+ 官方开机自启 API。 |
| **主要备选** | `CGEventTap`（全局监听热键）/ 第三方 `KeyboardShortcuts` 包 |
| **方案对比** | `CGEventTap` 强依赖辅助功能或输入监控权限，首次体验门槛高；`Carbon` 热键在未授予辅助功能权限时依然 100% 可用。 |
| **长期维护成本** | **低**。 |
| **技术风险** | `Carbon` 属老旧 C API，需严格封装在 `ScreenMindCore/HotKeyManager.swift` 单一文件内，隔离 `Unmanaged` 指针与事件回调。 |

### 2.8 日志、异常处理与自动化测试

| 维度 | 内容 |
| :--- | :--- |
| **推荐方案** | **`OSLog` (`os.Logger`) 结构化日志 + 强类型领域错误枚举 + 分层自动化测试（纯 SwiftPM 无 Xcode 兼容策略）** |
| **选择理由** | `os.Logger` 零开销、按子系统/分类过滤，且默认对敏感插值隐私脱敏（`privacy: .private`），避免意外打印剪贴板内容或密钥；日志同时支持在 `Console.app` 查看。 |
| **测试现状与风险** | **关键环境约束**：当前开发机仅安装 Command Line Tools（无 `Xcode.app`），导致 `swift test` 因缺失 `XCTest` 模块无法运行。建议保持 `Tests/` 标准测试代码（供未来 Xcode / GitHub Actions macOS Runner 运行），同时在开发阶段提供基于 SwiftPM 可执行验证目标或 `swift-testing`（若 CLT 可用需验证）的本地回归校验方案（见待决策项 #3）。 |

### 2.9 构建、签名与分发

| 维度 | 内容 |
| :--- | :--- |
| **推荐方案** | **SwiftPM + `scripts/bundle-app.sh`（`.app` 组装与签名）+ M4 `scripts/package-dmg.sh`（`hdiutil` / `create-dmg` + Homebrew Cask 模板）** |
| **选择理由** | 无 `.xcodeproj` 合并冲突，纯脚本可复现构建，极利于多 AI Agent 协作与后续 GitHub Actions CI/CD 自动化发布。 |
| **长期维护成本** | **极低**。 |
| **技术风险** | 未来公开发布给非极客用户时，ad-hoc 签名会触发 macOS Gatekeeper 拦截，M4 开源分发需提前规划 Apple Developer ID 签名与 `notarytool` 公证，或明确标注 Homebrew `--no-quarantine` 安装指引。 |
