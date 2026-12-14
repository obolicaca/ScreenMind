# ScreenMind 开发路线图（Roadmap）

本路线图源自 [ARCHITECTURE.md](ARCHITECTURE.md) 第 7 节，用于追踪长期里程碑；当前正在执行的细粒度任务请见 [TASKS.md](TASKS.md)。

## M0：工程初始化与协作基线（已完成）
- SwiftPM 8 模块工程骨架、资源文件与 `.app` 打包/启动脚本
- 本地 Git 仓库、忽略规则、目录与文件管理规范、AI Agent 协作配置

## M1：应用骨架 + 截图/标注/贴图 + 本地 OCR
- 权限状态检测与首次引导弹窗、全局快捷键注册中心（`Carbon`）
- `CaptureEngine`：多屏区域/窗口吸附选区、基础标注（矩形/箭头/文字/马赛克、撤销/重做）、贴图置顶（Pin）、悬浮动作条
- `OCREngine`：Apple Vision 本地 OCR、框选即识别浮窗（可编辑、自动复制）
- **验收标准**：能用快捷键流畅完成截图 → 标注 → 复制/保存/贴图，以及框选文字毫秒级本地 OCR。

## M2：剪贴板管理器 + SQLite FTS5 + 后台图片 OCR
- `ScreenMindStorage`：SQLite3 + FTS5 数据库初始化、媒体落盘与 30 天 / 1000 条自动清理器
- `ClipboardEngine`：`NSPasteboard` 轮询监听、密码管理器隐私过滤、SHA256 去重、图片后台 Vision OCR
- 键盘优先悬浮列表 UI（搜索、方向键/数字键选择、右侧预览、置顶、回车自动粘贴）
- **验收标准**：复制文本/图片后自动入库，能通过图片中的中英文文字毫秒级搜出该截图并回车粘贴。

## M3：AI 问答浮窗 + 多模型接入 + 全链路闭环
- `ScreenMindCore` Keychain 密钥管理 + 模型配置设置页（OpenAI / Claude / Gemini / OpenAI 兼容 / Ollama & LM Studio）
- `AIEngine`：多提供商 SSE 流式请求、多模态图片附件、快捷指令管理、对话历史持久化
- 可置顶悬浮 AI 问答窗（流式 Markdown、代码块一键复制、多轮追问）
- **全链路打通**：截图浮条「问 AI」、贴图右键「问 AI」、OCR 浮窗「AI 增强/追问」、剪贴板单选/多选「送入 AI」、快捷键「抓当前窗口问 AI」
- **验收标准**：任一捕获入口均可一键拉起 AI 浮窗并获得流式多模态回答。

## M4：屏幕录制 + 开源发布打包
- `RecorderEngine`：区域/窗口/全屏录屏、MP4 (H.264/HEVC) 与 GIF 导出、系统内录音频 + 麦克风
- 录制状态栏控制条与录后快捷预览
- 完善 `README.md`、开源协议、`scripts/package-dmg.sh` 与 Homebrew Cask 模板
- **验收标准**：稳定录制带系统声音/麦克风的 MP4 与流畅 GIF，可一键打包独立分发的 `ScreenMind.dmg`。
