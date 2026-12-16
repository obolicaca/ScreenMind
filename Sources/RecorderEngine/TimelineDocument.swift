import CoreMedia
import Foundation

public struct TimelineSegment: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var startSeconds: Double
    public var endSeconds: Double
    public var isKept: Bool

    public init(id: UUID = UUID(), startSeconds: Double, endSeconds: Double, isKept: Bool = true) {
        self.id = id
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.isKept = isKept
    }

    public var duration: Double {
        max(0, endSeconds - startSeconds)
    }

    public var cmTimeRange: CMTimeRange {
        let start = CMTime(seconds: startSeconds, preferredTimescale: 600)
        let end = CMTime(seconds: endSeconds, preferredTimescale: 600)
        return CMTimeRange(start: start, end: end)
    }
}

/// Pure, value-typed non-destructive multi-segment timeline model.
/// Supports splitting at playhead (`S`), handle & internal boundary trimming with minimum segment
/// duration guards, non-destructive exclude/restore (protecting the last kept segment), playback
/// auto-skip, bidirectional source <-> stitched time mapping, and one-click reset.
public struct TimelineDocument: Equatable, Sendable {
    public static let minimumSegmentDuration: Double = 0.15

    public let totalDuration: Double
    public private(set) var segments: [TimelineSegment]
    public var selectedSegmentID: UUID?

    public init(totalDuration: Double) {
        let safeDuration = max(0.05, totalDuration)
        self.totalDuration = safeDuration
        let initial = TimelineSegment(startSeconds: 0, endSeconds: safeDuration, isKept: true)
        self.segments = [initial]
        self.selectedSegmentID = initial.id
    }

    public init(totalDuration: Double, segments: [TimelineSegment], selectedSegmentID: UUID? = nil) {
        self.totalDuration = max(0.05, totalDuration)
        self.segments = segments.isEmpty
            ? [TimelineSegment(startSeconds: 0, endSeconds: max(0.05, totalDuration), isKept: true)]
            : segments
        self.selectedSegmentID = selectedSegmentID ?? self.segments.first?.id
    }

    public var keptSegments: [TimelineSegment] {
        segments.filter(\.isKept)
    }

    public var stitchedDuration: Double {
        keptSegments.reduce(0) { $0 + $1.duration }
    }

    public var canReset: Bool {
        guard segments.count == 1, let only = segments.first else { return true }
        return !only.isKept
            || abs(only.startSeconds) > 0.001
            || abs(only.endSeconds - totalDuration) > 0.001
    }

    /// Splits the segment containing `seconds` into two consecutive segments if both halves
    /// satisfy `minimumSegmentDuration`.
    @discardableResult
    public mutating func split(at seconds: Double) -> Bool {
        let clamped = min(max(seconds, 0), totalDuration)
        guard let idx = segments.firstIndex(where: { clamped > $0.startSeconds && clamped < $0.endSeconds }) else {
            return false
        }
        let target = segments[idx]
        guard (clamped - target.startSeconds) >= Self.minimumSegmentDuration,
              (target.endSeconds - clamped) >= Self.minimumSegmentDuration else {
            return false
        }

        let left = TimelineSegment(
            id: target.id,
            startSeconds: target.startSeconds,
            endSeconds: clamped,
            isKept: target.isKept
        )
        let right = TimelineSegment(
            startSeconds: clamped,
            endSeconds: target.endSeconds,
            isKept: target.isKept
        )
        segments.replaceSubrange(idx ... idx, with: [left, right])
        selectedSegmentID = right.id
        return true
    }

    /// Toggles kept/excluded state for `segmentID`. Refuses to exclude the last remaining kept segment.
    @discardableResult
    public mutating func toggleKeep(segmentID: UUID) -> Bool {
        guard let idx = segments.firstIndex(where: { $0.id == segmentID }) else { return false }
        if segments[idx].isKept {
            guard keptSegments.count > 1 else { return false }
            segments[idx].isKept = false
            return true
        } else {
            segments[idx].isKept = true
            return true
        }
    }

    @discardableResult
    public mutating func excludeSegment(id: UUID) -> Bool {
        guard let idx = segments.firstIndex(where: { $0.id == id }) else { return false }
        guard segments[idx].isKept, keptSegments.count > 1 else { return false }
        segments[idx].isKept = false
        return true
    }

    @discardableResult
    public mutating func restoreSegment(id: UUID) -> Bool {
        guard let idx = segments.firstIndex(where: { $0.id == id }) else { return false }
        guard !segments[idx].isKept else { return false }
        segments[idx].isKept = true
        return true
    }

    /// Adjusts the leading trim handle of the first segment.
    @discardableResult
    public mutating func trimStart(to seconds: Double) -> Bool {
        guard !segments.isEmpty else { return false }
        let maxAllowed = max(0, segments[0].endSeconds - Self.minimumSegmentDuration)
        let clamped = min(max(seconds, 0), maxAllowed)
        segments[0].startSeconds = clamped
        return true
    }

    /// Adjusts the trailing trim handle of the last segment.
    @discardableResult
    public mutating func trimEnd(to seconds: Double) -> Bool {
        guard let lastIdx = segments.indices.last else { return false }
        let minAllowed = min(totalDuration, segments[lastIdx].startSeconds + Self.minimumSegmentDuration)
        let clamped = min(max(seconds, minAllowed), totalDuration)
        segments[lastIdx].endSeconds = clamped
        return true
    }

    /// Moves the internal boundary shared between `segments[leftIdx]` and `segments[leftIdx + 1]`.
    @discardableResult
    public mutating func moveBoundary(betweenLeftIndex leftIdx: Int, to seconds: Double) -> Bool {
        let rightIdx = leftIdx + 1
        guard segments.indices.contains(leftIdx), segments.indices.contains(rightIdx) else {
            return false
        }
        let minAllowed = segments[leftIdx].startSeconds + Self.minimumSegmentDuration
        let maxAllowed = segments[rightIdx].endSeconds - Self.minimumSegmentDuration
        guard minAllowed <= maxAllowed else { return false }
        let clamped = min(max(seconds, minAllowed), maxAllowed)
        segments[leftIdx].endSeconds = clamped
        segments[rightIdx].startSeconds = clamped
        return true
    }

    public mutating func reset() {
        let full = TimelineSegment(startSeconds: 0, endSeconds: totalDuration, isKept: true)
        segments = [full]
        selectedSegmentID = full.id
    }

    /// Returns `sourceSeconds` if inside a kept segment; otherwise returns the start of the next
    /// kept segment after `sourceSeconds`, or `nil` if no kept segment remains.
    public func nextPlayableTime(from sourceSeconds: Double, tolerance: Double = 0.005) -> Double? {
        for seg in keptSegments {
            if sourceSeconds < seg.startSeconds - tolerance {
                return seg.startSeconds
            }
            if sourceSeconds >= seg.startSeconds - tolerance && sourceSeconds < seg.endSeconds - tolerance {
                return max(sourceSeconds, seg.startSeconds)
            }
        }
        return nil
    }

    /// Maps a source-timeline timestamp into the stitched-output timeline (`0 ... stitchedDuration`).
    public func stitchedTime(forSourceTime sourceSeconds: Double) -> Double {
        var accumulated = 0.0
        for seg in keptSegments {
            if sourceSeconds <= seg.startSeconds {
                return accumulated
            }
            if sourceSeconds < seg.endSeconds {
                return accumulated + (sourceSeconds - seg.startSeconds)
            }
            accumulated += seg.duration
        }
        return accumulated
    }

    /// Maps a stitched-output timestamp (`0 ... stitchedDuration`) back to the source video timestamp.
    public func sourceTime(forStitchedTime stitchedSeconds: Double) -> Double {
        let clamped = min(max(stitchedSeconds, 0), stitchedDuration)
        var remaining = clamped
        for seg in keptSegments {
            if remaining <= seg.duration + 0.0001 {
                return min(seg.endSeconds, seg.startSeconds + remaining)
            }
            remaining -= seg.duration
        }
        return keptSegments.last?.endSeconds ?? 0
    }

    /// Formats the final stitch sequence, e.g. `"拼接：① → ③ → ⑤"`.
    public func stitchOrderSummary(prefix: String = "拼接：") -> String {
        let labels = segments.enumerated().compactMap { index, seg -> String? in
            seg.isKept ? Self.circledNumber(index + 1) : nil
        }
        guard !labels.isEmpty else { return prefix + "—" }
        return prefix + labels.joined(separator: " → ")
    }

    public static func circledNumber(_ oneBasedIndex: Int) -> String {
        let symbols = [
            "①", "②", "③", "④", "⑤", "⑥", "⑦", "⑧", "⑨", "⑩",
            "⑪", "⑫", "⑬", "⑭", "⑮", "⑯", "⑰", "⑱", "⑲", "⑳"
        ]
        if oneBasedIndex >= 1 && oneBasedIndex <= symbols.count {
            return symbols[oneBasedIndex - 1]
        }
        return "(\(oneBasedIndex))"
    }
}
