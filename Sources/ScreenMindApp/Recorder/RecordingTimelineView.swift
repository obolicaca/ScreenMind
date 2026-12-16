import RecorderEngine
import ScreenMindCore
import SwiftUI

/// Interactive multi-segment non-destructive stitching timeline (`FR-03.2`), matching prototype Image 1:
/// - Top row: `[✂️ 分割 (S)]` `[剔除选中段]` `[重置]` on left; `保留 X/Y 段 · 拼接 Xs` on right;
/// - Bold dark-framed track with thick grip trim handles, centered `① 8.0s` segment blocks, red lollipop playhead;
/// - Bottom row: subtle hint on left; `拼接：① → ③` on right.
struct RecordingTimelineView: View {
    @ObservedObject var viewModel: RecordingStudioViewModel
    let palette: ThemePalette
    let lang: AppLanguage

    @State private var isDraggingPlayhead = false

    private let trackHeight: CGFloat = 44
    private let handleHitWidth: CGFloat = 14

    var body: some View {
        VStack(spacing: 9) {
            // Top Row: Edit buttons (left) + Kept/Stitched readout (right)
            HStack(spacing: 6) {
                Button {
                    viewModel.splitAtPlayhead()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "scissors")
                            .font(.system(size: 10.5, weight: .medium))
                        Text(L10n.text("分割 (S)", "Split (S)", language: lang))
                            .font(.system(size: 11.2, weight: .medium))
                    }
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background(Color(hex: palette.bgWindowHex))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(Color.black.opacity(0.12), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .darkTooltip(L10n.text("在红线处分割片段 (S)", "Split at Playhead (S)", language: lang), edge: .top)

                Button {
                    viewModel.excludeOrRestoreSelectedSegment()
                } label: {
                    Text(
                        selectedIsKept
                            ? L10n.text("剔除选中段", "Exclude", language: lang)
                            : L10n.text("恢复选中段", "Restore", language: lang)
                    )
                    .font(.system(size: 11.2, weight: .medium))
                    .foregroundStyle(selectedIsKept ? Color(hex: palette.statusDangerHex) : Color(hex: palette.accentPrimaryHex))
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background(
                        selectedIsKept
                            ? Color(hex: palette.statusDangerHex).opacity(0.08)
                            : Color(hex: palette.accentSoftHex)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(
                                selectedIsKept
                                    ? Color(hex: palette.statusDangerHex).opacity(0.24)
                                    : Color(hex: palette.accentPrimaryHex).opacity(0.24),
                                lineWidth: 1
                            )
                    )
                }
                .buttonStyle(.plain)
                .darkTooltip(L10n.text("双击片段或按 Backspace 无损剔除/恢复", "Double-click or press Backspace to exclude/restore", language: lang), edge: .top)

                Button {
                    viewModel.resetTimeline()
                } label: {
                    Text(L10n.text("重置", "Reset", language: lang))
                        .font(.system(size: 11.2, weight: .medium))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex).opacity(viewModel.timeline.canReset ? 0.9 : 0.45))
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(Color(hex: palette.bgWindowHex))
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(Color.black.opacity(0.10), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!viewModel.timeline.canReset)
                .darkTooltip(L10n.text("重置为完整未剪辑单段", "Reset to full clip", language: lang), edge: .top)

                Spacer()

                let keptCount = viewModel.timeline.keptSegments.count
                let totalCount = viewModel.timeline.segments.count
                let stitchedStr = String(format: "%.1fs", viewModel.timeline.stitchedDuration)
                Text(L10n.text(
                    "保留 \(keptCount)/\(totalCount) 段 · 拼接 \(stitchedStr)",
                    "Kept \(keptCount)/\(totalCount) · Stitched \(stitchedStr)",
                    language: lang
                ))
                .font(.system(size: 11.2, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color(hex: palette.textPrimaryHex))
                .lineLimit(1)
            }

            // Interactive Multi-Segment Track (bold dark frame + thick edge handles + red lollipop playhead)
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let total = max(0.05, viewModel.timeline.totalDuration)

                ZStack(alignment: .leading) {
                    // Track rail backdrop
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color(hex: palette.bgCanvasHex))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(Color.black.opacity(0.12), lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0, coordinateSpace: .named("timelineTrack"))
                                .onChanged { val in
                                    isDraggingPlayhead = true
                                    let sec = Double(min(max(0, val.location.x), width) / width) * total
                                    viewModel.seek(toSourceSeconds: sec)
                                }
                                .onEnded { _ in
                                    isDraggingPlayhead = false
                                }
                        )

                    // Segment blocks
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

                    // Leading thick dark grip trim handle
                    if let first = viewModel.timeline.segments.first {
                        let startX = CGFloat(first.startSeconds / total) * width
                        edgeTrimHandle()
                            .offset(x: max(0, startX - 5))
                            .gesture(
                                DragGesture(minimumDistance: 0, coordinateSpace: .named("timelineTrack"))
                                    .onChanged { val in
                                        let sec = Double(min(max(0, val.location.x), width) / width) * total
                                        viewModel.timeline.trimStart(to: sec)
                                        viewModel.seek(toSourceSeconds: viewModel.timeline.segments[0].startSeconds)
                                    }
                            )
                    }

                    // Trailing thick dark grip trim handle
                    if let last = viewModel.timeline.segments.last {
                        let endX = CGFloat(last.endSeconds / total) * width
                        edgeTrimHandle()
                            .offset(x: min(width - 10, endX - 5))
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
                            internalSplitHandle()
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

                    // Red lollipop playhead (circle head + crisp vertical red line)
                    let playheadX = CGFloat(min(max(0, viewModel.currentSourceSeconds), total) / total) * width
                    VStack(spacing: 0) {
                        Circle()
                            .fill(Color(hex: palette.statusDangerHex))
                            .frame(width: 9, height: 9)
                        Rectangle()
                            .fill(Color(hex: palette.statusDangerHex))
                            .frame(width: 2, height: trackHeight + 4)
                    }
                    .allowsHitTesting(false)
                    .offset(x: playheadX - 4.5, y: -5)
                }
                .coordinateSpace(name: "timelineTrack")
            }
            .frame(height: trackHeight)

            // Bottom Row: Hint on left, stitch sequence on right
            HStack {
                Text(L10n.text(
                    "点轨道定位红线 → 点「分割」切开 → 双击或剔除中间段，自动拼接",
                    "Click track to position playhead → Split → Double-click to exclude & auto-stitch",
                    language: lang
                ))
                .font(.system(size: 10.5))
                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                .lineLimit(1)

                Spacer()

                Text(viewModel.timeline.stitchOrderSummary(
                    prefix: L10n.text("拼接：", "Stitch: ", language: lang)
                ))
                .font(.system(size: 10.8, weight: .medium))
                .foregroundStyle(Color(hex: palette.textSecondaryHex))
                .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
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
            ? Color(hex: 0xF3F4F6)
            : Color.black.opacity(0.04)
        let borderColor: Color = segment.isKept
            ? (isSelected ? Color(hex: palette.accentPrimaryHex) : Color(hex: 0x1D1D1F).opacity(0.75))
            : Color.black.opacity(0.14)

        return ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(fillColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(
                            borderColor,
                            style: StrokeStyle(
                                lineWidth: segment.isKept ? (isSelected ? 2.4 : 1.8) : 1.0,
                                dash: segment.isKept ? [] : [4, 3]
                            )
                        )
                )

            if width >= 36 {
                HStack(spacing: 4) {
                    Text(TimelineDocument.circledNumber(index + 1))
                        .font(.system(size: 11.5, weight: .semibold))
                        .strikethrough(!segment.isKept)
                    if width >= 68 {
                        Text(String(format: "%.1fs", segment.duration))
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .strikethrough(!segment.isKept)
                    }
                }
                .foregroundStyle(
                    segment.isKept
                        ? Color(hex: palette.textPrimaryHex)
                        : Color(hex: palette.textSecondaryHex).opacity(0.55)
                )
            }
        }
        .frame(width: max(8, width - 1), height: trackHeight - 2)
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

    private func edgeTrimHandle() -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                .fill(Color(hex: palette.accentPrimaryHex))
                .frame(width: 10, height: trackHeight)
            RoundedRectangle(cornerRadius: 1)
                .fill(Color.white.opacity(0.92))
                .frame(width: 1.8, height: 14)
        }
        .frame(width: 10, height: trackHeight)
        .contentShape(Rectangle().inset(by: -3))
        .onHover { hovering in
            if hovering { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
        }
    }

    private func internalSplitHandle() -> some View {
        ZStack {
            Color.clear
            RoundedRectangle(cornerRadius: 1.5)
                .fill(Color(hex: 0x1D1D1F).opacity(0.65))
                .frame(width: 3, height: trackHeight - 6)
        }
        .frame(width: handleHitWidth, height: trackHeight)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
        }
    }
}
