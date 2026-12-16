# Ticket 05: 超级剪贴板 480pt↔960pt 浮窗、Maccy 来源卡与设置页剪贴板升级

Status: resolved

## Answer
Built `SuperClipboardWindowController` (`480pt <-> 960pt` zero-jitter `NSPanel`, `previousFrontmostApp` capture, full keyboard monitor, unified 40pt titlebar), `SuperClipboardViewModel`, `SuperClipboardListView`, `SuperClipboardDetailView` (including image `原图 / 图内 OCR 文字` toggle, Maccy 4-row metadata card, bottom action bar, and `.darkTooltip` coverage across all icons), and extracted `SettingsClipboardPaneView` (retention days/max items, visual `.app`/manual privacy blacklist, manual cleanup). Zero-warning build verified.
Spec: .scratch/sub-prd-04-super-clipboard/spec.md
Blocked by: 03, 04

## Scope
1. 在 `Sources/ScreenMindApp/SuperClipboard/` 实现：
   - `SuperClipboardWindowController`（`.floating` `NSPanel`、捕获 `previousFrontmostApp`、`480pt ↔ 960pt` 左栏零跳动防出屏平滑展开/收起、完整窗口快捷键）；
   - `SuperClipboardViewModel`（订阅 `ClipboardService` 实时更新、FTS5 搜索防抖、5 类筛选、多选、置顶、单击复制瞬时 `✓ 已复制` 与实时刷新 `copyCount`/`lastCopiedAt`、双击展开或自动粘贴、右键菜单与跨模块动作回调）；
   - `SuperClipboardListView`（40pt 统一顶栏、全宽搜索框高亮+`×`、5 枚图标筛选+`多选清空 (N)`+双选项`一键清空`、置顶分区+1px 分隔线、带缓存真实来源应用图标、图片微缩图+`OCR`/`OCR 命中` 徽标、多选底栏，全图标接入 `.darkTooltip`）；
   - `SuperClipboardDetailView`（来源头+`原图 / 图内 OCR 文字` 切换+置顶/删除、纯白预览卡、固定 4 行 Maccy 结构化来源元信息卡、底部联动栏 `贴图 Pin`/`OCR·翻译`/`纯文本 (⇧↵)`/`送入 AI`/`↵ 直接粘贴`，全图标接入 `.darkTooltip`）。
2. 提取并升级 `Sources/ScreenMindApp/Settings/SettingsClipboardPaneView.swift`：补齐保留天数、最大条数、隐私黑名单可视化增删（含 `NSOpenPanel` 选 `.app` 自动读取 Bundle ID、手动输入、删除、重置默认）与「立即清理过期历史」按钮。
