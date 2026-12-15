# 子 PRD 01：菜单栏面板、双主题图标、偏好设置与全局基础能力

> **所属总纲**：[docs/PRD.md](../PRD.md)  
> **对应模块**：`ScreenMindCore`、`ScreenMindApp`  
> **开发阶段**：Phase 1（M1-A 基础骨架，被后续所有引擎复用）

---

## 1. 模块目标与边界

### 1.1 目标
搭建 ScreenMind 的 macOS 原生基础底座：
- `LSUIElement = true` 常驻菜单栏应用入口与 ScreenMind 原创 Control Center 风格 `NSPopover` 面板；
- 两套定稿主题（苹果极简黑白灰 / 柑橘冰霜）与两套定稿 App 图标（G1 黑底白图 / S3 柑橘双折）联动系统；
- 紧凑 `790pt` 原生比例、10 项清晰分组的后台偏好设置窗口；
- 跨模块复用的 `Carbon` 全局热键注册中心、macOS Keychain 密钥管理器、系统权限检查器与全局双模式本地保存管理器。

### 1.2 范围边界（Out of Scope）
- 不在菜单栏弹出面板中重复堆叠历史记录列表、外观主题子菜单、权限明细子菜单或开机自启项（全部收口至超级剪贴板与偏好设置，保持菜单栏轻盈零重复）。

---

## 2. 功能需求清单（Functional Requirements）

### 2.1 品牌图标与双主题系统（`FR-01`）
- **FR-01.1 双主题 Token 体系**：
  - 所有 UI 颜色统一读取语义 Token（见 [ui-design-system.md](ui-design-system.md)），禁止视图层硬编码散落色值。
  - **苹果极简黑白灰（默认主主题）**：严禁使用系统蓝色作为强调色；主按钮/选中态采用深墨黑 `#1D1D1F`。
  - **柑橘冰霜（内置可选主题）**：浅杏暖白画布 + 焦糖活力橙 `#EA580C` 主按钮 + 珊瑚红 `#F84840` 选区框。
- **FR-01.2 双定稿应用图标（`AppIcon.icns` / 运行时图标联动）**：
  - 苹果极简黑白灰默认图标：**方案 G1 · 叠层折角（黑底白图）**——深曜石圆角底、半透错位后卡、纯白折角主卡（三点微顶栏 + 双摘要条 + 折痕投影）。
  - 柑橘冰霜配套图标：**方案 S3 · 柑橘双折（暖橘彩色）**——暖橘珊瑚渐变底、半透暖白后卡、纯白折角主卡（暖橘/浅杏双摘要条 + 浅金翻折角）。
  - 在「偏好设置 → 外观与主题」开启「应用图标跟随主题自动切换」时，切换主题同步更新弹出面板图标与 `NSApplication.shared.applicationIconImage`。
- **FR-01.3 18pt 顶部菜单栏单色模板图标**：
  - 使用 `NSImage.isTemplate = true` 双层折角轮廓 + 内部双横条 + 实心三角形翻折角，在深色/浅色壁纸下自动反色，确保 18pt 锐利饱满。

### 2.2 原创 macOS 菜单栏弹出面板（`FR-02`）
点击顶部菜单栏图标（呈现原生圆角高亮底块）弹出 `312pt` 宽毛玻璃 `NSPopover`（带居中顶部三角指针，点击外部或 `Esc` 自动收起）：
- **FR-02.1 极简品牌顶栏**：左侧展示当前主题 `20pt` 图标 + `ScreenMind`；右侧展示单枚实时权限状态胶囊（全部就绪显示绿色 `● 权限已就绪`，缺核心权限显示琥珀色 `● 待授权`，点击直接跳转「偏好设置 → 系统权限」）。
- **FR-02.2 2×2 四大核心引擎触感瓷砖（零重叠、1:1 映射四大支柱）**：
  1. `截图与贴图 (⇧⌘A)` — 副文案「选区 · 窗口吸附 · Pin」
  2. `OCR 与翻译 (⇧⌘O)` — 副文案「本地识字 · 双栏问答」
  3. `屏幕录制 (⇧⌘R)` — 副文案「区域 / 全屏 · 剪辑导出」
  4. `超级剪贴板 (⇧⌘V)` — 副文案「历史记忆 · 图内 OCR」
- **FR-02.3 专属特色条：抓取当前窗口并问 AI（`⌥⌘A`）**：
  - 实时展示系统当前感知的前台活跃窗口名称（如 `Cursor · CaptureService.swift`），点击立即静默抓取该窗口画面并弹出悬浮 AI 问答。
- **FR-02.4 三枚独立原子工具胶囊**：
  - `贴图显示 (N) (⌥⌘P)`：一键临时隐藏/恢复桌面所有置顶贴图，高亮态反映当前可见状态；
  - `重复选区 (⌃⇧⌘A)`：复用上一次截图选区坐标；
  - `屏幕取色 (⌃⌘C)`：呼出像素放大镜取色并复制 HEX。
- **FR-02.5 极简底栏**：左侧 `偏好设置… (⌘,)`，右侧 `退出 (⌘Q)`。

### 2.3 后台偏好设置窗口（`FR-03`）
- **FR-03.1 黄金比例窗口尺寸**：
  - 独立打开或从主窗齿轮切入时，窗口宽度收敛为 **`790pt`**（最小 `720pt`），左侧导航栏 **`206pt`**，右侧内容区 **`584pt`**（内容卡片最大宽 `536pt`），浅底白卡 + 1px 行分隔线。
- **FR-03.2 严格 10 项分组导航顺序**：
  1. **基础 → 外观与主题**（默认首屏）：双主题卡片（内置 G1 / S3 缩略图标）、图标随主题联动、开机自启（`SMAppService`）、记住窗口尺寸与分栏比例。
  2. **智能与检索 → 大模型**：提供商选择（Claude / OpenAI / Gemini / OpenAI 兼容 / Ollama & LM Studio）、默认模型名、Keychain 加密 API Key（明暗切换）、自定义 Base URL、测试连通性、仅上传当前活动窗口开关、流式输出开关。
  3. **智能与检索 → MCP 扩展**：导入 `mcp.json`、添加/编辑/删除 MCP 服务器（`STDIO` / `Streamable HTTP & SSE`）、单条刷新工具列表与启用开关、写入类工具执行前确认弹窗开关、Token 走 Keychain。
  4. **智能与检索 → OCR 与翻译**：识别后自动复制、默认合并段落断行、AI 增强视觉模型（VLM）选择、默认翻译目标语言与翻译风格。
  5. **智能与检索 → 搜索与联网**：AI 融合搜索后端（Tavily / Perplexity / Brave / MCP）、搜索 API Key（Keychain）、回答末尾附引用角标 `[1][2]`、左栏划词搜索引擎列表与自定义 URL 模板（`{query}`）。
  6. **捕获与效率 → 截图与录制**：`✓ 完成` 同时贴图+复制、默认打码效果（毛玻璃高斯模糊 / 马赛克）、贴图 `Space` 原地二次标注、**全局双模式导出保存方式与 3 类默认目录配置**、默认录屏导出格式/帧率/系统音频内录。
  7. **捕获与效率 → 剪贴板**：唤出默认形态（`480pt` 极简单栏 / `960pt` 1:1 等宽双栏）、左键单击即自动复制、图片后台 Vision OCR 索引、自动清理周期（保留置顶）、隐私保护应用黑名单（1Password / Bitwarden / KeePassXC / 钥匙串访问 + 自定义）。
  8. **捕获与效率 → 快捷键**：按「核心工作流」「高频快捷辅助」分组展示全部快捷键，支持点击按键胶囊录制新组合并做冲突检测。
  9. **系统 → 关于**：展示实时联动当前主题的 `58pt` 官方定稿 Logo、版本号、`所见即所捕获，所捕获即所问答`、3 枚原生架构特性卡、检查更新与 MIT 许可信息。
  10. **系统 → 系统权限**：实时检测并展示屏幕录制、辅助功能、麦克风三项权限状态，提供一键跳转「系统设置 → 隐私与安全性」对应子面板按钮。

### 2.4 全局核心基础设施（`FR-04`）
- **FR-04.1 Carbon 全局热键中心（`HotKeyManager`）**：
  - 基于 `Carbon` `RegisterEventHotKey` 注册全局热键，无需辅助功能权限即可响应；支持动态重绑、持久化键位与冲突提示。
- **FR-04.2 Keychain 安全存储（`KeychainStore`）**：
  - 统一封装 `SecItemAdd` / `SecItemUpdate` / `SecItemCopyMatching` / `SecItemDelete`（服务名 `com.screenmind.secrets`），支持存储所有模型 API Key、搜索 API Key 与 MCP Token。
- **FR-04.3 全局双模式本地导出管理器（`ExportDestinationManager`）**：
  - 持久化全局保存模式（`saveToDefault` | `alwaysAsk`）及三类自定义目录（默认兜底：`~/Pictures/ScreenMind/`、`~/Movies/ScreenMind/`、`~/Documents/ScreenMind/`）。
  - 提供统一异步接口：根据当前模式或调用方显式指定，自动创建缺失默认目录并直接写入，或唤起原生 `NSSavePanel`（记住上次目录、预填带时间戳文件名）供用户自选路径；同时提供 `NSOpenPanel` 目录选择器供设置页与各工作台修改默认目录。
- **FR-04.4 权限检测与优雅降级（`PermissionManager`）**：
  - 屏幕录制：`CGPreflightScreenCaptureAccess()`；
  - 辅助功能：`AXIsProcessTrusted()`（未授权时不阻塞应用，剪贴板回车降级为仅复制并提示）；
  - 麦克风：`AVCaptureDevice.authorizationStatus(for: .audio)`（仅开启麦克风录屏时按需申请）。

---

## 3. 数据与状态模型（`ScreenMindCore`）

```swift
public enum AppTheme: String, Codable, Sendable {
    case appleMonochrome // 默认：苹果极简黑白灰 + G1 图标
    case citrusFrost     // 可选：柑橘冰霜 + S3 图标
}

public enum ExportSaveMode: String, Codable, Sendable {
    case defaultDirectory // 一键保存到默认目录（导出旁下拉 ▾ 可随时自选）
    case askEveryTime     // 每次导出直接弹出 macOS NSSavePanel
}

public enum ExportCategory: String, Codable, Sendable {
    case screenshot // 初始默认 ~/Pictures/ScreenMind/
    case recording  // 初始默认 ~/Movies/ScreenMind/
    case ocrText    // 初始默认 ~/Documents/ScreenMind/
}
```

---

## 4. 验收标准（Acceptance Criteria）

- [ ] 启动 `build/ScreenMind.app` 后无 Dock 占位（`LSUIElement = true`），顶部菜单栏呈现清晰 `18pt` 双层折角模板图标，深/浅壁纸下均清晰可读。
- [ ] 点击菜单栏图标弹出 `312pt` Control Center 风格 `NSPopover`，2×2 四大引擎瓷砖、`⌥⌘A` 抓窗口问 AI、3 枚原子工具胶囊与底栏均可交互，且无重复菜单项。
- [ ] 偏好设置窗口宽度精确收敛为 `790pt`（206pt 侧栏 + 584pt 内容），左侧 10 项严格按约定顺序分组排列，无横向溢出或大片空洞留白。
- [ ] 切换「苹果极简黑白灰 ↔ 柑橘冰霜」后，全应用配色与定稿图标（G1 ↔ S3）实时同步更新。
- [ ] 所有 API Key 仅通过 `KeychainStore` 读写，检查 `UserDefaults` 与 SQLite 文件中零明文密钥。
- [ ] 全局热键 `⇧⌘A / ⇧⌘O / ⇧⌘R / ⇧⌘V / ⌥⌘A / ⌘,` 在任意第三方应用处于前台时均可可靠触发。
- [ ] 在设置页自定义默认保存路径、恢复初始默认路径，以及切换「一键存默认 / 每次弹 `NSSavePanel`」后，所有导出入口均实时生效。
