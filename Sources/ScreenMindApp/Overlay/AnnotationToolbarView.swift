import CaptureEngine
import ScreenMindCore
import SwiftUI

enum AnnotationToolbarContext {
    case selectionOverlay
    case pinInlineEdit
}

/// Snipaste-style double-layer floating toolbar (`FR-02.1` + `FR-02.2`).
/// Reused across both full-screen screenshot selection overlay and borderless Pin `Space` inline editing.
struct AnnotationToolbarView: View {
    @ObservedObject var editorState: AnnotationEditorState
    let context: AnnotationToolbarContext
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
        .padding(6)
        .fixedSize()
    }

    private var primaryToolbarRow: some View {
        HStack(spacing: 3) {
            // Group 1: 8 Annotation Tools
            toolButton(.shape, symbol: "square.on.circle", help: "形状（矩形 / 圆形）")
            toolButton(.lineArrow, symbol: "arrow.up.right", help: "直线与箭头")
            toolButton(.pen, symbol: "pencil.tip", help: "自由画笔")
            toolButton(.highlighter, symbol: "highlighter", help: "荧光记号笔")
            toolButton(.gaussianBlur, symbol: "aqi.medium", help: "高斯模糊隐私打码")
            toolButton(.stepCounter, symbol: "1.circle", help: "步骤序号标 (①②③)")
            toolButton(.text, symbol: "textformat", help: "原地文字标注")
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

            if context == .selectionOverlay {
                toolbarDivider

                // Group 3: Cross-Engine Handoff
                actionButton(symbol: "pin", help: "仅贴图置顶到桌面 (Pin)", action: onPin)
                actionButton(symbol: "arrow.up.and.down.text.horizontal", help: "滚动长截图（后续迭代）", action: onScrollCapture)
                actionButton(symbol: "record.circle", help: "直接录制当前选区（无需重框选）", action: onStartRecording)
                actionButton(symbol: "text.viewfinder", help: "OCR 离线识字与翻译", action: onOCR)
                actionButton(symbol: "sparkles", help: "发给 AI 多模态问答", action: onAskAI)

                toolbarDivider

                // Group 4: Output & Finish
                actionButton(symbol: "xmark", help: "取消截图 (Esc)", action: onCancel)
                dualModeSaveControl
                actionButton(symbol: "doc.on.doc", help: "仅复制到剪贴板并关闭 (⌘C)", action: onCopyOnly)

                Button(action: onComplete) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 28)
                        .background(Color(hex: palette.accentPrimaryHex))
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .help(completeActionPinAndCopy ? "完成：同时贴图置顶 + 复制到剪贴板 (↵)" : "完成：复制到剪贴板 (↵)")
            } else {
                toolbarDivider

                actionButton(symbol: "xmark", help: "取消本次编辑 (Esc)", action: onCancel)

                Button(action: onComplete) {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11.5, weight: .bold))
                        Text("保存")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Color(hex: palette.accentPrimaryHex))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("合成新标注并返回纯净贴图 (Space)")
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(Color(hex: palette.bgWindowHex).opacity(0.98))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.black.opacity(0.11), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.16), radius: 12, y: 4)
    }

    /// Dual-mode local save button (`⌘S` default mode + `▾` instant choice between default path and `NSSavePanel`).
    private var dualModeSaveControl: some View {
        HStack(spacing: 0) {
            Button {
                onSave(nil)
            } label: {
                Image(systemName: "square.and.arrow.down")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    .frame(width: 26, height: 28)
            }
            .buttonStyle(.plain)
            .help("保存本地 (⌘S) · 默认目录：\(defaultSaveDisplayPath)")

            Menu {
                Button("一键存至默认路径 (\(defaultSaveDisplayPath))") {
                    onSave(.defaultDirectory)
                }
                Button("自选路径另存为… (⇧⌘S)") {
                    onSave(.askEveryTime)
                }
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .frame(width: 14, height: 28)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("切换本次保存方式")
        }
        .background(Color.black.opacity(0.03))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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
        .help(help)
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
        .help(help)
    }

    private var toolbarDivider: some View {
        Rectangle()
            .fill(Color.black.opacity(0.10))
            .frame(width: 1, height: 18)
            .padding(.horizontal, 2)
    }
}
