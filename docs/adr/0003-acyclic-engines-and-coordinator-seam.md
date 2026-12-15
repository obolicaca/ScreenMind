# ADR-0003：强制业务引擎横向零耦合，通过 `AppCoordinator` 编排跨引擎联动

- **状态**：提议中（待架构评审确认）
- **日期**：2026-12-15

## 背景
ScreenMind 五大功能高度联动：截图完成后需同时贴图并入库剪贴板、截图选区需直达录屏、OCR 需支持升级到 AI 视觉精校（VLM）、剪贴板需支持多选送入 AI、录屏需支持截当前帧送入 OCR 或 AI。如果引擎之间直接相互 `import`，将迅速演变为网状循环依赖，难以独立编译与测试。

## 决策
1. 保持 `Package.swift` 中严格的 DAG 依赖：除 `ClipboardEngine` 依赖 `ScreenMindStorage + OCREngine`、`AIEngine` 依赖 `ScreenMindStorage` 之外，**五大业务引擎彼此横向禁止直接依赖**。
2. `OCREngine` 保持 100% 纯离线（仅依赖 `ScreenMindCore`）；VLM 增强识别归属 `AIEngine`，由 `AppCoordinator` 编排结果回填至双栏左栏，避免把网络/AI 依赖传递污染到 `ClipboardEngine`。
3. 所有跨引擎工作流跳转与数据交接（如截图选区直交录屏、截图入库剪贴板、剪贴板多选送入 AI）统一通过 `ScreenMindApp` 中的 `AppCoordinator` 接缝完成。

## 备选方案
- **引擎间直接互调或引入全局事件总线**：引擎互调会导致模块边界崩塌；过早引入泛化 EventBus 反而弱化编译期类型检查。

## 影响
- **正向**：每个引擎可独立演进、独立替换测试适配器、大幅降低后续新增功能对既有模块的侵入。
- **权衡**：`AppCoordinator` 需保持克制，仅做薄编排与窗口路由，不得承载具体业务逻辑；后续若路由增长，可按领域拆分为子 Coordinator。
