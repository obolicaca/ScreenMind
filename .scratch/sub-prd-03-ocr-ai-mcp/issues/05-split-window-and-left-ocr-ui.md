# Issue 05: 1:1 Equal-Split Window, Center-Seam Titlebar & Left OCR Workbench UI

Status: ready-for-agent
Spec: .scratch/sub-prd-03-ocr-ai-mcp/spec.md
Blocked by: 01, 02, 04

## Scope
- `ScreenMindApp/OCRAISplit/`:
  - `OCRAISplitViewModel.swift`: MainActor ObservableObject holding split ratio (`0.50` default, clamped `0.32...0.68`), right pane mode (`.aiChat` / `.translation`), window pinned state, OCR text state (current text, initial raw text, view mode `.plainText` / `.markdown` / `.code`, merge-linebreaks toggle, font scale cycle, find-in-page query & match navigation, original screenshot drawer toggle, TTS synthesizer `NSSpeechSynthesizer` / `AVSpeechSynthesizer` speak/stop, VLM enhancement streaming state, status bar metrics: engine, duration ms, detected languages, char/line count).
  - `OCRAISplitWindowController.swift`: `NSWindow` (`1080 × 700pt` default, `920 × 560pt` min, remembers geometry when enabled), custom `44pt` unified titlebar with macOS traffic lights + `识别结果` title, center `AI 问答 | 翻译对照` segmented control whose center seam is pixel-locked to `splitRatio * totalWidth` and tracks smoothly during divider dragging, and right-aligned `⚙️ 偏好设置 (⌘,)` + `📌 置顶窗口` controls. Handles smooth window width transition when opening/returning from Settings (`1080pt ↔ 790pt`).
  - `LeftOCRWorkbenchView.swift`:
    - Single-row `38pt` rounded white icon toolbar matching right-pane toolbar height 1:1, with hover tooltips and right-edge popovers anchored leftward:
      1. View modes: Plain Text / Markdown Rendered / Code Monospace
      2. Text tools: Merge/Restore line breaks, Clean extra spaces, Font size cycle, System TTS speak/stop, Find in page (`⌘F`)
      3. Image & recapture: Original screenshot drawer toggle, Re-capture OCR (`⇧⌘O`)
      4. Multi-engine search popover (Google, Bing, Baidu, GitHub, Stack Overflow, Zhihu, Wikipedia + custom templates; uses active selection or first-line keyword)
      5. Output & handoff: Copy all (`⌘C`), Send to Translate, Send to AI, Dual-mode Export `.md` / `.txt` (via `ExportDestinationManager` supporting default dir + `NSSavePanel`)
      6. Primary dark/accent button: AI VLM Visual Enhance
    - Collapsible original screenshot comparison drawer + collapsible `⌘F` find bar with prev/next/count.
    - Editable plain/code text view + Markdown preview view.
    - Bottom minimal status bar (`Vision · XXms · 中 / 英 · N 字符 · M 行` + Restore initial raw OCR text button).
  - `NativeMarkdownView.swift`: Reusable zero-dependency SwiftUI Markdown renderer (headings, paragraphs, bold/italic/inline code, ordered/unordered lists, tables, blockquotes, fenced code blocks with language badge and one-click Copy button) shared by Left OCR Markdown view and Right AI Chat / Translation panes.

## Testing Seam (TDD)
- Build + unit tests for pure layout math (`SplitTitlebarLayout` clamping & center-seam coordinate calculation) and `OCRAISplitViewModel` state transitions (line-break merge/restore, restore original text, find-in-page match indexing, export filename generation).
