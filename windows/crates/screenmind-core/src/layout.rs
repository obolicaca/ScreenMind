/// Pure layout math shared across 1:1 split workbenches, tray popup positioning,
/// compact popovers, and Super Clipboard expand/collapse transitions.

pub const SPLIT_MIN_RATIO: f64 = 0.32;
pub const SPLIT_MAX_RATIO: f64 = 0.68;
pub const SPLIT_DEFAULT_RATIO: f64 = 0.50;
pub const SPLIT_DIVIDER_WIDTH: f64 = 5.0;

pub fn clamp_split_ratio(ratio: f64, total_width: f64, min_pane_width: f64) -> f64 {
    let hard = ratio.clamp(SPLIT_MIN_RATIO, SPLIT_MAX_RATIO);
    let usable = (total_width - SPLIT_DIVIDER_WIDTH).max(1.0);
    let dyn_min = (min_pane_width / usable).min(0.48);
    let dyn_max = 1.0 - dyn_min;
    hard.clamp(SPLIT_MIN_RATIO.max(dyn_min), SPLIT_MAX_RATIO.min(dyn_max))
}

pub fn left_pane_width(total_width: f64, ratio: f64) -> f64 {
    let clamped = clamp_split_ratio(ratio, total_width, 340.0);
    ((total_width - SPLIT_DIVIDER_WIDTH).max(0.0) * clamped).round()
}

pub fn divider_center_x(total_width: f64, ratio: f64) -> f64 {
    left_pane_width(total_width, ratio) + SPLIT_DIVIDER_WIDTH / 2.0
}

pub fn segmented_center_x(
    total_width: f64,
    ratio: f64,
    segmented_width: f64,
    left_reserved: f64,
    right_reserved: f64,
) -> f64 {
    let target = divider_center_x(total_width, ratio);
    let half = segmented_width / 2.0;
    let min_c = left_reserved + half;
    let max_c = min_c.max(total_width - right_reserved - half);
    target.clamp(min_c, max_c)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ScreenRect {
    pub x: i32,
    pub y: i32,
    pub width: i32,
    pub height: i32,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TaskbarEdge {
    Bottom,
    Top,
    Left,
    Right,
}

/// Computes smart, clamped position for the 312px Tray Control Center popup
/// on any taskbar dock edge (Bottom / Top / Left / Right) across multi-monitor setups.
pub fn tray_popover_position(
    anchor_x: i32,
    anchor_y: i32,
    work_area: ScreenRect,
    popup_w: i32,
    popup_h: i32,
    margin: i32,
) -> (i32, i32) {
    let dist_bottom = (work_area.y + work_area.height - anchor_y).abs();
    let dist_top = (anchor_y - work_area.y).abs();
    let dist_left = (anchor_x - work_area.x).abs();
    let dist_right = (work_area.x + work_area.width - anchor_x).abs();

    let min_dist = dist_bottom.min(dist_top).min(dist_left).min(dist_right);
    let edge = if min_dist == dist_bottom {
        TaskbarEdge::Bottom
    } else if min_dist == dist_top {
        TaskbarEdge::Top
    } else if min_dist == dist_left {
        TaskbarEdge::Left
    } else {
        TaskbarEdge::Right
    };

    let (raw_x, raw_y) = match edge {
        TaskbarEdge::Bottom => (anchor_x - popup_w / 2, work_area.y + work_area.height - popup_h - margin),
        TaskbarEdge::Top => (anchor_x - popup_w / 2, work_area.y + margin),
        TaskbarEdge::Left => (work_area.x + margin, anchor_y - popup_h / 2),
        TaskbarEdge::Right => (work_area.x + work_area.width - popup_w - margin, anchor_y - popup_h / 2),
    };

    let min_x = work_area.x + margin;
    let max_x = (work_area.x + work_area.width - popup_w - margin).max(min_x);
    let min_y = work_area.y + margin;
    let max_y = (work_area.y + work_area.height - popup_h - margin).max(min_y);

    (raw_x.clamp(min_x, max_x), raw_y.clamp(min_y, max_y))
}

/// Normalizes persisted translation language names into canonical tags.
pub fn normalize_translation_source(raw: &str) -> &'static str {
    let trimmed = raw.trim();
    let lower = trimmed.to_lowercase();
    if trimmed.is_empty() || trimmed.contains("自动") || lower.contains("auto") || lower.contains("detect") {
        return "自动检测";
    }
    normalize_translation_target(trimmed)
}

pub fn normalize_translation_target(raw: &str) -> &'static str {
    let trimmed = raw.trim();
    let lower = trimmed.to_lowercase();
    if trimmed.contains("繁") || lower.contains("traditional") {
        return "繁體中文";
    }
    if trimmed.contains("日") || lower.contains("japanese") {
        return "日本語";
    }
    if trimmed.contains("韩") || trimmed.contains("韓") || lower.contains("korean") {
        return "한국어";
    }
    if trimmed.contains("英") || lower.contains("english") {
        return "English";
    }
    "简体中文"
}
