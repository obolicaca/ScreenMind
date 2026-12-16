import RecorderEngine
import ScreenMindCore
import SwiftUI

/// Interactive multi-segment non-destructive stitching timeline (`FR-03.2`):
/// - Click/drag playhead red line anywhere;
/// - Press `S` / click Split to divide segments (`① ② ③ …`);
/// - Drag leading/trailing trim handles & any internal split boundary;
/// - Double-click any segment or press `Backspace` to non-destructively exclude/restore;
/// - Real-time stitch sequence summary (`拼接：① → ③ → ⑤`) & one-click Reset.
struct RecordingTimelineView: View {
    @ObservedObject var viewModel: RecordingStudioViewModel
    let palette: ThemePalette
    let lang: AppLanguage

    @State private var isDraggingPlayhead = false

    private let trackHeight: CGFloat = 46
    private let handleHitWidth: CGFloat = 12

    var body: some View {
        VStack(spacing: 8) {
            // Header: Timeline quick edit actions + stitched summary
            HStack(spacing: 8) {
                Text(viewModel.timeline.stitchOrderSummary(
                    prefix: L10n.text("拼接：", "Stitch: ", language: lang)
                ))
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
                .lineLimit(1)

                Text("· \(RecordingStudioViewModel.formatTimecode(viewModel.timeline.stitchedDuration))")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(palette.textSecondaryColor)

                Spacer()

                HStack(spacing: 5) {
                    timelineMiniButton(
                        icon: "scissors",
                        title: L10n.text("分割", "Split", language: lang),
                        shortcut: "S",
                        tooltip: L10n.text("在红线处分割片段 (S)", "Split at Playhead (S)", language: lang)
                    ) {
                        viewModel.splitAtPlayhead()
                    }

                    timelineMiniButton(
                        icon: selectedIsKept ? "eye.slash" : "eye",
                        title: selectedIsKept
                            ? L10n.text("剔除段", "Exclude", language: lang)
                            : L10n.text("恢复段", "Restore", language: lang),
                        shortcut: "⌫",
                        tooltip: L10n.text("双击片段或按 Backspace 无损剔除/恢复", "Double-click or press Backspace to exclude/restore", language: lang)
                    ) {
                        viewModel.excludeOrRestoreSelectedSegment()
                    }

                    if viewModel.timeline.canReset {
                        Button {
                            viewModel.resetTimeline()
                        } label: {
                            Text(L10n.text("重置", "Reset", language: lang))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.textSecondaryColor)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 7)
                                .frame(height: 22)
                                .background(palette.controlFillColor)
                                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .darkTooltip(L10n.text("重置为完整未剪辑单段", "Reset to single full clip", language: lang), edge: .top, alignment: .trailing)
                    }
                }
            }

            // Interactive multi-segment track
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let total = max(0.05, viewModel.timeline.totalDuration)

                ZStack(alignment: .leading) {
                    // Track rail backdrop
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(palette.controlFillColor)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(palette.cardBorderColor, lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { val in
                                    isDraggingPlayhead = true
                                    let sec = Double(min(max(0, val.location.x), width) / width) * total
                                    viewModel.seek(toSourceSeconds: sec)
                                }
                                .onEnded { _ in
                                    isDraggingPlayhead = false
                                }
                        )

                    // Segment blocks (single click/drag scrubs playhead smoothly in track coordinates; double-click toggles exclude)
                    ForEach(Array(viewModel.timeline.segments.enumerated()), id: \.element.id) { index, seg in
                        let startX = CGFloat(seg.startSeconds / total) * width
                        let segW = max(10, CGFloat(seg.duration / total) * width)
                        let isSelected = viewModel.timeline.selectedSegmentID == seg.id

                        segmentBlock(
                            index: index,
                            segment: seg,
                            width: segW,
                            isSelected: isSelected,
                            trackWidth: width,
                            totalDuration: total
                        )
                        .offset(x: startX)
                    }

                    // Leading trim handle (segment[0].startSeconds)
                    if let first = viewModel.timeline.segments.first {
                        let startX = CGFloat(first.startSeconds / total) * width
                        trimHandle(isEdge: true)
                            .offset(x: startX - handleHitWidth / 2.0)
                            .gesture(
                                DragGesture(minimumDistance: 0, coordinateSpace: .named("timelineTrack"))
                                    .onChanged { val in
                                        let sec = Double(min(max(0, val.location.x), width) / width) * total
                                        viewModel.timeline.trimStart(to: sec)
                                        viewModel.seek(toSourceSeconds: viewModel.timeline.segments[0].startSeconds)
                                    }
                            )
                    }

                    // Trailing trim handle (segment[last].endSeconds)
                    if let last = viewModel.timeline.segments.last {
                        let endX = CGFloat(last.endSeconds / total) * width
                        trimHandle(isEdge: true)
                            .offset(x: endX - handleHitWidth / 2.0)
                            .gesture(
                                DragGesture(minimumDistance: 0, coordinateSpace: .named("timelineTrack"))
                                    .onChanged { val in
                                        let sec = Double(min(max(0, val.location.x), width) / width) * total
                                        viewModel.timeline.trimEnd(to: sec)
                                        if let updatedEnd = viewModel.timeline.segments.last?.endSeconds {
                                            viewModel.seek(toSourceSeconds: updatedEnd)
                                        }
                                    }
                            )
                    }

                    // Internal split boundary drag handles
                    if viewModel.timeline.segments.count > 1 {
                        ForEach(0 ..< (viewModel.timeline.segments.count - 1), id: \.self) { leftIdx in
                            let splitSec = viewModel.timeline.segments[leftIdx].endSeconds
                            let splitX = CGFloat(splitSec / total) * width
                            trimHandle(isEdge: false)
                                .offset(x: splitX - handleHitWidth / 2.0)
                                .gesture(
                                    DragGesture(minimumDistance: 0, coordinateSpace: .named("timelineTrack"))
                                        .onChanged { val in
                                            let sec = Double(min(max(0, val.location.x), width) / width) * total
                                            viewModel.timeline.moveBoundary(betweenLeftIndex: leftIdx, to: sec)
                                            viewModel.seek(toSourceSeconds: viewModel.timeline.segments[leftIdx].endSeconds)
                                        }
                                )
                        }
                    }

                    // Vivid red playhead indicator line
                    let playheadX = CGFloat(min(max(0, viewModel.currentSourceSeconds), total) / total) * width
                    VStack(spacing: 0) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color(hex: palette.statusDangerHex))
                            .frame(width: 8, height: 6)
                        Rectangle()
                            .fill(Color(hex: palette.statusDangerHex))
                            .frame(width: 2, height: trackHeight)
                    }
                    .allowsHitTesting(false)
                    .offset(x: playheadX - 4, y: -3)
                }
                .coordinateSpace(name: "timelineTrack")
            }
            .frame(height: trackHeight)

            // Subtle interaction hint row
            HStack(spacing: 8) {
                Text(L10n.text(
                    "点击轨道定位红线 · 按 S 分割 · 双击片段或按 ⌫ 剔除/恢复",
                    "Click to scrub · S split · Double-click or ⌫ exclude/restore",
                    language: lang
                ))
                .font(.system(size: 10.2))
                .foregroundStyle(palette.textSecondaryColor)
                .lineLimit(1)
                .truncationMode(.tail)
                Spacer(minLength: 4)
                Text(L10n.text(
                    "原始 \(RecordingStudioViewModel.formatTimecode(viewModel.timeline.totalDuration))",
                    "Raw \(RecordingStudioViewModel.formatTimecode(viewModel.timeline.totalDuration))",
                    language: lang
                ))
                .font(.system(size: 10.2, design: .monospaced))
                .foregroundStyle(palette.textSecondaryColor)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(palette.cardSurfaceColor)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(palette.cardBorderColor, lineWidth: 1)
        )
    }

    private var selectedIsKept: Bool {
        guard let sel = viewModel.timeline.selectedSegmentID else { return true }
        return viewModel.timeline.segments.first(where: { $0.id == sel })?.isKept ?? true
    }

    private func segmentBlock(
        index: Int,
        segment: TimelineSegment,
        width: CGFloat,
        isSelected: Bool,
        trackWidth: CGFloat,
        totalDuration: Double
    ) -> some View {
        let fillColor: Color = segment.isKept
            ? (isSelected ? palette.accentSoftColor : palette.controlActiveColor)
            : (palette.isDarkSurface ? Color.white.opacity(0.05) : Color.black.opacity(0.05))
        let borderColor: Color = isSelected
            ? palette.accentPrimaryColor
            : (segment.isKept ? palette.strongBorderColor : palette.subtleBorderColor)

        return ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(fillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(
                            borderColor,
                            style: StrokeStyle(lineWidth: isSelected ? 1.6 : 1, dash: segment.isKept ? [] : [4, 3])
                        )
                )

            if width >= 30 {
                VStack(spacing: 1) {
                    Text(TimelineDocument.circledNumber(index + 1))
                        .font(.system(size: 11.5, weight: .semibold))
                        .strikethrough(!segment.isKept)
                        .foregroundStyle(
                            segment.isKept
                                ? Color(hex: palette.textPrimaryHex)
                                : palette.textSecondaryColor.opacity(0.65)
                        )
                    if width >= 54 {
                        Text(String(format: "%.1fs", segment.duration))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(palette.textSecondaryColor.opacity(segment.isKept ? 0.9 : 0.5))
                    }
                }
            }
        }
        .frame(width: max(8, width - 2), height: trackHeight - 6)
        .padding(.horizontal, 1)
        .contentShape(Rectangle())
        .highPriorityGesture(
            TapGesture(count: 2).onEnded {
                viewModel.timeline.selectedSegmentID = segment.id
                viewModel.toggleKeepSegment(id: segment.id)
            }
        )
        .simultaneousGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .named("timelineTrack"))
                .onChanged { val in
                    isDraggingPlayhead = true
                    viewModel.timeline.selectedSegmentID = segment.id
                    let sec = Double(min(max(0, val.location.x), trackWidth) / trackWidth) * totalDuration
                    viewModel.seek(toSourceSeconds: sec)
                }
                .onEnded { _ in
                    isDraggingPlayhead = false
                }
        )
    }

    private func trimHandle(isEdge: Bool) -> some View {
        ZStack {
            Color.clear
            RoundedRectangle(cornerRadius: 2)
                .fill(isEdge ? Color(hex: palette.accentPrimaryHex) : Color(hex: palette.textPrimaryHex).opacity(0.55))
                .frame(width: isEdge ? 4.5 : 3, height: isEdge ? trackHeight - 4 : trackHeight - 10)
        }
        .frame(width: handleHitWidth, height: trackHeight)
        .contentShape(Rectangle())
        .hoverResizeLeftRightCursor()
    }

    private func timelineMiniButton(
        icon: String,
        title: String,
        shortcut: String,
        tooltip: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .medium))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                Text(shortcut)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(palette.textSecondaryColor)
            }
            .fixedSize(horizontal: true, vertical: false)
            .foregroundStyle(Color(hex: palette.textPrimaryHex))
            .padding(.horizontal, 7)
            .frame(height: 22)
            .background(palette.controlFillColor)
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .darkTooltip(tooltip, edge: .top)
    }
}
