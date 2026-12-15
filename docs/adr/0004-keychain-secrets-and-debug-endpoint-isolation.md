# ADR-0004：密钥严格托管于 macOS Keychain，本地联调端点通过 `#if DEBUG` 隔离

- **状态**：提议中（待架构评审确认）
- **日期**：2026-12-15

## 背景
ScreenMind 支持 BYOK 多家大模型、联网搜索后端与 MCP 工具扩展，涉及大量敏感 API Key 与鉴权 Token；同时开发期需直连用户本机 LocalProxy 代理（`http://127.0.0.1:8000/v1`，模型 `openai/gpt-4o`）验证流式对话与多模态能力。

## 决策
1. 所有 API Key、搜索密钥、MCP 凭据与敏感环境变量**唯一合法持久化位置为 macOS Keychain（`KeychainStore`，Service `com.screenmind.secrets`）**，严禁写入 `UserDefaults`、SQLite、JSON 配置文件或日志。
2. 本机 LocalProxy 测试配置（Base URL 与测试模型名）在正式实现阶段通过 `#if DEBUG` 编译隔离，**Release 构建默认不包含任何本地回环测试地址**，且联调密钥同样在运行时写入 Keychain、不硬编码进代码仓库。
3. 抓当前窗口问 AI（`⌥⌘A`）默认仅上传当前前台活跃窗口截图，MCP 写入类工具调用前强制经用户确认。

## 备选方案
- **使用 `.env` 或本地 JSON 存密钥**：极易意外提交到 Git 或被其他本地进程明文读取，不符合 macOS 安全最佳实践。

## 影响
- **正向**：满足个人极客与未来开源用户的最高隐私信任标准，开发测试体验与发行包洁净度兼得。
- **权衡**：ad-hoc 签名在重编译后可能触发系统钥匙串访问提示，建议开发期使用固定本地签名标识或在文档中给出清晰指引。
