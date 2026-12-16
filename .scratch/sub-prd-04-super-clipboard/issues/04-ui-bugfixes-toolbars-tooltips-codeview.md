# Ticket 04: 修复悬浮工具条阴影、统一贴图编辑工具条、全局黑色悬浮 Tooltip 与代码块视图空白

Status: resolved

## Answer
Fixed all 4 UI/UX bugs:
1. Disabled `FloatingToolbarPanel.hasShadow` and removed `.shadow(...)` on `AnnotationToolbarView` & `AnnotationPropertyBarView` (zero bottom gray shadow).
2. Unified `AnnotationToolbarView` so Pin `Space` inline editing displays the exact same 4 groups as screenshot selection, with full composited Pin duplicate, scroll capture toast, record region, OCR, AI, dual-mode save, copy, cancel, and save-confirm handlers.
3. Implemented `FloatingTooltipLayoutMath` + zero-clipping top-level charcoal-black `FloatingDarkTooltipPresenter` / `.darkTooltip(_:edge:)` and wired it across OCR/AI/Translation, Screenshot Overlay, Pin Edit, and Active Window AI icon buttons.
4. Fixed `OCRPlainTextEditor` monospace (`</>`) zero-width container bug via `OCRTextContainerSpec` + `AutoSizingOCRScrollView`.
Verified 100/100 tests passing via `./scripts/test.sh`.
Spec: .scratch/sub-prd-04-super-clipboard/spec.md
Blocked by: none

## Scope
1. **缺陷 #1**：关闭 `FloatingToolbarPanel.hasShadow` 并移除 `AnnotationToolbarView` / `AnnotationPropertyBarView` 上的 `.shadow(...)`，彻底消除图一/图二工具条下方灰影。
2. **缺陷 #2**：`AnnotationToolbarView` 统一截图选区与贴图 `Space` 原地编辑的完整 4 组双层工具条（零缺失、统一样式）；扩展 `PinnedImagePanel` 与 `PinWindowManager` 在贴图编辑态下先合成未提交标注再完整执行克隆新贴图、长截图提示、录屏交接、OCR、AI、双模式保存、仅复制、取消与保存返回。
3. **缺陷 #3**：在 `ScreenMindCore` 新增 `FloatingTooltipLayoutMath`；在 `ScreenMindApp/Shared/` 新增全局零裁切 `FloatingDarkTooltipPresenter`（炭黑圆角白字顶层穿透 `NSPanel` + `NSTrackingArea(.activeAlways)`）与 `.darkTooltip(_:edge:)`，全覆盖双栏 OCR/AI/翻译、截图工具条、贴图编辑工具条与抓窗口 AI 全部图标按钮并移除重复 `.help()`。
4. **顺带缺陷 #4**：修复 `OCRPlainTextEditor` 在 `</>` 等宽模式下的 `NSTextView` `minSize`/`maxSize`/`textContainer.containerSize` 同步问题，确保代码视图稳定渲染与滚动高亮。
5. 在 `ScreenMindCoreTests` 与 `CaptureEngineTests` 补充 TDD 回归测试。
