import CaptureEngine
import ScreenMindCore
import SwiftUI

/// Snipaste-style double-layer floating toolbar (`FR-02.1` + `FR-02.2`).
/// Strictly unified across BOTH full-screen screenshot selection overlay and borderless Pin `Space` inline editing
/// with zero bottom shadow artifacts (`Bug 1` & `Bug 2`) and crisp dark floating tooltips (`Bug 3`).
struct AnnotationToolbarView: View {
    @ObservedObject var editorState: AnnotationEditorState
    let mode: AnnotationToolbarMode
    let defaultSaveDisplayPath: String
    let completeActionPinAndCopy: Bool

    let onPin: () -> Void
    let onScrollCapture: () -> Void
    let onStartRecording: () -> Void
    let onOCR: () -> Void
    let onAskAI: () -> Void
    let onCancel: () -> Void
    let onSave: (ExportSaveMode?) -> Void
    let onCopyOnly: () -> Void
    let onComplete: () -> Void

    private var palette: ThemePalette { editorState.palette }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            primaryToolbarRow

            AnnotationPropertyBarView(editorState: editorState)
        }
        .padding(1)
        .fixedSize()
    }

    private var primaryToolbarRow: some View {
        HStack(spacing: 3) {
            // Group 1: 8 Annotation Tools
            toolButton(.shape, symbol: "square.on.circle", help: "形状（矩形 / 圆形）")
            toolButton(.lineArrow, symbol: "arrow.up.right", help: "直线与箭头")
            toolButton(.pen, symbol: "highlighter", help: "自由画笔")
            toolButton(.highlighter, symbol: "pencil.tip", help: "荧光记号笔")
            toolButton(.gaussianBlur, symbol: "aqi.medium", help: "高斯模糊隐私打码")
            toolButton(.stepCounter, symbol: "1.circle", help: "步骤序号标 (①②③)")
            serifTextToolButton
            toolButton(.eraser, symbol: "eraser", help: "橡皮擦（局部擦除 / 整条擦除）")

            toolbarDivider

            // Group 2: Edit History
            actionButton(symbol: "arrow.uturn.backward", help: "撤销 (⌘Z)", disabled: !editorState.canUndo) {
                editorState.undo()
            }
            actionButton(symbol: "arrow.uturn.forward", help: "重做 (⇧⌘Z)", disabled: !editorState.canRedo) {
                editorState.redo()
            }
            actionButton(symbol: "trash", help: "清空全部标注", disabled: !editorState.hasAnnotations) {
                editorState.clearAll()
            }

            toolbarDivider

            // Group 3: Cross-Engine Handoff (100% unified across selectionOverlay and pinInlineEdit)
            actionButton(
                symbol: "pin",
                help: mode == .pinInlineEdit ? "复制为新贴图副本 (Pin)" : "仅贴图置顶到桌面 (Pin)",
                action: onPin
            )
            actionButton(
                symbol: "arrow.up.and.down.text.horizontal",
                help: "滚动长截图（后续迭代）",
                action: onScrollCapture
            )
            actionButton(
                symbol: "record.circle",
                help: mode == .pinInlineEdit ? "录制当前贴图所在区域" : "直接录制当前选区（无需重框选）",
                action: onStartRecording
            )
            actionButton(
                symbol: "text.viewfinder",
                help: "OCR 离线识字与翻译",
                action: onOCR
            )
            actionButton(
                symbol: "sparkles",
                help: "发给 AI 多模态问答",
                action: onAskAI
            )

            toolbarDivider

            // Group 4: Output & Finish (100% unified across selectionOverlay and pinInlineEdit)
            actionButton(
                symbol: "xmark",
                help: mode == .pinInlineEdit ? "取消本次编辑 (Esc)" : "取消截图 (Esc)",
                action: onCancel
            )
            dualModeSaveControl
            actionButton(
                symbol: "doc.on.doc",
                help: mode == .pinInlineEdit ? "复制贴图到剪贴板 (⌘C)" : "仅复制到剪贴板并关闭 (⌘C)",
                action: onCopyOnly
            )

            Button(action: onComplete) {
                Image(systemName: "checkmark")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 28)
                    .background(Color(hex: palette.accentPrimaryHex))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .darkTooltip(completeButtonTooltip, edge: .top)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(Color(hex: palette.bgWindowHex).opacity(0.98))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.black.opacity(0.14), lineWidth: 1)
        )
    }

    private var completeButtonTooltip: String {
        if mode == .pinInlineEdit {
            return "保存新标注并返回纯净贴图 (Space)"
        }
        return completeActionPinAndCopy ? "完成：同时贴图置顶 + 复制到剪贴板 (↵)" : "完成：复制到剪贴板 (↵)"
    }

    /// Dual-mode local save button (`⌘S` default mode + compact `▾` instant choice, pure borderless matching sibling icons).
    private var dualModeSaveControl: some View {
        HStack(spacing: 0) {
            Button {
                onSave(nil)
            } label: {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    .frame(width: 24, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .darkTooltip("保存本地 (⌘S) · 默认目录：\(defaultSaveDisplayPath)", edge: .top)

            Button {
                presentSaveModeMenu()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex).opacity(0.72))
                    .frame(width: 13, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .darkTooltip("切换本次保存方式", edge: .top)
        }
    }

    private var serifTextToolButton: some View {
        let isActive = editorState.activeTool == .text
        return Button {
            editorState.selectTool(.text)
        } label: {
            Text("T")
                .font(.system(size: 15.5, weight: isActive ? .semibold : .regular, design: .serif))
                .foregroundStyle(isActive ? .white : Color(hex: palette.textPrimaryHex))
                .frame(width: 28, height: 28)
                .background(isActive ? Color(hex: palette.accentPrimaryHex) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .darkTooltip("原地文字标注", edge: .top)
    }

    private func presentSaveModeMenu() {
        let onSaveAction = onSave
        let items: [(title: String, action: () -> Void)] = [
            ("一键存至默认路径 (\(defaultSaveDisplayPath))", { onSaveAction(.defaultDirectory) }),
            ("自选路径另存为… (⇧⌘S)", { onSaveAction(.askEveryTime) })
        ]
        ToolbarPopupMenuHelper.popUp(items: items)
    }

    private func toolButton(_ tool: AnnotationToolKind, symbol: String, help: String) -> some View {
        let isActive = editorState.activeTool == tool
        return Button {
            editorState.selectTool(tool)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: isActive ? .semibold : .regular))
                .foregroundStyle(isActive ? .white : Color(hex: palette.textPrimaryHex))
                .frame(width: 28, height: 28)
                .background(isActive ? Color(hex: palette.accentPrimaryHex) : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .darkTooltip(help, edge: .top)
    }

    private func actionButton(
        symbol: String,
        help: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Color(hex: palette.textPrimaryHex).opacity(disabled ? 0.30 : 1.0))
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .darkTooltip(help, edge: .top)
    }

    private var toolbarDivider: some View {
        Rectangle()
            .fill(Color.black.opacity(0.10))
            .frame(width: 1, height: 18)
            .padding(.horizontal, 2)
    }
}

/// Lightweight AppKit `NSMenu` popup helper so split-button chevrons on non-activating floating panels
/// render via plain SwiftUI `Button`s at 100% crisp contrast (never dimmed by `NSPopUpButton`).
@MainActor
final class ToolbarPopupMenuHelper: NSObject {
    struct MenuEntry {
        let title: String
        let attributedTitle: NSAttributedString?
        let isSelected: Bool
        let action: () -> Void

        init(
            title: String,
            attributedTitle: NSAttributedString? = nil,
            isSelected: Bool = false,
            action: @escaping () -> Void
        ) {
            self.title = title
            self.attributedTitle = attributedTitle
            self.isSelected = isSelected
            self.action = action
        }
    }

    private static var activeHelper: ToolbarPopupMenuHelper?
    private var actions: [Int: () -> Void] = [:]

    static func popUp(items: [(title: String, action: () -> Void)], separatorIndices: Set<Int> = []) {
        popUp(
            entries: items.map { MenuEntry(title: $0.title, action: $0.action) },
            separatorIndices: separatorIndices
        )
    }

    static func popUp(entries: [MenuEntry], separatorIndices: Set<Int> = []) {
        let helper = ToolbarPopupMenuHelper()
        let menu = NSMenu()
        menu.autoenablesItems = false

        for (index, entry) in entries.enumerated() {
            if separatorIndices.contains(index) {
                menu.addItem(.separator())
            }
            let item = NSMenuItem(title: entry.title, action: #selector(handleMenuItem(_:)), keyEquivalent: "")
            if let attr = entry.attributedTitle {
                item.attributedTitle = attr
            }
            item.state = entry.isSelected ? .on : .off
            item.target = helper
            item.tag = index
            item.isEnabled = true
            helper.actions[index] = entry.action
            menu.addItem(item)
        }

        activeHelper = helper
        let location = NSEvent.mouseLocation
        menu.popUp(positioning: nil, at: NSPoint(x: location.x - 16, y: location.y - 14), in: nil)
        activeHelper = nil
    }

    @objc private func handleMenuItem(_ sender: NSMenuItem) {
        actions[sender.tag]?()
    }
}
