import AIEngine
import ScreenMindCore
import SwiftUI

/// Direction B — Codex-style lightweight recessed queue tray tucked seamlessly behind the top of the composer card.
/// Shows queued tasks with minimal ghost `↳ 引导` (Steer), `pencil` (Edit), and `trash` (Delete) actions.
struct QueuedTasksTrayView: View {
    let queue: AITaskQueue
    let isStreaming: Bool
    let palette: ThemePalette
    let language: AppLanguage
    let onSteer: (UUID) -> Void
    let onEdit: (UUID) -> Void
    let onRemove: (UUID) -> Void
    let onClearAll: () -> Void

    var body: some View {
        if !queue.isEmpty {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(queue.items.enumerated()), id: \.element.id) { index, task in
                        CodexQueuedRowView(
                            task: task,
                            isStreaming: isStreaming,
                            palette: palette,
                            language: language,
                            onSteer: { onSteer(task.id) },
                            onEdit: { onEdit(task.id) },
                            onRemove: { onRemove(task.id) }
                        )

                        if index < queue.items.count - 1 {
                            Rectangle()
                                .fill(palette.subtleBorderColor)
                                .frame(height: 1)
                                .padding(.horizontal, 10)
                        }
                    }
                }
                .themedSlimScrollbar(palette: palette)
            }
            .frame(maxHeight: queue.count == 1 ? 34 : 106)
            .background(palette.isGlass ? palette.cardSurfaceColor : Color(hex: palette.bgWindowHex).opacity(0.84))
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: 9,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 9,
                    style: .continuous
                )
            )
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: 9,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 9,
                    style: .continuous
                )
                .stroke(palette.cardBorderColor, lineWidth: 1)
            )
            .padding(.horizontal, 10)
            .padding(.bottom, -1)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

private struct CodexQueuedRowView: View {
    let task: QueuedAITask
    let isStreaming: Bool
    let palette: ThemePalette
    let language: AppLanguage
    let onSteer: () -> Void
    let onEdit: () -> Void
    let onRemove: () -> Void

    @State private var isRowHovered = false
    @State private var isSteerHovered = false
    @State private var isEditHovered = false
    @State private var isDeleteHovered = false

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "arrow.turn.down.right")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(palette.textSecondaryColor.opacity(0.68))

            Text(task.singleLinePreview)
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            // Clean ghost `↳ 引导` (Steer) / `▶ 运行` (Run) action
            Button(action: onSteer) {
                HStack(spacing: 3.5) {
                    Image(systemName: isStreaming ? "arrow.turn.down.right" : "play.fill")
                        .font(.system(size: isStreaming ? 9.8 : 8.5, weight: .semibold))
                    Text(
                        isStreaming
                            ? L10n.text("引导", "Steer", language: language)
                            : L10n.text("运行", "Run", language: language)
                    )
                    .font(.system(size: 11.4, weight: .medium))
                }
                .foregroundStyle(
                    isSteerHovered
                        ? palette.accentInkColor
                        : palette.textSecondaryColor
                )
                .padding(.horizontal, 6)
                .frame(height: 22)
                .background(isSteerHovered ? palette.accentSoftColor : Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { isSteerHovered = $0 }
            .darkTooltip(
                isStreaming
                    ? L10n.text("立即插队引导当前会话", "Steer active conversation now", language: language)
                    : L10n.text("立即运行此排队指令", "Run queued task now", language: language),
                edge: .top
            )

            // Subtle pencil edit button
            Button(action: onEdit) {
                Image(systemName: "pencil")
                    .font(.system(size: 10.8, weight: .medium))
                    .foregroundStyle(
                        isEditHovered
                            ? palette.textPrimaryColor
                            : palette.textSecondaryColor.opacity(0.82)
                    )
                    .frame(width: 22, height: 22)
                    .background(isEditHovered ? palette.cardHoverColor : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { isEditHovered = $0 }
            .darkTooltip(L10n.text("放回输入框编辑", "Edit in composer", language: language), edge: .top)

            // Subtle trash delete button
            Button(action: onRemove) {
                Image(systemName: "trash")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(
                        isDeleteHovered
                            ? palette.statusDangerColor
                            : palette.textSecondaryColor.opacity(0.82)
                    )
                    .frame(width: 22, height: 22)
                    .background(isDeleteHovered ? palette.statusDangerColor.opacity(0.14) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { isDeleteHovered = $0 }
            .darkTooltip(L10n.text("删除此排队指令", "Remove from queue", language: language), edge: .top)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isRowHovered ? palette.cardHoverColor.opacity(0.55) : Color.clear)
        .onHover { isRowHovered = $0 }
    }
}
