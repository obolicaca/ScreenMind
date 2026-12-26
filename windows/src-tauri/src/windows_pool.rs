//! Native multi-HWND floating window pool for ScreenMind Windows:
//! - `tray-popover` (312×396 smart-docked Control Center — default entry UI matching macOS)
//! - `main` (760×540 clean Preferences window — hidden until opened)
//! - `ocr-split` (1080×700 dedicated 1:1 Split OCR / AI / Translate Workbench)
//! - `recorder-studio` (1120×680 dedicated Recording Studio)
//! - `selection-overlay` (PerMonitorV2 full-virtual-screen frozen capture + window snap)
//! - `clipboard-panel` (480×600 `WS_EX_NOACTIVATE` click-to-paste floating panel)
//! - `active-window-ai` (440×420 floating card from foreground window OCR)
//! - `pin-<uuid>` (borderless always-on-top pins with click-through & Space inline edit)
//! - `recorder-hud` (440×52 `WDA_EXCLUDEFROMCAPTURE` floating recording control bar)

use crate::icon_renderer::render_taskbar_icon_rgba;
use crate::{save_capture_png, win32_window, AppState};
use screenmind_capture::capture_win32::{
    capture_frontmost_window_png, capture_virtual_screen_png, enumerate_visible_windows,
};
use screenmind_capture::DetectedWindow;
use screenmind_core::layout::{tray_popover_position, ScreenRect};
use screenmind_ocr::windows_ocr::recognize_png_bytes;
use serde::{Deserialize, Serialize};
use std::sync::atomic::Ordering;
use tauri::{AppHandle, Emitter, LogicalSize, Manager, PhysicalPosition, PhysicalSize, WebviewUrl, WebviewWindowBuilder};
use uuid::Uuid;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SelectionReadyPayload {
    pub path: String,
    pub origin_x: i32,
    pub origin_y: i32,
    pub width: u32,
    pub height: u32,
    pub windows: Vec<DetectedWindow>,
    pub mode: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ActiveWindowReadyPayload {
    pub path: String,
    pub title: String,
    pub ocr_text: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SplitHandoffPayload {
    pub image_path: Option<String>,
    pub ocr_text: String,
    pub prompt: Option<String>,
    pub messages: Vec<SplitHandoffMessage>,
    #[serde(default)]
    pub focus_ai: Option<bool>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SplitHandoffMessage {
    pub role: String,
    pub text: String,
    #[serde(default)]
    pub reasoning: Option<String>,
    #[serde(default)]
    pub reasoning_secs: Option<f64>,
    #[serde(default)]
    pub model_id: Option<String>,
    #[serde(default)]
    pub tool_traces: Option<Vec<serde_json::Value>>,
    #[serde(default)]
    pub citations: Option<Vec<serde_json::Value>>,
    #[serde(default)]
    pub tokens_in: Option<u64>,
    #[serde(default)]
    pub tokens_out: Option<u64>,
    #[serde(default)]
    pub cached_tokens: Option<u64>,
    #[serde(default)]
    pub elapsed_secs: Option<f64>,
    #[serde(default)]
    pub tps: Option<f64>,
}

fn percent_encode(input: &str) -> String {
    let mut out = String::with_capacity(input.len() * 2);
    for b in input.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(b as char);
            }
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

/// Compensates Edge WebView2's automatic Windows `TextScaleFactor` zoom so all fixed-geometry
/// utility panels and toolbars preserve 1:1 macOS DIP layout parity across any accessibility text scale.
pub fn normalize_webview_zoom(win: &tauri::WebviewWindow) {
    #[cfg(windows)]
    {
        let text_scale = win32_window::windows_text_scale_factor();
        if text_scale > 1.01 {
            let _ = win.set_zoom(1.0 / text_scale);
        }
    }
    #[cfg(not(windows))]
    let _ = win;
}

#[cfg(windows)]
fn apply_theme_backdrop(win: &tauri::WebviewWindow, state: &AppState) {
    normalize_webview_zoom(win);
    let s = state.settings.lock().unwrap();
    let icon_theme = if s.sync_icon_with_theme {
        s.theme
    } else {
        screenmind_core::AppTheme::AppleMonochrome
    };
    let icon_img = tauri::image::Image::new_owned(
        render_taskbar_icon_rgba(icon_theme, s.logo_style, 64),
        64,
        64,
    );
    let _ = win.set_icon(icon_img);
    if let Ok(hwnd) = win.hwnd() {
        win32_window::apply_window_backdrop(
            hwnd.0 as isize,
            s.theme.is_glass(),
            s.theme.is_dark_surface(),
        );
    }
}

#[cfg(windows)]
fn cursor_and_primary_work_area() -> ((i32, i32), ScreenRect) {
    use windows::Win32::Foundation::{POINT, RECT};
    use windows::Win32::UI::WindowsAndMessaging::{
        GetCursorPos, GetSystemMetrics, SystemParametersInfoW, SM_CXSCREEN, SM_CYSCREEN,
        SPI_GETWORKAREA, SYSTEM_PARAMETERS_INFO_UPDATE_FLAGS,
    };
    unsafe {
        let mut pt = POINT::default();
        let _ = GetCursorPos(&mut pt);
        let mut wa = RECT::default();
        let ok = SystemParametersInfoW(
            SPI_GETWORKAREA,
            0,
            Some(&mut wa as *mut _ as *mut _),
            SYSTEM_PARAMETERS_INFO_UPDATE_FLAGS(0),
        )
        .is_ok();
        if ok && (wa.right - wa.left) >= 400 && (wa.bottom - wa.top) >= 300 {
            return (
                (pt.x, pt.y),
                ScreenRect {
                    x: wa.left,
                    y: wa.top,
                    width: wa.right - wa.left,
                    height: wa.bottom - wa.top,
                },
            );
        }
        let sw = GetSystemMetrics(SM_CXSCREEN).max(800);
        let sh = GetSystemMetrics(SM_CYSCREEN).max(600);
        (
            (pt.x, pt.y),
            ScreenRect {
                x: 0,
                y: 0,
                width: sw,
                height: sh - 48,
            },
        )
    }
}

#[cfg(not(windows))]
fn cursor_and_primary_work_area() -> ((i32, i32), ScreenRect) {
    (
        (1000, 700),
        ScreenRect {
            x: 0,
            y: 0,
            width: 1280,
            height: 720,
        },
    )
}

pub fn hide_tray_popover(app: &AppHandle) {
    if let Some(state) = app.try_state::<AppState>() {
        state.tray_popover_show_gen.fetch_add(1, Ordering::SeqCst);
    }
    if let Some(win) = app.get_webview_window("tray-popover") {
        let _ = win.hide();
    }
}

#[cfg(windows)]
fn taskbar_tray_anchor(area: ScreenRect) -> (i32, i32) {
    use windows::core::PCWSTR;
    use windows::Win32::Foundation::RECT;
    use windows::Win32::UI::WindowsAndMessaging::{FindWindowW, GetWindowRect};

    unsafe {
        let cls: Vec<u16> = "Shell_TrayWnd\0".encode_utf16().collect();
        if let Ok(hwnd) = FindWindowW(PCWSTR(cls.as_ptr()), None) {
            let mut tr = RECT::default();
            if !hwnd.0.is_null() && GetWindowRect(hwnd, &mut tr).is_ok() {
                let tw = tr.right - tr.left;
                let th = tr.bottom - tr.top;
                // Horizontal taskbar (bottom or top): notification tray is at its right end.
                if tw >= th {
                    let ay = if tr.top >= area.y + area.height - 8 {
                        area.y + area.height
                    } else {
                        area.y
                    };
                    return ((tr.right - 96).max(area.x + area.width - 180), ay);
                }
                // Vertical taskbar (left or right): notification tray is at its bottom end.
                let ax = if tr.left >= area.x + area.width - 8 {
                    area.x + area.width
                } else {
                    area.x
                };
                return (ax, (tr.bottom - 96).max(area.y + area.height - 180));
            }
        }
    }
    (area.x + area.width - 24, area.y + area.height)
}

#[cfg(not(windows))]
fn taskbar_tray_anchor(area: ScreenRect) -> (i32, i32) {
    (area.x + area.width - 24, area.y + area.height)
}

/// Ensures an anchor point for the tray control center actually lies near a taskbar / work-area
/// edge; stray or default top-left coordinates always fall back to the real taskbar tray corner.
pub(crate) fn sanitize_tray_anchor(anchor_x: i32, anchor_y: i32, area: ScreenRect) -> (i32, i32) {
    let edge_band = 140;
    let near_bottom = anchor_y >= area.y + area.height - edge_band;
    let near_right = anchor_x >= area.x + area.width - edge_band;
    let near_top = anchor_y <= area.y + edge_band && anchor_x > area.x + edge_band;
    let near_left = anchor_x <= area.x + edge_band && anchor_y > area.y + edge_band;
    if (near_bottom || near_right || near_top || near_left) && !(anchor_x <= area.x + 8 && anchor_y <= area.y + 8) {
        (anchor_x, anchor_y)
    } else {
        taskbar_tray_anchor(area)
    }
}

/// Pre-warms the hidden `tray-popover` WebView2 at startup without displaying it,
/// pre-docked to the safe bottom-right tray corner so it never sits at top-left `(304, 304)`
/// and opens instantaneously on the user's first tray icon click.
pub fn prewarm_tray_popover_hidden(app: &AppHandle) -> Result<(), String> {
    if app.get_webview_window("tray-popover").is_some() {
        return Ok(());
    }
    const POP_W_LOGICAL: f64 = 340.0;
    const POP_H_LOGICAL: f64 = 356.0;
    let win = WebviewWindowBuilder::new(
        app,
        "tray-popover",
        WebviewUrl::App("index.html#surface=tray-popover".into()),
    )
    .title("ScreenMind")
    .inner_size(POP_W_LOGICAL, POP_H_LOGICAL)
    .decorations(false)
    .transparent(true)
    .always_on_top(true)
    .skip_taskbar(true)
    .resizable(false)
    .visible(false)
    .build()
    .map_err(|e| e.to_string())?;
    let (_, area) = cursor_and_primary_work_area();
    let scale = win
        .scale_factor()
        .unwrap_or(1.0)
        .clamp(1.0, 4.0);
    let phys_w = (POP_W_LOGICAL * scale).round() as i32;
    let phys_h = (POP_H_LOGICAL * scale).round() as i32;
    let margin = (10.0 * scale).round() as i32;
    let (ax, ay) = taskbar_tray_anchor(area);
    let (px, py) = tray_popover_position(ax, ay, area, phys_w, phys_h, margin);
    let _ = win.set_position(PhysicalPosition::new(px, py));
    #[cfg(windows)]
    if let Some(state) = app.try_state::<AppState>() {
        apply_theme_backdrop(&win, &state);
    }
    Ok(())
}

/// Spawns a lightweight outside-click & focus watchdog scoped strictly to a single
/// `tray-popover` show generation. Exits automatically the instant the popover hides.
#[cfg(windows)]
fn spawn_tray_outside_click_watcher(app: AppHandle, hwnd_raw: isize, gen_id: u64) {
    std::thread::spawn(move || {
        // Wait for the opening click release + brief settle window.
        let started = std::time::Instant::now();
        while win32_window::is_mouse_button_down() && started.elapsed() < std::time::Duration::from_millis(300) {
            std::thread::sleep(std::time::Duration::from_millis(15));
        }
        std::thread::sleep(std::time::Duration::from_millis(90));

        // Capture foreground baseline after settle: never falsely hide just because
        // Windows foreground-lock or Shell_TrayWnd delayed initial activation.
        let initial_fg = win32_window::foreground_hwnd();
        let mut had_foreground = initial_fg == hwnd_raw;

        loop {
            let Some(state) = app.try_state::<AppState>() else {
                break;
            };
            if state.tray_popover_show_gen.load(Ordering::SeqCst) != gen_id {
                break;
            }
            let Some(win) = app.get_webview_window("tray-popover") else {
                break;
            };
            if !win.is_visible().unwrap_or(false) {
                break;
            }

            let fg = win32_window::foreground_hwnd();
            if fg == hwnd_raw {
                had_foreground = true;
            }

            let clicked_outside = win32_window::is_mouse_button_down()
                && !win32_window::is_cursor_inside_hwnd(hwnd_raw);
            let lost_foreground = started.elapsed() > std::time::Duration::from_millis(260)
                && fg != 0
                && fg != hwnd_raw
                && (had_foreground || (initial_fg != 0 && fg != initial_fg));

            if clicked_outside || lost_foreground {
                *state.tray_popover_last_blur.lock().unwrap() = Some(std::time::Instant::now());
                state.tray_popover_show_gen.fetch_add(1, Ordering::SeqCst);
                let _ = win.hide();
                break;
            }
            std::thread::sleep(std::time::Duration::from_millis(30));
        }
    });
}

/// Called on `MouseButtonState::Down` on the tray icon.
/// Captures whether the popover was open (or just auto-hid by this click's blur within 250ms)
/// so `MouseButtonState::Up` never race-reopens it even on slow clicks.
pub fn note_tray_click_down(app: &AppHandle) {
    let is_vis = app
        .get_webview_window("tray-popover")
        .map(|w| w.is_visible().unwrap_or(false))
        .unwrap_or(false);
    let recently_blurred = app
        .try_state::<AppState>()
        .and_then(|s| *s.tray_popover_last_blur.lock().unwrap())
        .map(|t| t.elapsed() < std::time::Duration::from_millis(320))
        .unwrap_or(false);
    if is_vis || recently_blurred {
        if let Some(state) = app.try_state::<AppState>() {
            state
                .tray_popover_closing_on_click
                .store(true, Ordering::SeqCst);
            *state.tray_popover_last_blur.lock().unwrap() = None;
        }
        if is_vis {
            hide_tray_popover(app);
        }
    } else if let Some(state) = app.try_state::<AppState>() {
        state
            .tray_popover_closing_on_click
            .store(false, Ordering::SeqCst);
    }
}

/// Called on `MouseButtonState::Up` on the tray icon (after the Windows taskbar finishes click focus).
pub fn handle_tray_click_up(app: &AppHandle, anchor_x: i32, anchor_y: i32) -> Result<(), String> {
    if let Some(state) = app.try_state::<AppState>() {
        if state
            .tray_popover_closing_on_click
            .swap(false, Ordering::SeqCst)
        {
            return Ok(());
        }
    }
    toggle_tray_popover_at(app, anchor_x, anchor_y)
}

pub fn toggle_tray_popover_at(app: &AppHandle, anchor_x: i32, anchor_y: i32) -> Result<(), String> {
    if let Some(win) = app.get_webview_window("tray-popover") {
        if win.is_visible().unwrap_or(false) {
            hide_tray_popover(app);
            if let Some(state) = app.try_state::<AppState>() {
                *state.tray_popover_last_blur.lock().unwrap() = None;
            }
            return Ok(());
        }
    }
    if let Some(state) = app.try_state::<AppState>() {
        let mut blur_guard = state.tray_popover_last_blur.lock().unwrap();
        if let Some(blurred_at) = *blur_guard {
            if blurred_at.elapsed() < std::time::Duration::from_millis(250) {
                *blur_guard = None;
                return Ok(());
            }
        }
        *blur_guard = None;
    }
    open_or_position_tray_popover(app, anchor_x, anchor_y, false)
}

pub fn toggle_tray_popover(app: &AppHandle) -> Result<(), String> {
    let ((cx, cy), area) = cursor_and_primary_work_area();
    let (ax, ay) = sanitize_tray_anchor(cx, cy, area);
    toggle_tray_popover_at(app, ax, ay)
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LongImageContextPayload {
    pub image_path: Option<String>,
    pub source_kind: Option<String>,
    pub source_id: Option<String>,
    pub start_scroll: Option<bool>,
}

pub fn open_long_image_studio_window(
    app: &AppHandle,
    context: Option<LongImageContextPayload>,
) -> Result<(), String> {
    hide_tray_popover(app);
    let win = if let Some(existing) = app.get_webview_window("long-image-studio") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "long-image-studio",
            WebviewUrl::App("index.html#surface=long-image-studio".into()),
        )
        .title("ScreenMind — 长图编辑与分割工作台")
        .inner_size(920.0, 620.0)
        .min_inner_size(760.0, 520.0)
        .decorations(false)
        .transparent(true)
        .resizable(true)
        .center()
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    #[cfg(windows)]
    if let Some(state) = app.try_state::<AppState>() {
        apply_theme_backdrop(&win, &state);
    }
    if let Some(ctx) = context {
        if let Some(state) = app.try_state::<AppState>() {
            *state.last_long_image_context.lock().unwrap() = Some(ctx.clone());
        }
        let _ = app.emit("screenmind://long-image-context", &ctx);
    }
    let _ = win.show();
    let _ = win.unminimize();
    let _ = win.set_focus();
    Ok(())
}

fn open_or_position_tray_popover(
    app: &AppHandle,
    anchor_x: i32,
    anchor_y: i32,
    toggle_if_visible: bool,
) -> Result<(), String> {
    const POP_W_LOGICAL: f64 = 340.0;
    let (is_recording, has_click_through) = app
        .try_state::<AppState>()
        .map(|s| {
            (
                s.recording.lock().unwrap().is_some(),
                !s.click_through_pins.lock().unwrap().is_empty(),
            )
        })
        .unwrap_or((false, false));
    let pop_h_logical: f64 = 356.0
        + if is_recording { 54.0 } else { 0.0 }
        + if has_click_through { 40.0 } else { 0.0 };
    let (_, area) = cursor_and_primary_work_area();
    let monitor_scale = app
        .primary_monitor()
        .ok()
        .flatten()
        .map(|m| m.scale_factor())
        .unwrap_or(1.0)
        .clamp(1.0, 4.0);

    let position_window = |win: &tauri::WebviewWindow| {
        let _ = win.set_size(LogicalSize::new(POP_W_LOGICAL, pop_h_logical));
        let scale = win.scale_factor().unwrap_or(monitor_scale).clamp(1.0, 4.0);
        let fallback_w = (POP_W_LOGICAL * scale).round() as i32;
        let fallback_h = (pop_h_logical * scale).round() as i32;
        let (phys_w, phys_h) = win
            .outer_size()
            .map(|s| ((s.width as i32).max(fallback_w), (s.height as i32).max(fallback_h)))
            .unwrap_or((fallback_w, fallback_h));
        let margin = (10.0 * scale).round() as i32;
        let (safe_ax, safe_ay) = sanitize_tray_anchor(anchor_x, anchor_y, area);
        let (px, py) = tray_popover_position(safe_ax, safe_ay, area, phys_w, phys_h, margin);
        let max_x = (area.x + area.width - phys_w - margin).max(area.x);
        let max_y = (area.y + area.height - phys_h - margin).max(area.y);
        let clamped_x = px.clamp(area.x + margin, max_x);
        let clamped_y = py.clamp(area.y + margin, max_y);
        let _ = win.set_position(PhysicalPosition::new(clamped_x, clamped_y));
    };

    if let Some(win) = app.get_webview_window("tray-popover") {
        if toggle_if_visible && win.is_visible().unwrap_or(false) {
            let _ = win.hide();
            return Ok(());
        }
        position_window(&win);
        #[cfg(windows)]
        if let Some(state) = app.try_state::<AppState>() {
            apply_theme_backdrop(&win, &state);
        }
        if let Some(state) = app.try_state::<AppState>() {
            *state.tray_popover_last_show.lock().unwrap() = Some(std::time::Instant::now());
            *state.tray_popover_last_blur.lock().unwrap() = None;
            let gen_id = state.tray_popover_show_gen.fetch_add(1, Ordering::SeqCst) + 1;
            let _ = win.show();
            #[cfg(windows)]
            if let Ok(hwnd) = win.hwnd() {
                win32_window::force_foreground_window(hwnd.0 as isize);
                spawn_tray_outside_click_watcher(app.clone(), hwnd.0 as isize, gen_id);
            }
            let _ = win.set_focus();
            return Ok(());
        }
        let _ = win.show();
        let _ = win.set_focus();
        return Ok(());
    }

    let win = WebviewWindowBuilder::new(
        app,
        "tray-popover",
        WebviewUrl::App("index.html#surface=tray-popover".into()),
    )
    .title("ScreenMind")
    .inner_size(POP_W_LOGICAL, pop_h_logical)
    .decorations(false)
    .transparent(true)
    .always_on_top(true)
    .skip_taskbar(true)
    .resizable(false)
    .visible(false)
    .build()
    .map_err(|e| e.to_string())?;
    position_window(&win);
    #[cfg(windows)]
    if let Some(state) = app.try_state::<AppState>() {
        apply_theme_backdrop(&win, &state);
    }
    if let Some(state) = app.try_state::<AppState>() {
        *state.tray_popover_last_show.lock().unwrap() = Some(std::time::Instant::now());
        *state.tray_popover_last_blur.lock().unwrap() = None;
        let gen_id = state.tray_popover_show_gen.fetch_add(1, Ordering::SeqCst) + 1;
        let _ = win.show();
        #[cfg(windows)]
        if let Ok(hwnd) = win.hwnd() {
            win32_window::force_foreground_window(hwnd.0 as isize);
            spawn_tray_outside_click_watcher(app.clone(), hwnd.0 as isize, gen_id);
        }
        let _ = win.set_focus();
        return Ok(());
    }
    let _ = win.show();
    let _ = win.set_focus();
    Ok(())
}

pub fn open_settings_window(app: &AppHandle, tab: Option<&str>) -> Result<(), String> {
    hide_tray_popover(app);
    if let Some(win) = app.get_webview_window("main") {
        #[cfg(windows)]
        if let Some(state) = app.try_state::<AppState>() {
            apply_theme_backdrop(&win, &state);
        }
        let _ = win.show();
        let _ = win.unminimize();
        let _ = win.set_focus();
    }
    if let Some(tab_id) = tab {
        let _ = app.emit("screenmind://settings-tab", tab_id);
    }
    Ok(())
}

pub fn open_ocr_split_window(
    app: &AppHandle,
    payload: Option<SplitHandoffPayload>,
) -> Result<(), String> {
    hide_tray_popover(app);
    let (init_w, init_h) = app
        .try_state::<AppState>()
        .map(|st| {
            let s = st.settings.lock().unwrap();
            if s.remember_window_geometry {
                (s.split_window_width.clamp(460.0, 2200.0), s.split_window_height.clamp(520.0, 1400.0))
            } else {
                (1080.0, 700.0)
            }
        })
        .unwrap_or((1080.0, 700.0));
    let win = if let Some(existing) = app.get_webview_window("ocr-split") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "ocr-split",
            WebviewUrl::App("index.html#surface=ocr-split".into()),
        )
        .title("ScreenMind — OCR & AI")
        .inner_size(init_w, init_h)
        .min_inner_size(460.0, 520.0)
        .decorations(false)
        .transparent(true)
        .resizable(true)
        .center()
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    #[cfg(windows)]
    if let Some(state) = app.try_state::<AppState>() {
        apply_theme_backdrop(&win, &state);
    }
    let _ = win.show();
    let _ = win.unminimize();
    let _ = win.set_focus();
    if let Some(ctx) = payload {
        if let Some(state) = app.try_state::<AppState>() {
            *state.last_split_payload.lock().unwrap() = Some(ctx.clone());
        }
        let _ = app.emit("screenmind://open-split-with-context", &ctx);
    }
    Ok(())
}

pub fn open_recorder_studio_window(app: &AppHandle) -> Result<(), String> {
    hide_tray_popover(app);
    let win = if let Some(existing) = app.get_webview_window("recorder-studio") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "recorder-studio",
            WebviewUrl::App("index.html#surface=recorder-studio".into()),
        )
        .title("ScreenMind — 录屏工作台")
        .inner_size(1120.0, 680.0)
        .min_inner_size(960.0, 580.0)
        .decorations(false)
        .transparent(true)
        .resizable(true)
        .center()
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    #[cfg(windows)]
    if let Some(state) = app.try_state::<AppState>() {
        apply_theme_backdrop(&win, &state);
    }
    let _ = win.show();
    let _ = win.unminimize();
    let _ = win.set_focus();
    Ok(())
}

pub fn open_selection_overlay(app: &AppHandle, mode: &str) -> Result<SelectionReadyPayload, String> {
    hide_tray_popover(app);
    // Give Windows DWM ~75ms so the hidden tray popover is excluded from the frozen desktop snapshot.
    std::thread::sleep(std::time::Duration::from_millis(75));
    let state = app
        .try_state::<AppState>()
        .ok_or_else(|| "app state unavailable".to_string())?;
    let (png, ox, oy, w, h) = capture_virtual_screen_png()?;
    let path = save_capture_png(&state.app_data, &png)?;
    let windows = enumerate_visible_windows(std::process::id());
    let payload = SelectionReadyPayload {
        path: path.to_string_lossy().to_string(),
        origin_x: ox,
        origin_y: oy,
        width: w,
        height: h,
        windows,
        mode: mode.to_string(),
    };
    *state.last_selection_payload.lock().unwrap() = Some(payload.clone());

    let win = if let Some(existing) = app.get_webview_window("selection-overlay") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "selection-overlay",
            WebviewUrl::App("index.html#surface=selection-overlay".into()),
        )
        .title("ScreenMind Capture")
        .decorations(false)
        .transparent(true)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };

    normalize_webview_zoom(&win);
    let _ = win.set_position(PhysicalPosition::new(ox, oy));
    let _ = win.set_size(PhysicalSize::new(w, h));
    let _ = win.show();
    let _ = win.set_focus();
    let _ = app.emit("screenmind://selection-ready", &payload);
    Ok(payload)
}

pub fn toggle_clipboard_panel(app: &AppHandle) -> Result<(), String> {
    hide_tray_popover(app);
    if let Some(win) = app.get_webview_window("clipboard-panel") {
        let is_min = win.is_minimized().unwrap_or(false);
        if win.is_visible().unwrap_or(false) && !is_min {
            let _ = win.hide();
            return Ok(());
        }
        normalize_webview_zoom(&win);
        #[cfg(windows)]
        if let Ok(hwnd) = win.hwnd() {
            win32_window::set_no_activate(hwnd.0 as isize, true);
        }
        let _ = win.unminimize();
        let _ = win.show();
        return Ok(());
    }
    let initial_width = app
        .try_state::<AppState>()
        .map(|st| {
            let s = st.settings.lock().unwrap();
            match s.clipboard_initial_layout {
                screenmind_core::ClipboardInitialLayout::SlimList => 480.0,
                screenmind_core::ClipboardInitialLayout::SplitPreview => 960.0,
            }
        })
        .unwrap_or(480.0);
    let win = WebviewWindowBuilder::new(
        app,
        "clipboard-panel",
        WebviewUrl::App("index.html#surface=clipboard-panel".into()),
    )
    .title("ScreenMind 超级剪贴板")
    .inner_size(initial_width, 600.0)
    .min_inner_size(480.0, 460.0)
    .decorations(false)
    .transparent(true)
    .always_on_top(true)
    .skip_taskbar(false)
    .resizable(true)
    .center()
    .visible(false)
    .build()
    .map_err(|e| e.to_string())?;
    #[cfg(windows)]
    if let Ok(hwnd) = win.hwnd() {
        win32_window::set_no_activate(hwnd.0 as isize, true);
        if let Some(state) = app.try_state::<AppState>() {
            apply_theme_backdrop(&win, &state);
        }
    }
    let _ = win.show();
    Ok(())
}

pub fn open_active_window_ai(app: &AppHandle) -> Result<ActiveWindowReadyPayload, String> {
    hide_tray_popover(app);
    std::thread::sleep(std::time::Duration::from_millis(75));
    let state = app
        .try_state::<AppState>()
        .ok_or_else(|| "app state unavailable".to_string())?;
    let (png, title) = capture_frontmost_window_png()?;
    let path = save_capture_png(&state.app_data, &png)?;
    let ocr_text = recognize_png_bytes(&png, None)
        .map(|r| r.text)
        .unwrap_or_default();
    let payload = ActiveWindowReadyPayload {
        path: path.to_string_lossy().to_string(),
        title,
        ocr_text,
    };
    *state.last_active_window_payload.lock().unwrap() = Some(payload.clone());

    let win = if let Some(existing) = app.get_webview_window("active-window-ai") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "active-window-ai",
            WebviewUrl::App("index.html#surface=active-window-ai".into()),
        )
        .title("ScreenMind Active Window AI")
        .inner_size(440.0, 370.0)
        .min_inner_size(400.0, 340.0)
        .decorations(false)
        .transparent(true)
        .always_on_top(true)
        .skip_taskbar(false)
        .resizable(true)
        .center()
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };

    #[cfg(windows)]
    apply_theme_backdrop(&win, &state);
    let _ = win.show();
    let _ = win.set_focus();
    let _ = app.emit("screenmind://active-window-ready", &payload);
    Ok(payload)
}

pub fn create_pin_window(
    app: &AppHandle,
    image_path: String,
    x: Option<i32>,
    y: Option<i32>,
    width: u32,
    height: u32,
) -> Result<String, String> {
    let label = format!("pin-{}", Uuid::new_v4().simple());
    let encoded_path = percent_encode(&image_path);
    let url = format!("index.html#surface=pin&label={label}&path={encoded_path}");
    let w = (width.max(120)).min(1400) as f64;
    let h = (height.max(80)).min(1000) as f64;
    let win = WebviewWindowBuilder::new(app, &label, WebviewUrl::App(url.into()))
        .title("ScreenMind Pin")
        .inner_size(w, h)
        .decorations(false)
        .transparent(true)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(true)
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?;
    normalize_webview_zoom(&win);
    if let (Some(px), Some(py)) = (x, y) {
        let _ = win.set_position(PhysicalPosition::new(px, py));
    }
    let _ = win.show();
    if let Some(state) = app.try_state::<AppState>() {
        state.pins.lock().unwrap().push(label.clone());
        state
            .pin_groups
            .lock()
            .unwrap()
            .insert(label.clone(), "默认分组".to_string());
        state.pins_visible.store(true, Ordering::Relaxed);
    }
    Ok(label)
}

pub fn update_pin_window(
    app: &AppHandle,
    label: &str,
    width: Option<u32>,
    height: Option<u32>,
    always_on_top: Option<bool>,
    shadow: Option<bool>,
    group_name: Option<String>,
) -> Result<(), String> {
    let win = app
        .get_webview_window(label)
        .ok_or_else(|| format!("pin window not found: {label}"))?;
    if let (Some(w), Some(h)) = (width, height) {
        let clamped_w = w.clamp(56, 2200) as f64;
        let clamped_h = h.clamp(56, 1600) as f64;
        let scale = win.scale_factor().unwrap_or(1.0).clamp(1.0, 4.0);
        if let (Ok(pos), Ok(size)) = (win.outer_position(), win.outer_size()) {
            let cx = pos.x + (size.width as i32) / 2;
            let cy = pos.y + (size.height as i32) / 2;
            let new_pw = (clamped_w * scale).round() as i32;
            let new_ph = (clamped_h * scale).round() as i32;
            let _ = win.set_size(LogicalSize::new(clamped_w, clamped_h));
            let _ = win.set_position(PhysicalPosition::new(cx - new_pw / 2, cy - new_ph / 2));
        } else {
            let _ = win.set_size(LogicalSize::new(clamped_w, clamped_h));
        }
    }
    if let Some(top) = always_on_top {
        let _ = win.set_always_on_top(top);
    }
    if let Some(sh) = shadow {
        let _ = win.set_shadow(sh);
    }
    if let Some(grp) = group_name {
        if let Some(state) = app.try_state::<AppState>() {
            state
                .pin_groups
                .lock()
                .unwrap()
                .insert(label.to_string(), grp);
        }
    }
    Ok(())
}

pub fn set_pin_group_visibility(app: &AppHandle, group_name: &str, visible: bool) -> usize {
    let Some(state) = app.try_state::<AppState>() else {
        return 0;
    };
    let labels: Vec<String> = state
        .pin_groups
        .lock()
        .unwrap()
        .iter()
        .filter(|(_, g)| g.as_str() == group_name)
        .map(|(l, _)| l.clone())
        .collect();
    let mut affected = 0;
    for label in labels {
        if let Some(win) = app.get_webview_window(&label) {
            if visible {
                let _ = win.show();
            } else {
                let _ = win.hide();
            }
            affected += 1;
        }
    }
    affected
}

pub fn list_pin_groups(app: &AppHandle) -> Vec<String> {
    let mut groups = vec!["默认分组".to_string(), "工作参考".to_string(), "设计素材".to_string()];
    if let Some(state) = app.try_state::<AppState>() {
        for g in state.pin_groups.lock().unwrap().values() {
            if !groups.contains(g) {
                groups.push(g.clone());
            }
        }
    }
    groups
}

pub fn toggle_all_pins(app: &AppHandle) -> bool {
    let Some(state) = app.try_state::<AppState>() else {
        return false;
    };
    let cur = state.pins_visible.load(Ordering::Relaxed);
    let next = !cur;
    let mut alive = Vec::new();
    for label in state.pins.lock().unwrap().iter() {
        if let Some(win) = app.get_webview_window(label) {
            if next {
                let _ = win.show();
            } else {
                let _ = win.hide();
            }
            alive.push(label.clone());
        }
    }
    *state.pins.lock().unwrap() = alive;
    state.pins_visible.store(next, Ordering::Relaxed);
    next
}

pub fn set_pin_click_through(app: &AppHandle, label: &str, enabled: bool) -> Result<(), String> {
    let win = app
        .get_webview_window(label)
        .ok_or_else(|| format!("pin window not found: {label}"))?;
    #[cfg(windows)]
    {
        let hwnd = win.hwnd().map_err(|e| e.to_string())?;
        win32_window::set_click_through(hwnd.0 as isize, enabled);
    }
    if let Some(state) = app.try_state::<AppState>() {
        let mut ct = state.click_through_pins.lock().unwrap();
        if enabled {
            if !ct.iter().any(|l| l == label) {
                ct.push(label.to_string());
            }
        } else {
            ct.retain(|l| l != label);
        }
        let any_ct = !ct.is_empty();
        drop(ct);
        if enabled {
            // Spawn a separate NON-click-through tiny floating pill anchored at top-right of the pin
            // so the user can physically click "Exit Pass-Through" right on screen.
            if let (Ok(pos), Ok(size)) = (win.outer_position(), win.outer_size()) {
                let scale = win.scale_factor().unwrap_or(1.0).clamp(1.0, 4.0);
                let pill_w = (122.0 * scale).round() as i32;
                let px = pos.x + (size.width as i32) - pill_w - 6;
                let py = (pos.y - (32.0 * scale).round() as i32).max(8);
                let _ = open_pin_ct_exit_pill(app, px, py);
            }
        } else if !any_ct {
            close_pin_ct_exit_pill(app);
        }
    }
    Ok(())
}

fn open_pin_ct_exit_pill(app: &AppHandle, px: i32, py: i32) -> Result<(), String> {
    let pill = if let Some(existing) = app.get_webview_window("pin-ct-exit") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "pin-ct-exit",
            WebviewUrl::App("index.html#surface=pin-ct-exit".into()),
        )
        .title("Exit Pass-Through")
        .inner_size(124.0, 30.0)
        .decorations(false)
        .transparent(true)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    normalize_webview_zoom(&pill);
    let _ = pill.set_position(PhysicalPosition::new(px, py));
    let _ = pill.show();
    Ok(())
}

fn close_pin_ct_exit_pill(app: &AppHandle) {
    if let Some(pill) = app.get_webview_window("pin-ct-exit") {
        let _ = pill.hide();
    }
}

pub fn exit_all_click_through_pins(app: &AppHandle) -> usize {
    let Some(state) = app.try_state::<AppState>() else {
        return 0;
    };
    let labels: Vec<String> = state.click_through_pins.lock().unwrap().drain(..).collect();
    let mut cleared = 0;
    for label in labels {
        if let Some(win) = app.get_webview_window(&label) {
            #[cfg(windows)]
            if let Ok(hwnd) = win.hwnd() {
                win32_window::set_click_through(hwnd.0 as isize, false);
            }
            let _ = win.emit("screenmind://pin-click-through-changed", false);
            cleared += 1;
        }
    }
    close_pin_ct_exit_pill(app);
    cleared
}

pub fn close_pin_window(app: &AppHandle, label: &str) -> Result<(), String> {
    if let Some(win) = app.get_webview_window(label) {
        let _ = win.close();
    }
    if let Some(state) = app.try_state::<AppState>() {
        state.pins.lock().unwrap().retain(|l| l != label);
        let mut ct = state.click_through_pins.lock().unwrap();
        ct.retain(|l| l != label);
        let empty = ct.is_empty();
        drop(ct);
        if empty {
            close_pin_ct_exit_pill(app);
        }
        state.pin_groups.lock().unwrap().remove(label);
    }
    Ok(())
}

pub fn open_recorder_hud(app: &AppHandle) -> Result<(), String> {
    const HUD_W: f64 = 486.0;
    const HUD_H: f64 = 44.0;
    let win = if let Some(existing) = app.get_webview_window("recorder-hud") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "recorder-hud",
            WebviewUrl::App("index.html#surface=recorder-hud".into()),
        )
        .title("ScreenMind Recorder HUD")
        .inner_size(HUD_W, HUD_H)
        .decorations(false)
        .transparent(true)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    let (_, area) = cursor_and_primary_work_area();
    let scale = win.scale_factor().unwrap_or(1.0).clamp(1.0, 4.0);
    let phys_w = (HUD_W * scale).round() as i32;
    let phys_h = (HUD_H * scale).round() as i32;
    let margin = (22.0 * scale).round() as i32;
    let px = area.x + (area.width - phys_w) / 2;
    let py = (area.y + area.height - phys_h - margin).max(area.y + margin);
    let _ = win.set_size(LogicalSize::new(HUD_W, HUD_H));
    let _ = win.set_position(PhysicalPosition::new(px, py));
    #[cfg(windows)]
    if let Ok(hwnd) = win.hwnd() {
        let _ = win32_window::set_exclude_from_capture(hwnd.0 as isize, true);
        if let Some(state) = app.try_state::<AppState>() {
            apply_theme_backdrop(&win, &state);
        }
    }
    let _ = win.show();
    Ok(())
}

pub fn close_recorder_hud(app: &AppHandle) {
    if let Some(win) = app.get_webview_window("recorder-hud") {
        let _ = win.hide();
    }
    close_recorder_border(app);
    close_recorder_live_overlay(app);
}

/// Opens an excluded-from-capture (`WDA_EXCLUDEFROMCAPTURE`) click-through red/accent border frame
/// positioned cleanly outside `(x, y, width, height)` so the user sees live recording bounds & pause state.
pub fn open_recorder_border(app: &AppHandle, x: i32, y: i32, width: u32, height: u32) -> Result<(), String> {
    const PAD: i32 = 4;
    let bx = x - PAD;
    let by = y - PAD;
    let bw = width.max(64) + (PAD as u32) * 2;
    let bh = height.max(64) + (PAD as u32) * 2;
    let win = if let Some(existing) = app.get_webview_window("recorder-border") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "recorder-border",
            WebviewUrl::App("index.html#surface=recorder-border".into()),
        )
        .title("ScreenMind Recorder Border")
        .inner_size(bw as f64, bh as f64)
        .decorations(false)
        .transparent(true)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    normalize_webview_zoom(&win);
    let _ = win.set_position(PhysicalPosition::new(bx, by));
    let _ = win.set_size(PhysicalSize::new(bw, bh));
    #[cfg(windows)]
    if let Ok(hwnd) = win.hwnd() {
        let _ = win32_window::set_exclude_from_capture(hwnd.0 as isize, true);
        win32_window::set_click_through(hwnd.0 as isize, true);
    }
    let _ = win.show();
    Ok(())
}

pub fn close_recorder_border(app: &AppHandle) {
    if let Some(win) = app.get_webview_window("recorder-border") {
        let _ = win.hide();
    }
}

/// Opens the real multi-window click-through Scroll Capture overlay:
/// 1. `scroll-border`: transparent `WS_EX_TRANSPARENT | WS_EX_TOPMOST` L-bracket frame around `(x, y, w, h)`
/// 2. `scroll-hud`: draggable 38px non-click-through HUD anchored below/above the region
/// 3. `scroll-preview`: 178px live stitched preview beside the region
pub fn open_scroll_overlay_windows(app: &AppHandle, x: i32, y: i32, width: u32, height: u32) -> Result<(), String> {
    let (_, area) = cursor_and_primary_work_area();
    let scale = app
        .primary_monitor()
        .ok()
        .flatten()
        .map(|m| m.scale_factor())
        .unwrap_or(1.0)
        .clamp(1.0, 4.0);

    // 1. Click-through transparent L-bracket border frame around capture region
    let border = if let Some(existing) = app.get_webview_window("scroll-border") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "scroll-border",
            WebviewUrl::App("index.html#surface=scroll-border".into()),
        )
        .title("ScreenMind Scroll Border")
        .inner_size(width.max(64) as f64, height.max(64) as f64)
        .decorations(false)
        .transparent(true)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    let pad = 4;
    let _ = border.set_position(PhysicalPosition::new(x - pad, y - pad));
    let _ = border.set_size(PhysicalSize::new(width.max(64) + 8, height.max(64) + 8));
    #[cfg(windows)]
    if let Ok(hwnd) = border.hwnd() {
        let _ = win32_window::set_exclude_from_capture(hwnd.0 as isize, true);
        win32_window::set_click_through(hwnd.0 as isize, true);
    }
    let _ = border.show();

    // 2. Draggable 38px Scroll HUD anchored below (or above) the region
    const HUD_W: f64 = 520.0;
    const HUD_H: f64 = 46.0;
    let hud = if let Some(existing) = app.get_webview_window("scroll-hud") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "scroll-hud",
            WebviewUrl::App("index.html#surface=scroll-hud".into()),
        )
        .title("ScreenMind Scroll HUD")
        .inner_size(HUD_W, HUD_H)
        .decorations(false)
        .transparent(true)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    normalize_webview_zoom(&hud);
    let hud_pw = (HUD_W * scale).round() as i32;
    let hud_ph = (HUD_H * scale).round() as i32;
    let hud_x = (x + (width as i32 - hud_pw) / 2).clamp(area.x + 8, (area.x + area.width - hud_pw - 8).max(area.x + 8));
    let below_y = y + height as i32 + 12;
    let hud_y = if below_y + hud_ph <= area.y + area.height - 8 {
        below_y
    } else {
        (y - hud_ph - 12).max(area.y + 8)
    };
    let _ = hud.set_position(PhysicalPosition::new(hud_x, hud_y));
    #[cfg(windows)]
    if let Ok(hwnd) = hud.hwnd() {
        let _ = win32_window::set_exclude_from_capture(hwnd.0 as isize, true);
    }
    let _ = hud.show();

    // 3. 178px live stitched preview beside the capture region
    const PREV_W: f64 = 186.0;
    const PREV_H: f64 = 320.0;
    let preview = if let Some(existing) = app.get_webview_window("scroll-preview") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "scroll-preview",
            WebviewUrl::App("index.html#surface=scroll-preview".into()),
        )
        .title("ScreenMind Scroll Preview")
        .inner_size(PREV_W, PREV_H)
        .decorations(false)
        .transparent(true)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    normalize_webview_zoom(&preview);
    let prev_pw = (PREV_W * scale).round() as i32;
    let prev_ph = (PREV_H * scale).round() as i32;
    let right_x = x + width as i32 + 12;
    let prev_x = if right_x + prev_pw <= area.x + area.width - 8 {
        right_x
    } else {
        (x - prev_pw - 12).max(area.x + 8)
    };
    let prev_y = y.clamp(area.y + 8, (area.y + area.height - prev_ph - 8).max(area.y + 8));
    let _ = preview.set_position(PhysicalPosition::new(prev_x, prev_y));
    #[cfg(windows)]
    if let Ok(hwnd) = preview.hwnd() {
        let _ = win32_window::set_exclude_from_capture(hwnd.0 as isize, true);
    }
    let _ = preview.show();
    Ok(())
}

pub fn close_scroll_overlay_windows(app: &AppHandle) {
    for label in ["scroll-border", "scroll-hud", "scroll-preview"] {
        if let Some(win) = app.get_webview_window(label) {
            let _ = win.hide();
        }
    }
}

/// Opens or updates the capturable transparent overlay over the active recording region
/// (intentionally NOT excluded from capture so live brush strokes record into the video).
pub fn open_recorder_live_overlay(
    app: &AppHandle,
    x: i32,
    y: i32,
    width: u32,
    height: u32,
    drawing_enabled: bool,
) -> Result<(), String> {
    let win = if let Some(existing) = app.get_webview_window("recorder-live-overlay") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "recorder-live-overlay",
            WebviewUrl::App("index.html#surface=recorder-live-overlay".into()),
        )
        .title("ScreenMind Live Annotation")
        .inner_size(width.max(64) as f64, height.max(64) as f64)
        .decorations(false)
        .transparent(true)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    let _ = win.set_position(PhysicalPosition::new(x, y));
    let _ = win.set_size(tauri::PhysicalSize::new(width.max(64), height.max(64)));
    #[cfg(windows)]
    if let Ok(hwnd) = win.hwnd() {
        win32_window::set_click_through(hwnd.0 as isize, !drawing_enabled);
    }
    let _ = win.show();
    if drawing_enabled {
        let _ = win.set_focus();
    }
    let _ = app.emit("screenmind://recorder-live-brush", drawing_enabled);
    Ok(())
}

pub fn set_recorder_live_brush(app: &AppHandle, enabled: bool) -> Result<(), String> {
    let region = app
        .try_state::<AppState>()
        .and_then(|s| s.recording.lock().unwrap().as_ref().map(|r| r.region()));
    if let Some((x, y, w, h)) = region {
        open_recorder_live_overlay(app, x, y, w, h, enabled)?;
    } else if let Some(win) = app.get_webview_window("recorder-live-overlay") {
        #[cfg(windows)]
        if let Ok(hwnd) = win.hwnd() {
            win32_window::set_click_through(hwnd.0 as isize, !enabled);
        }
        let _ = app.emit("screenmind://recorder-live-brush", enabled);
    }
    Ok(())
}

pub fn clear_recorder_live_strokes(app: &AppHandle) {
    let _ = app.emit("screenmind://recorder-live-clear", true);
    if let Some(win) = app.get_webview_window("recorder-live-overlay") {
        #[cfg(windows)]
        if let Ok(hwnd) = win.hwnd() {
            win32_window::set_click_through(hwnd.0 as isize, true);
        }
    }
}

pub fn close_recorder_live_overlay(app: &AppHandle) {
    if let Some(win) = app.get_webview_window("recorder-live-overlay") {
        let _ = win.emit("screenmind://recorder-live-clear", true);
        let _ = win.hide();
    }
}

pub fn expand_active_ai_to_split(app: &AppHandle, payload: SplitHandoffPayload) -> Result<(), String> {
    if let Some(active) = app.get_webview_window("active-window-ai") {
        let _ = active.hide();
    }
    open_ocr_split_window(app, Some(payload))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sanitize_tray_anchor_snaps_top_left_stray_coordinates_to_edge() {
        let area = ScreenRect {
            x: 0,
            y: 0,
            width: 1920,
            height: 1032,
        };
        let (sx, sy) = sanitize_tray_anchor(304, 304, area);
        assert!(
            sx >= area.width - 260 || sy >= area.height - 200 || sy <= 140,
            "stray top-left anchor (304,304) must snap to taskbar edge, got ({sx},{sy})"
        );
        let (z_x, z_y) = sanitize_tray_anchor(0, 0, area);
        assert!(
            !(z_x <= 8 && z_y <= 8),
            "origin anchor (0,0) must never stay at top-left, got ({z_x},{z_y})"
        );
        // Legitimate bottom-right tray icon click coordinate is preserved verbatim
        let (bx, by) = sanitize_tray_anchor(1820, 1052, area);
        assert_eq!((bx, by), (1820, 1052));
    }
}
