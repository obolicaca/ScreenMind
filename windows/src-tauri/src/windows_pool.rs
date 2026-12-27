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
use std::sync::Mutex;
use tauri::{AppHandle, Emitter, LogicalSize, Manager, PhysicalPosition, PhysicalSize, WebviewUrl, WebviewWindowBuilder};
use uuid::Uuid;

fn lock_unpoisoned<T>(m: &Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

fn theme_slug(theme: screenmind_core::AppTheme) -> &'static str {
    match theme {
        screenmind_core::AppTheme::AppleMonochrome => "apple_monochrome",
        screenmind_core::AppTheme::CitrusFrost => "citrus_frost",
        screenmind_core::AppTheme::LiquidCrystal => "liquid_crystal",
        screenmind_core::AppTheme::MistFrosted => "mist_frosted",
        screenmind_core::AppTheme::ObsidianSmoked => "obsidian_smoked",
        screenmind_core::AppTheme::SakuraMist => "sakura_mist",
    }
}

fn surface_url(app: &AppHandle, base_hash: &str) -> WebviewUrl {
    let (theme, lang) = app
        .try_state::<AppState>()
        .map(|st| {
            let s = lock_unpoisoned(&st.settings);
            let l = match s.language {
                screenmind_core::AppLanguage::En => "en",
                screenmind_core::AppLanguage::ZhHans => "zh",
            };
            (theme_slug(s.theme), l)
        })
        .unwrap_or(("apple_monochrome", "zh"));
    WebviewUrl::App(format!("index.html#{base_hash}&theme={theme}&lang={lang}").into())
}

const TRANSPARENT_BG: tauri::window::Color = tauri::window::Color(0, 0, 0, 0);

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
fn apply_theme_backdrop(win: &tauri::WebviewWindow, state: &AppState, set_taskbar_icon: bool) {
    normalize_webview_zoom(win);
    // Copy settings and DROP the mutex BEFORE calling into Win32/tao main-thread APIs
    // (`set_icon`, `hwnd`, `DwmSetWindowAttribute`) to prevent AB-BA deadlocks with sync IPCs.
    let (theme, logo_style, sync_icon) = {
        let s = lock_unpoisoned(&state.settings);
        (s.theme, s.logo_style, s.sync_icon_with_theme)
    };
    if set_taskbar_icon {
        let icon_theme = if sync_icon {
            theme
        } else {
            screenmind_core::AppTheme::AppleMonochrome
        };
        let icon_img = tauri::image::Image::new_owned(
            render_taskbar_icon_rgba(icon_theme, logo_style, 64),
            64,
            64,
        );
        let _ = win.set_icon(icon_img);
    }
    let _ = win.set_shadow(false);
    if let Ok(hwnd) = win.hwnd() {
        win32_window::apply_window_backdrop(
            hwnd.0 as isize,
            theme.is_glass(),
            theme.is_dark_surface(),
        );
    }
}

fn work_area_and_scale_at(px: i32, py: i32) -> (ScreenRect, f64) {
    let wa = win32_window::monitor_work_area_and_scale_at(px, py)
        .unwrap_or_else(win32_window::primary_monitor_work_area_and_scale);
    (
        ScreenRect {
            x: wa.x,
            y: wa.y,
            width: wa.width,
            height: wa.height,
        },
        wa.scale,
    )
}

#[cfg(windows)]
fn cursor_and_primary_work_area() -> ((i32, i32), ScreenRect) {
    use windows::Win32::Foundation::POINT;
    use windows::Win32::UI::WindowsAndMessaging::GetCursorPos;
    let pt = unsafe {
        let mut p = POINT::default();
        let _ = GetCursorPos(&mut p);
        (p.x, p.y)
    };
    let (area, _) = work_area_and_scale_at(pt.0, pt.1);
    (pt, area)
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
    const POP_W_LOGICAL: f64 = 364.0;
    const POP_H_LOGICAL: f64 = 380.0;
    let win = WebviewWindowBuilder::new(
        app,
        "tray-popover",
        surface_url(app, "surface=tray-popover"),
    )
    .title("ScreenMind")
    .inner_size(POP_W_LOGICAL, POP_H_LOGICAL)
    .background_color(TRANSPARENT_BG)
    .decorations(false)
    .transparent(true)    .shadow(false)
    .always_on_top(true)
    .skip_taskbar(true)
    .resizable(false)
    .visible(false)
    .build()
    .map_err(|e| e.to_string())?;
    let (area, mon_scale) = work_area_and_scale_at(0, 0);
    let scale = win.scale_factor().unwrap_or(mon_scale).clamp(1.0, 4.0);
    let phys_w = (POP_W_LOGICAL * scale).round() as i32;
    let phys_h = (POP_H_LOGICAL * scale).round() as i32;
    let margin = (10.0 * scale).round() as i32;
    let (ax, ay) = taskbar_tray_anchor(area);
    let (px, py) = tray_popover_position(ax, ay, area, phys_w, phys_h, margin);
    let _ = win.set_position(PhysicalPosition::new(px, py));
    #[cfg(windows)]
    if let Some(state) = app.try_state::<AppState>() {
        apply_theme_backdrop(&win, &state, false);
    }
    Ok(())
}

/// Spawns a lightweight outside-click & focus watchdog scoped strictly to a single
/// `tray-popover` show generation. Exits automatically the instant the popover hides.
#[cfg(windows)]
fn spawn_tray_outside_click_watcher(app: AppHandle, hwnd_raw: isize, gen_id: u64) {
    std::thread::spawn(move || {
        // Wait for the opening click release + brief settle window, checking gen_id each tick.
        let started = std::time::Instant::now();
        while win32_window::is_mouse_button_down() && started.elapsed() < std::time::Duration::from_millis(300) {
            if let Some(state) = app.try_state::<AppState>() {
                if state.tray_popover_show_gen.load(Ordering::SeqCst) != gen_id {
                    return;
                }
            } else {
                return;
            }
            std::thread::sleep(std::time::Duration::from_millis(15));
        }
        for _ in 0..3 {
            if let Some(state) = app.try_state::<AppState>() {
                if state.tray_popover_show_gen.load(Ordering::SeqCst) != gen_id {
                    return;
                }
            } else {
                return;
            }
            std::thread::sleep(std::time::Duration::from_millis(30));
        }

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
                // Atomically claim this generation before hiding so a stale watcher can never hide a newly reopened popover.
                if state
                    .tray_popover_show_gen
                    .compare_exchange(gen_id, gen_id + 1, Ordering::SeqCst, Ordering::SeqCst)
                    .is_ok()
                {
                    *lock_unpoisoned(&state.tray_popover_last_blur) = Some(std::time::Instant::now());
                    let _ = win.hide();
                }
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
        .and_then(|s| *lock_unpoisoned(&s.tray_popover_last_blur))
        .map(|t| t.elapsed() < std::time::Duration::from_millis(320))
        .unwrap_or(false);
    if is_vis || recently_blurred {
        if let Some(state) = app.try_state::<AppState>() {
            state
                .tray_popover_closing_on_click
                .store(true, Ordering::SeqCst);
            *lock_unpoisoned(&state.tray_popover_last_blur) = None;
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
                *lock_unpoisoned(&state.tray_popover_last_blur) = None;
            }
            return Ok(());
        }
    }
    if let Some(state) = app.try_state::<AppState>() {
        let mut blur_guard = lock_unpoisoned(&state.tray_popover_last_blur);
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
    #[serde(default)]
    pub initial_tab: Option<String>,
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
            surface_url(app, "surface=long-image-studio"),
        )
        .title("ScreenMind — 长图编辑与分割工作台")
        .inner_size(920.0, 620.0)
        .min_inner_size(820.0, 540.0)
        .background_color(TRANSPARENT_BG)
        .decorations(false)
        .transparent(true)
        .shadow(false)
        .resizable(true)
        .center()
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    #[cfg(windows)]
    if let Some(state) = app.try_state::<AppState>() {
        apply_theme_backdrop(&win, &state, true);
    }
    if let Some(ctx) = context {
        if let Some(state) = app.try_state::<AppState>() {
            *lock_unpoisoned(&state.last_long_image_context) = Some(ctx.clone());
        }
        let _ = app.emit("screenmind://long-image-context", &ctx);
    }
    let _ = win.show();
    let _ = win.unminimize();
    let _ = win.set_focus();
    Ok(())
}

/// Safely clamps a tray popover position within a monitor work area without ever panicking
/// even on tiny or ultra-high-DPI screens where `phys_w`/`phys_h` approaches `area` size.
pub(crate) fn clamp_tray_popover_pos(
    px: i32,
    py: i32,
    area: ScreenRect,
    phys_w: i32,
    phys_h: i32,
    margin: i32,
) -> (i32, i32) {
    let min_x = area.x + margin;
    let min_y = area.y + margin;
    let max_x = (area.x + area.width - phys_w - margin).max(min_x);
    let max_y = (area.y + area.height - phys_h - margin).max(min_y);
    (px.clamp(min_x, max_x), py.clamp(min_y, max_y))
}

fn open_or_position_tray_popover(
    app: &AppHandle,
    anchor_x: i32,
    anchor_y: i32,
    toggle_if_visible: bool,
) -> Result<(), String> {
    const POP_W_LOGICAL: f64 = 364.0;
    let (is_recording, has_click_through) = app
        .try_state::<AppState>()
        .map(|s| {
            (
                lock_unpoisoned(&s.recording).is_some(),
                !lock_unpoisoned(&s.click_through_pins).is_empty(),
            )
        })
        .unwrap_or((false, false));
    let pop_h_logical: f64 = 380.0
        + if is_recording { 54.0 } else { 0.0 }
        + if has_click_through { 40.0 } else { 0.0 };
    let (area, monitor_scale) = work_area_and_scale_at(anchor_x, anchor_y);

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
        let (clamped_x, clamped_y) = clamp_tray_popover_pos(px, py, area, phys_w, phys_h, margin);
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
            apply_theme_backdrop(&win, &state, false);
        }
        if let Some(state) = app.try_state::<AppState>() {
            *lock_unpoisoned(&state.tray_popover_last_show) = Some(std::time::Instant::now());
            *lock_unpoisoned(&state.tray_popover_last_blur) = None;
            let gen_id = state.tray_popover_show_gen.fetch_add(1, Ordering::SeqCst) + 1;
            let _ = win.show();
            #[cfg(windows)]
            if let Ok(hwnd) = win.hwnd() {
                win32_window::force_foreground_window(hwnd.0 as isize);
                spawn_tray_outside_click_watcher(app.clone(), hwnd.0 as isize, gen_id);
            }
            let _ = win.set_focus();
            let _ = win.emit("screenmind://tray-popover-shown", true);
            return Ok(());
        }
        let _ = win.show();
        let _ = win.set_focus();
        let _ = win.emit("screenmind://tray-popover-shown", true);
        return Ok(());
    }

    let win = WebviewWindowBuilder::new(
        app,
        "tray-popover",
        surface_url(app, "surface=tray-popover"),
    )
    .title("ScreenMind")
    .inner_size(POP_W_LOGICAL, pop_h_logical)
    .background_color(TRANSPARENT_BG)
    .decorations(false)
    .transparent(true)    .shadow(false)
    .always_on_top(true)
    .skip_taskbar(true)
    .resizable(false)
    .visible(false)
    .build()
    .map_err(|e| e.to_string())?;
    position_window(&win);
    #[cfg(windows)]
    if let Some(state) = app.try_state::<AppState>() {
        apply_theme_backdrop(&win, &state, false);
    }
    if let Some(state) = app.try_state::<AppState>() {
        *lock_unpoisoned(&state.tray_popover_last_show) = Some(std::time::Instant::now());
        *lock_unpoisoned(&state.tray_popover_last_blur) = None;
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
            apply_theme_backdrop(&win, &state, true);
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
    // Hide any always-on-top Active Window AI floating card so it never blocks the OCR & Translate Split window.
    if let Some(active_win) = app.get_webview_window("active-window-ai") {
        let _ = active_win.hide();
    }
    // Store latest payload BEFORE building/showing so cold-start `get_last_split_payload` never races.
    if let Some(ref ctx) = payload {
        if let Some(state) = app.try_state::<AppState>() {
            *lock_unpoisoned(&state.last_split_payload) = Some(ctx.clone());
        }
    }
    let (init_w, init_h) = app
        .try_state::<AppState>()
        .map(|st| {
            let s = lock_unpoisoned(&st.settings);
            if s.remember_window_geometry {
                (s.split_window_width.clamp(920.0, 2200.0), s.split_window_height.clamp(540.0, 1400.0))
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
            surface_url(app, "surface=ocr-split"),
        )
        .title("ScreenMind — OCR & AI")
        .inner_size(init_w, init_h)
        .min_inner_size(920.0, 540.0)
        .background_color(TRANSPARENT_BG)
        .decorations(false)
        .transparent(true)
        .shadow(false)
        .resizable(true)
        .center()
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    #[cfg(windows)]
    if let Some(state) = app.try_state::<AppState>() {
        apply_theme_backdrop(&win, &state, true);
    }
    if let Some(state) = app.try_state::<AppState>() {
        state
            .reopen_ocr_split_on_cancel
            .store(false, Ordering::SeqCst);
    }
    let _ = win.unminimize();
    let _ = win.show();
    #[cfg(windows)]
    if let Ok(hwnd) = win.hwnd() {
        win32_window::force_foreground_window(hwnd.0 as isize);
    }
    let _ = win.set_focus();
    if let Some(ctx) = payload {
        let _ = app.emit("screenmind://open-split-with-context", &ctx);
    }
    Ok(())
}

/// Silently pre-warms the hidden `recorder-studio` WebView2 while the user is recording
/// so clicking "Stop & Edit" pops Stage 3 Studio open in < 25ms with zero WebView2 cold start.
pub fn prewarm_recorder_studio_hidden(app: &AppHandle) -> Result<(), String> {
    if app.get_webview_window("recorder-studio").is_some() {
        return Ok(());
    }
    let win = WebviewWindowBuilder::new(
        app,
        "recorder-studio",
        surface_url(app, "surface=recorder-studio"),
    )
    .title("ScreenMind — 录屏工作台")
    .inner_size(1120.0, 680.0)
    .min_inner_size(960.0, 580.0)
    .background_color(TRANSPARENT_BG)
    .decorations(false)
    .transparent(true)
    .shadow(false)
    .resizable(true)
    .center()
    .visible(false)
    .build()
    .map_err(|e| e.to_string())?;
    normalize_webview_zoom(&win);
    #[cfg(windows)]
    if let Some(state) = app.try_state::<AppState>() {
        let s = lock_unpoisoned(&state.settings);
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
        let is_glass = s.theme.is_glass();
        let is_dark = s.theme.is_dark_surface();
        drop(s);
        let _ = win.set_icon(icon_img);
        if let Ok(hwnd) = win.hwnd() {
            win32_window::apply_window_backdrop(hwnd.0 as isize, is_glass, is_dark);
        }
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
            surface_url(app, "surface=recorder-studio"),
        )
        .title("ScreenMind — 录屏工作台")
        .inner_size(1120.0, 680.0)
        .min_inner_size(960.0, 580.0)
        .background_color(TRANSPARENT_BG)
        .decorations(false)
        .transparent(true)
        .shadow(false)
        .resizable(true)
        .center()
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    #[cfg(windows)]
    if let Some(state) = app.try_state::<AppState>() {
        apply_theme_backdrop(&win, &state, true);
    }
    let _ = win.show();
    let _ = win.unminimize();
    #[cfg(windows)]
    if let Ok(hwnd) = win.hwnd() {
        win32_window::force_foreground_window(hwnd.0 as isize);
    }
    let _ = win.set_focus();
    Ok(())
}

pub fn open_selection_overlay(app: &AppHandle, mode: &str) -> Result<SelectionReadyPayload, String> {
    open_selection_overlay_with_options(app, mode, mode == "ocr")
}

pub fn open_selection_overlay_with_options(
    app: &AppHandle,
    mode: &str,
    hide_ocr_split: bool,
) -> Result<SelectionReadyPayload, String> {
    hide_tray_popover(app);
    // Hide any currently open selection overlay first so rapid hotkey presses never capture the overlay itself!
    if let Some(existing) = app.get_webview_window("selection-overlay") {
        let _ = existing.hide();
    }
    let mut hid_split = false;
    let mut hid_active_ai = false;
    let mut hid_studio = false;
    if hide_ocr_split {
        if let Some(split_win) = app.get_webview_window("ocr-split") {
            if split_win.is_visible().unwrap_or(false) {
                let _ = split_win.hide();
                hid_split = true;
            }
        }
        // Also dismiss any always-on-top Active Window AI card so it neither pollutes the
        // OCR screenshot nor remains floating above the resulting OCR Split window.
        if let Some(active_win) = app.get_webview_window("active-window-ai") {
            if active_win.is_visible().unwrap_or(false) {
                let _ = active_win.hide();
                hid_active_ai = true;
            }
        }
    }
    if mode == "record" {
        if let Some(studio_win) = app.get_webview_window("recorder-studio") {
            if studio_win.is_visible().unwrap_or(false) {
                let _ = studio_win.hide();
                hid_studio = true;
            }
        }
    }
    let state = app
        .try_state::<AppState>()
        .ok_or_else(|| "app state unavailable".to_string())?;
    state
        .reopen_ocr_split_on_cancel
        .store(hid_split, Ordering::SeqCst);
    // Give Windows DWM enough time so hidden popups / OCR Split / Recorder Studio finish fade-out before snapping.
    let settle_ms = if hid_studio {
        180
    } else if hid_split || hid_active_ai {
        120
    } else {
        75
    };
    std::thread::sleep(std::time::Duration::from_millis(settle_ms));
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
    *lock_unpoisoned(&state.last_selection_payload) = Some(payload.clone());

    let win = if let Some(existing) = app.get_webview_window("selection-overlay") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "selection-overlay",
            surface_url(app, "surface=selection-overlay"),
        )
        .title("ScreenMind Capture")
        .background_color(TRANSPARENT_BG)
        .decorations(false)
        .transparent(true)
        .shadow(false)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };

    normalize_webview_zoom(&win);
    let _ = app.emit("screenmind://selection-ready", &payload);
    let _ = win.set_position(PhysicalPosition::new(ox, oy));
    let _ = win.set_size(PhysicalSize::new(w, h));
    let _ = win.show();
    let app_focus = app.clone();
    let _ = app.run_on_main_thread(move || {
        if let Some(ov) = app_focus.get_webview_window("selection-overlay") {
            #[cfg(windows)]
            if let Ok(hwnd) = ov.hwnd() {
                win32_window::force_foreground_window(hwnd.0 as isize);
            }
            let _ = ov.set_focus();
        }
    });
    let app_focus2 = app.clone();
    std::thread::spawn(move || {
        std::thread::sleep(std::time::Duration::from_millis(80));
        let app_inner = app_focus2.clone();
        let _ = app_focus2.run_on_main_thread(move || {
            if let Some(ov) = app_inner.get_webview_window("selection-overlay") {
                if ov.is_visible().unwrap_or(false) {
                    #[cfg(windows)]
                    if let Ok(hwnd) = ov.hwnd() {
                        win32_window::force_foreground_window(hwnd.0 as isize);
                    }
                    let _ = ov.set_focus();
                }
            }
        });
    });
    let _ = app.emit("screenmind://selection-ready", &payload);
    Ok(payload)
}

pub fn toggle_clipboard_panel(app: &AppHandle) -> Result<(), String> {
    if let Some(fg) = screenmind_clipboard::win32_clipboard::capture_external_foreground_hwnd() {
        if let Some(state) = app.try_state::<AppState>() {
            state.clipboard.record_target_hwnd(fg);
        }
    }
    hide_tray_popover(app);
    if let Some(win) = app.get_webview_window("clipboard-panel") {
        let is_min = win.is_minimized().unwrap_or(false);
        if win.is_visible().unwrap_or(false) && !is_min {
            let _ = win.hide();
            return Ok(());
        }
        normalize_webview_zoom(&win);
        let _ = win.unminimize();
        let _ = win.show();
        #[cfg(windows)]
        if let Ok(hwnd) = win.hwnd() {
            win32_window::set_no_activate(hwnd.0 as isize, true);
        }
        let _ = win.emit("screenmind://clipboard-shown", true);
        return Ok(());
    }
    let (initial_width, initial_min_width, initial_min_height) = app
        .try_state::<AppState>()
        .map(|st| {
            let s = lock_unpoisoned(&st.settings);
            match s.clipboard_initial_layout {
                screenmind_core::ClipboardInitialLayout::SlimList => (480.0, 460.0, 460.0),
                screenmind_core::ClipboardInitialLayout::SplitPreview => (960.0, 820.0, 480.0),
            }
        })
        .unwrap_or((480.0, 460.0, 460.0));
    let win = WebviewWindowBuilder::new(
        app,
        "clipboard-panel",
        surface_url(app, "surface=clipboard-panel"),
    )
    .title("ScreenMind 超级剪贴板")
    .inner_size(initial_width, 600.0)
    .min_inner_size(initial_min_width, initial_min_height)
    .background_color(TRANSPARENT_BG)
    .decorations(false)
    .transparent(true)    .shadow(false)
    .always_on_top(true)
    .skip_taskbar(false)
    .resizable(true)
    .center()
    .visible(false)
    .build()
    .map_err(|e| e.to_string())?;
    #[cfg(windows)]
    if let Some(state) = app.try_state::<AppState>() {
        apply_theme_backdrop(&win, &state, true);
    }
    let _ = win.show();
    #[cfg(windows)]
    if let Ok(hwnd) = win.hwnd() {
        win32_window::set_no_activate(hwnd.0 as isize, true);
    }
    let _ = win.emit("screenmind://clipboard-shown", true);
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
    *lock_unpoisoned(&state.last_active_window_payload) = Some(payload.clone());

    let win = if let Some(existing) = app.get_webview_window("active-window-ai") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "active-window-ai",
            surface_url(app, "surface=active-window-ai"),
        )
        .title("ScreenMind Active Window AI")
        .inner_size(440.0, 370.0)
        .min_inner_size(400.0, 340.0)
        .background_color(TRANSPARENT_BG)
        .decorations(false)
        .transparent(true)
        .shadow(false)
        .always_on_top(true)
        .skip_taskbar(false)
        .resizable(true)
        .center()
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };

    #[cfg(windows)]
    apply_theme_backdrop(&win, &state, true);
    let _ = win.show();
    let _ = win.set_focus();
    let _ = app.emit("screenmind://active-window-ready", &payload);
    Ok(payload)
}

const PIN_SHADOW_PAD_LOGICAL: f64 = 12.0;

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
    let url = surface_url(app, &format!("surface=pin&label={label}&path={encoded_path}"));
    let raw_w = width.max(1) as f64;
    let raw_h = height.max(1) as f64;
    let max_fit = (1400.0_f64 / raw_w).min(960.0_f64 / raw_h).min(1.0);
    let min_fit = (80.0_f64 / (raw_w * max_fit).max(1.0))
        .max(80.0_f64 / (raw_h * max_fit).max(1.0))
        .max(1.0);
    let scale_fit = max_fit * min_fit;
    let w = (raw_w * scale_fit).round().max(1.0);
    let h = (raw_h * scale_fit).round().max(1.0);
    let win = WebviewWindowBuilder::new(app, &label, url)
        .title("ScreenMind Pin")
        .inner_size(w + PIN_SHADOW_PAD_LOGICAL * 2.0, h + PIN_SHADOW_PAD_LOGICAL * 2.0)
        .background_color(TRANSPARENT_BG)
        .decorations(false)
        .transparent(true)        .shadow(false)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?;
    normalize_webview_zoom(&win);
    #[cfg(windows)]
    if let Ok(hwnd) = win.hwnd() {
        win32_window::make_frameless_transparent(hwnd.0 as isize);
    }
    if let (Some(px), Some(py)) = (x, y) {
        let scale = win.scale_factor().unwrap_or(1.0).clamp(1.0, 4.0);
        let pad_px = (PIN_SHADOW_PAD_LOGICAL * scale).round() as i32;
        let _ = win.set_position(PhysicalPosition::new(px - pad_px, py - pad_px));
    }
    let _ = win.show();
    if let Some(state) = app.try_state::<AppState>() {
        lock_unpoisoned(&state.pins).push(label.clone());
        lock_unpoisoned(&state.pin_groups).insert(label.clone(), "默认分组".to_string());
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
    anchor_mode: Option<String>,
) -> Result<(), String> {
    let win = app
        .get_webview_window(label)
        .ok_or_else(|| format!("pin window not found: {label}"))?;
    if let (Some(w), Some(h)) = (width, height) {
        let clamped_w = w.clamp(80, 2400) as f64;
        let clamped_h = h.clamp(80, 2400) as f64;
        let scale = win.scale_factor().unwrap_or(1.0).clamp(1.0, 4.0);
        if let (Ok(pos), Ok(size)) = (win.outer_position(), win.outer_size()) {
            let new_pw = (clamped_w * scale).round() as i32;
            let new_ph = (clamped_h * scale).round() as i32;
            let mode = anchor_mode.as_deref().unwrap_or("center");
            let (next_x, next_y) = match mode {
                "top_left" => (pos.x, pos.y),
                "top_right" => (pos.x + (size.width as i32) - new_pw, pos.y),
                "top_center" => {
                    let cx = pos.x as f64 + (size.width as f64) * 0.5;
                    let cy = pos.y as f64 + (size.height as f64) * 0.5;
                    let (area, _) = work_area_and_scale_at(cx.round() as i32, cy.round() as i32);
                    let margin = (8.0 * scale).round() as i32;
                    let max_x = (area.x + area.width - new_pw - margin).max(area.x + margin);
                    let centered_x = (cx - (new_pw as f64) * 0.5).round() as i32;
                    (centered_x.clamp(area.x + margin, max_x), pos.y)
                }
                _ => {
                    let cx = pos.x as f64 + (size.width as f64) * 0.5;
                    let cy = pos.y as f64 + (size.height as f64) * 0.5;
                    (
                        (cx - (new_pw as f64) * 0.5).round() as i32,
                        (cy - (new_ph as f64) * 0.5).round() as i32,
                    )
                }
            };
            if next_x == pos.x
                && next_y == pos.y
                && new_pw == size.width as i32
                && new_ph == size.height as i32
            {
                // Skip no-op SetWindowPos to avoid redundant DWM recomposition
            } else {
                #[cfg(windows)]
                if let Ok(hwnd) = win.hwnd() {
                    win32_window::set_window_bounds_atomic(
                        hwnd.0 as isize,
                        next_x,
                        next_y,
                        new_pw,
                        new_ph,
                    );
                } else {
                    let _ = win.set_size(LogicalSize::new(clamped_w, clamped_h));
                    if next_x != pos.x || next_y != pos.y {
                        let _ = win.set_position(PhysicalPosition::new(next_x, next_y));
                    }
                }
                #[cfg(not(windows))]
                {
                    let _ = win.set_size(LogicalSize::new(clamped_w, clamped_h));
                    if next_x != pos.x || next_y != pos.y {
                        let _ = win.set_position(PhysicalPosition::new(next_x, next_y));
                    }
                }
            }
        } else {
            let _ = win.set_size(LogicalSize::new(clamped_w, clamped_h));
        }
    }
    if let Some(top) = always_on_top {
        let _ = win.set_always_on_top(top);
    }
    // Pin renders its drop shadow purely via CSS around the image box so expanded toolbars/menus
    // never gain a giant DWM window box or shadow; always keep native DWM frame/shadow disabled.
    if shadow.is_some() {
        let _ = win.set_shadow(false);
        #[cfg(windows)]
        if let Ok(hwnd) = win.hwnd() {
            win32_window::make_frameless_transparent(hwnd.0 as isize);
        }
    }
    if let Some(grp) = group_name {
        if let Some(state) = app.try_state::<AppState>() {
            lock_unpoisoned(&state.pin_groups).insert(label.to_string(), grp);
        }
    }
    Ok(())
}

pub fn set_pin_group_visibility(app: &AppHandle, group_name: &str, visible: bool) -> usize {
    let Some(state) = app.try_state::<AppState>() else {
        return 0;
    };
    let labels: Vec<String> = lock_unpoisoned(&state.pin_groups)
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
        for g in lock_unpoisoned(&state.pin_groups).values() {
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
    let labels: Vec<String> = lock_unpoisoned(&state.pins).clone();
    for label in &labels {
        if let Some(win) = app.get_webview_window(label) {
            if next {
                let _ = win.show();
            } else {
                let _ = win.hide();
            }
        }
    }
    // Use retain instead of replacing the entire Vec so pins created concurrently are never lost.
    lock_unpoisoned(&state.pins).retain(|l| app.get_webview_window(l).is_some());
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
        let mut ct = lock_unpoisoned(&state.click_through_pins);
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
            // using the pin's own monitor work area (supports multi-monitor negative coordinates).
            if let (Ok(pos), Ok(size)) = (win.outer_position(), win.outer_size()) {
                let (area, mon_scale) = work_area_and_scale_at(pos.x, pos.y);
                let scale = win.scale_factor().unwrap_or(mon_scale).clamp(1.0, 4.0);
                let pill_w = (124.0 * scale).round() as i32;
                let pill_h = (30.0 * scale).round() as i32;
                let min_x = area.x + 8;
                let max_x = (area.x + area.width - pill_w - 8).max(min_x);
                let min_y = area.y + 8;
                let max_y = (area.y + area.height - pill_h - 8).max(min_y);
                let px = (pos.x + (size.width as i32) - pill_w - 6).clamp(min_x, max_x);
                let py = (pos.y - (32.0 * scale).round() as i32).clamp(min_y, max_y);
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
            surface_url(app, "surface=pin-ct-exit"),
        )
        .title("Exit Pass-Through")
        .inner_size(124.0, 30.0)
        .background_color(TRANSPARENT_BG)
        .decorations(false)
        .transparent(true)
        .shadow(false)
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

pub(crate) fn close_pin_ct_exit_pill(app: &AppHandle) {
    if let Some(pill) = app.get_webview_window("pin-ct-exit") {
        let _ = pill.hide();
    }
}

pub fn exit_all_click_through_pins(app: &AppHandle) -> usize {
    let Some(state) = app.try_state::<AppState>() else {
        return 0;
    };
    let labels: Vec<String> = lock_unpoisoned(&state.click_through_pins).drain(..).collect();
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
    cleanup_destroyed_pin(app, label);
    Ok(())
}

/// Cleans up Pin bookkeeping when a pin window is closed either programmatically or via Alt+F4 / OS destroy.
pub fn cleanup_destroyed_pin(app: &AppHandle, label: &str) {
    if let Some(state) = app.try_state::<AppState>() {
        lock_unpoisoned(&state.pins).retain(|l| l != label);
        let mut ct = lock_unpoisoned(&state.click_through_pins);
        ct.retain(|l| l != label);
        let empty = ct.is_empty();
        drop(ct);
        if empty {
            close_pin_ct_exit_pill(app);
        }
        lock_unpoisoned(&state.pin_groups).remove(label);
    }
}

/// Computes the horizontal-centered physical origin `(x, y)` for a floating HUD / control bar
/// relative to an anchor region `(ax, ay, aw, ah)` within monitor work area `area`:
/// - Horizontal: strictly centered on `ax + aw / 2`, clamped to `[area.x + margin, area.x + area.width - bar_w - margin]`;
/// - Vertical: prefers below (`ay + ah + gap`), flips above (`ay - bar_h - gap`), else clamps inside bottom margin.
pub(crate) fn compute_centered_bar_origin(
    anchor_x: i32,
    anchor_y: i32,
    anchor_w: i32,
    anchor_h: i32,
    bar_w: i32,
    bar_h: i32,
    area: ScreenRect,
    gap: i32,
    margin: i32,
    bottom_fallback_margin: i32,
) -> (i32, i32) {
    let max_x = (area.x + area.width - bar_w - margin).max(area.x + margin);
    let centered_x = anchor_x + (anchor_w - bar_w) / 2;
    let x = centered_x.clamp(area.x + margin, max_x);

    let below_y = anchor_y + anchor_h + gap;
    let above_y = anchor_y - bar_h - gap;
    let y = if below_y + bar_h <= area.y + area.height - margin {
        below_y
    } else if above_y >= area.y + margin {
        above_y
    } else {
        (area.y + area.height - bar_h - bottom_fallback_margin).max(area.y + margin)
    };
    (x, y)
}

pub fn open_recorder_hud(app: &AppHandle) -> Result<(), String> {
    const HUD_W: f64 = 476.0;
    const HUD_H: f64 = 58.0;
    let win = if let Some(existing) = app.get_webview_window("recorder-hud") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "recorder-hud",
            surface_url(app, "surface=recorder-hud"),
        )
        .title("ScreenMind Recorder HUD")
        .inner_size(HUD_W, HUD_H)
        .background_color(TRANSPARENT_BG)
        .decorations(false)
        .transparent(true)
        .shadow(false)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    let rec_rect = app.try_state::<AppState>().and_then(|s| {
        lock_unpoisoned(&s.recording_config)
            .as_ref()
            .map(|c| (c.x, c.y, c.width as i32, c.height as i32))
    });
    let anchor = rec_rect
        .map(|(rx, ry, rw, rh)| (rx + rw / 2, ry + rh / 2))
        .unwrap_or((0, 0));
    let (area, mon_scale) = work_area_and_scale_at(anchor.0, anchor.1);
    let scale = win.scale_factor().unwrap_or(mon_scale).clamp(1.0, 4.0);
    let phys_w = (HUD_W * scale).round() as i32;
    let phys_h = (HUD_H * scale).round() as i32;
    let gap = (10.0 * scale).round() as i32;
    let margin = (14.0 * scale).round() as i32;
    let fallback_margin = (24.0 * scale).round() as i32;
    let (px, py) = if let Some((rx, ry, rw, rh)) = rec_rect {
        compute_centered_bar_origin(
            rx,
            ry,
            rw,
            rh,
            phys_w,
            phys_h,
            area,
            gap,
            margin,
            fallback_margin,
        )
    } else {
        (
            area.x + (area.width - phys_w) / 2,
            (area.y + area.height - phys_h - fallback_margin).max(area.y + margin),
        )
    };
    let _ = win.set_size(LogicalSize::new(HUD_W, HUD_H));
    let _ = win.set_position(PhysicalPosition::new(px, py));
    #[cfg(windows)]
    if let Ok(hwnd) = win.hwnd() {
        win32_window::make_frameless_transparent(hwnd.0 as isize);
        let _ = win32_window::set_exclude_from_capture(hwnd.0 as isize, true);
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

/// Opens an excluded-from-capture (`WDA_EXCLUDEFROMCAPTURE`) click-through theme-matched border frame
/// with the top-left `● REC / PAUSED 00:xx` pill positioned cleanly OUTSIDE above the recording region
/// (1:1 parity with macOS `RecordingBorderOverlayView`).
pub fn open_recorder_border(app: &AppHandle, x: i32, y: i32, width: u32, height: u32) -> Result<(), String> {
    let (area, mon_scale) = work_area_and_scale_at(x + width as i32 / 2, y + height as i32 / 2);
    let pad = (3.0 * mon_scale).round() as i32;
    let badge_h = (28.0 * mon_scale).round() as i32;
    let badge_outside = y - badge_h >= area.y;
    let top_extra = if badge_outside { badge_h } else { pad };
    let bx = x - pad;
    let by = y - top_extra;
    let bw = width.max(64) + (pad as u32) * 2;
    let bh = height.max(64) + (top_extra as u32) + (pad as u32);
    let win = if let Some(existing) = app.get_webview_window("recorder-border") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "recorder-border",
            surface_url(app, "surface=recorder-border"),
        )
        .title("ScreenMind Recorder Border")
        .inner_size(bw as f64, bh as f64)
        .background_color(TRANSPARENT_BG)
        .decorations(false)
        .transparent(true)
        .shadow(false)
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
    let _ = win.show();
    let _ = win.emit("screenmind://recorder-border-layout", badge_outside);
    let _ = win.set_ignore_cursor_events(true);
    #[cfg(windows)]
    if let Ok(hwnd) = win.hwnd() {
        let _ = win32_window::set_exclude_from_capture(hwnd.0 as isize, true);
        win32_window::set_click_through(hwnd.0 as isize, true);
    }
    Ok(())
}

pub fn close_recorder_border(app: &AppHandle) {
    if let Some(win) = app.get_webview_window("recorder-border") {
        let _ = win.hide();
    }
}

/// Opens the real multi-window click-through Scroll Capture overlay on the region's actual monitor:
/// 1. `scroll-border`: transparent `WS_EX_TRANSPARENT | WS_EX_TOPMOST` L-bracket frame around `(x, y, w, h)`
/// 2. `scroll-hud`: draggable 38px non-click-through HUD anchored below/above the region
/// 3. `scroll-preview`: 178px live stitched preview beside the region
pub fn open_scroll_overlay_windows(app: &AppHandle, x: i32, y: i32, width: u32, height: u32) -> Result<(), String> {
    let (area, scale) = work_area_and_scale_at(x + width as i32 / 2, y + height as i32 / 2);

    // 1. Click-through transparent L-bracket border frame around capture region
    let border = if let Some(existing) = app.get_webview_window("scroll-border") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "scroll-border",
            surface_url(app, "surface=scroll-border"),
        )
        .title("ScreenMind Scroll Border")
        .inner_size(width.max(64) as f64, height.max(64) as f64)
        .background_color(TRANSPARENT_BG)
        .decorations(false)
        .transparent(true)
        .shadow(false)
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
    let _ = border.show();
    let _ = border.set_ignore_cursor_events(true);
    #[cfg(windows)]
    if let Ok(hwnd) = border.hwnd() {
        let _ = win32_window::set_exclude_from_capture(hwnd.0 as isize, true);
        win32_window::set_click_through(hwnd.0 as isize, true);
    }

    // 2. Draggable 38px Scroll HUD (exact Image 6 `.sm-floating-bar` style, horizontally centered below selection)
    const HUD_W: f64 = 324.0;
    const HUD_H: f64 = 44.0;
    let hud = if let Some(existing) = app.get_webview_window("scroll-hud") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "scroll-hud",
            surface_url(app, "surface=scroll-hud"),
        )
        .title("ScreenMind Scroll HUD")
        .inner_size(HUD_W, HUD_H)
        .background_color(TRANSPARENT_BG)
        .decorations(false)
        .transparent(true)
        .shadow(false)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    normalize_webview_zoom(&hud);
    let _ = hud.set_size(LogicalSize::new(HUD_W, HUD_H));
    let hud_pw = (HUD_W * scale).round() as i32;
    let hud_ph = (HUD_H * scale).round() as i32;
    let gap = (8.0 * scale).round() as i32;
    let margin = (10.0 * scale).round() as i32;
    let (hud_x, hud_y) = compute_centered_bar_origin(
        x,
        y,
        width as i32,
        height as i32,
        hud_pw,
        hud_ph,
        area,
        gap,
        margin,
        margin,
    );
    let _ = hud.set_position(PhysicalPosition::new(hud_x, hud_y));
    #[cfg(windows)]
    if let Ok(hwnd) = hud.hwnd() {
        let _ = win32_window::set_exclude_from_capture(hwnd.0 as isize, true);
    }
    let _ = hud.show();

    // 3. 178px shadowless live stitched preview beside the capture region
    const PREV_W: f64 = 186.0;
    let prev_h_logical: f64 = ((height as f64) / scale).clamp(240.0, 440.0);
    let preview = if let Some(existing) = app.get_webview_window("scroll-preview") {
        existing
    } else {
        WebviewWindowBuilder::new(
            app,
            "scroll-preview",
            surface_url(app, "surface=scroll-preview"),
        )
        .title("ScreenMind Scroll Preview")
        .inner_size(PREV_W, prev_h_logical)
        .background_color(TRANSPARENT_BG)
        .decorations(false)
        .transparent(true)
        .shadow(false)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    normalize_webview_zoom(&preview);
    let _ = preview.set_size(LogicalSize::new(PREV_W, prev_h_logical));
    let prev_pw = (PREV_W * scale).round() as i32;
    let prev_ph = (prev_h_logical * scale).round() as i32;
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
            surface_url(app, "surface=recorder-live-overlay"),
        )
        .title("ScreenMind Live Annotation")
        .inner_size(width.max(64) as f64, height.max(64) as f64)
        .background_color(TRANSPARENT_BG)
        .decorations(false)
        .transparent(true)
        .shadow(false)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .visible(false)
        .build()
        .map_err(|e| e.to_string())?
    };
    let _ = win.set_position(PhysicalPosition::new(x, y));
    let _ = win.set_size(tauri::PhysicalSize::new(width.max(64), height.max(64)));
    let _ = win.show();
    let _ = win.set_ignore_cursor_events(!drawing_enabled);
    #[cfg(windows)]
    if let Ok(hwnd) = win.hwnd() {
        win32_window::set_click_through(hwnd.0 as isize, !drawing_enabled);
    }
    if drawing_enabled {
        let _ = win.set_focus();
    }
    let _ = app.emit("screenmind://recorder-live-brush", drawing_enabled);
    Ok(())
}

pub fn set_recorder_live_brush(app: &AppHandle, enabled: bool) -> Result<(), String> {
    let region = app
        .try_state::<AppState>()
        .and_then(|s| lock_unpoisoned(&s.recording).as_ref().map(|r| r.region()));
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

/// Canonical dynamic minimum logical inner dimensions `(min_w, min_h)` for all 6 resizable
/// ScreenMind windows across their layout modes (1:1 aligned with macOS `SplitPaneLayoutMath`).
pub fn window_min_size_for_state(label: &str, mode: Option<&str>) -> (f64, f64) {
    match label {
        "ocr-split" => match mode.unwrap_or("expanded") {
            "collapsed" => (480.0, 500.0),
            "settings" => (740.0, 520.0),
            _ => (920.0, 540.0),
        },
        "clipboard-panel" => match mode.unwrap_or("split") {
            "slim" | "compact" => (460.0, 460.0),
            _ => (820.0, 480.0),
        },
        "main" | "settings" => (720.0, 500.0),
        "long-image-studio" => (820.0, 540.0),
        "recorder-studio" => (960.0, 580.0),
        "active-window-ai" => (400.0, 340.0),
        _ => (400.0, 340.0),
    }
}

/// Synchronizes a window's OS-level `min_inner_size` in logical DIPs (DPI & TextScaleFactor safe).
/// If `ensure_at_least` is true AND the window is NOT currently maximized, smoothly expands its
/// current inner size up to at least `(min_w, min_h)` without ever breaking maximized state.
pub fn sync_window_min_size(
    win: &tauri::WebviewWindow,
    min_w: f64,
    min_h: f64,
    ensure_at_least: bool,
) -> Result<(), String> {
    let min_w = min_w.clamp(320.0, 2400.0);
    let min_h = min_h.clamp(280.0, 1600.0);
    win.set_min_size(Some(LogicalSize::new(min_w, min_h)))
        .map_err(|e| e.to_string())?;
    let is_max = win.is_maximized().unwrap_or(false) || is_work_area_maximized(win.label());
    if ensure_at_least && !is_max {
        let scale = win.scale_factor().unwrap_or(1.0).clamp(0.5, 4.0);
        if let Ok(phys) = win.inner_size() {
            let cur_w = phys.width as f64 / scale;
            let cur_h = phys.height as f64 / scale;
            if cur_w + 1.0 < min_w || cur_h + 1.0 < min_h {
                let target_w = cur_w.max(min_w).round();
                let target_h = cur_h.max(min_h).round();
                let _ = win.set_size(LogicalSize::new(target_w, target_h));
            }
        }
    }
    Ok(())
}

static WORK_AREA_RESTORE_RECTS: std::sync::OnceLock<
    Mutex<std::collections::HashMap<String, (i32, i32, u32, u32)>>,
> = std::sync::OnceLock::new();

fn restore_rect_map() -> &'static Mutex<std::collections::HashMap<String, (i32, i32, u32, u32)>> {
    WORK_AREA_RESTORE_RECTS.get_or_init(|| Mutex::new(std::collections::HashMap::new()))
}

pub fn is_work_area_maximized(label: &str) -> bool {
    lock_unpoisoned(restore_rect_map()).contains_key(label)
}

/// Work-area-exact maximize / restore for borderless transparent Win32 windows
/// (including `WS_EX_NOACTIVATE` SuperClipboard):
/// - Maximizes flush to the current monitor's `rcWork` (never covers taskbar, never drifts origin,
///   never clips top-right caption buttons);
/// - Restores back to the exact pre-maximized physical `(x, y, w, h)` rect.
pub fn toggle_window_maximize_work_area(win: &tauri::WebviewWindow) -> Result<bool, String> {
    let label = win.label().to_string();
    if let Some((rx, ry, rw, rh)) = lock_unpoisoned(restore_rect_map()).remove(&label) {
        if win.is_maximized().unwrap_or(false) {
            let _ = win.unmaximize();
        }
        let _ = win.set_size(PhysicalSize::new(rw, rh));
        let _ = win.set_position(PhysicalPosition::new(rx, ry));
        return Ok(false);
    }
    if win.is_maximized().unwrap_or(false) {
        let _ = win.unmaximize();
        return Ok(false);
    }
    let pos = win.outer_position().unwrap_or(PhysicalPosition::new(100, 100));
    let sz = win.outer_size().unwrap_or(PhysicalSize::new(960, 600));
    let cx = pos.x + (sz.width as i32) / 2;
    let cy = pos.y + (sz.height as i32) / 2;
    let (wa, _) = work_area_and_scale_at(cx, cy);
    lock_unpoisoned(restore_rect_map()).insert(label, (pos.x, pos.y, sz.width, sz.height));
    let _ = win.set_position(PhysicalPosition::new(wa.x, wa.y));
    let _ = win.set_size(PhysicalSize::new(wa.width.max(320) as u32, wa.height.max(240) as u32));
    Ok(true)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dynamic_min_sizes_match_all_six_resizable_windows() {
        assert_eq!(window_min_size_for_state("ocr-split", Some("expanded")), (920.0, 540.0));
        assert_eq!(window_min_size_for_state("ocr-split", Some("collapsed")), (480.0, 500.0));
        assert_eq!(window_min_size_for_state("ocr-split", Some("settings")), (740.0, 520.0));
        assert_eq!(window_min_size_for_state("clipboard-panel", Some("split")), (820.0, 480.0));
        assert_eq!(window_min_size_for_state("clipboard-panel", Some("slim")), (460.0, 460.0));
        assert_eq!(window_min_size_for_state("main", None), (720.0, 500.0));
        assert_eq!(window_min_size_for_state("long-image-studio", None), (820.0, 540.0));
        assert_eq!(window_min_size_for_state("recorder-studio", None), (960.0, 580.0));
        assert_eq!(window_min_size_for_state("active-window-ai", None), (400.0, 340.0));
    }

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

    #[test]
    fn clamp_tray_popover_pos_handles_compact_and_negative_monitors_without_panicking() {
        // Compact high-DPI screen where popover height exceeds work area height
        let tiny = ScreenRect {
            x: 0,
            y: 0,
            width: 300,
            height: 300,
        };
        let (cx, cy) = clamp_tray_popover_pos(100, 100, tiny, 540, 620, 14);
        assert_eq!((cx, cy), (14, 14));

        // Secondary monitor to the left (negative X coordinates)
        let left_mon = ScreenRect {
            x: -1920,
            y: 0,
            width: 1920,
            height: 1040,
        };
        let (lx, ly) = clamp_tray_popover_pos(-120, 900, left_mon, 312, 356, 8);
        assert!(lx >= -1912 && lx <= -1920 + 1920 - 312 - 8);
        assert!(ly >= 8 && ly <= 1040 - 356 - 8);
    }

    #[test]
    fn centered_bar_origin_centers_under_anchor_clamps_edges_and_flips_vertically() {
        let area = ScreenRect {
            x: 0,
            y: 0,
            width: 1920,
            height: 1040,
        };
        // Normal centered region: anchor [400..1000] (midX = 700), barW = 324 -> x = 700 - 162 = 538, below y = 600 + 8 = 608
        assert_eq!(
            compute_centered_bar_origin(400, 200, 600, 400, 324, 44, area, 8, 10, 10),
            (538, 608)
        );
        // Near left screen edge: clamps to area.x + margin = 10
        let (lx, _) = compute_centered_bar_origin(0, 200, 120, 300, 324, 44, area, 8, 10, 10);
        assert_eq!(lx, 10);
        // Near right screen edge: clamps to 1920 - 324 - 10 = 1586
        let (rx, _) = compute_centered_bar_origin(1800, 200, 120, 300, 324, 44, area, 8, 10, 10);
        assert_eq!(rx, 1586);
        // Near bottom screen edge: flips above anchor (ay - bar_h - gap = 700 - 44 - 8 = 648)
        let (_, flip_y) = compute_centered_bar_origin(400, 700, 600, 320, 324, 44, area, 8, 10, 10);
        assert_eq!(flip_y, 648);
        // Full-height anchor (neither below nor above fits): falls back inside bottom margin
        let (fx, fy) = compute_centered_bar_origin(0, 0, 1920, 1040, 476, 58, area, 10, 14, 24);
        assert_eq!(fx, (1920 - 476) / 2);
        assert_eq!(fy, 1040 - 58 - 24);
    }
}
