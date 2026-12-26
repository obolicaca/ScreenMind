pub mod capture_win32;
pub mod scroll_stitch;

use serde::{Deserialize, Serialize};
use uuid::Uuid;

pub const MAX_UNDO_STEPS: usize = 60;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum AnnotationToolKind {
    Shape,
    LineArrow,
    Pen,
    Highlighter,
    GaussianBlur,
    StepCounter,
    Text,
    Eraser,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum WheelRouteAction {
    PassThrough,
    ZoomCanvas,
    AdjustAnnotation,
}

/// Deterministic scroll-wheel router mirroring macOS `ScrollWheelRouter`.
pub fn route_scroll_wheel(
    over_passthrough_region: bool,
    ctrl_pressed: bool,
    has_active_tool_or_selection: bool,
    is_zoomable_surface: bool,
) -> WheelRouteAction {
    if over_passthrough_region {
        return WheelRouteAction::PassThrough;
    }
    if ctrl_pressed && is_zoomable_surface {
        return WheelRouteAction::ZoomCanvas;
    }
    if has_active_tool_or_selection {
        return WheelRouteAction::AdjustAnnotation;
    }
    if is_zoomable_surface {
        WheelRouteAction::ZoomCanvas
    } else {
        WheelRouteAction::PassThrough
    }
}

/// Trackpad anti-jitter wheel accumulator mirroring macOS `WheelStepperFilter`.
#[derive(Debug, Clone)]
pub struct WheelStepperFilter {
    pub threshold: f64,
    accum: f64,
}

impl Default for WheelStepperFilter {
    fn default() -> Self {
        Self {
            threshold: 8.0,
            accum: 0.0,
        }
    }
}

impl WheelStepperFilter {
    pub fn feed(&mut self, delta: f64) -> i32 {
        if delta == 0.0 {
            return 0;
        }
        if self.accum * delta < 0.0 {
            self.accum = 0.0;
        }
        self.accum += delta;
        let steps = (self.accum / self.threshold).trunc() as i32;
        if steps != 0 {
            self.accum -= (steps as f64) * self.threshold;
        }
        steps
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AnnotationItem {
    pub id: String,
    pub tool: AnnotationToolKind,
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
    pub color_hex: u32,
    pub line_width: f64,
    pub text: Option<String>,
    pub step_number: Option<u32>,
}

/// Bounded 60-step undo/redo annotation document.
#[derive(Debug, Clone, Default)]
pub struct AnnotationDocument {
    pub items: Vec<AnnotationItem>,
    undo_stack: Vec<Vec<AnnotationItem>>,
    redo_stack: Vec<Vec<AnnotationItem>>,
    next_step: u32,
}

impl AnnotationDocument {
    pub fn new() -> Self {
        Self {
            items: Vec::new(),
            undo_stack: Vec::new(),
            redo_stack: Vec::new(),
            next_step: 1,
        }
    }

    pub fn add_item(&mut self, mut item: AnnotationItem) {
        self.snapshot_for_undo();
        if item.id.is_empty() {
            item.id = Uuid::new_v4().to_string();
        }
        if item.tool == AnnotationToolKind::StepCounter && item.step_number.is_none() {
            item.step_number = Some(self.next_step);
            self.next_step += 1;
        }
        self.items.push(item);
        self.redo_stack.clear();
    }

    pub fn undo(&mut self) -> bool {
        let Some(prev) = self.undo_stack.pop() else {
            return false;
        };
        let cur = std::mem::replace(&mut self.items, prev);
        self.redo_stack.push(cur);
        true
    }

    pub fn redo(&mut self) -> bool {
        let Some(next) = self.redo_stack.pop() else {
            return false;
        };
        let cur = std::mem::replace(&mut self.items, next);
        self.undo_stack.push(cur);
        true
    }

    fn snapshot_for_undo(&mut self) {
        if self.undo_stack.len() >= MAX_UNDO_STEPS {
            self.undo_stack.remove(0);
        }
        self.undo_stack.push(self.items.clone());
    }
}

/// Physical ↔ CSS logical coordinate mapper for PerMonitorV2 mixed-DPI displays.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct DisplayCoordinateMapper {
    pub origin_x: i32,
    pub origin_y: i32,
    pub scale: f64,
}

impl DisplayCoordinateMapper {
    pub fn physical_to_logical(&self, px: i32, py: i32) -> (f64, f64) {
        (
            (px - self.origin_x) as f64 / self.scale.max(0.5),
            (py - self.origin_y) as f64 / self.scale.max(0.5),
        )
    }

    pub fn logical_to_physical(&self, lx: f64, ly: f64) -> (i32, i32) {
        (
            self.origin_x + (lx * self.scale.max(0.5)).round() as i32,
            self.origin_y + (ly * self.scale.max(0.5)).round() as i32,
        )
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DetectedWindow {
    pub hwnd: isize,
    pub pid: u32,
    pub title: String,
    pub left: i32,
    pub top: i32,
    pub right: i32,
    pub bottom: i32,
    pub is_cloaked: bool,
    pub is_tool_window: bool,
}

/// Filters out cloaked UWP/virtual-desktop windows, tool windows, and ScreenMind itself.
pub fn filter_eligible_windows(windows: Vec<DetectedWindow>, self_pid: u32) -> Vec<DetectedWindow> {
    windows
        .into_iter()
        .filter(|w| {
            w.pid != self_pid
                && !w.is_cloaked
                && !w.is_tool_window
                && (w.right - w.left) >= 24
                && (w.bottom - w.top) >= 24
        })
        .collect()
}

/// Equal / exact split line generator for Long Image Studio (up to 32 equal pieces).
pub fn compute_equal_split_cuts(total_px: u32, pieces: u32) -> Vec<u32> {
    let n = pieces.clamp(1, 32);
    if n <= 1 || total_px == 0 {
        return Vec::new();
    }
    (1..n).map(|i| (total_px as u64 * i as u64 / n as u64) as u32).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wheel_router_respects_priority_and_ctrl_override() {
        assert_eq!(route_scroll_wheel(true, true, true, true), WheelRouteAction::PassThrough);
        assert_eq!(route_scroll_wheel(false, true, true, true), WheelRouteAction::ZoomCanvas);
        assert_eq!(route_scroll_wheel(false, false, true, true), WheelRouteAction::AdjustAnnotation);
        assert_eq!(route_scroll_wheel(false, false, false, true), WheelRouteAction::ZoomCanvas);
    }

    #[test]
    fn wheel_stepper_resets_on_direction_reversal() {
        let mut f = WheelStepperFilter::default();
        assert_eq!(f.feed(5.0), 0);
        assert_eq!(f.feed(-6.0), 0);
        assert_eq!(f.feed(-3.0), -1);
    }

    #[test]
    fn annotation_document_undo_redo_and_60_step_bound() {
        let mut doc = AnnotationDocument::new();
        for i in 0..70 {
            doc.add_item(AnnotationItem {
                id: format!("a-{i}"),
                tool: AnnotationToolKind::StepCounter,
                x: i as f64,
                y: 0.0,
                width: 20.0,
                height: 20.0,
                color_hex: 0xEA580C,
                line_width: 2.0,
                text: None,
                step_number: None,
            });
        }
        assert_eq!(doc.items.len(), 70);
        assert_eq!(doc.items[0].step_number, Some(1));
        assert!(doc.undo());
        assert_eq!(doc.items.len(), 69);
        assert!(doc.redo());
        assert_eq!(doc.items.len(), 70);
    }

    #[test]
    fn mixed_dpi_coordinate_roundtrip_handles_negative_origins() {
        let m = DisplayCoordinateMapper { origin_x: -1920, origin_y: 0, scale: 1.5 };
        let (lx, ly) = m.physical_to_logical(-1620, 300);
        assert!((lx - 200.0).abs() < 1e-6);
        assert!((ly - 200.0).abs() < 1e-6);
        assert_eq!(m.logical_to_physical(lx, ly), (-1620, 300));
    }

    #[test]
    fn filters_cloaked_tool_and_self_windows() {
        let wins = vec![
            DetectedWindow { hwnd: 1, pid: 100, title: "Self".into(), left: 0, top: 0, right: 500, bottom: 500, is_cloaked: false, is_tool_window: false },
            DetectedWindow { hwnd: 2, pid: 200, title: "Cloaked".into(), left: 0, top: 0, right: 500, bottom: 500, is_cloaked: true, is_tool_window: false },
            DetectedWindow { hwnd: 3, pid: 300, title: "Editor".into(), left: 0, top: 0, right: 800, bottom: 600, is_cloaked: false, is_tool_window: false },
        ];
        let out = filter_eligible_windows(wins, 100);
        assert_eq!(out.len(), 1);
        assert_eq!(out[0].hwnd, 3);
    }

    #[test]
    fn computes_equal_split_cuts() {
        assert_eq!(compute_equal_split_cuts(1000, 4), vec![250, 500, 750]);
    }
}
