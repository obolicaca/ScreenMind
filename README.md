# ScreenMind

macOS 原生菜单栏效率工具（Swift 6 + SwiftUI + AppKit，macOS 14.0+，纯 SwiftPM 工程）。

围绕「**所见即所捕获，所捕获即所问答**」整合五大核心能力：
- **截图与贴图**：区域/窗口选区、基础标注、无边框置顶贴图（Pin）
- **本地 + AI 增强 OCR**：默认 Apple Vision 离线识别，复杂公式/表格/代码可一键切换视觉模型增强
- **剪贴板记忆**：SQLite FTS5 全文检索、隐私过滤、图片后台自动 OCR、键盘优先悬浮粘贴
- **悬浮 AI 问答**：可置顶流式 Markdown 多轮对话，BYOK 多模型 + 本地模型，支持抓当前窗口直接问 AI
- **屏幕录制**：基于 ScreenCaptureKit 的 MP4 / GIF 录制，支持系统内录声音 + 麦克风

## 快速开始

### 环境要求
- macOS 14.0 (Sonoma) 及以上（Apple Silicon `arm64`）
- Swift 6+ Command Line Tools（无需安装 `Xcode.app`）

### 常用命令

```bash
# 编译 SwiftPM 工程
swift build

# 编译、组装并 ad-hoc 签名 build/ScreenMind.app
./scripts/bundle-app.sh

# 编译、打包并直接启动 ScreenMind.app
./scripts/run.sh

# 运行单元测试（兼容纯 Command Line Tools 与 Xcode 环境）
./scripts/test.sh
```

## 官方展示网站与 GitHub Pages 托管

官方对客产品展示站点位于 [`website/`](website/index.html)，采用纯静态 HTML + CSS + 原生 JS（零 Node/npm 构建依赖、零外部 CDN，全相对路径 `./`，已内置 `.nojekyll`），内置 6 套与 macOS 客户端 1:1 同步的主题、2 套矢量 Logo 及中/英文实时切换。

### 本地预览

```bash
# 方式一：直接双击或通过系统默认浏览器离线打开
open website/index.html

# 方式二：本地静态服务预览（推荐）
python3 -m http.server 8765 --bind 127.0.0.1 --directory website
# 访问 http://127.0.0.1:8765/
```

### 自动部署至 GitHub Pages

仓库已配置 [`.github/workflows/pages.yml`](.github/workflows/pages.yml)：
1. 在 GitHub 仓库的 **Settings → Pages → Build and deployment** 中将 Source 设为 **GitHub Actions**；
2. 当 `main` 分支上的 `website/` 目录发生更新时，工作流会自动构建并发布到 `https://<username>.github.io/<repo>/`（也支持在 Actions 页面手动触发 `workflow_dispatch`）。

## 文档导航

所有正式文档均位于 [`docs/`](docs/README.md)：
- [文档总索引](docs/README.md)
- [项目目录与文件管理规范](docs/PROJECT_STRUCTURE.md)
- [产品与技术架构设计](docs/ARCHITECTURE.md)
- [开发路线图](docs/ROADMAP.md)
- [当前任务与进度](docs/TASKS.md)
- [AI Agent 协作规范](AGENTS.md)
- [版本变更记录](CHANGELOG.md)
