pub mod audio_wasapi;
pub mod beautify;
pub mod capture_loop;
pub mod export;

use serde::{Deserialize, Serialize};
use uuid::Uuid;

pub const MIN_SEGMENT_DURATION_SECS: f64 = 0.15;

/// Exact 9 playback speed steps matching macOS `RecordingStudioViewModel.availablePlaybackRates`.
pub const AVAILABLE_PLAYBACK_RATES: [f64; 9] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0, 4.0];

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum FrameBeautifyBackdrop {
    #[default]
    None,
    SoftGray,
    Obsidian,
    WarmApricot,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FrameBeautifyOptions {
    pub backdrop: FrameBeautifyBackdrop,
    /// Padding in pixels (0..=48), even-aligned for hardware encoders.
    pub padding_px: u32,
    pub corner_radius_px: u32,
    pub shadow_enabled: bool,
}

impl Default for FrameBeautifyOptions {
    fn default() -> Self {
        Self {
            backdrop: FrameBeautifyBackdrop::None,
            padding_px: 0,
            corner_radius_px: 12,
            shadow_enabled: true,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TimelineSegment {
    pub id: String,
    pub start_secs: f64,
    pub end_secs: f64,
    pub excluded: bool,
}

impl TimelineSegment {
    pub fn duration(&self) -> f64 {
        (self.end_secs - self.start_secs).max(0.0)
    }
}

/// Non-destructive multi-segment timeline mirroring macOS `TimelineDocument`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TimelineDocument {
    pub total_duration_secs: f64,
    pub segments: Vec<TimelineSegment>,
}

impl TimelineDocument {
    pub fn new(total_duration_secs: f64) -> Self {
        Self {
            total_duration_secs: total_duration_secs.max(0.0),
            segments: vec![TimelineSegment {
                id: Uuid::new_v4().to_string(),
                start_secs: 0.0,
                end_secs: total_duration_secs.max(0.0),
                excluded: false,
            }],
        }
    }

    pub fn kept_duration(&self) -> f64 {
        self.segments
            .iter()
            .filter(|s| !s.excluded)
            .map(TimelineSegment::duration)
            .sum()
    }

    pub fn split_at(&mut self, time_secs: f64) -> bool {
        let Some(idx) = self.segments.iter().position(|s| {
            time_secs - s.start_secs >= MIN_SEGMENT_DURATION_SECS
                && s.end_secs - time_secs >= MIN_SEGMENT_DURATION_SECS
        }) else {
            return false;
        };
        let orig = self.segments[idx].clone();
        let left = TimelineSegment {
            id: orig.id,
            start_secs: orig.start_secs,
            end_secs: time_secs,
            excluded: orig.excluded,
        };
        let right = TimelineSegment {
            id: Uuid::new_v4().to_string(),
            start_secs: time_secs,
            end_secs: orig.end_secs,
            excluded: orig.excluded,
        };
        self.segments.splice(idx..=idx, [left, right]);
        true
    }

    /// Toggles exclusion while protecting the last remaining kept segment.
    pub fn toggle_exclude(&mut self, segment_id: &str) -> bool {
        let kept_count = self.segments.iter().filter(|s| !s.excluded).count();
        let Some(seg) = self.segments.iter_mut().find(|s| s.id == segment_id) else {
            return false;
        };
        if !seg.excluded && kept_count <= 1 {
            return false;
        }
        seg.excluded = !seg.excluded;
        true
    }

    pub fn next_playable_time(&self, current_secs: f64) -> Option<f64> {
        for seg in &self.segments {
            if seg.excluded {
                continue;
            }
            if current_secs < seg.start_secs {
                return Some(seg.start_secs);
            }
            if current_secs >= seg.start_secs && current_secs < seg.end_secs {
                return Some(current_secs);
            }
        }
        None
    }

    pub fn stitch_summary(&self) -> String {
        let circled = ["①", "②", "③", "④", "⑤", "⑥", "⑦", "⑧", "⑨", "⑩"];
        self.segments
            .iter()
            .enumerate()
            .filter(|(_, s)| !s.excluded)
            .map(|(i, _)| {
                circled
                    .get(i)
                    .map(|c| c.to_string())
                    .unwrap_or_else(|| format!("#{}", i + 1))
            })
            .collect::<Vec<_>>()
            .join(" → ")
    }
}

/// Zero-drift monotonic PTS retimer subtracting accumulated pause intervals across Video/SysAudio/Mic.
#[derive(Debug, Clone, Default)]
pub struct PauseTimestampRetimer {
    paused_at_ns: Option<u64>,
    accumulated_pause_ns: u64,
}

impl PauseTimestampRetimer {
    pub fn pause(&mut self, now_ns: u64) {
        if self.paused_at_ns.is_none() {
            self.paused_at_ns = Some(now_ns);
        }
    }

    pub fn resume(&mut self, now_ns: u64) {
        if let Some(p) = self.paused_at_ns.take() {
            self.accumulated_pause_ns = self.accumulated_pause_ns.saturating_add(now_ns.saturating_sub(p));
        }
    }

    pub fn retime(&self, raw_pts_ns: u64) -> u64 {
        raw_pts_ns.saturating_sub(self.accumulated_pause_ns)
    }
}

pub fn estimate_output_bytes(duration_secs: f64, width: u32, height: u32, fps: u32, is_gif: bool) -> u64 {
    let pixels = (width as f64) * (height as f64);
    if is_gif {
        let bpp = 0.28;
        ((pixels * bpp * (fps.min(30) as f64) / 8.0) * duration_secs.max(0.0)).round() as u64
    } else {
        let bps = (pixels * (fps as f64) * 0.08).clamp(500_000.0, 20_000_000.0);
        ((bps / 8.0) * duration_secs.max(0.0)).round() as u64
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn timeline_split_exclude_and_last_segment_protection() {
        let mut doc = TimelineDocument::new(10.0);
        assert!(doc.split_at(4.0));
        assert!(doc.split_at(7.0));
        assert_eq!(doc.segments.len(), 3);

        let mid = doc.segments[1].id.clone();
        assert!(doc.toggle_exclude(&mid));
        assert!((doc.kept_duration() - 7.0).abs() < 1e-6);
        assert_eq!(doc.next_playable_time(4.5), Some(7.0));
        assert_eq!(doc.stitch_summary(), "① → ③");

        // Protect final remaining kept segment
        let first = doc.segments[0].id.clone();
        let last = doc.segments[2].id.clone();
        assert!(doc.toggle_exclude(&first));
        assert!(!doc.toggle_exclude(&last));
    }

    #[test]
    fn pause_retimer_keeps_monotonic_zero_drift() {
        let mut r = PauseTimestampRetimer::default();
        assert_eq!(r.retime(1_000), 1_000);
        r.pause(2_000);
        r.resume(5_000);
        assert_eq!(r.retime(6_000), 3_000);
    }

    #[test]
    fn exposes_exact_nine_playback_rates() {
        assert_eq!(AVAILABLE_PLAYBACK_RATES.len(), 9);
        assert_eq!(AVAILABLE_PLAYBACK_RATES[0], 0.5);
        assert_eq!(AVAILABLE_PLAYBACK_RATES[8], 4.0);
    }
}
