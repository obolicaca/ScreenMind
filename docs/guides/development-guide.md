# ScreenMind 工程开发与协作指南（Development Guide）

> **状态**：待评审确认  
> **适用对象**：人类开发者与多会话 AI Coding Agent  
> **配套规范**：[目录与文件管理规范](../PROJECT_STRUCTURE.md) · [系统总架构](../ARCHITECTURE.md) · [开发路线图](../ROADMAP.md)

---

## 1. 本地工具链与常用命令

- **操作系统与架构**：macOS 14.0+（当前开发机 macOS 26.3.2, Apple Silicon `arm64`）
- **编译器**：Swift 6.x Command Line Tools（无需安装 `Xcode.app`）

```bash
# 1. 编译全部 SwiftPM 模块（含 Swift 6 严格并发检查）
swift build

# 2. 编译、组装并 ad-hoc 签名 build/ScreenMind.app
./scripts/bundle-app.sh debug

# 3. 编译、打包并直接启动应用
./scripts/run.sh

# 4. 运行全量 Swift Testing 单元测试（自动兼容纯 CLT 与完整 Xcode 环境）
./scripts/test.sh
```

---

## 2. 多 AI Agent 跨会话协作纪律

1. **先读规范再改代码**：每次新会话先阅读 `AGENTS.md`、`docs/PROJECT_STRUCTURE.md`、当前对应子 PRD 与相关 `docs/adr/`。
2. **禁止破坏模块依赖方向**：新增 `import` 前必须核对 [module-design.md](../architecture/module-design.md) 中的依赖 DAG，严禁引擎间横向循环依赖。
3. **单文件与单目录规模控制**：单个业务文件超过 ~400–500 行或单目录超过 8–10 个文件时，按子域拆分为清晰子目录（总嵌套深度 ≤ 3 层），严禁堆出全局大杂烩 `Utils.swift`。
4. **临时文件隔离**：所有调试脚本、原型 HTML、性能基准、截图对比统一放 `.tmp/<category>/<task-slug>/`，禁止污染根目录、`Sources/` 和 `docs/`。
5. **严禁历史版本后缀命名**：禁止出现 `_new`、`_old`、`_backup`、`_copy`、`_final` 等命名。

---

## 3. Swift 6 并发与安全编码规范

- **UI 状态统一 `@MainActor`**：所有 SwiftUI `ObservableObject`、AppKit `NSWindow`/`NSPanel` 控制器与 `Carbon` 热键回调必须标注 `@MainActor`。
- **后台引擎统一 `actor`**：`SQLiteStore`、`ClipboardService`、`AIEngineService`、`RecorderService` 使用 `actor` 保护可变状态，对外 DTO 全部遵守 `Sendable`。
- **密钥零明文红线**：
  - 所有 API Key、搜索密钥、MCP Token 只能通过 `KeychainStore` 读写；
  - 禁止在 `UserDefaults`、SQLite、JSON 文件、源码常量或 `os.Logger` 明文输出任何密钥；
  - 日志打印剪贴板或 OCR 内容时必须使用 `privacy: .private`。
- **Debug / Release 环境隔离**：
  - 本机联调 AI 功能使用用户提供的 **LocalProxy** 本地代理（`http://127.0.0.1:8000/v1`，推荐多模态+推理模型 `openai/gpt-4o`）；
  - 开发期便捷默认项仅允许写在 `#if DEBUG` 块内，Release 包不得预填本机回环地址，联调密钥依然在运行时写入 Keychain。

---

## 4. 错误处理与日志约定

- 使用 `os.Logger(subsystem: AppConstants.bundleIdentifier, category: "<ModuleName>")` 分模块打点。
- 每个业务模块定义强类型 `Error` + `LocalizedError`，向上抛出后由 `ScreenMindApp` 统一转换为面向用户的自然语言提示（非阻塞 Toast 或带操作按钮的 Alert），避免静默吞掉 `try?` 导致排障困难。

---

## 5. 无 Xcode 环境下的验证与测试策略

由于当前开发机仅安装 Command Line Tools（缺少 `XCTest` 框架），采取 **双轨质量保障**：

1. **标准 `Tests/` 持续维护**：所有核心算法与接口测试仍按标准 `XCTest` 编写并保持可编译结构，用于有 Xcode 环境或 GitHub Actions（`macos-15`）CI 自动运行。
2. **本机 CLT 即时验证**：
   - 每次改动后必须执行 `swift build` 确保 Swift 6 严格并发与跨模块类型契约零错误、零警告；
   - 涉及应用启动/UI 改动后执行 `./scripts/bundle-app.sh debug` 校验 `.app` 组装、资源复制与 entitlements 签名；
   - 对纯算法/存储/SSE 解析模块，可在确认方案后引入轻量 SwiftPM 验证命令（或 `swift-testing` 若工具链支持），使每次迭代在本机即可自动跑通核心回归用例。

---

## 6. 变更与文档同步检查清单

提交任何阶段性改动前确认：
- [ ] 是否新增/调整了模块目录或 SwiftPM Target？若是，同步更新 `docs/PROJECT_STRUCTURE.md`、`docs/README.md`。
- [ ] 是否作出了新的重要架构取舍？若是，在 `docs/adr/` 新增编号 ADR。
- [ ] 是否完成了对应任务？若是，勾选 `docs/TASKS.md` 并记录关键变更到 `CHANGELOG.md`。
