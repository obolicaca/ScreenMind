import AIEngine
import ScreenMindCore
import SwiftUI

/// Codex / Antigravity-inspired docked task queue tray tucked directly above the AI composer card.
/// Shows pending follow-up tasks with one-click "引导 / Steer" (immediate interrupt & inject),
/// "编辑 / Edit" (pop back into composer), and "移除 / Remove".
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
            VStack(spacing: 0) {
                if queue.count > 1 {
                    HStack(spacing: 6) {
                        Image(systemName: "clock.arrow.2.circlepath")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                        Text(
                            L10n.text(
                                "排队中的指令 · \(queue.count) 条",
                                "Queued Tasks · \(queue.count)",
                                language: language
                            )
                        )
                        .font(.system(size: 10.4, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))

                        Spacer()

                        Button {
                            onClearAll()
                        } label: {
                            Text(L10n.text("清空", "Clear", language: language))
                                .font(.system(size: 10.2, weight: .medium))
                                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                        }
                        .buttonStyle(.plain)
                        .darkTooltip(L10n.text("清空所有待执行指令", "Clear all queued tasks", language: language), edge: .top)
                    }
                    .padding(.horizontal, 11)
                    .padding(.top, 6)
                    .padding(.bottom, 4)

                    Divider()
                        .overlay(Color.black.opacity(0.06))
                }

                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(queue.items.enumerated()), id: \.element.id) { index, task in
                            QueuedTaskRowView(
                                task: task,
                                index: index,
                                totalCount: queue.count,
                                isStreaming: isStreaming,
                                palette: palette,
                                language: language,
                                onSteer: { onSteer(task.id) },
                                onEdit: { onEdit(task.id) },
                                onRemove: { onRemove(task.id) }
                            )

                            if index < queue.items.count - 1 {
                                Divider()
                                    .overlay(Color.black.opacity(0.05))
                                    .padding(.horizontal, 10)
                            }
                        }
                    }
                }
                .frame(maxHeight: queue.count == 1 ? 38 : 114)
            }
            .background(Color(hex: palette.bgWindowHex).opacity(0.96))
            .clipShape(
                UnevenRoundedRectangle(
                    topLeadingRadius: 10,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 10,
                    style: .continuous
                )
            )
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: 10,
                    bottomLeadingRadius: 0,
                    bottomTrailingRadius: 0,
                    topTrailingRadius: 10,
                    style: .continuous
                )
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
            )
            .padding(.horizontal, 8)
            .padding(.bottom, -1)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

private struct QueuedTaskRowView: View {
    let task: QueuedAITask
    let index: Int
    let totalCount: Int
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
            if totalCount > 1 {
                Text("\(index + 1)")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .frame(width: 15, height: 15)
                    .background(Color(hex: palette.bgCanvasHex))
                    .clipShape(Circle())
            } else {
                Image(systemName: "clock")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.85))
            }

            Text(task.singleLinePreview)
                .font(.system(size: 11.8, weight: .regular))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
                .lineLimit(1)
                .truncationMode(.tail)

            if task.attachmentCount > 0 {
                HStack(spacing: 2.5) {
                    Image(systemName: "clipboard")
                        .font(.system(size: 8.8, weight: .medium))
                    Text("\(task.attachmentCount)")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                }
                .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                .padding(.horizontal, 5)
                .padding(.vertical, 1.5)
                .background(Color(hex: palette.accentSoftHex))
                .clipShape(Capsule())
            }

            Spacer(minLength: 4)

            // Steer / Run now button
            Button(action: onSteer) {
                HStack(spacing: 3.5) {
                    Image(systemName: isStreaming ? "arrow.turn.down.right" : "play.fill")
                        .font(.system(size: isStreaming ? 9.8 : 8.5, weight: .semibold))
                    Text(
                        isStreaming
                            ? L10n.text("引导", "Steer", language: language)
                            : L10n.text("运行", "Run", language: language)
                    )
                    .font(.system(size: 10.6, weight: .semibold))
                }
                .foregroundStyle(
                    isSteerHovered
                        ? Color(hex: palette.accentPrimaryHex)
                        : Color(hex: palette.textPrimaryHex).opacity(0.82)
                )
                .padding(.horizontal, 7.5)
                .padding(.vertical, 3)
                .background(
                    isSteerHovered
                        ? Color(hex: palette.accentSoftHex)
                        : Color(hex: palette.bgCanvasHex)
                )
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(
                            isSteerHovered
                                ? Color(hex: palette.accentPrimaryHex).opacity(0.32)
                                : Color.black.opacity(0.07),
                            lineWidth: 1
                        )
                )
            }
            .buttonStyle(.plain)
            .onHover { isSteerHovered = $0 }
            .darkTooltip(
                isStreaming
                    ? L10n.text("立即引导插队：暂停当前回答并马上切入此指令", "Steer now: interrupt active reply and inject this instruction", language: language)
                    : L10n.text("立即运行此排队指令", "Run this queued instruction now", language: language),
                edge: .top
            )

            // Edit button (pop back into composer)
            Button(action: onEdit) {
                Image(systemName: "pencil")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(
                        isEditHovered
                            ? Color(hex: palette.textPrimaryHex)
                            : Color(hex: palette.textSecondaryHex)
                    )
                    .frame(width: 22, height: 22)
                    .background(isEditHovered ? Color.black.opacity(0.06) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { isEditHovered = $0 }
            .darkTooltip(L10n.text("放回输入框编辑", "Move back to composer to edit", language: language), edge: .top)

            // Delete button
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.8, weight: .semibold))
                    .foregroundStyle(
                        isDeleteHovered
                            ? Color(hex: palette.statusDangerHex)
                            : Color(hex: palette.textSecondaryHex)
                    )
                    .frame(width: 22, height: 22)
                    .background(isDeleteHovered ? Color(hex: palette.statusDangerHex).opacity(0.10) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { isDeleteHovered = $0 }
            .darkTooltip(L10n.text("移出队列", "Remove from queue", language: language), edge: .top)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isRowHovered ? Color(hex: palette.bgPaneAltHex).opacity(0.85) : Color.clear)
        .onHover { isRowHovered = $0 }
    }
}
