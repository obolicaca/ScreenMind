# 当前开发任务与进度（Tasks）

> 里程碑总览见 [ROADMAP.md](ROADMAP.md)；具体功能的拆解票据按需存放在 `.scratch/<feature>/`（见 [agents/issue-tracker.md](agents/issue-tracker.md)）。

## 已完成（M0：工程基线）
- [x] 初始化本地 Git 仓库与 `.gitignore`
- [x] 搭建 SwiftPM 多模块工程与 4 个测试目标
- [x] 创建 `Resources/Info.plist`、`Resources/ScreenMind.entitlements` 与打包脚本（`scripts/bundle-app.sh`、`scripts/run.sh`）
- [x] 建立目录规范（`docs/PROJECT_STRUCTURE.md`）、文档索引（`docs/README.md`）与 `AGENTS.md` 长期协作规则
- [x] 完成 UI 原型探索与定稿：默认主开发主题「苹果极简黑白灰」+ 内置可选主题「柑橘冰霜」（见 `docs/features/ui-design-system.md`）

## 下一步（M1：截图/贴图 + 本地 OCR）
- [ ] 完成首次基线 `git commit`
- [ ] 在 `ScreenMindCore` 实现全局快捷键注册中心（`Carbon`）与权限引导逻辑
- [ ] 在 `CaptureEngine` 实现多显示器区域/窗口选区覆盖层与基础标注
- [ ] 在 `CaptureEngine` 实现无边框置顶贴图窗口（Pin）与悬浮动作条
- [ ] 在 `OCREngine` 实现 Apple Vision 本地文字识别与可编辑结果浮窗
- [ ] 联调 M1 验收闭环：快捷键截图 → 标注 → 复制/保存/贴图 & 框选 OCR
