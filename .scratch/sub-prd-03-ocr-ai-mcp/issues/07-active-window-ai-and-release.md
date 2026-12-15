# Issue 07: Active Window AI Panel (⌥⌘A), Full Coordinator Wiring, Live LocalProxy Test, Code Review & .output Release

Status: ready-for-agent
Spec: .scratch/sub-prd-03-ocr-ai-mcp/spec.md
Blocked by: 06

## Scope
- `ScreenMindApp/Overlay/`:
  - Add `.ocrCapture` lightweight mode to `SelectionOverlayMode` / `SelectionCanvasView` / `SelectionOverlayController`: dragging or clicking a snapped window immediately captures and completes with `.handoffOCR(asset)` on mouse-up without requiring an extra click on `✓`.
- `ScreenMindApp/ActiveWindowAI/ActiveWindowAIPanel.swift`:
  - Compact floating `NSPanel` (`440pt` wide, auto-growing height up to `560pt`, `16pt` corners, `.floating` level, dual theme tokens) triggered by `⌥⌘A` or Menu Bar featured strip.
  - Shows captured frontmost window app badge + thumbnail preview, 4 quick prompt chips, streaming reasoning + Markdown answer, follow-up input, Stop/Copy, and top-right `展开至双栏问答 ↗` button that hands off the exact image, OCR text, and conversation messages seamlessly into `OCRAISplitWindowController`.
- `ScreenMindApp/AppCoordinator.swift`:
  - Wire `⇧⌘O` (`ocrArea`): if a Pin is key window -> OCR that Pin; else launch `.ocrCapture` selection -> `OCRService.recognizeLocal` -> optional auto-copy + clipboard ingest -> open `OCRAISplitWindowController` (`.aiChat` focus on left OCR).
  - Wire `⌥⌘A` (`askActiveWindow`): if a Pin is key window -> open dual-pane AI with that Pin; else silently call `captureService.captureFrontmostWindow()` (or active display fallback if `activeWindowAIOnlyFrontmost == false`) + quick offline Vision OCR -> present `ActiveWindowAIPanel`.
  - Replace `routeAssetToOCR` and `routeAssetToAI` stubs completely with real `OCRAISplitWindowController` launches (carrying 2x Retina composite image without clobbering system clipboard).
  - Ensure `shutdown()` calls `mcpClientManager.shutdownAll()` so zero STDIO child processes leak on quit.
- Verification, Code Review & Release:
  - Run `./scripts/test.sh` (full Swift Testing suite across all targets).
  - Run live integration verification against user's local LocalProxy (`http://127.0.0.1:8000/v1`, model `openai/gpt-4o`): verify `/v1/models`, streaming reasoning + answer, multimodal image Q&A, VLM OCR, and translation.
  - Run dual-axis `code-review` (Standards + Spec in parallel) on `main...HEAD` and fix all discovered bugs/violations.
  - Build Release `.app` (`./scripts/bundle-app.sh release`), copy via `ditto` to `.output/ScreenMind.app`, verify `codesign --verify --deep --strict`, smoke-test launch, and update `docs/TASKS.md`, `docs/PROJECT_STRUCTURE.md`, `CHANGELOG.md`.

## Testing Seam (TDD)
- Full `./scripts/test.sh` pass across all test suites + live LocalProxy probe script in `.tmp/` (cleaned up afterwards) + Release bundle & launch verification.
