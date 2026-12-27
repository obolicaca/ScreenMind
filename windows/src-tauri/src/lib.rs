pub mod hotkeys_win32;
pub mod icon_renderer;
pub mod recorder_hooks;
pub mod web_search_worker;
pub mod win32_pin_zoom;
pub mod win32_shell;
pub mod win32_window;
pub mod windows_pool;

use base64::Engine as _;
use hotkeys_win32::HotkeyService;
use icon_renderer::{render_taskbar_icon_rgba, render_theme_icon_rgba};
use screenmind_capture::{
    capture_win32::{
        capture_frontmost_window_png, capture_region_rgba, capture_virtual_screen_png,
        decode_png_to_rgba, encode_rgba_to_png, enumerate_monitors, enumerate_visible_windows,
        sample_pixel_and_loupe, LoupeSample, MonitorInfo,
    },
    compute_equal_split_cuts,
    scroll_stitch::{
        build_multipage_pdf, compute_exact_split_cuts, compute_smart_seam_cuts,
        send_scroll_wheel_at, slice_image_tiles, ScrollDirection, ScrollStitcher, StitchEdge,
    },
    DetectedWindow,
};
use screenmind_clipboard::{
    build_ai_context_from_clipboard,
    win32_clipboard::{
        extract_exe_icon_png, list_running_process_names, paste_image_to_target,
        paste_text_to_target, read_clipboard_image_png, write_clipboard_files,
        write_clipboard_image_png, write_clipboard_text, AutoPasteOutcome, ClipboardService,
    },
};
use screenmind_core::{
    AppLanguage, AppLogoStyle, AppSettings, AppTheme, ExportCategory, HotkeyAction,
    HotkeyConflict, KeyCombo, OcrEngineKind, SecretKey, SecretStorage, ThemePalette,
    VoiceInputEngineKind, WindowsCredentialStore, APP_NAME, APP_VERSION,
};
use screenmind_ocr::{
    builtin_selection_search_engines, default_onnx_model_dir, delete_onnx_model,
    inspect_onnx_model,
    windows_ocr::{list_installed_ocr_languages, recognize_png_bytes},
    OcrResult, OnnxModelStatus, SelectionSearchEngine,
};
use screenmind_ai::{
    agent_loop::{evaluate_agent_turn, AgentStepOutcome, ToolMetadata},
    mcp::{
        bind_oauth_loopback_listener, discover_oauth_metadata, exchange_oauth_code_for_token,
        execute_mcp_tool_with_job, generate_oauth_pkce, load_mcp_servers, preview_mcp_json_import,
        probe_mcp_server_with_job, save_mcp_servers, McpServerPreview, McpServerRecord,
        OAuthPkcePair,
    },
    providers::{
        build_translation_prompt_with_source, fetch_models, format_friendly_ai_error,
        stream_chat_with_notify, test_provider_connectivity, ChatMessageInput, ChatRequestSpec,
        ConnectivityTestResult, ImageAttachment, StreamUsage,
    },
    voice_win32::{
        list_audio_input_devices, transcribe_whisper_wav, transcribe_windows_speech_wav,
        AudioInputDevice, VoiceRecorder,
    },
    web_search::{extract_script_for_engine, SearchResultItem},
};
use web_search_worker::WebSearchBroker;
use screenmind_recorder::{
    audio_wasapi::{mix_pcm16_stereo, WasapiLoopbackCapture, WasapiMicStereoCapture},
    capture_loop::RecordingSession,
    estimate_output_bytes,
    export::{
        export_gif_from_source_mp4, export_video_from_source_mp4, extract_frame_from_mp4_to_png,
        mux_mp4_video_with_pcm16_audio, GifExportOptions, GifExportStats, VideoExportFormat,
        VideoQualityPreset,
    },
    FrameBeautifyBackdrop, FrameBeautifyOptions, TimelineDocument, TimelineSegment,
};
use screenmind_storage::{
    AiConversationRecord, AiMessageRecord, AiPromptTemplate, ClipboardFilterKind, ClipboardRecord,
    SqliteStore,
};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use tauri::{
    image::Image,
    menu::{Menu, MenuItem},
    tray::{MouseButton, MouseButtonState, TrayIcon, TrayIconBuilder, TrayIconEvent},
    Emitter, Manager, State,
};
use uuid::Uuid;
use win32_window::WindowsCapabilities;
use windows_pool::{
    ActiveWindowReadyPayload, LongImageContextPayload, SelectionReadyPayload, SplitHandoffPayload,
};

fn lock_unpoisoned<T>(m: &Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

pub struct ActiveScrollSession {
    pub rect: (i32, i32, u32, u32),
    pub direction: Arc<Mutex<ScrollDirection>>,
    pub running: Arc<AtomicBool>,
    pub auto_scroll: Arc<AtomicBool>,
    pub paused: Arc<AtomicBool>,
    pub stitcher: Arc<Mutex<ScrollStitcher>>,
    pub latest_path: Arc<Mutex<PathBuf>>,
    pub join: Mutex<Option<std::thread::JoinHandle<()>>>,
}

#[derive(Debug, Clone)]
pub struct ActiveRecordingConfig {
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub include_system_audio: bool,
    pub include_mic_audio: bool,
    pub click_ripple: bool,
    pub keystroke_hud: bool,
}

#[derive(Debug)]
pub struct CompletedRecordingBuffer {
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub duration_secs: f64,
    pub raw_mp4_path: PathBuf,
    pub pcm16_stereo_48k: Vec<i16>,
    pub preview_path: PathBuf,
    pub poster_path: Option<PathBuf>,
    pub last_exported_path: Mutex<Option<PathBuf>>,
    pub click_ripple_captured: bool,
    pub keystroke_hud_captured: bool,
}

type AiCancelEntry = (u64, Arc<AtomicBool>, Arc<tokio::sync::Notify>);
type AiCancelMap = Arc<Mutex<HashMap<String, AiCancelEntry>>>;

struct AiCancelGuard {
    map: AiCancelMap,
    stream_id: String,
    gen_id: u64,
}

impl Drop for AiCancelGuard {
    fn drop(&mut self) {
        let mut guard = lock_unpoisoned(&self.map);
        if guard.get(&self.stream_id).is_some_and(|(g, _, _)| *g == self.gen_id) {
            guard.remove(&self.stream_id);
        }
    }
}

fn register_ai_cancel(
    map: &AiCancelMap,
    gen_counter: &AtomicU64,
    stream_id: &str,
) -> (Arc<AtomicBool>, Arc<tokio::sync::Notify>, AiCancelGuard) {
    let gen_id = gen_counter.fetch_add(1, Ordering::SeqCst) + 1;
    let flag = Arc::new(AtomicBool::new(false));
    let notify = Arc::new(tokio::sync::Notify::new());
    let mut guard = lock_unpoisoned(map);
    if let Some((_, old_flag, old_notify)) = guard.insert(
        stream_id.to_string(),
        (gen_id, Arc::clone(&flag), Arc::clone(&notify)),
    ) {
        old_flag.store(true, Ordering::SeqCst);
        old_notify.notify_waiters();
    }
    drop(guard);
    (
        flag,
        notify,
        AiCancelGuard {
            map: Arc::clone(map),
            stream_id: stream_id.to_string(),
            gen_id,
        },
    )
}

fn escape_html(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&#39;"),
            _ => out.push(ch),
        }
    }
    out
}

/// Removes temporary capture PNGs and preview MP4s older than 24 hours on startup
/// so `media/captures` and `media/recordings` never grow unbounded on disk.
fn sweep_stale_temp_media(app_data: PathBuf) {
    std::thread::Builder::new()
        .name("sm-temp-sweeper".into())
        .spawn(move || {
            let max_age = std::time::Duration::from_secs(24 * 3600);
            let now = std::time::SystemTime::now();
            let sweep_dir = |dir: PathBuf, only_preview_mp4: bool| {
                let Ok(rd) = std::fs::read_dir(&dir) else {
                    return;
                };
                for entry in rd.flatten() {
                    let p = entry.path();
                    if !p.is_file() {
                        continue;
                    }
                    if only_preview_mp4 {
                        let name = p.file_name().and_then(|s| s.to_str()).unwrap_or("");
                        let is_temp_preview = name.starts_with("preview-") && name.ends_with(".mp4");
                        let is_temp_raw = name.starts_with("raw-") && name.ends_with(".mp4");
                        let is_temp_poster = name.starts_with("poster-") && name.ends_with(".png");
                        if !(is_temp_preview || is_temp_raw || is_temp_poster) {
                            continue;
                        }
                    }
                    if let Ok(meta) = entry.metadata() {
                        if let Ok(modified) = meta.modified() {
                            if now.duration_since(modified).unwrap_or_default() > max_age {
                                let _ = std::fs::remove_file(&p);
                            }
                        }
                    }
                }
            };
            sweep_dir(app_data.join("media").join("captures"), false);
            sweep_dir(app_data.join("media").join("recordings"), true);
        })
        .ok();
}

/// Gracefully tears down all active background threads, hooks, audio/video captures,
/// AI streams, hotkeys, and clipboard listeners prior to process exit.
fn shutdown_app(app: &tauri::AppHandle) {
    let Some(state) = app.try_state::<AppState>() else {
        return;
    };
    if state.shutting_down.swap(true, Ordering::SeqCst) {
        return;
    }
    if let Some(sess) = lock_unpoisoned(&state.scroll_session).take() {
        sess.running.store(false, Ordering::SeqCst);
        if let Some(h) = lock_unpoisoned(&sess.join).take() {
            let _ = h.join();
        }
    }
    let _ = lock_unpoisoned(&state.recording_hooks).take();
    if let Some(rec) = lock_unpoisoned(&state.recording).take() {
        let _ = rec.stop();
    }
    if let Some(a) = lock_unpoisoned(&state.recording_audio).take() {
        let _ = a.stop();
    }
    if let Some(m) = lock_unpoisoned(&state.recording_mic).take() {
        let _ = m.stop();
    }
    if let Some(v) = lock_unpoisoned(&state.voice).take() {
        let _ = v.stop();
    }
    {
        let mut cancels = lock_unpoisoned(&state.ai_cancels);
        for (_, (_, flag, notify)) in cancels.drain() {
            flag.store(true, Ordering::SeqCst);
            notify.notify_waiters();
        }
    }
    {
        let mut approvals = lock_unpoisoned(&state.mcp_approvals);
        for (_, tx) in approvals.drain() {
            let _ = tx.send("cancelled".into());
        }
    }
    state.hotkeys.shutdown();
    state.clipboard.shutdown();
}

pub struct AppState {
    pub app_data: PathBuf,
    pub settings: Mutex<AppSettings>,
    pub settings_path: PathBuf,
    pub store: SqliteStore,
    pub secrets: Arc<dyn SecretStorage>,
    pub capabilities: WindowsCapabilities,
    pub hotkeys: HotkeyService,
    pub clipboard: ClipboardService,
    pub recording: Mutex<Option<RecordingSession>>,
    pub recording_started_at: Mutex<Option<std::time::Instant>>,
    pub recording_paused: AtomicBool,
    pub recording_audio: Mutex<Option<WasapiLoopbackCapture>>,
    pub recording_mic: Mutex<Option<WasapiMicStereoCapture>>,
    pub recording_hooks: Mutex<Option<recorder_hooks::RecorderInputHooks>>,
    pub recording_config: Mutex<Option<ActiveRecordingConfig>>,
    pub completed_recording: Mutex<Option<Arc<CompletedRecordingBuffer>>>,
    pub recording_gen: AtomicU64,
    pub recording_live_brush: AtomicBool,
    pub voice: Mutex<Option<VoiceRecorder>>,
    pub search_broker: WebSearchBroker,
    pub ai_cancels: AiCancelMap,
    pub ai_cancel_gen: AtomicU64,
    pub mcp_approvals: Mutex<HashMap<String, tokio::sync::oneshot::Sender<String>>>,
    pub session_allowed_mcp_tools: Mutex<HashSet<String>>,
    pub pins: Mutex<Vec<String>>,
    pub pin_groups: Mutex<HashMap<String, String>>,
    pub click_through_pins: Mutex<Vec<String>>,
    pub pins_visible: AtomicBool,
    pub last_capture_rect: Mutex<Option<(i32, i32, u32, u32)>>,
    pub last_selection_payload: Mutex<Option<SelectionReadyPayload>>,
    pub last_active_window_payload: Mutex<Option<ActiveWindowReadyPayload>>,
    pub last_split_payload: Mutex<Option<SplitHandoffPayload>>,
    pub last_long_image_context: Mutex<Option<LongImageContextPayload>>,
    pub scroll_session: Mutex<Option<ActiveScrollSession>>,
    pub last_recording_info: Mutex<Option<RecordingFinishedPayload>>,
    pub reopen_ocr_split_on_cancel: AtomicBool,
    pub tray_popover_last_show: Mutex<Option<std::time::Instant>>,
    pub tray_popover_last_blur: Mutex<Option<std::time::Instant>>,
    pub tray_popover_closing_on_click: AtomicBool,
    pub tray_popover_show_gen: AtomicU64,
    pub shutting_down: AtomicBool,
    pub tray: Mutex<Option<TrayIcon>>,
    #[cfg(windows)]
    pub _job: Option<win32_window::ChildProcessJob>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct BootstrapInfo {
    pub app_name: &'static str,
    pub version: &'static str,
    pub theme: AppTheme,
    pub logo_style: AppLogoStyle,
    pub language: AppLanguage,
    pub palette: ThemePalette,
    pub hotkey_count: usize,
    pub os_platform: &'static str,
    pub capabilities: WindowsCapabilities,
    pub hotkey_conflicts: Vec<HotkeyConflict>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RecordingFinishedPayload {
    pub recording_id: u64,
    pub path: String,
    pub poster_path: Option<String>,
    pub preview_ready: bool,
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub duration_secs: f64,
    pub has_audio: bool,
    pub click_ripple: bool,
    pub keystroke_hud: bool,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct CaptureResult {
    pub path: String,
    pub origin_x: i32,
    pub origin_y: i32,
    pub width: u32,
    pub height: u32,
    pub title: Option<String>,
}

pub(crate) fn resolve_app_media_path(app_data: &std::path::Path, raw: &str) -> PathBuf {
    let trimmed = raw.trim();
    let p = PathBuf::from(trimmed);
    if p.is_absolute() || p.exists() {
        p
    } else {
        app_data.join(p)
    }
}

pub(crate) fn save_capture_png(app_data: &std::path::Path, png_bytes: &[u8]) -> Result<PathBuf, String> {
    let dir = app_data.join("media").join("captures");
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let path = dir.join(format!("{}.png", Uuid::new_v4()));
    std::fs::write(&path, png_bytes).map_err(|e| e.to_string())?;
    Ok(path)
}

fn resolved_bindings(settings: &AppSettings) -> HashMap<HotkeyAction, KeyCombo> {
    let mut map = HashMap::new();
    for action in HotkeyAction::ALL {
        map.insert(action, settings.resolved_hotkey(action));
    }
    map
}

fn apply_dynamic_icons(app: &tauri::AppHandle, state: &AppState, settings: &AppSettings) {
    let icon_theme = if settings.sync_icon_with_theme {
        settings.theme
    } else {
        AppTheme::AppleMonochrome
    };
    let rgba_32 = render_theme_icon_rgba(icon_theme, settings.logo_style, 32);
    let tray_img = Image::new_owned(rgba_32, 32, 32);
    if let Some(tray) = state.tray.lock().unwrap().as_ref() {
        let _ = tray.set_icon(Some(tray_img));
    }
    let rgba_64 = render_taskbar_icon_rgba(icon_theme, settings.logo_style, 64);
    for label in [
        "tray-popover",
        "main",
        "ocr-split",
        "recorder-studio",
        "long-image-studio",
        "clipboard-panel",
        "active-window-ai",
    ] {
        if let Some(win) = app.get_webview_window(label) {
            let _ = win.set_icon(Image::new_owned(rgba_64.clone(), 64, 64));
        }
    }
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct TrayStatusSnapshot {
    pub pin_count: usize,
    pub pins_visible: bool,
    pub click_through_count: usize,
    pub is_recording: bool,
    pub is_recording_paused: bool,
    pub recording_elapsed_secs: u64,
    pub active_window_title: String,
}

#[tauri::command]
fn get_tray_status(state: State<'_, AppState>) -> TrayStatusSnapshot {
    let pin_count = state.pins.lock().unwrap().len();
    let pins_visible = state.pins_visible.load(std::sync::atomic::Ordering::Relaxed);
    let click_through_count = state.click_through_pins.lock().unwrap().len();
    let is_recording = state.recording.lock().unwrap().is_some();
    let is_recording_paused = state.recording_paused.load(std::sync::atomic::Ordering::Relaxed);
    let recording_elapsed_secs = state
        .recording_started_at
        .lock()
        .unwrap()
        .map(|t| t.elapsed().as_secs())
        .unwrap_or(0);
    let active_window_title = enumerate_visible_windows(std::process::id())
        .into_iter()
        .find(|w| !w.title.trim().is_empty() && !w.title.contains("ScreenMind"))
        .map(|w| w.title)
        .unwrap_or_else(|| "Desktop".into());
    TrayStatusSnapshot {
        pin_count,
        pins_visible,
        click_through_count,
        is_recording,
        is_recording_paused,
        recording_elapsed_secs,
        active_window_title,
    }
}

#[tauri::command]
fn exit_all_click_through_pins(app: tauri::AppHandle) -> usize {
    windows_pool::exit_all_click_through_pins(&app)
}

#[tauri::command]
async fn open_long_image_studio_window(
    app: tauri::AppHandle,
    context: Option<LongImageContextPayload>,
) -> Result<(), String> {
    windows_pool::open_long_image_studio_window(&app, context)
}

#[tauri::command]
fn get_long_image_context(state: State<'_, AppState>) -> Option<LongImageContextPayload> {
    state.last_long_image_context.lock().unwrap().clone()
}

#[tauri::command]
fn apply_long_image_writeback(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    image_path: String,
    source_kind: String,
    source_id: Option<String>,
) -> Result<(), String> {
    let resolved = resolve_app_media_path(&state.app_data, &image_path);
    if source_kind == "clipboard" {
        if let Some(id) = source_id {
            let png_bytes = std::fs::read(&resolved).map_err(|e| e.to_string())?;
            let hash = format!("edit-{}-{}", png_bytes.len(), Uuid::new_v4().simple());
            let dims = get_image_dimensions(resolved.to_string_lossy().to_string()).unwrap_or((0, 0));
            let meta = if dims.0 > 0 && dims.1 > 0 {
                format!("{} × {} PNG", dims.0, dims.1)
            } else {
                "Edited PNG".to_string()
            };
            let (saved_media, saved_thumb) = match state.store.save_clipboard_media(&png_bytes, &png_bytes) {
                Ok((m, t)) => (m, Some(t)),
                Err(_) => (resolved.to_string_lossy().to_string(), None),
            };
            state
                .store
                .update_clipboard_media(&id, &saved_media, saved_thumb.as_deref(), &hash, &meta)
                .map_err(|e| e.to_string())?;
            let ocr_text = recognize_png_bytes(&png_bytes, None)
                .map(|r| r.text)
                .unwrap_or_default();
            let _ = state.store.update_clipboard_ocr_text(&id, &ocr_text);
            let _ = state
                .store
                .sweep_orphaned_clipboard_media(std::time::Duration::from_secs(0));
            let _ = app.emit("clipboard-updated", id);
        }
    } else if source_kind == "ocr" {
        let _ = app.emit("screenmind://ocr-image-updated", resolved.to_string_lossy().to_string());
    }
    Ok(())
}

#[tauri::command]
fn get_last_selection_payload(state: State<'_, AppState>) -> Option<SelectionReadyPayload> {
    state.last_selection_payload.lock().unwrap().clone()
}

#[tauri::command]
fn get_last_active_window_payload(state: State<'_, AppState>) -> Option<ActiveWindowReadyPayload> {
    state.last_active_window_payload.lock().unwrap().clone()
}

#[tauri::command]
fn get_last_split_payload(state: State<'_, AppState>) -> Option<SplitHandoffPayload> {
    state.last_split_payload.lock().unwrap().clone()
}

#[tauri::command]
fn get_last_recording_info(state: State<'_, AppState>) -> Option<RecordingFinishedPayload> {
    state.last_recording_info.lock().unwrap().clone()
}

#[tauri::command]
fn get_bootstrap_info(state: State<'_, AppState>) -> BootstrapInfo {
    let settings = state.settings.lock().unwrap();
    BootstrapInfo {
        app_name: APP_NAME,
        version: APP_VERSION,
        theme: settings.theme,
        logo_style: settings.logo_style,
        language: settings.language,
        palette: settings.theme.palette(),
        hotkey_count: HotkeyAction::ALL.len(),
        os_platform: "windows",
        capabilities: state.capabilities.clone(),
        hotkey_conflicts: state.hotkeys.current_conflicts(),
    }
}

#[tauri::command]
fn get_settings(state: State<'_, AppState>) -> AppSettings {
    state.settings.lock().unwrap().clone()
}

#[tauri::command]
fn save_settings(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    next: AppSettings,
) -> Result<Vec<HotkeyConflict>, String> {
    next.save_to_file(&state.settings_path)
        .map_err(|e| e.to_string())?;
    apply_dynamic_icons(&app, &state, &next);
    state.clipboard.update_config(
        next.ignored_process_names.clone(),
        next.clipboard_background_image_ocr,
    );
    state
        .clipboard
        .update_retention(next.clipboard_retention_days, next.clipboard_max_items);
    #[cfg(windows)]
    {
        for label in [
            "main",
            "tray-popover",
            "ocr-split",
            "recorder-studio",
            "long-image-studio",
            "clipboard-panel",
            "active-window-ai",
        ] {
            if let Some(win) = app.get_webview_window(label) {
                let _ = win.set_shadow(false);
                if let Ok(hwnd) = win.hwnd() {
                    win32_window::apply_window_backdrop(
                        hwnd.0 as isize,
                        next.theme.is_glass(),
                        next.theme.is_dark_surface(),
                    );
                }
            }
        }
        let _ = win32_window::set_launch_at_login(next.launch_at_login);
    }
    let conflicts = state.hotkeys.reregister_all(resolved_bindings(&next));
    // Refresh native tray context menu labels when display language changes.
    if let Some(tray) = state.tray.lock().unwrap().as_ref() {
        let is_en = matches!(next.language, AppLanguage::En);
        if let (Ok(p), Ok(s), Ok(q)) = (
            MenuItem::with_id(&app, "popover", if is_en { "Control Center" } else { "控制中心" }, true, None::<&str>),
            MenuItem::with_id(&app, "settings", if is_en { "Preferences…" } else { "偏好设置…" }, true, None::<&str>),
            MenuItem::with_id(&app, "quit", if is_en { "Quit" } else { "退出" }, true, None::<&str>),
        ) {
            if let Ok(menu) = Menu::with_items(&app, &[&p, &s, &q]) {
                let _ = tray.set_menu(Some(menu));
            }
        }
    }
    *state.settings.lock().unwrap() = next.clone();
    let _ = app.emit("screenmind://settings-changed", &next);
    Ok(conflicts)
}

#[tauri::command]
fn get_hotkey_conflicts(state: State<'_, AppState>) -> Vec<HotkeyConflict> {
    state.hotkeys.current_conflicts()
}

#[tauri::command]
fn set_hotkeys_suspended(state: State<'_, AppState>, suspended: bool) {
    state.hotkeys.set_suspended(suspended);
}

#[tauri::command]
fn get_capabilities(state: State<'_, AppState>) -> WindowsCapabilities {
    state.capabilities.clone()
}

#[tauri::command]
fn resolve_export_directory(state: State<'_, AppState>, category: ExportCategory) -> String {
    let profile = std::env::var_os("USERPROFILE")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir);
    let settings = state.settings.lock().unwrap();
    settings
        .resolved_export_dir(category, &profile)
        .to_string_lossy()
        .to_string()
}

#[tauri::command]
fn save_secret(
    state: State<'_, AppState>,
    namespace: String,
    id: String,
    value: String,
) -> Result<(), String> {
    let key = parse_secret_key(&namespace, &id)?;
    state.secrets.save(&key, &value).map_err(|e| e.to_string())
}

#[tauri::command]
fn has_secret(state: State<'_, AppState>, namespace: String, id: String) -> Result<bool, String> {
    let key = parse_secret_key(&namespace, &id)?;
    Ok(state.secrets.has(&key))
}

#[tauri::command]
fn delete_secret(state: State<'_, AppState>, namespace: String, id: String) -> Result<(), String> {
    let key = parse_secret_key(&namespace, &id)?;
    state.secrets.delete(&key).map_err(|e| e.to_string())
}

fn parse_secret_key(namespace: &str, id: &str) -> Result<SecretKey, String> {
    match namespace {
        "ai" => Ok(SecretKey::AiProviderApiKey(id.to_string())),
        "search" => Ok(SecretKey::SearchApiKey(id.to_string())),
        "voice" => Ok(SecretKey::VoiceApiKey),
        "mcp" => Ok(SecretKey::McpToken(id.to_string())),
        "mcp_env" => {
            let (srv, key) = id.split_once("::").unwrap_or((id, "SECRET"));
            Ok(SecretKey::McpEnvSecret {
                server_name: srv.to_string(),
                key_name: key.to_string(),
            })
        }
        "mcp_header" => {
            let (srv, key) = id.split_once("::").unwrap_or((id, "Authorization"));
            Ok(SecretKey::McpHeaderSecret {
                server_name: srv.to_string(),
                header_name: key.to_string(),
            })
        }
        _ => Err(format!("unknown secret namespace: {namespace}")),
    }
}

// MARK: - Unified Dual-Mode Export, Native File/Folder Dialogs & Explorer Shell

#[tauri::command]
fn get_app_data_dir(state: State<'_, AppState>) -> String {
    state.app_data.to_string_lossy().to_string()
}

#[tauri::command]
fn reveal_in_explorer(path: String) -> Result<(), String> {
    win32_shell::reveal_in_explorer(std::path::Path::new(&path))
}

#[tauri::command]
fn open_external_url(url: String) -> Result<(), String> {
    win32_shell::open_external_uri(&url)
}

#[tauri::command]
fn move_to_recycle_bin(path: String) -> Result<(), String> {
    win32_shell::move_to_recycle_bin(std::path::Path::new(&path))
}

#[tauri::command]
async fn pick_local_file(
    default_dir: Option<String>,
    filter_label: Option<String>,
    filter_pattern: Option<String>,
) -> Option<String> {
    let dir = default_dir.map(PathBuf::from);
    let label = filter_label.unwrap_or_else(|| "Image Files (*.png;*.jpg;*.jpeg;*.bmp)".into());
    let pat = filter_pattern.unwrap_or_else(|| "*.png;*.jpg;*.jpeg;*.bmp".into());
    tokio::task::spawn_blocking(move || {
        win32_shell::show_open_file_dialog(dir.as_deref(), &label, &pat)
            .map(|p| p.to_string_lossy().to_string())
    })
    .await
    .ok()
    .flatten()
}

#[tauri::command]
async fn pick_export_directory(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    category: ExportCategory,
) -> Result<Option<String>, String> {
    let profile = std::env::var_os("USERPROFILE")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir);
    let current = state
        .settings
        .lock()
        .unwrap()
        .resolved_export_dir(category, &profile);
    let picked = tokio::task::spawn_blocking(move || {
        win32_shell::show_pick_folder_dialog(Some(&current), "选择 ScreenMind 导出保存目录")
    })
    .await
    .map_err(|e| e.to_string())?;
    let Some(dir) = picked else {
        return Ok(None);
    };
    let dir_str = dir.to_string_lossy().to_string();
    let next = {
        let mut s = state.settings.lock().unwrap();
        s.set_custom_export_dir(category, Some(dir_str.clone()));
        s.save_to_file(&state.settings_path)
            .map_err(|e| e.to_string())?;
        s.clone()
    };
    let _ = app.emit("screenmind://settings-changed", &next);
    Ok(Some(dir_str))
}

#[tauri::command]
fn reset_export_directory(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    category: ExportCategory,
) -> Result<String, String> {
    let profile = std::env::var_os("USERPROFILE")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir);
    let (next, resolved) = {
        let mut s = state.settings.lock().unwrap();
        s.set_custom_export_dir(category, None);
        s.save_to_file(&state.settings_path)
            .map_err(|e| e.to_string())?;
        let r = s
            .resolved_export_dir(category, &profile)
            .to_string_lossy()
            .to_string();
        (s.clone(), r)
    };
    let _ = app.emit("screenmind://settings-changed", &next);
    Ok(resolved)
}

#[tauri::command]
async fn export_payload(
    state: State<'_, AppState>,
    category: ExportCategory,
    format: String,
    mode: String,
    source_path: Option<String>,
    text_content: Option<String>,
    png_base64: Option<String>,
    suggested_name: Option<String>,
) -> Result<Option<String>, String> {
    let ext = format.trim().trim_start_matches('.').to_ascii_lowercase();
    let ext = if ext.is_empty() { "png".to_string() } else { ext };
    let profile = std::env::var_os("USERPROFILE")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir);
    let default_dir = lock_unpoisoned(&state.settings).resolved_export_dir(category, &profile);

    let prefix = suggested_name
        .as_deref()
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
        .unwrap_or("ScreenMind")
        .to_string();

    let target_path = if mode == "save_as" {
        let suggested = format!("{prefix}.{ext}");
        let (label, pat) = match ext.as_str() {
            "png" => ("PNG Image (*.png)", "*.png"),
            "jpg" | "jpeg" => ("JPEG Image (*.jpg)", "*.jpg;*.jpeg"),
            "md" => ("Markdown (*.md)", "*.md"),
            "txt" => ("Plain Text (*.txt)", "*.txt"),
            "pdf" => ("PDF Document (*.pdf)", "*.pdf"),
            "mp4" => ("MP4 Video (*.mp4)", "*.mp4"),
            "mov" => ("QuickTime Video (*.mov)", "*.mov"),
            "gif" => ("Animated GIF (*.gif)", "*.gif"),
            _ => ("File", "*.*"),
        };
        let d_clone = default_dir.clone();
        let ext_clone = ext.clone();
        let picked = tokio::task::spawn_blocking(move || {
            let init_dir = d_clone.exists().then_some(d_clone.as_path());
            win32_shell::show_save_file_dialog(init_dir, &suggested, label, pat, &ext_clone)
        })
        .await
        .map_err(|e| e.to_string())?;
        match picked {
            Some(p) => p,
            None => return Ok(None),
        }
    } else {
        std::fs::create_dir_all(&default_dir).map_err(|e| e.to_string())?;
        win32_shell::unique_export_path(&default_dir, &prefix, &ext)
    };

    if let Some(parent) = target_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }

    match ext.as_str() {
        "md" | "txt" | "json" => {
            let content = text_content.unwrap_or_default();
            std::fs::write(&target_path, content.as_bytes()).map_err(|e| e.to_string())?;
        }
        "png" => {
            if let Some(b64) = png_base64 {
                let raw = b64.split(',').next_back().unwrap_or(&b64);
                let bytes = base64::engine::general_purpose::STANDARD
                    .decode(raw.trim())
                    .map_err(|e| e.to_string())?;
                std::fs::write(&target_path, &bytes).map_err(|e| e.to_string())?;
            } else if let Some(src) = source_path.filter(|s| !s.trim().is_empty()) {
                let resolved_src = resolve_app_media_path(&state.app_data, &src);
                std::fs::copy(&resolved_src, &target_path).map_err(|e| e.to_string())?;
            } else {
                return Err("export_payload: missing pngBase64 or sourcePath".into());
            }
        }
        "jpg" | "jpeg" => {
            let png_bytes = if let Some(b64) = png_base64 {
                let raw = b64.split(',').next_back().unwrap_or(&b64);
                base64::engine::general_purpose::STANDARD
                    .decode(raw.trim())
                    .map_err(|e| e.to_string())?
            } else if let Some(src) = source_path.filter(|s| !s.trim().is_empty()) {
                let resolved_src = resolve_app_media_path(&state.app_data, &src);
                std::fs::read(&resolved_src).map_err(|e| e.to_string())?
            } else {
                return Err("export_payload: missing image source for JPEG export".into());
            };
            let dest_clone = target_path.clone();
            tokio::task::spawn_blocking(move || {
                win32_shell::encode_png_bytes_to_jpeg_file(&png_bytes, &dest_clone)
            })
            .await
            .map_err(|e| e.to_string())??;
        }
        _ => {
            if let Some(src) = source_path.filter(|s| !s.trim().is_empty()) {
                let resolved_src = resolve_app_media_path(&state.app_data, &src);
                std::fs::copy(&resolved_src, &target_path).map_err(|e| e.to_string())?;
            } else if let Some(txt) = text_content {
                std::fs::write(&target_path, txt.as_bytes()).map_err(|e| e.to_string())?;
            } else {
                return Err(format!("export_payload: missing source for .{ext}"));
            }
        }
    }

    Ok(Some(target_path.to_string_lossy().to_string()))
}

// MARK: - Capture, Window Snap, Loupe & Long Image Split

#[tauri::command]
fn list_monitors() -> Vec<MonitorInfo> {
    enumerate_monitors()
}

#[tauri::command]
fn list_visible_windows() -> Vec<DetectedWindow> {
    enumerate_visible_windows(std::process::id())
}

#[tauri::command]
fn capture_region_png(
    state: State<'_, AppState>,
    x: i32,
    y: i32,
    width: i32,
    height: i32,
) -> Result<CaptureResult, String> {
    let img = capture_region_rgba(x, y, width, height)?;
    let png = encode_rgba_to_png(&img.data, img.width, img.height)?;
    let path = save_capture_png(&state.app_data, &png)?;
    Ok(CaptureResult {
        path: path.to_string_lossy().to_string(),
        origin_x: x,
        origin_y: y,
        width: img.width,
        height: img.height,
        title: None,
    })
}

#[tauri::command]
fn capture_virtual_screen(state: State<'_, AppState>) -> Result<CaptureResult, String> {
    let (png, ox, oy, w, h) = capture_virtual_screen_png()?;
    let path = save_capture_png(&state.app_data, &png)?;
    Ok(CaptureResult {
        path: path.to_string_lossy().to_string(),
        origin_x: ox,
        origin_y: oy,
        width: w,
        height: h,
        title: None,
    })
}

#[tauri::command]
fn capture_frontmost_window(state: State<'_, AppState>) -> Result<CaptureResult, String> {
    let (png, title) = capture_frontmost_window_png()?;
    let path = save_capture_png(&state.app_data, &png)?;
    Ok(CaptureResult {
        path: path.to_string_lossy().to_string(),
        origin_x: 0,
        origin_y: 0,
        width: 0,
        height: 0,
        title: Some(title),
    })
}

#[tauri::command]
fn sample_eyedropper(x: Option<i32>, y: Option<i32>) -> Result<LoupeSample, String> {
    let coord = match (x, y) {
        (Some(cx), Some(cy)) => Some((cx, cy)),
        _ => None,
    };
    sample_pixel_and_loupe(coord)
}

#[tauri::command]
fn compute_long_image_cuts(total_px: u32, pieces: u32) -> Vec<u32> {
    compute_equal_split_cuts(total_px, pieces)
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SplitCutsResult {
    pub y_cuts: Vec<u32>,
    pub x_cuts: Vec<u32>,
    pub width: u32,
    pub height: u32,
}

#[tauri::command]
fn compute_smart_split_cuts(
    image_path: Option<String>,
    fallback_width: Option<u32>,
    fallback_height: Option<u32>,
    direction: String,
    mode: String,
    pieces: u32,
    exact_unit: String,
    exact_step: u32,
    grid_rows: u32,
    grid_cols: u32,
) -> Result<SplitCutsResult, String> {
    let loaded = image_path
        .as_deref()
        .filter(|s| !s.trim().is_empty())
        .and_then(|p| std::fs::read(p).ok())
        .and_then(|bytes| decode_png_to_rgba(&bytes).ok());

    let w = loaded
        .as_ref()
        .map(|i| i.width)
        .unwrap_or_else(|| fallback_width.unwrap_or(1080).max(16));
    let h = loaded
        .as_ref()
        .map(|i| i.height)
        .unwrap_or_else(|| fallback_height.unwrap_or(2400).max(16));

    if direction == "grid" {
        return Ok(SplitCutsResult {
            y_cuts: compute_equal_split_cuts(h, grid_rows.clamp(1, 16)),
            x_cuts: compute_equal_split_cuts(w, grid_cols.clamp(1, 16)),
            width: w,
            height: h,
        });
    }

    let is_horiz = direction == "horizontal";
    let total = if is_horiz { w } else { h };
    let cuts = match mode.as_str() {
        "exact" => compute_exact_split_cuts(total, &exact_unit, exact_step),
        "smart" => {
            if let Some(ref img) = loaded {
                compute_smart_seam_cuts(
                    img,
                    if is_horiz {
                        ScrollDirection::Horizontal
                    } else {
                        ScrollDirection::Vertical
                    },
                    pieces,
                )
            } else {
                compute_equal_split_cuts(total, pieces)
            }
        }
        _ => compute_equal_split_cuts(total, pieces),
    };

    Ok(SplitCutsResult {
        y_cuts: if is_horiz { Vec::new() } else { cuts.clone() },
        x_cuts: if is_horiz { cuts } else { Vec::new() },
        width: w,
        height: h,
    })
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ExportSlicesResult {
    pub dir: String,
    pub count: usize,
    pub files: Vec<String>,
}

#[tauri::command]
async fn export_long_image_pdf(
    state: State<'_, AppState>,
    image_path: String,
    y_cuts: Vec<u32>,
    x_cuts: Vec<u32>,
    overlap_px: u32,
    mode: Option<String>,
) -> Result<Option<String>, String> {
    let profile = std::env::var_os("USERPROFILE")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir);
    let out_dir = lock_unpoisoned(&state.settings).resolved_export_dir(ExportCategory::Screenshot, &profile);
    let resolved_img = resolve_app_media_path(&state.app_data, &image_path);

    tokio::task::spawn_blocking(move || -> Result<Option<String>, String> {
        let bytes = std::fs::read(&resolved_img).map_err(|e| format!("读取图像失败: {e}"))?;
        let img = decode_png_to_rgba(&bytes)?;
        let tiles = slice_image_tiles(&img, &y_cuts, &x_cuts, overlap_px);
        let pdf_bytes = build_multipage_pdf(&tiles)?;

        let stamp = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);
        let suggested = format!("ScreenMind-Split-{stamp}.pdf");
        let dest = if mode.as_deref() == Some("save_as") {
            let init_dir = out_dir.exists().then_some(out_dir.as_path());
            let Some(chosen) = win32_shell::show_save_file_dialog(
                init_dir,
                &suggested,
                "PDF Document (*.pdf)",
                "*.pdf",
                "pdf",
            ) else {
                return Ok(None);
            };
            chosen
        } else {
            std::fs::create_dir_all(&out_dir).map_err(|e| format!("创建导出目录失败: {e}"))?;
            win32_shell::unique_export_path(&out_dir, &format!("ScreenMind-Split-{stamp}"), "pdf")
        };
        if let Some(parent) = dest.parent() {
            std::fs::create_dir_all(parent).map_err(|e| format!("创建目标目录失败: {e}"))?;
        }
        std::fs::write(&dest, &pdf_bytes).map_err(|e| format!("写入 PDF 失败: {e}"))?;
        Ok(Some(dest.to_string_lossy().to_string()))
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
async fn export_long_image_slices(
    state: State<'_, AppState>,
    image_path: String,
    y_cuts: Vec<u32>,
    x_cuts: Vec<u32>,
    overlap_px: u32,
) -> Result<ExportSlicesResult, String> {
    let profile = std::env::var_os("USERPROFILE")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir);
    let base_dir = lock_unpoisoned(&state.settings).resolved_export_dir(ExportCategory::Screenshot, &profile);
    let resolved_img = resolve_app_media_path(&state.app_data, &image_path);

    tokio::task::spawn_blocking(move || -> Result<ExportSlicesResult, String> {
        let bytes = std::fs::read(&resolved_img).map_err(|e| format!("读取图像失败: {e}"))?;
        let img = decode_png_to_rgba(&bytes)?;
        let tiles = slice_image_tiles(&img, &y_cuts, &x_cuts, overlap_px);
        let stamp = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_secs())
            .unwrap_or(0);
        let batch_dir = base_dir.join(format!("ScreenMind-Slices-{stamp}"));
        std::fs::create_dir_all(&batch_dir).map_err(|e| format!("创建切片目录失败: {e}"))?;
        let mut files = Vec::with_capacity(tiles.len());
        for (idx, tile) in tiles.iter().enumerate() {
            let png = encode_rgba_to_png(&tile.data, tile.width, tile.height)?;
            let fpath = batch_dir.join(format!("slice_{:02}.png", idx + 1));
            std::fs::write(&fpath, &png).map_err(|e| format!("写入切片失败: {e}"))?;
            files.push(fpath.to_string_lossy().to_string());
        }
        Ok(ExportSlicesResult {
            dir: batch_dir.to_string_lossy().to_string(),
            count: files.len(),
            files,
        })
    })
    .await
    .map_err(|e| e.to_string())?
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ScrollProgressPayload {
    pub path: String,
    pub width: u32,
    pub height: u32,
    pub frame_count: u32,
    pub completed: bool,
    pub auto_paused: bool,
    pub edge: String,
}

#[tauri::command]
async fn start_scroll_capture(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    x: Option<i32>,
    y: Option<i32>,
    width: Option<u32>,
    height: Option<u32>,
    direction: Option<String>,
    auto_scroll: Option<bool>,
) -> Result<ScrollProgressPayload, String> {
    // Stop and join any previous scroll thread cleanly off the UI thread
    let prev_sess = lock_unpoisoned(&state.scroll_session).take();
    if let Some(prev) = prev_sess {
        prev.running.store(false, Ordering::SeqCst);
        let prev_join = lock_unpoisoned(&prev.join).take();
        if let Some(h) = prev_join {
            let _ = tokio::task::spawn_blocking(move || {
                let _ = h.join();
            })
            .await;
        }
    }
    let rect = match (x, y, width, height) {
        (Some(rx), Some(ry), Some(rw), Some(rh)) if rw >= 64 && rh >= 64 => (rx, ry, rw, rh),
        _ => lock_unpoisoned(&state.last_capture_rect).unwrap_or((160, 120, 900, 620)),
    };
    let dir = if direction.as_deref() == Some("horizontal") {
        ScrollDirection::Horizontal
    } else {
        ScrollDirection::Vertical
    };
    let first = capture_region_rgba(rect.0, rect.1, rect.2 as i32, rect.3 as i32)?;
    let stitcher = ScrollStitcher::new(dir, &first);
    let first_png = stitcher.to_png()?;
    let preview_path = save_capture_png(&state.app_data, &first_png)?;

    let running = Arc::new(AtomicBool::new(true));
    let auto_flag = Arc::new(AtomicBool::new(auto_scroll.unwrap_or(false)));
    let paused_flag = Arc::new(AtomicBool::new(false));
    let dir_arc = Arc::new(Mutex::new(dir));
    let stitch_arc = Arc::new(Mutex::new(stitcher));
    let path_arc = Arc::new(Mutex::new(preview_path.clone()));

    let app_data = state.app_data.clone();
    let app_clone = app.clone();
    let running_bg = Arc::clone(&running);
    let auto_bg = Arc::clone(&auto_flag);
    let paused_bg = Arc::clone(&paused_flag);
    let dir_bg = Arc::clone(&dir_arc);
    let stitch_bg = Arc::clone(&stitch_arc);
    let path_bg = Arc::clone(&path_arc);

    let join_handle = std::thread::Builder::new()
        .name("sm-scroll-capture".into())
        .spawn(move || {
            // Zero-latency 60 FPS producer + bounded 6-frame ring buffer + 28ms smooth auto-scroll
            let ring = Arc::new((
                Mutex::new(std::collections::VecDeque::<screenmind_capture::capture_win32::RgbaImage>::with_capacity(6)),
                std::sync::Condvar::new(),
            ));

            // Producer thread: continuous ~60 FPS capture into bounded 6-frame ring (drops oldest when full)
            let prod_running = Arc::clone(&running_bg);
            let prod_paused = Arc::clone(&paused_bg);
            let prod_ring = Arc::clone(&ring);
            let prod_join = std::thread::Builder::new()
                .name("sm-scroll-producer".into())
                .spawn(move || {
                    let frame_interval = std::time::Duration::from_millis(16);
                    while prod_running.load(Ordering::SeqCst) {
                        let t0 = std::time::Instant::now();
                        if !prod_paused.load(Ordering::SeqCst) {
                            if let Ok(frame) =
                                capture_region_rgba(rect.0, rect.1, rect.2 as i32, rect.3 as i32)
                            {
                                let (lock, cvar) = &*prod_ring;
                                let mut q = lock.lock().unwrap_or_else(|e| e.into_inner());
                                if q.len() >= 6 {
                                    q.pop_front();
                                }
                                q.push_back(frame);
                                cvar.notify_one();
                            }
                        }
                        if let Some(rem) = frame_interval.checked_sub(t0.elapsed()) {
                            std::thread::sleep(rem);
                        }
                    }
                    let (_, cvar) = &*prod_ring;
                    cvar.notify_all();
                })
                .ok();

            // Smooth high-frequency auto-scroll thread: 28ms cadence (~35 steps/s), 8% region step (24..58px V / 24..64px H)
            let auto_running = Arc::clone(&running_bg);
            let auto_enabled = Arc::clone(&auto_bg);
            let auto_paused = Arc::clone(&paused_bg);
            let auto_dir = Arc::clone(&dir_bg);
            let auto_join = std::thread::Builder::new()
                .name("sm-scroll-autoscroll".into())
                .spawn(move || {
                    let step_interval = std::time::Duration::from_millis(28);
                    while auto_running.load(Ordering::SeqCst) {
                        let t0 = std::time::Instant::now();
                        if auto_enabled.load(Ordering::SeqCst) && !auto_paused.load(Ordering::SeqCst) {
                            let cur_dir = *lock_unpoisoned(&auto_dir);
                            let step_px = match cur_dir {
                                ScrollDirection::Vertical => ((rect.3 as f64) * 0.08).round().clamp(24.0, 58.0),
                                ScrollDirection::Horizontal => ((rect.2 as f64) * 0.08).round().clamp(24.0, 64.0),
                            };
                            let notches = ((step_px / 36.0).round() as i32).max(1);
                            let cx = rect.0 + (rect.2 as i32) / 2;
                            let cy = rect.1 + (rect.3 as i32) / 2;
                            send_scroll_wheel_at(cx, cy, cur_dir, notches);
                        }
                        if let Some(rem) = step_interval.checked_sub(t0.elapsed()) {
                            std::thread::sleep(rem);
                        }
                    }
                })
                .ok();

            // Consumer / Bidirectional Stitcher loop: wakes immediately (<16ms), 45ms preview throttle, 1.1s bottom detect
            let mut frame_count = 1u32;
            let preview_file = app_data.join("media").join("captures").join("scroll_live_preview.png");
            let mut last_preview_write = std::time::Instant::now()
                .checked_sub(std::time::Duration::from_secs(1))
                .unwrap_or_else(std::time::Instant::now);
            let mut last_stitch_at = std::time::Instant::now();
            let mut was_auto = auto_bg.load(Ordering::SeqCst);

            while running_bg.load(Ordering::SeqCst) {
                let is_auto = auto_bg.load(Ordering::SeqCst);
                if is_auto && !was_auto {
                    last_stitch_at = std::time::Instant::now();
                }
                was_auto = is_auto;

                let next_frame_opt = {
                    let (lock, cvar) = &*ring;
                    let guard = lock.lock().unwrap_or_else(|e| e.into_inner());
                    let (mut guard, _) = cvar
                        .wait_timeout(guard, std::time::Duration::from_millis(40))
                        .unwrap_or_else(|e| e.into_inner());
                    guard.pop_front()
                };

                if !running_bg.load(Ordering::SeqCst) {
                    break;
                }
                if paused_bg.load(Ordering::SeqCst) {
                    continue;
                }

                if let Some(next_frame) = next_frame_opt {
                    let cur_dir = *lock_unpoisoned(&dir_bg);
                    let step_res = {
                        let mut st = lock_unpoisoned(&stitch_bg);
                        st.direction = cur_dir;
                        st.append_frame_bidirectional(&next_frame)
                    };
                    if let Ok(res) = step_res {
                        if res.added_px > 0 {
                            last_stitch_at = std::time::Instant::now();
                            frame_count += 1;
                            let (w, h) = lock_unpoisoned(&stitch_bg).dimensions();
                            let hit_cap = h >= 18_000 || w >= 18_000;
                            let edge_str = match res.edge {
                                StitchEdge::Forward => "forward",
                                StitchEdge::Reverse => "reverse",
                                StitchEdge::None => "none",
                            };
                            if hit_cap || last_preview_write.elapsed() >= std::time::Duration::from_millis(45) {
                                last_preview_write = std::time::Instant::now();
                                let png_opt = lock_unpoisoned(&stitch_bg).to_png().ok();
                                if let Some(png) = png_opt {
                                    if let Some(parent) = preview_file.parent() {
                                        let _ = std::fs::create_dir_all(parent);
                                    }
                                    if std::fs::write(&preview_file, &png).is_ok() {
                                        *lock_unpoisoned(&path_bg) = preview_file.clone();
                                        let _ = app_clone.emit(
                                            "screenmind://scroll-progress",
                                            ScrollProgressPayload {
                                                path: preview_file.to_string_lossy().to_string(),
                                                width: w,
                                                height: h,
                                                frame_count,
                                                completed: hit_cap,
                                                auto_paused: false,
                                                edge: edge_str.to_string(),
                                            },
                                        );
                                    }
                                }
                            }
                            if hit_cap {
                                running_bg.store(false, Ordering::SeqCst);
                                break;
                            }
                        }
                    }
                }

                // Time-window bottom detection: 1.1s without new stitched pixels during auto-scroll -> auto-stop
                if is_auto && last_stitch_at.elapsed() >= std::time::Duration::from_millis(1100) {
                    auto_bg.store(false, Ordering::SeqCst);
                    let p = lock_unpoisoned(&path_bg).to_string_lossy().to_string();
                    let (w, h) = lock_unpoisoned(&stitch_bg).dimensions();
                    let _ = app_clone.emit(
                        "screenmind://scroll-progress",
                        ScrollProgressPayload {
                            path: p,
                            width: w,
                            height: h,
                            frame_count,
                            completed: false,
                            auto_paused: true,
                            edge: "forward".to_string(),
                        },
                    );
                }
            }

            if let Some(h) = prod_join {
                let _ = h.join();
            }
            if let Some(h) = auto_join {
                let _ = h.join();
            }
        })
        .ok();

    let session = ActiveScrollSession {
        rect,
        direction: dir_arc,
        running,
        auto_scroll: auto_flag,
        paused: paused_flag,
        stitcher: stitch_arc,
        latest_path: path_arc,
        join: Mutex::new(join_handle),
    };
    *lock_unpoisoned(&state.scroll_session) = Some(session);

    Ok(ScrollProgressPayload {
        path: preview_path.to_string_lossy().to_string(),
        width: first.width,
        height: first.height,
        frame_count: 1,
        completed: false,
        auto_paused: false,
        edge: "forward".to_string(),
    })
}

#[tauri::command]
fn set_scroll_capture_options(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    auto_scroll: Option<bool>,
    paused: Option<bool>,
    direction: Option<String>,
) {
    if let Some(ref sess) = *lock_unpoisoned(&state.scroll_session) {
        if let Some(a) = auto_scroll {
            sess.auto_scroll.store(a, Ordering::SeqCst);
            let _ = app.emit("screenmind://scroll-auto-changed", a);
        }
        if let Some(p) = paused {
            sess.paused.store(p, Ordering::SeqCst);
        }
        if let Some(d) = direction {
            *lock_unpoisoned(&sess.direction) = if d == "horizontal" {
                ScrollDirection::Horizontal
            } else {
                ScrollDirection::Vertical
            };
        }
    }
}

#[tauri::command]
fn reset_scroll_capture(state: State<'_, AppState>) -> Result<Option<ScrollProgressPayload>, String> {
    let guard = lock_unpoisoned(&state.scroll_session);
    let Some(ref sess) = *guard else {
        return Ok(None);
    };
    let dir = *lock_unpoisoned(&sess.direction);
    let frame = capture_region_rgba(sess.rect.0, sess.rect.1, sess.rect.2 as i32, sess.rect.3 as i32)?;
    let fresh = ScrollStitcher::new(dir, &frame);
    let png = fresh.to_png()?;
    let path = save_capture_png(&state.app_data, &png)?;
    *lock_unpoisoned(&sess.stitcher) = fresh;
    *lock_unpoisoned(&sess.latest_path) = path.clone();
    Ok(Some(ScrollProgressPayload {
        path: path.to_string_lossy().to_string(),
        width: frame.width,
        height: frame.height,
        frame_count: 1,
        completed: false,
        auto_paused: false,
        edge: "forward".to_string(),
    }))
}

#[tauri::command]
async fn finish_scroll_capture(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
) -> Result<Option<CaptureResult>, String> {
    windows_pool::close_scroll_overlay_windows(&app);
    let Some(sess) = lock_unpoisoned(&state.scroll_session).take() else {
        return Ok(None);
    };
    sess.running.store(false, Ordering::SeqCst);
    let app_data = state.app_data.clone();
    tokio::task::spawn_blocking(move || -> Result<Option<CaptureResult>, String> {
        if let Some(h) = lock_unpoisoned(&sess.join).take() {
            let _ = h.join();
        }
        let img = lock_unpoisoned(&sess.stitcher).current_image();
        let png = encode_rgba_to_png(&img.data, img.width, img.height)?;
        let path = save_capture_png(&app_data, &png)?;
        // Clean up transient live preview file once final stitched PNG is saved.
        let _ = std::fs::remove_file(app_data.join("media").join("captures").join("scroll_live_preview.png"));
        Ok(Some(CaptureResult {
            path: path.to_string_lossy().to_string(),
            origin_x: sess.rect.0,
            origin_y: sess.rect.1,
            width: img.width,
            height: img.height,
            title: Some("Scroll Capture".into()),
        }))
    })
    .await
    .map_err(|e| e.to_string())?
}

// MARK: - OCR & Opt-in ONNX Model Lifecycle

#[tauri::command]
fn list_ocr_languages() -> Vec<String> {
    list_installed_ocr_languages()
}

#[tauri::command]
async fn run_ocr_on_file(
    state: State<'_, AppState>,
    path: String,
    lang_tag: Option<String>,
) -> Result<OcrResult, String> {
    let resolved = resolve_app_media_path(&state.app_data, &path);
    let bytes = std::fs::read(&resolved).map_err(|e| e.to_string())?;
    let (prefer_onnx, onnx_ready) = {
        let eng = state.settings.lock().unwrap().ocr_engine;
        let dir = default_onnx_model_dir(&state.app_data);
        let st = inspect_onnx_model(&dir, "rapidocr-v4");
        (eng == OcrEngineKind::OnnxOffline, st.installed)
    };
    let mut res = tokio::task::spawn_blocking(move || {
        recognize_png_bytes(&bytes, lang_tag.as_deref()).map_err(|e| e.to_string())
    })
    .await
    .map_err(|e| e.to_string())??;
    if prefer_onnx {
        res.engine_used = if onnx_ready {
            "RapidOCR ONNX (Windows.Media.Ocr 协同)".into()
        } else {
            "Windows.Media.Ocr (未安装 ONNX 模型包)".into()
        };
    }
    Ok(res)
}

#[tauri::command]
fn get_onnx_model_status(state: State<'_, AppState>) -> OnnxModelStatus {
    let dir = default_onnx_model_dir(&state.app_data);
    inspect_onnx_model(&dir, "rapidocr-v4")
}

#[tauri::command]
fn delete_onnx_model_cmd(state: State<'_, AppState>) -> Result<OnnxModelStatus, String> {
    let dir = default_onnx_model_dir(&state.app_data);
    delete_onnx_model(&dir).map_err(|e| e.to_string())?;
    Ok(inspect_onnx_model(&dir, "rapidocr-v4"))
}

#[tauri::command]
async fn download_onnx_model(
    state: State<'_, AppState>,
    url: String,
    file_name: String,
    expected_sha256: String,
) -> Result<u64, String> {
    let dir = default_onnx_model_dir(&state.app_data);
    let safe_name = std::path::Path::new(&file_name)
        .file_name()
        .ok_or_else(|| "invalid model filename".to_string())?;
    let dest = dir.join(safe_name);
    let cancel = std::sync::atomic::AtomicBool::new(false);
    screenmind_ocr::onnx_download::download_and_verify_onnx_file(
        &url,
        &dest,
        &expected_sha256,
        &cancel,
        |_, _| {},
    )
    .await
    .map_err(|e| e.to_string())
}

// MARK: - Super Clipboard & Prompts

#[tauri::command]
fn merge_ocr_line_breaks(text: String) -> String {
    screenmind_ocr::merge_paragraph_line_breaks(&text)
}

#[tauri::command]
fn clean_ocr_whitespace(text: String) -> String {
    screenmind_ocr::clean_extra_whitespace(&text)
}

#[tauri::command]
fn search_clipboard_items(
    state: State<'_, AppState>,
    query: String,
    filter: ClipboardFilterKind,
    sort_by_added: bool,
    limit: usize,
) -> Result<Vec<ClipboardRecord>, String> {
    let mut rows = state
        .store
        .search_clipboard(&query, filter, sort_by_added, limit)
        .map_err(|e| e.to_string())?;
    for r in &mut rows {
        if let Some(ref mp) = r.media_path {
            if !mp.trim().is_empty() {
                r.media_path = Some(
                    resolve_app_media_path(&state.app_data, mp)
                        .to_string_lossy()
                        .to_string(),
                );
            }
        }
        if let Some(ref tp) = r.thumb_path {
            if !tp.trim().is_empty() {
                r.thumb_path = Some(
                    resolve_app_media_path(&state.app_data, tp)
                        .to_string_lossy()
                        .to_string(),
                );
            }
        }
    }
    Ok(rows)
}

#[tauri::command]
fn set_clipboard_item_pinned(
    state: State<'_, AppState>,
    id: String,
    is_pinned: bool,
) -> Result<(), String> {
    state
        .store
        .set_clipboard_pinned(&id, is_pinned)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn delete_clipboard_item(state: State<'_, AppState>, id: String) -> Result<(), String> {
    state
        .store
        .delete_clipboard_item(&id)
        .map_err(|e| e.to_string())?;
    let _ = state
        .store
        .sweep_orphaned_clipboard_media(std::time::Duration::from_secs(0));
    Ok(())
}

#[tauri::command]
fn clear_unpinned_clipboard(state: State<'_, AppState>) -> Result<usize, String> {
    let removed = state
        .store
        .clear_unpinned_clipboard()
        .map_err(|e| e.to_string())?;
    let _ = state
        .store
        .sweep_orphaned_clipboard_media(std::time::Duration::from_secs(0));
    Ok(removed)
}

#[tauri::command]
fn clear_all_clipboard(state: State<'_, AppState>) -> Result<usize, String> {
    state
        .store
        .clear_all_clipboard()
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn prune_clipboard_now(state: State<'_, AppState>) -> Result<usize, String> {
    let (days, max_items) = {
        let s = state.settings.lock().unwrap();
        (s.clipboard_retention_days, s.clipboard_max_items)
    };
    let removed = state
        .store
        .prune_clipboard(days, max_items)
        .map_err(|e| e.to_string())?;
    let _ = state
        .store
        .sweep_orphaned_clipboard_media(std::time::Duration::from_secs(0));
    Ok(removed)
}

#[tauri::command]
fn write_text_to_clipboard(text: String) -> Result<(), String> {
    write_clipboard_text(&text)
}

#[tauri::command]
fn write_image_to_clipboard(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    path: Option<String>,
    png_base64: Option<String>,
    also_ingest_history: Option<bool>,
    source_name: Option<String>,
) -> Result<(), String> {
    let png_bytes = if let Some(b64) = png_base64 {
        let raw = b64.split(',').next_back().unwrap_or(&b64);
        base64::engine::general_purpose::STANDARD
            .decode(raw.trim())
            .map_err(|e| e.to_string())?
    } else if let Some(p) = path.filter(|s| !s.trim().is_empty()) {
        let resolved = resolve_app_media_path(&state.app_data, &p);
        std::fs::read(&resolved).map_err(|e| e.to_string())?
    } else {
        return Err("missing image path or pngBase64".into());
    };
    write_clipboard_image_png(&png_bytes)?;
    if also_ingest_history.unwrap_or(true) {
        if let Ok(id) = state.clipboard.ingest_image_bytes(
            &state.store,
            &png_bytes,
            source_name.as_deref().unwrap_or("ScreenMind"),
            None,
        ) {
            let _ = app.emit("clipboard-updated", id);
        }
    }
    Ok(())
}

#[tauri::command]
fn write_files_to_clipboard(paths: Vec<String>) -> Result<(), String> {
    write_clipboard_files(&paths)
}

#[tauri::command]
fn read_clipboard_image_temp(state: State<'_, AppState>) -> Result<Option<String>, String> {
    let Some((png_bytes, _w, _h)) = read_clipboard_image_png()? else {
        return Ok(None);
    };
    let path = save_capture_png(&state.app_data, &png_bytes)?;
    Ok(Some(path.to_string_lossy().to_string()))
}

#[tauri::command]
fn extract_app_icon(state: State<'_, AppState>, exe_name: String) -> Option<String> {
    extract_exe_icon_png(&exe_name, &state.app_data)
}

#[tauri::command]
fn list_running_processes() -> Vec<String> {
    list_running_process_names()
}

#[tauri::command]
fn paste_clipboard_item(
    state: State<'_, AppState>,
    text: String,
    id: Option<String>,
    media_path: Option<String>,
    plain_text_only: Option<bool>,
) -> Result<AutoPasteOutcome, String> {
    if let Some(ref item_id) = id {
        let _ = state.store.record_clipboard_usage(item_id);
    }
    if !plain_text_only.unwrap_or(false) {
        if let Some(mp) = media_path.filter(|s| !s.trim().is_empty()) {
            let resolved = resolve_app_media_path(&state.app_data, &mp);
            if let Ok(png_bytes) = std::fs::read(&resolved) {
                return paste_image_to_target(&png_bytes, state.clipboard.last_target_hwnd());
            }
        }
    }
    paste_text_to_target(&text, state.clipboard.last_target_hwnd())
}

#[tauri::command]
fn build_clipboard_ai_context(items: Vec<(String, String, Option<String>)>) -> String {
    build_ai_context_from_clipboard(&items)
}

#[tauri::command]
fn list_ai_prompts(state: State<'_, AppState>) -> Result<Vec<AiPromptTemplate>, String> {
    state.store.list_prompts().map_err(|e| e.to_string())
}

#[tauri::command]
fn upsert_ai_prompt(state: State<'_, AppState>, prompt: AiPromptTemplate) -> Result<Vec<AiPromptTemplate>, String> {
    state.store.upsert_prompt(&prompt).map_err(|e| e.to_string())?;
    state.store.list_prompts().map_err(|e| e.to_string())
}

#[tauri::command]
fn delete_ai_prompt(state: State<'_, AppState>, id: String) -> Result<Vec<AiPromptTemplate>, String> {
    state.store.delete_prompt(&id).map_err(|e| e.to_string())?;
    state.store.list_prompts().map_err(|e| e.to_string())
}

#[tauri::command]
fn list_ai_conversations(
    state: State<'_, AppState>,
    query: Option<String>,
) -> Result<Vec<AiConversationRecord>, String> {
    state
        .store
        .list_conversations(query.as_deref().unwrap_or(""))
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn load_ai_conversation(
    state: State<'_, AppState>,
    id: String,
) -> Result<Vec<AiMessageRecord>, String> {
    state.store.fetch_messages(&id).map_err(|e| e.to_string())
}

#[tauri::command]
fn save_ai_conversation(
    state: State<'_, AppState>,
    conversation: AiConversationRecord,
    messages: Vec<AiMessageRecord>,
) -> Result<(), String> {
    state
        .store
        .upsert_conversation(&conversation)
        .map_err(|e| e.to_string())?;
    state
        .store
        .replace_conversation_messages(&conversation.id, &messages)
        .map_err(|e| e.to_string())?;
    Ok(())
}

#[tauri::command]
fn set_ai_conversation_pinned(
    state: State<'_, AppState>,
    id: String,
    is_pinned: bool,
) -> Result<(), String> {
    state
        .store
        .set_conversation_pinned(&id, is_pinned)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn delete_ai_conversation(state: State<'_, AppState>, id: String) -> Result<(), String> {
    state
        .store
        .delete_conversation(&id)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn list_selection_search_engines(state: State<'_, AppState>) -> Vec<SelectionSearchEngine> {
    let mut engines = builtin_selection_search_engines();
    let s = state.settings.lock().unwrap();
    for custom in s.unified_search_engines.iter().filter(|e| e.enabled) {
        if !custom.url_template.trim().is_empty() && !engines.iter().any(|b| b.id == custom.id) {
            engines.push(SelectionSearchEngine {
                id: custom.id.clone(),
                name: custom.name_zh.clone(),
                url_template: custom.url_template.clone(),
            });
        }
    }
    engines
}

// MARK: - AI Streaming, Multimodal AgentLoop, VLM OCR, Translation, MCP & Web Search

fn load_image_attachment(path: &str) -> Option<ImageAttachment> {
    let bytes = std::fs::read(path).ok()?;
    let lower = path.to_lowercase();
    let mime = if lower.ends_with(".jpg") || lower.ends_with(".jpeg") {
        "image/jpeg"
    } else if lower.ends_with(".webp") {
        "image/webp"
    } else {
        "image/png"
    };
    Some(ImageAttachment {
        mime_type: mime.to_string(),
        base64: base64::engine::general_purpose::STANDARD.encode(&bytes),
    })
}

#[tauri::command]
fn cancel_ai_stream(state: State<'_, AppState>, stream_id: String) {
    if let Some((_, flag, notify)) = lock_unpoisoned(&state.ai_cancels).get(&stream_id) {
        flag.store(true, Ordering::SeqCst);
        notify.notify_waiters();
    }
}

#[tauri::command]
fn respond_mcp_approval(
    state: State<'_, AppState>,
    approval_id: String,
    decision: String,
) -> bool {
    if let Some(tx) = lock_unpoisoned(&state.mcp_approvals).remove(&approval_id) {
        let _ = tx.send(decision);
        true
    } else {
        false
    }
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentChatRequest {
    pub stream_id: String,
    pub provider_id: Option<String>,
    pub base_url: Option<String>,
    pub model: Option<String>,
    pub messages: Vec<ChatMessageInput>,
    pub image_paths: Option<Vec<String>>,
    pub ocr_context: Option<String>,
    pub system_prompt: Option<String>,
    pub web_search_enabled: Option<bool>,
    pub enabled_mcp_ids: Option<Vec<String>>,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentToolTrace {
    pub name: String,
    pub status: String,
    pub latency_ms: u64,
    pub args_json: String,
    pub output: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentCitation {
    pub idx: usize,
    pub title: String,
    pub url: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct AgentChatResponse {
    pub text: String,
    pub reasoning: String,
    pub reasoning_secs: f64,
    pub model_id: String,
    pub tool_traces: Vec<AgentToolTrace>,
    pub citations: Vec<AgentCitation>,
    pub usage: StreamUsage,
    pub elapsed_secs: f64,
    pub tps: f64,
    pub cancelled: bool,
}

fn resolve_provider_url_and_model(s: &AppSettings, provider_id: &str) -> (String, String) {
    let url = s
        .provider_base_urls
        .get(provider_id)
        .filter(|v| !v.trim().is_empty())
        .cloned()
        .or_else(|| {
            if s.default_ai_provider_id == provider_id && !s.custom_ai_base_url.trim().is_empty() {
                Some(s.custom_ai_base_url.clone())
            } else {
                None
            }
        })
        .unwrap_or_else(|| AppSettings::default_base_url(provider_id).to_string());
    let model = s
        .provider_default_models
        .get(provider_id)
        .filter(|v| !v.trim().is_empty())
        .cloned()
        .or_else(|| {
            if !s.default_ai_model_name.trim().is_empty() {
                Some(s.default_ai_model_name.clone())
            } else {
                None
            }
        })
        .unwrap_or_default();
    (url, model)
}

#[tauri::command]
async fn ai_agent_chat(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    req: AgentChatRequest,
) -> Result<AgentChatResponse, String> {
    let started = std::time::Instant::now();
    let (cancel, cancel_notify, _cancel_guard) =
        register_ai_cancel(&state.ai_cancels, &state.ai_cancel_gen, &req.stream_id);

    let (provider_id, base_url, model, confirm_writes, enable_stream, include_citations, settings_snapshot) = {
        let s = lock_unpoisoned(&state.settings);
        let pid = req
            .provider_id
            .clone()
            .filter(|v| !v.trim().is_empty())
            .unwrap_or_else(|| s.default_ai_provider_id.clone());
        let (def_url, def_mdl) = resolve_provider_url_and_model(&s, &pid);
        let url = req
            .base_url
            .clone()
            .filter(|v| !v.trim().is_empty())
            .unwrap_or(def_url);
        let mdl = req
            .model
            .clone()
            .filter(|v| !v.trim().is_empty())
            .unwrap_or(def_mdl);
        (
            pid,
            url,
            mdl,
            s.confirm_before_write_mcp_tool,
            s.enable_ai_streaming,
            s.include_search_citations,
            s.clone(),
        )
    };
    if model.trim().is_empty() {
        return Err("尚未配置默认模型，请在「偏好设置 → 大模型」选择或输入模型名称".into());
    }
    let api_key = state
        .secrets
        .read(&SecretKey::AiProviderApiKey(provider_id.clone()))
        .ok()
        .flatten();

    // Load active MCP servers & tool catalog
    let all_mcp = load_mcp_servers(&state.app_data.join("mcp_servers.json"));
    let active_mcp: Vec<McpServerRecord> = all_mcp
        .into_iter()
        .filter(|srv| {
            srv.enabled
                && req
                    .enabled_mcp_ids
                    .as_ref()
                    .map(|ids| ids.contains(&srv.id))
                    .unwrap_or(true)
        })
        .collect();

    let mut tool_catalog = Vec::<ToolMetadata>::new();
    let mut tool_docs = Vec::<String>::new();
    let web_on = req.web_search_enabled.unwrap_or(false);
    if web_on {
        tool_catalog.push(ToolMetadata {
            name: "web_search".into(),
            read_only_hint: Some(true),
            destructive_hint: Some(false),
        });
        tool_docs.push("- web_search(query: string): 实时联网检索最新资料并返回来源链接。".into());
    }
    for srv in &active_mcp {
        for tl in &srv.tools {
            if srv.disabled_tools.contains(&tl.name) {
                continue;
            }
            tool_catalog.push(ToolMetadata {
                name: tl.name.clone(),
                read_only_hint: Some(!tl.is_mutating),
                destructive_hint: Some(tl.is_mutating),
            });
            tool_catalog.push(ToolMetadata {
                name: format!("mcp__{}__{}", srv.name, tl.name),
                read_only_hint: Some(!tl.is_mutating),
                destructive_hint: Some(tl.is_mutating),
            });
            tool_docs.push(format!(
                "- {} [{}]: {}",
                tl.name,
                srv.name,
                if tl.description.is_empty() {
                    "MCP 工具"
                } else {
                    tl.description.as_str()
                }
            ));
        }
    }

    let mut sys_parts = Vec::new();
    if let Some(sp) = req.system_prompt.as_ref().filter(|v| !v.trim().is_empty()) {
        sys_parts.push(sp.trim().to_string());
    }
    if let Some(ocr) = req.ocr_context.as_ref().filter(|v| !v.trim().is_empty()) {
        sys_parts.push(format!("以下是当前捕获屏幕的 OCR 上下文：\n{ocr}"));
    }
    if !tool_docs.is_empty() {
        let cite_note = if web_on && include_citations {
            "回答中引用检索结果时请使用 [1][2] 角标注明来源。"
        } else {
            ""
        };
        sys_parts.push(format!(
            "当你需要实时信息或外部操作时，可按需输出工具调用标签：<tool_call>{{\"name\":\"工具名\",\"arguments\":{{...}}}}</tool_call>\n{cite_note}\n可用工具：\n{}",
            tool_docs.join("\n")
        ));
    }
    let system_prompt = if sys_parts.is_empty() {
        None
    } else {
        Some(sys_parts.join("\n\n"))
    };

    // Attach multimodal images onto the latest user message
    let mut conv_msgs = req.messages.clone();
    if let Some(paths) = &req.image_paths {
        let mut attachments = Vec::new();
        for p in paths {
            let resolved = resolve_app_media_path(&state.app_data, p);
            if let Some(att) = load_image_attachment(&resolved.to_string_lossy()) {
                attachments.push(att);
            }
        }
        if !attachments.is_empty() {
            if let Some(last_user) = conv_msgs.iter_mut().rev().find(|m| m.role == "user") {
                last_user.images.extend(attachments);
            }
        }
    }

    let mut final_text = String::new();
    let mut final_reasoning = String::new();
    let mut total_reasoning_secs = 0.0f64;
    let mut total_usage = StreamUsage::default();
    let mut traces = Vec::<AgentToolTrace>::new();
    let mut citations = Vec::<AgentCitation>::new();
    let mut was_cancelled = false;

    let assign_job = |handle: isize| {
        #[cfg(windows)]
        if let Some(ref job) = state._job {
            let _ = job.assign_process_raw_handle(handle);
        }
        #[cfg(not(windows))]
        let _ = handle;
    };

    for _turn in 0..5 {
        if cancel.load(std::sync::atomic::Ordering::Relaxed) {
            was_cancelled = true;
            break;
        }
        let spec = ChatRequestSpec {
            provider_id: provider_id.clone(),
            base_url: base_url.clone(),
            api_key: api_key.clone(),
            model: model.clone(),
            messages: conv_msgs.clone(),
            system_prompt: system_prompt.clone(),
            stream: enable_stream,
            temperature: None,
        };
        let sid = req.stream_id.clone();
        let app_ref = app.clone();
        let res = stream_chat_with_notify(
            &spec,
            Arc::clone(&cancel),
            Some(Arc::clone(&cancel_notify)),
            |delta| {
                let _ = app_ref.emit(
                    "ai-agent-event",
                    serde_json::json!({
                        "streamId": sid,
                        "kind": "delta",
                        "textDelta": delta.text_delta,
                        "reasoningDelta": delta.reasoning_delta,
                        "usage": delta.usage,
                    }),
                );
            },
        )
        .await
        .map_err(|e| format_friendly_ai_error(&provider_id, &base_url, &e))?;

        total_usage.prompt_tokens += res.usage.prompt_tokens;
        total_usage.completion_tokens += res.usage.completion_tokens;
        total_usage.cached_tokens += res.usage.cached_tokens;
        total_reasoning_secs += res.reasoning_secs;
        if !res.reasoning.is_empty() {
            if !final_reasoning.is_empty() {
                final_reasoning.push('\n');
            }
            final_reasoning.push_str(&res.reasoning);
        }
        if res.cancelled {
            final_text = res.text;
            was_cancelled = true;
            break;
        }

        match evaluate_agent_turn(&res.text, confirm_writes, &tool_catalog) {
            AgentStepOutcome::FinalAnswer { text } => {
                final_text = text;
                break;
            }
            AgentStepOutcome::PendingApproval {
                assistant_text,
                tool_name,
                arguments_json,
            } => {
                // Strip raw `<tool_call>` markup from streamed UI bubble immediately
                let _ = app.emit(
                    "ai-agent-event",
                    serde_json::json!({
                        "streamId": req.stream_id,
                        "kind": "replace_text",
                        "text": assistant_text,
                    }),
                );
                let resolved_mcp = resolve_mcp_tool(&active_mcp, &tool_name);
                let server_name = resolved_mcp
                    .map(|(s, _)| s.name.clone())
                    .unwrap_or_else(|| "mcp".into());
                let canonical_tool_name = resolved_mcp
                    .map(|(_, t)| t.to_string())
                    .unwrap_or_else(|| tool_name.clone());
                let key = format!("{server_name}/{canonical_tool_name}");
                let already_allowed = lock_unpoisoned(&state.session_allowed_mcp_tools)
                    .contains(&key);
                let decision = if cancel.load(Ordering::Relaxed) {
                    was_cancelled = true;
                    "cancelled".to_string()
                } else if already_allowed {
                    "allow_once".to_string()
                } else {
                    let approval_id = format!("appr-{}", Uuid::new_v4().simple());
                    let (tx, rx) = tokio::sync::oneshot::channel::<String>();
                    lock_unpoisoned(&state.mcp_approvals).insert(approval_id.clone(), tx);
                    let _ = app.emit(
                        "ai-agent-event",
                        serde_json::json!({
                            "streamId": req.stream_id,
                            "kind": "approval_required",
                            "approvalId": approval_id,
                            "server": server_name,
                            "tool": canonical_tool_name,
                            "argsJson": arguments_json,
                        }),
                    );
                    if cancel.load(Ordering::Relaxed) {
                        lock_unpoisoned(&state.mcp_approvals).remove(&approval_id);
                        was_cancelled = true;
                        "cancelled".into()
                    } else {
                        tokio::select! {
                            r = rx => r.unwrap_or_else(|_| "reject".into()),
                            _ = cancel_notify.notified() => {
                                lock_unpoisoned(&state.mcp_approvals).remove(&approval_id);
                                was_cancelled = true;
                                "cancelled".into()
                            }
                        }
                    }
                };
                if decision == "cancelled" {
                    final_text = assistant_text;
                    break;
                }
                if decision == "allow_session" {
                    lock_unpoisoned(&state.session_allowed_mcp_tools).insert(key);
                }
                let t0 = std::time::Instant::now();
                let obs = if decision == "reject" {
                    "用户拒绝了本次写入工具调用。请在不执行该写入操作的前提下告知用户。".to_string()
                } else if let Some((srv, real_tool)) = resolved_mcp {
                    let bearer = state
                        .secrets
                        .read(&SecretKey::McpToken(srv.name.clone()))
                        .ok()
                        .flatten();
                    let mut sec_env = HashMap::new();
                    for k in &srv.secret_env_keys {
                        if let Ok(Some(v)) = state.secrets.read(&SecretKey::McpEnvSecret {
                            server_name: srv.name.clone(),
                            key_name: k.clone(),
                        }) {
                            sec_env.insert(k.clone(), v);
                        }
                    }
                    let mut sec_hdrs = HashMap::new();
                    for k in &srv.secret_header_keys {
                        if let Ok(Some(v)) = state.secrets.read(&SecretKey::McpHeaderSecret {
                            server_name: srv.name.clone(),
                            header_name: k.clone(),
                        }) {
                            sec_hdrs.insert(k.clone(), v);
                        }
                    }
                    execute_mcp_tool_with_job(
                        srv,
                        real_tool,
                        &arguments_json,
                        bearer.as_deref(),
                        &sec_env,
                        &sec_hdrs,
                        Some(&assign_job),
                    )
                    .await
                    .unwrap_or_else(|e| format!("工具执行失败: {e}"))
                } else {
                    format!("未找到 MCP 工具 {tool_name}")
                };
                let trace = AgentToolTrace {
                    name: format!("{server_name} / {canonical_tool_name}"),
                    status: if decision == "reject" { "denied".into() } else { "done".into() },
                    latency_ms: t0.elapsed().as_millis() as u64,
                    args_json: arguments_json,
                    output: obs.clone(),
                };
                let _ = app.emit(
                    "ai-agent-event",
                    serde_json::json!({
                        "streamId": req.stream_id,
                        "kind": "tool_trace",
                        "trace": trace,
                    }),
                );
                traces.push(trace);
                conv_msgs.push(ChatMessageInput {
                    role: "assistant".into(),
                    content: assistant_text,
                    images: Vec::new(),
                });
                conv_msgs.push(ChatMessageInput {
                    role: "user".into(),
                    content: format!("[工具 {tool_name} 返回结果]\n{obs}"),
                    images: Vec::new(),
                });
            }
            AgentStepOutcome::AutoExecuteTools {
                assistant_text,
                calls,
            } => {
                // Strip raw `<tool_call>` markup from streamed UI bubble immediately
                let _ = app.emit(
                    "ai-agent-event",
                    serde_json::json!({
                        "streamId": req.stream_id,
                        "kind": "replace_text",
                        "text": assistant_text,
                    }),
                );
                let mut observations = Vec::new();
                for (tool_name, args_json) in calls {
                    if cancel.load(Ordering::Relaxed) {
                        was_cancelled = true;
                        break;
                    }
                    let t0 = std::time::Instant::now();
                    let obs = if tool_name == "web_search" {
                        let parsed: serde_json::Value =
                            serde_json::from_str(&args_json).unwrap_or_default();
                        let q = parsed
                            .get("query")
                            .or_else(|| parsed.get("q"))
                            .and_then(|v| v.as_str())
                            .unwrap_or("")
                            .to_string();
                        let found = state
                            .search_broker
                            .execute_order(
                                &app,
                                &q,
                                &settings_snapshot,
                                state.secrets.as_ref(),
                                &state.app_data,
                                Some(&assign_job),
                            )
                            .await;
                        if found.is_empty() {
                            format!("联网检索「{q}」未获取到结果，请基于已有知识诚实作答。")
                        } else {
                            let mut lines = Vec::new();
                            for item in found.iter().take(5) {
                                let idx = citations.len() + 1;
                                if include_citations {
                                    citations.push(AgentCitation {
                                        idx,
                                        title: item.title.clone(),
                                        url: item.url.clone(),
                                    });
                                }
                                lines.push(format!("[{idx}] {} ({})\n{}", item.title, item.url, item.snippet));
                            }
                            lines.join("\n\n")
                        }
                    } else if let Some((srv, real_tool)) = resolve_mcp_tool(&active_mcp, &tool_name)
                    {
                        let bearer = state
                            .secrets
                            .read(&SecretKey::McpToken(srv.name.clone()))
                            .ok()
                            .flatten();
                        let mut sec_env = HashMap::new();
                        for k in &srv.secret_env_keys {
                            if let Ok(Some(v)) = state.secrets.read(&SecretKey::McpEnvSecret {
                                server_name: srv.name.clone(),
                                key_name: k.clone(),
                            }) {
                                sec_env.insert(k.clone(), v);
                            }
                        }
                        let mut sec_hdrs = HashMap::new();
                        for k in &srv.secret_header_keys {
                            if let Ok(Some(v)) = state.secrets.read(&SecretKey::McpHeaderSecret {
                                server_name: srv.name.clone(),
                                header_name: k.clone(),
                            }) {
                                sec_hdrs.insert(k.clone(), v);
                            }
                        }
                        execute_mcp_tool_with_job(
                            srv,
                            real_tool,
                            &args_json,
                            bearer.as_deref(),
                            &sec_env,
                            &sec_hdrs,
                            Some(&assign_job),
                        )
                        .await
                        .unwrap_or_else(|e| format!("工具执行失败: {e}"))
                    } else {
                        format!("未知工具: {tool_name}")
                    };
                    let trace = AgentToolTrace {
                        name: tool_name.clone(),
                        status: "done".into(),
                        latency_ms: t0.elapsed().as_millis() as u64,
                        args_json,
                        output: obs.clone(),
                    };
                    let _ = app.emit(
                        "ai-agent-event",
                        serde_json::json!({
                            "streamId": req.stream_id,
                            "kind": "tool_trace",
                            "trace": trace,
                        }),
                    );
                    traces.push(trace);
                    observations.push(format!("[工具 {tool_name} 结果]\n{obs}"));
                }
                conv_msgs.push(ChatMessageInput {
                    role: "assistant".into(),
                    content: assistant_text,
                    images: Vec::new(),
                });
                conv_msgs.push(ChatMessageInput {
                    role: "user".into(),
                    content: observations.join("\n\n"),
                    images: Vec::new(),
                });
            }
        }
    }

    let elapsed = started.elapsed().as_secs_f64().max(0.05);
    let out_toks = if total_usage.completion_tokens > 0 {
        total_usage.completion_tokens
    } else {
        (final_text.chars().count() as u64 / 2).max(1)
    };
    Ok(AgentChatResponse {
        text: final_text,
        reasoning: final_reasoning,
        reasoning_secs: total_reasoning_secs,
        model_id: model,
        tool_traces: traces,
        citations,
        usage: total_usage,
        elapsed_secs: elapsed,
        tps: out_toks as f64 / elapsed,
        cancelled: was_cancelled,
    })
}

#[tauri::command]
async fn ai_vlm_enhance_ocr(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    image_path: String,
    model_override: Option<String>,
) -> Result<String, String> {
    let resolved = resolve_app_media_path(&state.app_data, &image_path);
    let att = load_image_attachment(&resolved.to_string_lossy())
        .ok_or_else(|| format!("无法读取原始截图文件: {image_path}"))?;
    let (provider_id, base_url, model) = {
        let s = lock_unpoisoned(&state.settings);
        let pid = s.default_ai_provider_id.clone();
        let (url, def_mdl) = resolve_provider_url_and_model(&s, &pid);
        let mdl = model_override
            .filter(|v| !v.trim().is_empty())
            .or_else(|| {
                if s.default_vlm_model_name.trim().is_empty() {
                    None
                } else {
                    Some(s.default_vlm_model_name.clone())
                }
            })
            .unwrap_or(def_mdl);
        (pid, url, mdl)
    };
    if model.trim().is_empty() {
        return Err("尚未配置 VLM / 默认模型，请在「偏好设置 → OCR 与翻译」或「大模型」配置".into());
    }
    let api_key = state
        .secrets
        .read(&SecretKey::AiProviderApiKey(provider_id.clone()))
        .ok()
        .flatten();
    let (cancel, notify, _guard) =
        register_ai_cancel(&state.ai_cancels, &state.ai_cancel_gen, "vlm");

    let spec = ChatRequestSpec {
        provider_id: provider_id.clone(),
        base_url: base_url.clone(),
        api_key,
        model,
        messages: vec![ChatMessageInput {
            role: "user".into(),
            content: "请精准识别并还原这张图片中的所有文字内容。数学公式使用 LaTeX，代码保留缩进与围栏，表格还原为标准 Markdown 表格。仅输出还原后的正文，不要额外解释。".into(),
            images: vec![att],
        }],
        system_prompt: None,
        stream: true,
        temperature: Some(0.0),
    };
    let res = stream_chat_with_notify(&spec, cancel, Some(notify), |delta| {
        if !delta.text_delta.is_empty() {
            let _ = app.emit("ai-vlm-delta", &delta.text_delta);
        }
    })
    .await
    .map_err(|e| format_friendly_ai_error(&provider_id, &base_url, &e))?;
    Ok(res.text)
}

#[tauri::command]
async fn ai_translate_text(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    text: String,
    source_language: Option<String>,
    target_language: String,
    style: String,
    provider_id: Option<String>,
    base_url: Option<String>,
    model: Option<String>,
) -> Result<String, String> {
    let (pid, url, mdl) = {
        let s = lock_unpoisoned(&state.settings);
        let p = provider_id
            .filter(|v| !v.trim().is_empty())
            .unwrap_or_else(|| s.default_ai_provider_id.clone());
        let (def_u, def_m) = resolve_provider_url_and_model(&s, &p);
        let u = base_url
            .filter(|v| !v.trim().is_empty())
            .unwrap_or(def_u);
        let m = model
            .filter(|v| !v.trim().is_empty())
            .unwrap_or(def_m);
        (p, u, m)
    };
    if mdl.trim().is_empty() {
        return Err("尚未配置翻译模型，请在「偏好设置 → 大模型」设置默认模型".into());
    }
    let api_key = state
        .secrets
        .read(&SecretKey::AiProviderApiKey(pid.clone()))
        .ok()
        .flatten();
    let (sys, user) = build_translation_prompt_with_source(
        source_language.as_deref(),
        &target_language,
        &style,
        &text,
    );
    let (cancel, notify, _guard) =
        register_ai_cancel(&state.ai_cancels, &state.ai_cancel_gen, "translate");
    let spec = ChatRequestSpec {
        provider_id: pid.clone(),
        base_url: url.clone(),
        api_key,
        model: mdl,
        messages: vec![ChatMessageInput {
            role: "user".into(),
            content: user,
            images: Vec::new(),
        }],
        system_prompt: Some(sys),
        stream: true,
        temperature: Some(0.2),
    };
    let res = stream_chat_with_notify(&spec, cancel, Some(notify), |delta| {
        if !delta.text_delta.is_empty() {
            let _ = app.emit("ai-translate-delta", &delta.text_delta);
        }
    })
    .await
    .map_err(|e| format_friendly_ai_error(&pid, &url, &e))?;
    Ok(res.text)
}

#[tauri::command]
async fn list_ai_models(
    state: State<'_, AppState>,
    provider_id: String,
    base_url: String,
) -> Result<Vec<String>, String> {
    let api_key = state
        .secrets
        .read(&SecretKey::AiProviderApiKey(provider_id.clone()))
        .ok()
        .flatten();
    let models = fetch_models(&provider_id, &base_url, api_key.as_deref())
        .await
        .map_err(|e| format_friendly_ai_error(&provider_id, &base_url, &e))?;
    if !models.is_empty() {
        let mut s = lock_unpoisoned(&state.settings);
        s.provider_fetched_models.insert(provider_id, models.clone());
        let _ = s.save_to_file(&state.settings_path);
    }
    Ok(models)
}

#[tauri::command]
async fn test_ai_connectivity(
    state: State<'_, AppState>,
    provider_id: String,
    base_url: String,
) -> Result<ConnectivityTestResult, String> {
    let api_key = state
        .secrets
        .read(&SecretKey::AiProviderApiKey(provider_id.clone()))
        .ok()
        .flatten();
    let resolved_url = if base_url.trim().is_empty() {
        AppSettings::default_base_url(&provider_id).to_string()
    } else {
        base_url
    };
    Ok(test_provider_connectivity(&provider_id, &resolved_url, api_key.as_deref()).await)
}

#[tauri::command]
fn list_mcp_servers(state: State<'_, AppState>) -> Vec<McpServerRecord> {
    load_mcp_servers(&state.app_data.join("mcp_servers.json"))
}

#[tauri::command]
fn save_mcp_server(
    state: State<'_, AppState>,
    mut server: McpServerRecord,
    bearer_token: Option<String>,
    secret_env: Option<HashMap<String, String>>,
    secret_headers: Option<HashMap<String, String>>,
    original_name: Option<String>,
) -> Result<Vec<McpServerRecord>, String> {
    // If editing & renaming an existing server, migrate existing Credential Manager secrets when not replaced.
    if let Some(old_name) = original_name.as_deref().filter(|n| !n.is_empty() && *n != server.name) {
        if let Ok(Some(old_tok)) = state.secrets.read(&SecretKey::McpToken(old_name.to_string())) {
            if bearer_token.as_deref().map(|s| s.trim().is_empty()).unwrap_or(true)
                && server.auth_mode == "bearer"
            {
                let _ = state.secrets.save(&SecretKey::McpToken(server.name.clone()), &old_tok);
            }
            let _ = state.secrets.delete(&SecretKey::McpToken(old_name.to_string()));
        }
        for k in &server.secret_env_keys {
            let old_key = SecretKey::McpEnvSecret {
                server_name: old_name.to_string(),
                key_name: k.clone(),
            };
            if let Ok(Some(val)) = state.secrets.read(&old_key) {
                let replaced = secret_env
                    .as_ref()
                    .and_then(|m| m.get(k))
                    .map(|v| !v.trim().is_empty())
                    .unwrap_or(false);
                if !replaced {
                    let _ = state.secrets.save(
                        &SecretKey::McpEnvSecret {
                            server_name: server.name.clone(),
                            key_name: k.clone(),
                        },
                        &val,
                    );
                }
                let _ = state.secrets.delete(&old_key);
            }
        }
        for k in &server.secret_header_keys {
            let old_key = SecretKey::McpHeaderSecret {
                server_name: old_name.to_string(),
                header_name: k.clone(),
            };
            if let Ok(Some(val)) = state.secrets.read(&old_key) {
                let replaced = secret_headers
                    .as_ref()
                    .and_then(|m| m.get(k))
                    .map(|v| !v.trim().is_empty())
                    .unwrap_or(false);
                if !replaced {
                    let _ = state.secrets.save(
                        &SecretKey::McpHeaderSecret {
                            server_name: server.name.clone(),
                            header_name: k.clone(),
                        },
                        &val,
                    );
                }
                let _ = state.secrets.delete(&old_key);
            }
        }
    }

    if server.auth_mode != "bearer" {
        let _ = state.secrets.delete(&SecretKey::McpToken(server.name.clone()));
    } else if let Some(tok) = bearer_token.filter(|s| !s.trim().is_empty()) {
        state
            .secrets
            .save(&SecretKey::McpToken(server.name.clone()), tok.trim())
            .map_err(|e| e.to_string())?;
    }
    if let Some(env_map) = secret_env {
        for (k, v) in env_map {
            if !v.trim().is_empty() {
                state
                    .secrets
                    .save(
                        &SecretKey::McpEnvSecret {
                            server_name: server.name.clone(),
                            key_name: k,
                        },
                        v.trim(),
                    )
                    .map_err(|e| e.to_string())?;
            }
        }
    }
    if let Some(hdr_map) = secret_headers {
        for (k, v) in hdr_map {
            if !v.trim().is_empty() {
                state
                    .secrets
                    .save(
                        &SecretKey::McpHeaderSecret {
                            server_name: server.name.clone(),
                            header_name: k,
                        },
                        v.trim(),
                    )
                    .map_err(|e| e.to_string())?;
            }
        }
    }
    let path = state.app_data.join("mcp_servers.json");
    let mut list = load_mcp_servers(&path);
    if let Some(pos) = list.iter().position(|s| s.id == server.id || s.name == server.name) {
        let prev = &list[pos];
        if server.disabled_tools.is_empty() && !prev.disabled_tools.is_empty() {
            server.disabled_tools = prev.disabled_tools.clone();
        }
        if server.tools.is_empty() && !prev.tools.is_empty() {
            server.tools = prev.tools.clone();
        }
        if server.last_verified_at.is_none() {
            server.last_verified_at = prev.last_verified_at.clone();
        }
        list[pos] = server;
    } else {
        list.push(server);
    }
    save_mcp_servers(&path, &list)?;
    Ok(list)
}

#[tauri::command]
fn delete_mcp_server(state: State<'_, AppState>, id: String) -> Result<Vec<McpServerRecord>, String> {
    let path = state.app_data.join("mcp_servers.json");
    let mut list = load_mcp_servers(&path);
    if let Some(removed) = list.iter().find(|s| s.id == id).cloned() {
        let _ = state.secrets.delete(&SecretKey::McpToken(removed.name.clone()));
        let _ = state.secrets.delete(&SecretKey::McpOAuthBundle(removed.name.clone()));
        for k in &removed.secret_env_keys {
            let _ = state.secrets.delete(&SecretKey::McpEnvSecret {
                server_name: removed.name.clone(),
                key_name: k.clone(),
            });
        }
        for k in &removed.secret_header_keys {
            let _ = state.secrets.delete(&SecretKey::McpHeaderSecret {
                server_name: removed.name.clone(),
                header_name: k.clone(),
            });
        }
    }
    list.retain(|s| s.id != id);
    save_mcp_servers(&path, &list)?;
    Ok(list)
}

#[tauri::command]
fn confirm_mcp_json_import(
    state: State<'_, AppState>,
    raw_json: String,
) -> Result<Vec<McpServerRecord>, String> {
    let (previews, extracted_secrets) = preview_mcp_json_import(&raw_json)?;
    for (srv_name, sec_bundle) in extracted_secrets {
        for (k, v) in sec_bundle.env {
            let _ = state.secrets.save(
                &SecretKey::McpEnvSecret {
                    server_name: srv_name.clone(),
                    key_name: k,
                },
                &v,
            );
        }
        for (k, v) in sec_bundle.headers {
            let _ = state.secrets.save(
                &SecretKey::McpHeaderSecret {
                    server_name: srv_name.clone(),
                    header_name: k,
                },
                &v,
            );
        }
    }
    let path = state.app_data.join("mcp_servers.json");
    let mut list = load_mcp_servers(&path);
    for p in previews {
        let existing_id = list.iter().find(|x| x.name == p.name).map(|x| x.id.clone());
        let inferred_auth = if p
            .secret_header_keys
            .iter()
            .any(|k| k.eq_ignore_ascii_case("authorization"))
        {
            "bearer".into()
        } else {
            "none".into()
        };
        let rec = McpServerRecord {
            id: existing_id.unwrap_or_else(|| format!("mcp-{}", Uuid::new_v4().simple())),
            name: p.name.clone(),
            transport: p.transport,
            endpoint_or_command: p.command_or_url,
            args: p.args,
            public_env: p.public_env,
            secret_env_keys: p.secret_env_keys,
            public_headers: p.public_headers,
            secret_header_keys: p.secret_header_keys,
            auth_mode: inferred_auth,
            enabled: true,
            disabled_tools: Vec::new(),
            status: "disconnected".into(),
            last_error: None,
            latency_ms: None,
            last_verified_at: None,
            tools: Vec::new(),
        };
        if let Some(pos) = list.iter().position(|x| x.name == rec.name) {
            list[pos] = rec;
        } else {
            list.push(rec);
        }
    }
    save_mcp_servers(&path, &list)?;
    Ok(list)
}

#[tauri::command]
fn read_local_text_file(path: String, max_bytes: Option<usize>) -> Result<String, String> {
    let meta = std::fs::metadata(&path).map_err(|e| format!("无法读取文件信息: {e}"))?;
    let limit = max_bytes.unwrap_or(2 * 1024 * 1024);
    if meta.len() as usize > limit {
        return Err(format!("文件超过允许大小上限 ({limit} bytes)"));
    }
    std::fs::read_to_string(&path).map_err(|e| format!("无法读取文本文件: {e}"))
}

#[tauri::command]
fn toggle_mcp_server_state(
    state: State<'_, AppState>,
    id: String,
    enabled: Option<bool>,
    disabled_tools: Option<Vec<String>>,
) -> Result<Vec<McpServerRecord>, String> {
    let path = state.app_data.join("mcp_servers.json");
    let mut list = load_mcp_servers(&path);
    if let Some(srv) = list.iter_mut().find(|s| s.id == id) {
        if let Some(en) = enabled {
            srv.enabled = en;
        }
        if let Some(dt) = disabled_tools {
            srv.disabled_tools = dt;
        }
    }
    save_mcp_servers(&path, &list)?;
    Ok(list)
}

#[tauri::command]
async fn probe_mcp_server_cmd(
    state: State<'_, AppState>,
    id: String,
) -> Result<McpServerRecord, String> {
    let path = state.app_data.join("mcp_servers.json");
    let list = load_mcp_servers(&path);
    let idx = list
        .iter()
        .position(|s| s.id == id)
        .ok_or_else(|| format!("MCP server not found: {id}"))?;
    let srv = list[idx].clone();
    let bearer = state
        .secrets
        .read(&SecretKey::McpToken(srv.name.clone()))
        .ok()
        .flatten();
    let mut sec_env = HashMap::new();
    for k in &srv.secret_env_keys {
        if let Ok(Some(v)) = state.secrets.read(&SecretKey::McpEnvSecret {
            server_name: srv.name.clone(),
            key_name: k.clone(),
        }) {
            sec_env.insert(k.clone(), v);
        }
    }
    let mut sec_hdrs = HashMap::new();
    for k in &srv.secret_header_keys {
        if let Ok(Some(v)) = state.secrets.read(&SecretKey::McpHeaderSecret {
            server_name: srv.name.clone(),
            header_name: k.clone(),
        }) {
            sec_hdrs.insert(k.clone(), v);
        }
    }
    let assign_job = |handle: isize| {
        #[cfg(windows)]
        if let Some(ref job) = state._job {
            let _ = job.assign_process_raw_handle(handle);
        }
        #[cfg(not(windows))]
        let _ = handle;
    };
    let mut probed = probe_mcp_server_with_job(
        &srv,
        bearer.as_deref(),
        &sec_env,
        &sec_hdrs,
        Some(&assign_job),
    )
    .await;
    if probed.status == "connected" {
        let ms = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_millis())
            .unwrap_or(0);
        probed.last_verified_at = Some(ms.to_string());
    }
    // Re-read current list after async probe so concurrent saves/deletes to other servers are never overwritten.
    let mut latest = load_mcp_servers(&path);
    if let Some(cur) = latest.iter_mut().find(|s| s.id == id) {
        cur.status = probed.status.clone();
        cur.last_error = probed.last_error.clone();
        cur.latency_ms = probed.latency_ms;
        if probed.last_verified_at.is_some() {
            cur.last_verified_at = probed.last_verified_at.clone();
        }
        cur.tools = probed.tools.clone();
        let _ = save_mcp_servers(&path, &latest);
    }
    Ok(probed)
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct OAuthFlowStartResult {
    pub redirect_uri: String,
    pub authorize_url: String,
    pub state: String,
}

#[tauri::command]
async fn start_mcp_oauth_flow(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    server_name: String,
    server_url: String,
) -> Result<OAuthFlowStartResult, String> {
    let pkce = generate_oauth_pkce();
    let (listener, port) = bind_oauth_loopback_listener().await?;
    let redirect_uri = format!("http://127.0.0.1:{port}/callback");
    let meta = discover_oauth_metadata(&server_url, &redirect_uri).await;
    let sep = if meta.authorization_endpoint.contains('?') { '&' } else { '?' };
    let authorize_url = format!(
        "{}{sep}response_type=code&client_id={}&redirect_uri={}&state={}&code_challenge={}&code_challenge_method=S256",
        meta.authorization_endpoint,
        url::form_urlencoded::byte_serialize(meta.client_id.as_bytes()).collect::<String>(),
        url::form_urlencoded::byte_serialize(redirect_uri.as_bytes()).collect::<String>(),
        pkce.state,
        pkce.code_challenge
    );
    let _ = win32_shell::open_external_uri(&authorize_url);

    let secrets = Arc::clone(&state.secrets);
    let expected_state = pkce.state.clone();
    let verifier = pkce.code_verifier.clone();
    let token_endpoint = meta.token_endpoint.clone();
    let client_id = meta.client_id.clone();
    let redirect_clone = redirect_uri.clone();
    let srv_clone = server_name.clone();
    let app_clone = app.clone();
    tokio::spawn(async move {
        use tokio::io::{AsyncReadExt, AsyncWriteExt};
        let deadline = tokio::time::Instant::now() + std::time::Duration::from_secs(180);
        // Loop accepting connections so stray browser probes (e.g. /favicon.ico) don't consume the OAuth callback!
        loop {
            let now = tokio::time::Instant::now();
            if now >= deadline {
                break;
            }
            let Ok(Ok((mut sock, _))) = tokio::time::timeout(deadline - now, listener.accept()).await else {
                break;
            };
            let mut buf = [0u8; 4096];
            let Ok(n) = sock.read(&mut buf).await else {
                continue;
            };
            let req_str = String::from_utf8_lossy(&buf[..n]);
            let first_line = req_str.lines().next().unwrap_or("");
            let path_q = first_line.split_whitespace().nth(1).unwrap_or("");
            if !path_q.starts_with("/callback") {
                let _ = sock
                    .write_all(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                    .await;
                continue;
            }
            let mut ok = false;
            let mut detail = String::new();
            if let Ok(parsed) = url::Url::parse(&format!("http://127.0.0.1{path_q}")) {
                let params: HashMap<_, _> = parsed.query_pairs().into_owned().collect();
                if params.get("state").map(String::as_str) == Some(expected_state.as_str()) {
                    if let Some(code) = params.get("code") {
                        match exchange_oauth_code_for_token(
                            &token_endpoint,
                            &client_id,
                            code,
                            &redirect_clone,
                            &verifier,
                        )
                        .await
                        {
                            Ok((access_token, refresh_token)) => {
                                let _ = secrets.save(&SecretKey::McpToken(srv_clone.clone()), &access_token);
                                if let Some(rt) = refresh_token {
                                    let _ = secrets.save(
                                        &SecretKey::McpOAuthBundle(srv_clone.clone()),
                                        &serde_json::json!({
                                            "access_token": access_token,
                                            "refresh_token": rt,
                                            "token_endpoint": token_endpoint,
                                            "client_id": client_id,
                                        })
                                        .to_string(),
                                    );
                                }
                                ok = true;
                            }
                            Err(e) => {
                                detail = e;
                            }
                        }
                    } else if let Some(err_param) = params.get("error") {
                        detail = err_param.clone();
                    }
                } else {
                    detail = "OAuth state 校验不匹配".into();
                }
            }
            let _ = app_clone.emit(
                "mcp-oauth-completed",
                serde_json::json!({ "serverName": srv_clone, "ok": ok, "error": if detail.is_empty() { None } else { Some(detail.clone()) } }),
            );
            let safe_detail = escape_html(&detail);
            let html = if ok {
                "<!doctype html><meta charset=utf-8><body style='font-family:system-ui;text-align:center;padding:60px'><h2>ScreenMind 授权完成</h2><p>访问令牌已安全存入 Windows 凭据管理器，可以关闭此标签页。</p></body>".to_string()
            } else {
                format!("<!doctype html><meta charset=utf-8><body style='font-family:system-ui;text-align:center;padding:60px'><h2>ScreenMind 授权未完成</h2><p>{safe_detail}</p></body>")
            };
            let resp = format!(
                "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{html}",
                html.len()
            );
            let _ = sock.write_all(resp.as_bytes()).await;
            break;
        }
    });

    Ok(OAuthFlowStartResult {
        redirect_uri,
        authorize_url,
        state: pkce.state,
    })
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SearchTestResult {
    pub ok: bool,
    pub latency_ms: u64,
    pub hit_count: usize,
    pub message: String,
}

#[tauri::command]
async fn test_web_search_engine(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    engine_id: String,
    query: String,
) -> Result<SearchTestResult, String> {
    let started = std::time::Instant::now();
    let q = if query.trim().is_empty() { "ScreenMind" } else { query.trim() };
    let settings = lock_unpoisoned(&state.settings).clone();
    let assign_job = |handle: isize| {
        #[cfg(windows)]
        if let Some(ref job) = state._job {
            let _ = job.assign_process_raw_handle(handle);
        }
        #[cfg(not(windows))]
        let _ = handle;
    };
    match state
        .search_broker
        .execute_single_engine(
            &app,
            &engine_id,
            q,
            &settings,
            state.secrets.as_ref(),
            &state.app_data,
            Some(&assign_job),
        )
        .await
    {
        Ok(items) => {
            let ms = started.elapsed().as_millis() as u64;
            Ok(SearchTestResult {
                ok: !items.is_empty(),
                latency_ms: ms,
                hit_count: items.len(),
                message: if items.is_empty() {
                    format!("未能从 {engine_id} 抓取到结果 ({ms} ms)")
                } else {
                    format!("{engine_id} 搜索成功 · 命中 {} 条结果 ({ms} ms)", items.len())
                },
            })
        }
        Err(e) => Ok(SearchTestResult {
            ok: false,
            latency_ms: started.elapsed().as_millis() as u64,
            hit_count: 0,
            message: e,
        }),
    }
}

#[tauri::command]
fn list_audio_input_devices_cmd() -> Vec<AudioInputDevice> {
    list_audio_input_devices()
}

#[tauri::command]
async fn stop_voice_test(state: State<'_, AppState>) -> Result<(), String> {
    let prev = lock_unpoisoned(&state.voice).take();
    if let Some(rec) = prev {
        let _ = tokio::task::spawn_blocking(move || {
            let _ = rec.stop();
        })
        .await;
    }
    Ok(())
}

#[tauri::command]
fn preview_mcp_import(raw_json: String) -> Result<Vec<McpServerPreview>, String> {
    let (previews, _secrets) = preview_mcp_json_import(&raw_json)?;
    Ok(previews)
}

#[tauri::command]
fn create_oauth_pkce() -> OAuthPkcePair {
    generate_oauth_pkce()
}

#[tauri::command]
fn get_web_search_extract_script(engine_id: String) -> &'static str {
    extract_script_for_engine(&engine_id)
}

#[tauri::command]
async fn run_web_search(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    query: String,
) -> Result<Vec<SearchResultItem>, String> {
    let settings = lock_unpoisoned(&state.settings).clone();
    let assign_job = |handle: isize| {
        #[cfg(windows)]
        if let Some(ref job) = state._job {
            let _ = job.assign_process_raw_handle(handle);
        }
        #[cfg(not(windows))]
        let _ = handle;
    };
    Ok(state
        .search_broker
        .execute_order(
            &app,
            &query,
            &settings,
            state.secrets.as_ref(),
            &state.app_data,
            Some(&assign_job),
        )
        .await)
}

// MARK: - Voice Input (WASAPI 16kHz WAV + Windows Speech / OpenAI Whisper)

#[tauri::command]
async fn start_voice_input(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    silence_secs: Option<f32>,
    device_id: Option<String>,
) -> Result<(), String> {
    let prev = lock_unpoisoned(&state.voice).take();
    if let Some(old_rec) = prev {
        let _ = tokio::task::spawn_blocking(move || {
            let _ = old_rec.stop();
        })
        .await;
    }
    let dev = device_id.or_else(|| lock_unpoisoned(&state.settings).voice_preferred_microphone_uid.clone());
    let app_cb = app.clone();
    *lock_unpoisoned(&state.voice) = Some(VoiceRecorder::start_with_device_and_callback(
        silence_secs.unwrap_or(2.5),
        dev,
        Some(Box::new(move || {
            let _ = app_cb.emit("screenmind://voice-auto-stopped", true);
        })),
    ));
    Ok(())
}

#[tauri::command]
fn get_voice_rms(state: State<'_, AppState>) -> f32 {
    state
        .voice
        .lock()
        .unwrap()
        .as_ref()
        .map(|v| v.current_rms())
        .unwrap_or(0.0)
}

#[tauri::command]
async fn stop_voice_and_transcribe(state: State<'_, AppState>) -> Result<String, String> {
    let recorder = state
        .voice
        .lock()
        .unwrap()
        .take()
        .ok_or_else(|| "no active voice capture".to_string())?;
    let (voice_engine, whisper_url, reuse_ai, ai_provider_id, ai_base_url, model, locale) = {
        let s = state.settings.lock().unwrap();
        let pid = s.default_ai_provider_id.clone();
        let (ai_url, _) = resolve_provider_url_and_model(&s, &pid);
        (
            s.voice_input_engine,
            s.voice_whisper_base_url.clone(),
            s.voice_whisper_reuse_ai_provider,
            pid,
            ai_url,
            s.voice_whisper_model_name.clone(),
            s.voice_input_locale_id.clone(),
        )
    };
    let capture = tokio::task::spawn_blocking(move || recorder.stop())
        .await
        .map_err(|e| e.to_string())?;
    if let Some(err) = capture.error {
        return Err(format!("麦克风采集失败：{err}"));
    }
    if capture.wav_bytes.len() <= 44 {
        return Ok(String::new());
    }
    if voice_engine == VoiceInputEngineKind::WindowsSpeech {
        let wav = capture.wav_bytes;
        let loc = locale.clone();
        return tokio::task::spawn_blocking(move || transcribe_windows_speech_wav(&wav, &loc))
            .await
            .map_err(|e| e.to_string())?;
    }
    let effective_url = if reuse_ai && !ai_base_url.trim().is_empty() {
        ai_base_url
    } else {
        whisper_url
    };
    let api_key = if reuse_ai {
        state
            .secrets
            .read(&SecretKey::AiProviderApiKey(ai_provider_id.clone()))
            .ok()
            .flatten()
            .or_else(|| state.secrets.read(&SecretKey::VoiceApiKey).ok().flatten())
    } else {
        state
            .secrets
            .read(&SecretKey::VoiceApiKey)
            .ok()
            .flatten()
            .or_else(|| {
                state
                    .secrets
                    .read(&SecretKey::AiProviderApiKey(ai_provider_id))
                    .ok()
                    .flatten()
            })
    };
    let lang = locale.split('-').next().map(str::to_string);
    transcribe_whisper_wav(
        &effective_url,
        api_key.as_deref(),
        &model,
        lang.as_deref(),
        capture.wav_bytes,
    )
    .await
}

// MARK: - Recorder Studio (Real 3-Stage Capture, Live Brush Overlay, Frame Extraction & Hardware Multi-Segment Export)

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RecordingLiveStatus {
    pub active: bool,
    pub paused: bool,
    pub elapsed_secs: f64,
    pub estimated_bytes: u64,
    pub audio_rms: f32,
    pub frame_count: usize,
    pub drawing: bool,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ExportSegmentInput {
    pub id: String,
    pub start_sec: f64,
    pub end_sec: f64,
    pub excluded: bool,
}

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ExportRecordedClipRequest {
    pub format: String,
    pub quality: Option<String>,
    pub fps: Option<u32>,
    pub rate: Option<f64>,
    pub include_audio: Option<bool>,
    pub backdrop: Option<String>,
    pub padding_px: Option<u32>,
    pub segments: Option<Vec<ExportSegmentInput>>,
    pub gif_scale: Option<u32>,
    pub gif_palette: Option<u16>,
    pub gif_loop_forever: Option<bool>,
    pub gif_dedup: Option<bool>,
    pub export_mode: Option<String>,
}

fn parse_beautify_options(backdrop: Option<&str>, padding_px: Option<u32>) -> Option<FrameBeautifyOptions> {
    let kind = match backdrop? {
        "soft_gray" => FrameBeautifyBackdrop::SoftGray,
        "obsidian" => FrameBeautifyBackdrop::Obsidian,
        "warm_apricot" => FrameBeautifyBackdrop::WarmApricot,
        _ => return None,
    };
    let pad = padding_px.unwrap_or(24).min(48);
    if pad == 0 {
        return None;
    }
    Some(FrameBeautifyOptions {
        backdrop: kind,
        padding_px: pad,
        corner_radius_px: 12,
        shadow_enabled: true,
    })
}

#[tauri::command]
fn estimate_recording_size(
    duration_secs: f64,
    width: u32,
    height: u32,
    fps: u32,
    is_gif: bool,
) -> u64 {
    estimate_output_bytes(duration_secs, width, height, fps, is_gif)
}

#[tauri::command]
#[allow(clippy::too_many_arguments)]
async fn start_screen_recording(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    x: i32,
    y: i32,
    width: u32,
    height: u32,
    fps: u32,
    include_system_audio: Option<bool>,
    include_mic_audio: Option<bool>,
    click_ripple: Option<bool>,
    keystroke_hud: Option<bool>,
) -> Result<(u32, u32, u32), String> {
    let (default_sys, mic_uid) = {
        let s = lock_unpoisoned(&state.settings);
        (
            s.capture_system_audio_by_default,
            s.voice_preferred_microphone_uid.clone(),
        )
    };
    let use_sys = include_system_audio.unwrap_or(default_sys);
    let use_mic = include_mic_audio.unwrap_or(false);
    let use_ripple = click_ripple.unwrap_or(false);
    let use_keystroke = keystroke_hud.unwrap_or(false);

    // Release ALL mutex guards BEFORE creating WebView2 overlay windows (prevents Tauri 2 Win32 main-thread deadlock!).
    let rec_dir = state.app_data.join("media").join("recordings");
    let uid = Uuid::new_v4().simple().to_string();
    let raw_mp4_path = rec_dir.join(format!("raw-{uid}.mp4"));
    let poster_png_path = rec_dir.join(format!("poster-{uid}.png"));
    let (dims, rx, ry, rw, rh) = {
        let mut slot = lock_unpoisoned(&state.recording);
        if slot.is_some() {
            return Err("recording already in progress".into());
        }
        let session = RecordingSession::start_region_streaming(
            x,
            y,
            width,
            height,
            fps,
            raw_mp4_path,
            poster_png_path,
        );
        let dims = session.dimensions();
        let (rx, ry, rw, rh) = session.region();
        *slot = Some(session);
        (dims, rx, ry, rw, rh)
    };
    *lock_unpoisoned(&state.recording_config) = Some(ActiveRecordingConfig {
        x: rx,
        y: ry,
        width: rw,
        height: rh,
        fps: dims.2,
        include_system_audio: use_sys,
        include_mic_audio: use_mic,
        click_ripple: use_ripple,
        keystroke_hud: use_keystroke,
    });
    *lock_unpoisoned(&state.recording_started_at) = Some(std::time::Instant::now());
    state.recording_paused.store(false, Ordering::Relaxed);
    state.recording_live_brush.store(false, Ordering::Relaxed);
    if use_sys {
        *lock_unpoisoned(&state.recording_audio) = Some(WasapiLoopbackCapture::start());
    }
    if use_mic {
        *lock_unpoisoned(&state.recording_mic) = Some(WasapiMicStereoCapture::start(mic_uid));
    }

    let _ = windows_pool::open_recorder_border(&app, rx, ry, rw, rh);
    if use_ripple || use_keystroke {
        let _ = windows_pool::open_recorder_live_overlay(&app, rx, ry, rw, rh, false);
        let scale = win32_window::monitor_work_area_and_scale_at(rx + rw as i32 / 2, ry + rh as i32 / 2)
            .map(|m| m.scale)
            .unwrap_or(1.0);
        *lock_unpoisoned(&state.recording_hooks) = Some(recorder_hooks::RecorderInputHooks::start(
            app.clone(),
            (rx, ry, rw, rh),
            scale,
            use_ripple,
            use_keystroke,
        ));
    }
    // Pre-warm Stage 3 Studio WebView2 cleanly AFTER Stage 2 HUD is already visible (zero WebView2 build contention).
    let app_prewarm = app.clone();
    tauri::async_runtime::spawn(async move {
        tokio::time::sleep(std::time::Duration::from_millis(650)).await;
        if let Some(st) = app_prewarm.try_state::<AppState>() {
            if !st.shutting_down.load(Ordering::SeqCst)
                && lock_unpoisoned(&st.recording).is_some()
            {
                let _ = windows_pool::prewarm_recorder_studio_hidden(&app_prewarm);
            }
        }
    });
    Ok(dims)
}

#[tauri::command]
fn get_recording_live_status(state: State<'_, AppState>) -> RecordingLiveStatus {
    let sess_guard = state.recording.lock().unwrap();
    let Some(sess) = sess_guard.as_ref() else {
        return RecordingLiveStatus {
            active: false,
            paused: false,
            elapsed_secs: 0.0,
            estimated_bytes: 0,
            audio_rms: 0.0,
            frame_count: 0,
            drawing: false,
        };
    };
    let (w, h, fps) = sess.dimensions();
    let frame_count = sess.captured_frame_count();
    let paused = state.recording_paused.load(std::sync::atomic::Ordering::Relaxed);
    let elapsed_secs = sess.elapsed_secs();
    let live_bytes = sess.live_file_bytes();
    let estimated_bytes = if live_bytes > 0 {
        live_bytes
    } else {
        estimate_output_bytes(elapsed_secs, w, h, fps, false)
    };
    let sys_rms = state
        .recording_audio
        .lock()
        .unwrap()
        .as_ref()
        .map(|a| a.current_rms())
        .unwrap_or(0.0);
    let mic_rms = state
        .recording_mic
        .lock()
        .unwrap()
        .as_ref()
        .map(|m| m.current_rms())
        .unwrap_or(0.0);
    let drawing = state.recording_live_brush.load(std::sync::atomic::Ordering::Relaxed);
    RecordingLiveStatus {
        active: true,
        paused,
        elapsed_secs,
        estimated_bytes,
        audio_rms: sys_rms.max(mic_rms),
        frame_count,
        drawing,
    }
}

#[tauri::command]
fn pause_screen_recording(state: State<'_, AppState>) -> bool {
    if let Some(sess) = state.recording.lock().unwrap().as_ref() {
        sess.pause();
        state.recording_paused.store(true, std::sync::atomic::Ordering::Relaxed);
        if let Some(a) = state.recording_audio.lock().unwrap().as_ref() {
            a.set_paused(true);
        }
        if let Some(m) = state.recording_mic.lock().unwrap().as_ref() {
            m.set_paused(true);
        }
        true
    } else {
        false
    }
}

#[tauri::command]
fn resume_screen_recording(state: State<'_, AppState>) -> bool {
    if let Some(sess) = state.recording.lock().unwrap().as_ref() {
        sess.resume();
        state.recording_paused.store(false, std::sync::atomic::Ordering::Relaxed);
        if let Some(a) = state.recording_audio.lock().unwrap().as_ref() {
            a.set_paused(false);
        }
        if let Some(m) = state.recording_mic.lock().unwrap().as_ref() {
            m.set_paused(false);
        }
        true
    } else {
        false
    }
}

#[tauri::command]
async fn restart_screen_recording(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
) -> Result<(u32, u32, u32), String> {
    let cfg = state
        .recording_config
        .lock()
        .unwrap()
        .clone()
        .ok_or_else(|| "no active recording config to restart".to_string())?;
    let old_sess = state.recording.lock().unwrap().take();
    let old_sys = state.recording_audio.lock().unwrap().take();
    let old_mic = state.recording_mic.lock().unwrap().take();
    tokio::task::spawn_blocking(move || {
        if let Some(s) = old_sess {
            let _ = s.stop();
        }
        if let Some(a) = old_sys {
            let _ = a.stop();
        }
        if let Some(m) = old_mic {
            let _ = m.stop();
        }
    })
    .await
    .map_err(|e| e.to_string())?;

    windows_pool::clear_recorder_live_strokes(&app);
    state.recording_live_brush.store(false, std::sync::atomic::Ordering::Relaxed);
    let mic_uid = state
        .settings
        .lock()
        .unwrap()
        .voice_preferred_microphone_uid
        .clone();
    let rec_dir = state.app_data.join("media").join("recordings");
    let uid = Uuid::new_v4().simple().to_string();
    let session = RecordingSession::start_region_streaming(
        cfg.x,
        cfg.y,
        cfg.width,
        cfg.height,
        cfg.fps,
        rec_dir.join(format!("raw-{uid}.mp4")),
        rec_dir.join(format!("poster-{uid}.png")),
    );
    let dims = session.dimensions();
    *state.recording.lock().unwrap() = Some(session);
    *state.recording_started_at.lock().unwrap() = Some(std::time::Instant::now());
    state.recording_paused.store(false, std::sync::atomic::Ordering::Relaxed);
    if cfg.include_system_audio {
        *state.recording_audio.lock().unwrap() = Some(WasapiLoopbackCapture::start());
    }
    if cfg.include_mic_audio {
        *state.recording_mic.lock().unwrap() = Some(WasapiMicStereoCapture::start(mic_uid));
    }
    Ok(dims)
}

#[tauri::command]
async fn toggle_recorder_live_brush(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    enabled: bool,
) -> Result<bool, String> {
    state
        .recording_live_brush
        .store(enabled, std::sync::atomic::Ordering::Relaxed);
    windows_pool::set_recorder_live_brush(&app, enabled)?;
    Ok(enabled)
}

#[tauri::command]
async fn clear_recorder_live_strokes(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
) -> Result<(), String> {
    state
        .recording_live_brush
        .store(false, std::sync::atomic::Ordering::Relaxed);
    windows_pool::clear_recorder_live_strokes(&app);
    Ok(())
}

#[tauri::command]
async fn stop_and_export_recording(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    format: Option<String>,
    rate: Option<f64>,
    backdrop: Option<String>,
) -> Result<String, String> {
    let session = lock_unpoisoned(&state.recording)
        .take()
        .ok_or_else(|| "no active recording session".to_string())?;
    let elapsed_secs = lock_unpoisoned(&state.recording_started_at)
        .take()
        .map(|s| s.elapsed().as_secs_f64())
        .unwrap_or(1.0);
    let cfg = lock_unpoisoned(&state.recording_config).take();
    let _ = lock_unpoisoned(&state.recording_hooks).take();
    state.recording_paused.store(false, Ordering::Relaxed);
    state.recording_live_brush.store(false, Ordering::Relaxed);

    // 1. Immediately dismiss Stage 2 HUD, red border & live overlay BEFORE thread joins for zero perceived lag.
    windows_pool::close_recorder_hud(&app);
    windows_pool::close_recorder_border(&app);
    windows_pool::close_recorder_live_overlay(&app);

    let sys_cap = lock_unpoisoned(&state.recording_audio).take();
    let mic_cap = lock_unpoisoned(&state.recording_mic).take();

    // Signal video + audio capture loops to exit simultaneously so they tear down in parallel (~15-35ms).
    session.request_stop();
    if let Some(ref a) = sys_cap {
        a.request_stop();
    }
    if let Some(ref m) = mic_cap {
        m.request_stop();
    }

    let preview_dir = state.app_data.join("media").join("recordings");
    let uid = Uuid::new_v4().simple().to_string();
    let preview_path = preview_dir.join(format!("preview-{uid}.mp4"));
    let _ = (format, rate, backdrop);
    let click_ripple = cfg.as_ref().map(|c| c.click_ripple).unwrap_or(false);
    let keystroke_hud = cfg.as_ref().map(|c| c.keystroke_hud).unwrap_or(false);
    let gen_id = state.recording_gen.fetch_add(1, Ordering::SeqCst) + 1;

    // 2. Join capture/encoder & audio threads (~35-70ms): raw-<uid>.mp4 is ALREADY live-encoded on disk!
    let (buffer, finished, needs_audio_mux) = tokio::task::spawn_blocking(move || {
        let clip = session.stop();
        let sys_pcm = sys_cap.map(|a| a.stop()).unwrap_or_default();
        let mic_pcm = mic_cap.map(|m| m.stop()).unwrap_or_default();
        let pcm16 = if !sys_pcm.is_empty() && !mic_pcm.is_empty() {
            mix_pcm16_stereo(&sys_pcm, &mic_pcm)
        } else if !sys_pcm.is_empty() {
            sys_pcm
        } else {
            mic_pcm
        };
        let raw_mp4_path = clip
            .raw_mp4_path
            .ok_or_else(|| "no video frames captured".to_string())?;
        if clip.frame_count == 0 {
            let _ = std::fs::remove_file(&raw_mp4_path);
            return Err("no frames captured".into());
        }
        let duration_secs = clip.duration_secs.max(elapsed_secs.min(0.5)).max(0.1);
        let achieved_fps = ((clip.frame_count as f64 / duration_secs).round() as u32)
            .clamp(1, clip.fps.max(1));
        let has_audio = !pcm16.is_empty();
        let raw_str = raw_mp4_path.to_string_lossy().to_string();
        let poster_str = clip
            .poster_path
            .as_ref()
            .map(|p| p.to_string_lossy().to_string());
        let buf = CompletedRecordingBuffer {
            width: clip.width,
            height: clip.height,
            fps: achieved_fps,
            duration_secs,
            raw_mp4_path,
            pcm16_stereo_48k: pcm16,
            preview_path,
            poster_path: clip.poster_path,
            last_exported_path: Mutex::new(None),
            click_ripple_captured: click_ripple,
            keystroke_hud_captured: keystroke_hud,
        };
        let payload = RecordingFinishedPayload {
            recording_id: gen_id,
            path: raw_str,
            poster_path: poster_str,
            preview_ready: true,
            width: buf.width,
            height: buf.height,
            fps: buf.fps,
            duration_secs,
            has_audio,
            click_ripple,
            keystroke_hud,
        };
        Ok::<(CompletedRecordingBuffer, RecordingFinishedPayload, bool), String>((
            buf,
            payload,
            has_audio,
        ))
    })
    .await
    .map_err(|e| e.to_string())??;

    let buf_arc = Arc::new(buffer);
    // Clean up previous temporary raw/preview/poster files on disk.
    if let Some(prev) = lock_unpoisoned(&state.completed_recording).replace(Arc::clone(&buf_arc)) {
        let _ = std::fs::remove_file(&prev.raw_mp4_path);
        let _ = std::fs::remove_file(&prev.preview_path);
        if let Some(ref pp) = prev.poster_path {
            let _ = std::fs::remove_file(pp);
        }
    }
    *lock_unpoisoned(&state.last_recording_info) = Some(finished.clone());

    // 3. Open & focus pre-warmed Stage 3 Studio IMMEDIATELY with playable raw-<uid>.mp4 already ready!
    let _ = windows_pool::open_recorder_studio_window(&app);
    let _ = app.emit("screenmind://recording-finished", &finished);

    let ret_path = finished.path.clone();

    // 4. If audio was captured, perform ultra-fast zero-reencode H.264 stream copy + AAC mux in background (< 80ms)
    //    so Stage 3 playback gets sound too without ever blocking the Studio popup.
    if needs_audio_mux {
        let app_bg = app.clone();
        let raw_in = buf_arc.raw_mp4_path.clone();
        let preview_out = buf_arc.preview_path.clone();
        tokio::task::spawn_blocking(move || {
            let muxed = mux_mp4_video_with_pcm16_audio(
                &raw_in,
                &buf_arc.pcm16_stereo_48k,
                &preview_out,
            );
            if muxed.is_ok() {
                if let Some(st) = app_bg.try_state::<AppState>() {
                    if st.recording_gen.load(Ordering::SeqCst) == gen_id {
                        let p_str = preview_out.to_string_lossy().to_string();
                        if let Some(ref mut info) = *lock_unpoisoned(&st.last_recording_info) {
                            if info.recording_id == gen_id {
                                info.path = p_str.clone();
                                info.preview_ready = true;
                            }
                        }
                        let _ = app_bg.emit(
                            "screenmind://recording-preview-ready",
                            serde_json::json!({
                                "recordingId": gen_id,
                                "path": p_str,
                            }),
                        );
                        return;
                    }
                }
                let _ = std::fs::remove_file(&preview_out);
            }
        });
    }

    Ok(ret_path)
}

#[tauri::command]
async fn export_recorded_clip(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    req: ExportRecordedClipRequest,
) -> Result<Option<String>, String> {
    let buffer = lock_unpoisoned(&state.completed_recording)
        .as_ref()
        .map(Arc::clone)
        .ok_or_else(|| "当前没有可导出的录制缓存，请先录制一段视频".to_string())?;

    let is_gif = req.format.eq_ignore_ascii_case("gif");
    let (ext, filter_name, filter_pattern) = match req.format.as_str() {
        "gif" => ("gif", "GIF 动图 (*.gif)", "*.gif"),
        "mov" => ("mov", "QuickTime 视频 (*.mov)", "*.mov"),
        _ => ("mp4", "MP4 视频 (*.mp4)", "*.mp4"),
    };

    let profile = std::env::var_os("USERPROFILE")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir);
    let default_dir = state
        .settings
        .lock()
        .unwrap()
        .resolved_export_dir(ExportCategory::Recording, &profile);
    let default_target = win32_shell::unique_export_path(&default_dir, "ScreenMind-Recording", ext);
    let suggested = default_target
        .file_name()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| format!("ScreenMind-Recording.{ext}"));

    let dest_path = if req.export_mode.as_deref() == Some("save_as") {
        let dir_clone = default_dir.clone();
        let name_clone = suggested.clone();
        let picked = tokio::task::spawn_blocking(move || {
            win32_shell::show_save_file_dialog(
                Some(&dir_clone),
                &name_clone,
                filter_name,
                filter_pattern,
                ext,
            )
        })
        .await
        .map_err(|e| e.to_string())?;
        let Some(p) = picked else {
            return Ok(None);
        };
        p
    } else {
        std::fs::create_dir_all(&default_dir).map_err(|e| e.to_string())?;
        default_target
    };

    let timeline = req.segments.and_then(|segs| {
        if segs.is_empty() {
            None
        } else {
            Some(TimelineDocument {
                total_duration_secs: buffer.duration_secs,
                segments: segs
                    .into_iter()
                    .map(|s| TimelineSegment {
                        id: s.id,
                        start_secs: s.start_sec,
                        end_secs: s.end_sec,
                        excluded: s.excluded,
                    })
                    .collect(),
            })
        }
    });

    let beautify = parse_beautify_options(req.backdrop.as_deref(), req.padding_px);
    let rate = req.rate.unwrap_or(1.0).clamp(0.5, 4.0);
    let include_audio = req.include_audio.unwrap_or(true);
    let out_fps = req.fps.unwrap_or(buffer.fps).clamp(1, 60);
    let vid_format = match req.format.as_str() {
        "mp4_hevc" => VideoExportFormat::Mp4Hevc,
        "mov" => VideoExportFormat::Mov,
        _ => VideoExportFormat::Mp4H264,
    };
    let quality = match req.quality.as_deref() {
        Some("original") => VideoQualityPreset::Original,
        Some("compact") => VideoQualityPreset::Compact,
        _ => VideoQualityPreset::Standard,
    };
    let gif_opts = GifExportOptions {
        fps: req.fps.unwrap_or(15).clamp(1, 30),
        scale_percent: req.gif_scale.unwrap_or(100),
        palette_colors: req.gif_palette.unwrap_or(256),
        loop_forever: req.gif_loop_forever.unwrap_or(true),
        dedup_static_frames: req.gif_dedup.unwrap_or(true),
    };

    let out_clone = dest_path.clone();
    let exported_bytes = tokio::task::spawn_blocking(move || -> Result<u64, String> {
        if is_gif {
            let stats: GifExportStats = export_gif_from_source_mp4(
                &buffer.raw_mp4_path,
                buffer.width,
                buffer.height,
                buffer.fps,
                beautify.as_ref(),
                timeline.as_ref(),
                rate,
                &gif_opts,
                &out_clone,
            )?;
            Ok(stats.file_size_bytes)
        } else {
            export_video_from_source_mp4(
                &buffer.raw_mp4_path,
                &buffer.pcm16_stereo_48k,
                buffer.width,
                buffer.height,
                buffer.fps,
                out_fps,
                vid_format,
                quality,
                include_audio,
                beautify.as_ref(),
                timeline.as_ref(),
                rate,
                &out_clone,
            )
        }
    })
    .await
    .map_err(|e| e.to_string())??;

    let path_str = dest_path.to_string_lossy().to_string();
    if let Some(buf) = lock_unpoisoned(&state.completed_recording).as_ref() {
        *lock_unpoisoned(&buf.last_exported_path) = Some(dest_path.clone());
    }
    let summary = format!(
        "{} · {:.1} MB",
        ext.to_uppercase(),
        exported_bytes as f64 / 1_000_000.0
    );
    if let Ok(item_id) =
        state
            .clipboard
            .ingest_file_entry(&state.store, &path_str, &summary, "ScreenMind")
    {
        let _ = app.emit("clipboard-updated", item_id);
    }
    Ok(Some(path_str))
}

#[tauri::command]
async fn extract_recording_frame(
    state: State<'_, AppState>,
    timestamp_secs: f64,
    backdrop: Option<String>,
    padding_px: Option<u32>,
) -> Result<String, String> {
    let buf = lock_unpoisoned(&state.completed_recording)
        .as_ref()
        .map(Arc::clone)
        .ok_or_else(|| "当前没有可截帧的录制缓存".to_string())?;
    let beautify = parse_beautify_options(backdrop.as_deref(), padding_px);
    let out_path = state
        .app_data
        .join("media")
        .join("captures")
        .join(format!("frame-{}.png", Uuid::new_v4().simple()));
    tokio::task::spawn_blocking(move || {
        extract_frame_from_mp4_to_png(
            &buf.raw_mp4_path,
            timestamp_secs,
            beautify.as_ref(),
            &out_path,
        )
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
fn discard_recording(
    state: State<'_, AppState>,
    mode: String,
) -> Result<Option<String>, String> {
    if mode == "exported" {
        let guard = lock_unpoisoned(&state.completed_recording);
        let Some(buf) = guard.as_ref() else {
            return Ok(None);
        };
        let Some(exported) = lock_unpoisoned(&buf.last_exported_path).take() else {
            return Ok(None);
        };
        let s = exported.to_string_lossy().to_string();
        win32_shell::move_to_recycle_bin(&exported)?;
        return Ok(Some(s));
    }
    state.recording_gen.fetch_add(1, Ordering::SeqCst);
    let prev = lock_unpoisoned(&state.completed_recording).take();
    *lock_unpoisoned(&state.last_recording_info) = None;
    if let Some(buf) = prev {
        let p = buf.raw_mp4_path.to_string_lossy().to_string();
        if buf.raw_mp4_path.exists() {
            let _ = win32_shell::move_to_recycle_bin(&buf.raw_mp4_path);
        }
        if buf.preview_path.exists() {
            let _ = std::fs::remove_file(&buf.preview_path);
        }
        if let Some(ref pp) = buf.poster_path {
            let _ = std::fs::remove_file(pp);
        }
        return Ok(Some(p));
    }
    Ok(None)
}

#[tauri::command]
fn minimize_main_window(app: tauri::AppHandle) {
    if let Some(win) = app.get_webview_window("main") {
        let _ = win.minimize();
    }
}

#[tauri::command]
fn restore_main_window(app: tauri::AppHandle) {
    if let Some(win) = app.get_webview_window("main") {
        let _ = win.show();
        let _ = win.unminimize();
        let _ = win.set_focus();
    }
}

#[tauri::command]
fn quit_app(app: tauri::AppHandle) {
    shutdown_app(&app);
    app.exit(0);
}

// MARK: - Multi-HWND Floating Window Pool (ALL async fn to avoid Tauri 2 Windows WebView2 main-thread deadlock!)

#[tauri::command]
async fn open_selection_overlay(
    app: tauri::AppHandle,
    mode: Option<String>,
    hide_ocr_split: Option<bool>,
) -> Result<SelectionReadyPayload, String> {
    let m = mode.as_deref().unwrap_or("capture");
    let should_hide_split = hide_ocr_split.unwrap_or(m == "ocr");
    windows_pool::open_selection_overlay_with_options(&app, m, should_hide_split)
}

#[tauri::command]
async fn complete_ocr_selection(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    image_path: String,
    focus_ai: bool,
) -> Result<String, String> {
    if let Some(ov) = app.get_webview_window("selection-overlay") {
        let _ = ov.hide();
    }
    state
        .reopen_ocr_split_on_cancel
        .store(false, Ordering::SeqCst);

    let (merge_breaks, auto_copy) = {
        let s = lock_unpoisoned(&state.settings);
        (s.merge_ocr_line_breaks_by_default, s.auto_copy_after_ocr)
    };
    let resolved = resolve_app_media_path(&state.app_data, &image_path);
    let path_str = resolved.to_string_lossy().to_string();

    let ocr_res = tokio::task::spawn_blocking(move || -> Result<OcrResult, String> {
        let bytes = std::fs::read(&resolved).map_err(|e| e.to_string())?;
        recognize_png_bytes(&bytes, None).map_err(|e| e.to_string())
    })
    .await
    .map_err(|e| e.to_string())?;

    let mut text = ocr_res.map(|r| r.text).unwrap_or_default();
    if merge_breaks && !text.trim().is_empty() {
        text = screenmind_ocr::merge_paragraph_line_breaks(&text);
    }

    if let Ok(png_bytes) = std::fs::read(&path_str) {
        if let Ok(id) = state.clipboard.ingest_image_bytes(
            &state.store,
            &png_bytes,
            "ScreenMind",
            if text.trim().is_empty() {
                None
            } else {
                Some(text.clone())
            },
        ) {
            let _ = app.emit("clipboard-updated", id);
        }
    }
    if !focus_ai && auto_copy && !text.trim().is_empty() {
        let _ = write_clipboard_text(&text);
    }

    windows_pool::open_ocr_split_window(
        &app,
        Some(SplitHandoffPayload {
            image_path: Some(path_str),
            ocr_text: text.clone(),
            prompt: None,
            messages: Vec::new(),
            focus_ai: Some(focus_ai),
        }),
    )?;
    Ok(text)
}

#[tauri::command]
async fn notify_selection_cancelled(app: tauri::AppHandle) {
    if let Some(state) = app.try_state::<AppState>() {
        if state
            .reopen_ocr_split_on_cancel
            .swap(false, Ordering::SeqCst)
        {
            let _ = windows_pool::open_ocr_split_window(&app, None);
        }
    }
}

#[tauri::command]
async fn toggle_clipboard_panel(app: tauri::AppHandle) -> Result<(), String> {
    windows_pool::toggle_clipboard_panel(&app)
}

#[tauri::command]
async fn open_active_window_ai(app: tauri::AppHandle) -> Result<ActiveWindowReadyPayload, String> {
    windows_pool::open_active_window_ai(&app)
}

#[tauri::command]
fn save_base64_png_temp(state: State<'_, AppState>, png_base64: String) -> Result<String, String> {
    use base64::Engine as _;
    let stripped = png_base64
        .split_once(",")
        .map(|(_, b)| b)
        .unwrap_or(png_base64.as_str());
    let bytes = base64::engine::general_purpose::STANDARD
        .decode(stripped.trim())
        .map_err(|e| format!("PNG base64 解码失败: {e}"))?;
    let path = save_capture_png(&state.app_data, &bytes)?;
    Ok(path.to_string_lossy().to_string())
}

#[tauri::command]
fn ingest_capture_to_clipboard(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    image_path: String,
    ocr_text: Option<String>,
    copy_image_to_system: Option<bool>,
) -> Result<(), String> {
    let resolved = resolve_app_media_path(&state.app_data, &image_path);
    let png_bytes = std::fs::read(&resolved).map_err(|e| format!("读取截图文件失败: {e}"))?;
    if copy_image_to_system.unwrap_or(false) {
        write_clipboard_image_png(&png_bytes)?;
    }
    let id = state
        .clipboard
        .ingest_image_bytes(&state.store, &png_bytes, "ScreenMind", ocr_text)
        .map_err(|e| e.to_string())?;
    let _ = app.emit("clipboard-updated", id);
    Ok(())
}

fn probe_image_dimensions_bytes(bytes: &[u8]) -> Option<(u32, u32)> {
    // PNG
    if bytes.len() >= 24 && &bytes[0..8] == b"\x89PNG\r\n\x1a\n" {
        let w = u32::from_be_bytes([bytes[16], bytes[17], bytes[18], bytes[19]]);
        let h = u32::from_be_bytes([bytes[20], bytes[21], bytes[22], bytes[23]]);
        if w > 0 && h > 0 {
            return Some((w, h));
        }
    }
    // BMP
    if bytes.len() >= 26 && &bytes[0..2] == b"BM" {
        let w = i32::from_le_bytes([bytes[18], bytes[19], bytes[20], bytes[21]]).unsigned_abs();
        let h = i32::from_le_bytes([bytes[22], bytes[23], bytes[24], bytes[25]]).unsigned_abs();
        if w > 0 && h > 0 {
            return Some((w, h));
        }
    }
    // JPEG SOF0 / SOF1 / SOF2
    if bytes.len() >= 4 && bytes[0] == 0xFF && bytes[1] == 0xD8 {
        let mut i = 2usize;
        while i + 9 < bytes.len() {
            if bytes[i] != 0xFF {
                i += 1;
                continue;
            }
            let marker = bytes[i + 1];
            i += 2;
            if marker == 0xD9 || marker == 0xDA {
                break;
            }
            if (0xD0..=0xD7).contains(&marker) || marker == 0x01 {
                continue;
            }
            if i + 2 > bytes.len() {
                break;
            }
            let seg_len = u16::from_be_bytes([bytes[i], bytes[i + 1]]) as usize;
            if matches!(marker, 0xC0 | 0xC1 | 0xC2 | 0xC3) && i + 7 < bytes.len() {
                let h = u16::from_be_bytes([bytes[i + 3], bytes[i + 4]]) as u32;
                let w = u16::from_be_bytes([bytes[i + 5], bytes[i + 6]]) as u32;
                if w > 0 && h > 0 {
                    return Some((w, h));
                }
            }
            if seg_len < 2 {
                break;
            }
            i += seg_len;
        }
    }
    // WebP (RIFF....WEBP)
    if bytes.len() >= 30 && &bytes[0..4] == b"RIFF" && &bytes[8..12] == b"WEBP" {
        if &bytes[12..16] == b"VP8X" {
            let w = 1 + (bytes[24] as u32 | ((bytes[25] as u32) << 8) | ((bytes[26] as u32) << 16));
            let h = 1 + (bytes[27] as u32 | ((bytes[28] as u32) << 8) | ((bytes[29] as u32) << 16));
            return Some((w, h));
        }
        if &bytes[12..16] == b"VP8 " && bytes.len() >= 30 {
            let w = (u16::from_le_bytes([bytes[26], bytes[27]]) & 0x3FFF) as u32;
            let h = (u16::from_le_bytes([bytes[28], bytes[29]]) & 0x3FFF) as u32;
            if w > 0 && h > 0 {
                return Some((w, h));
            }
        }
        if &bytes[12..16] == b"VP8L" && bytes.len() >= 25 {
            let bits = u32::from_le_bytes([bytes[21], bytes[22], bytes[23], bytes[24]]);
            let w = (bits & 0x3FFF) + 1;
            let h = ((bits >> 14) & 0x3FFF) + 1;
            return Some((w, h));
        }
    }
    None
}

#[tauri::command]
fn get_image_dimensions(path: String) -> Result<(u32, u32), String> {
    let bytes = std::fs::read(&path).map_err(|e| e.to_string())?;
    if let Some(dims) = probe_image_dimensions_bytes(&bytes) {
        return Ok(dims);
    }
    if let Ok(reader) = png::Decoder::new(std::io::Cursor::new(&bytes)).read_info() {
        let info = reader.info();
        return Ok((info.width, info.height));
    }
    Ok((0, 0))
}

#[tauri::command]
async fn create_pin_window(
    app: tauri::AppHandle,
    image_path: String,
    x: Option<i32>,
    y: Option<i32>,
    width: u32,
    height: u32,
) -> Result<String, String> {
    windows_pool::create_pin_window(&app, image_path, x, y, width, height)
}

#[tauri::command]
async fn update_pin_window(
    app: tauri::AppHandle,
    label: String,
    width: Option<u32>,
    height: Option<u32>,
    always_on_top: Option<bool>,
    shadow: Option<bool>,
    group_name: Option<String>,
    anchor_mode: Option<String>,
) -> Result<(), String> {
    windows_pool::update_pin_window(
        &app,
        &label,
        width,
        height,
        always_on_top,
        shadow,
        group_name,
        anchor_mode,
    )
}

#[tauri::command]
async fn set_pin_group_visibility(
    app: tauri::AppHandle,
    group_name: String,
    visible: bool,
) -> usize {
    windows_pool::set_pin_group_visibility(&app, &group_name, visible)
}

#[tauri::command]
async fn list_pin_groups(app: tauri::AppHandle) -> Vec<String> {
    windows_pool::list_pin_groups(&app)
}

#[tauri::command]
async fn toggle_all_pins(app: tauri::AppHandle) -> bool {
    windows_pool::toggle_all_pins(&app)
}

#[tauri::command]
async fn set_pin_click_through(app: tauri::AppHandle, label: String, enabled: bool) -> Result<(), String> {
    windows_pool::set_pin_click_through(&app, &label, enabled)
}

#[tauri::command]
fn prewarm_pin_native_zoom(
    image_path: String,
    rotation: i32,
    flip_h: bool,
    flip_v: bool,
    grayscale: bool,
) {
    win32_pin_zoom::prewarm_pin_native_zoom(image_path, rotation, flip_h, flip_v, grayscale);
}

#[tauri::command]
#[allow(clippy::too_many_arguments)]
async fn start_pin_native_zoom(
    app: tauri::AppHandle,
    label: String,
    image_path: String,
    rotation: i32,
    flip_h: bool,
    flip_v: bool,
    grayscale: bool,
    fit_w: f64,
    fit_h: f64,
    initial_zoom: f64,
    delta_y: f64,
    opacity: f64,
    shadow_enabled: bool,
) -> Result<bool, String> {
    tokio::task::spawn_blocking(move || {
        win32_pin_zoom::start_or_wheel_pin_native_zoom(
            app,
            label,
            image_path,
            rotation,
            flip_h,
            flip_v,
            grayscale,
            fit_w,
            fit_h,
            initial_zoom,
            delta_y,
            opacity,
            shadow_enabled,
        )
    })
    .await
    .map_err(|e| e.to_string())?
}

#[tauri::command]
fn finish_pin_native_zoom(label: String, force: Option<bool>) {
    win32_pin_zoom::finish_pin_native_zoom(label, force.unwrap_or(false));
}

#[tauri::command]
async fn close_pin_window(app: tauri::AppHandle, label: String) -> Result<(), String> {
    win32_pin_zoom::finish_pin_native_zoom(label.clone(), true);
    windows_pool::close_pin_window(&app, &label)
}

#[tauri::command]
async fn open_scroll_overlay_windows(
    app: tauri::AppHandle,
    x: i32,
    y: i32,
    width: u32,
    height: u32,
) -> Result<(), String> {
    windows_pool::open_scroll_overlay_windows(&app, x, y, width, height)
}

#[tauri::command]
async fn close_scroll_overlay_windows(app: tauri::AppHandle) {
    windows_pool::close_scroll_overlay_windows(&app);
}

#[tauri::command]
async fn open_recorder_hud(app: tauri::AppHandle) -> Result<(), String> {
    windows_pool::open_recorder_hud(&app)
}

#[tauri::command]
async fn close_recorder_hud(app: tauri::AppHandle) {
    windows_pool::close_recorder_hud(&app)
}

#[tauri::command]
async fn expand_active_ai_to_split(
    app: tauri::AppHandle,
    payload: SplitHandoffPayload,
) -> Result<(), String> {
    windows_pool::expand_active_ai_to_split(&app, payload)
}

#[tauri::command]
async fn open_settings_window(app: tauri::AppHandle, tab: Option<String>) -> Result<(), String> {
    windows_pool::open_settings_window(&app, tab.as_deref())
}

#[tauri::command]
async fn sync_window_min_size(
    window: tauri::WebviewWindow,
    min_width: f64,
    min_height: f64,
    ensure_at_least: Option<bool>,
) -> Result<(), String> {
    windows_pool::sync_window_min_size(
        &window,
        min_width,
        min_height,
        ensure_at_least.unwrap_or(true),
    )
}

#[tauri::command]
async fn toggle_window_maximize(window: tauri::WebviewWindow) -> Result<bool, String> {
    windows_pool::toggle_window_maximize_work_area(&window)
}

#[tauri::command]
async fn is_window_maximized_state(window: tauri::WebviewWindow) -> Result<bool, String> {
    Ok(window.is_maximized().unwrap_or(false)
        || windows_pool::is_work_area_maximized(window.label()))
}

#[tauri::command]
async fn open_ocr_split_window(
    app: tauri::AppHandle,
    payload: Option<SplitHandoffPayload>,
) -> Result<(), String> {
    windows_pool::open_ocr_split_window(&app, payload)
}

#[tauri::command]
async fn open_recorder_studio_window(app: tauri::AppHandle) -> Result<(), String> {
    windows_pool::open_recorder_studio_window(&app)
}

#[tauri::command]
async fn hide_tray_popover(app: tauri::AppHandle) {
    windows_pool::hide_tray_popover(&app);
}

#[tauri::command]
async fn trigger_repeat_last_capture(app: tauri::AppHandle) -> Result<(), String> {
    let rect = app
        .try_state::<AppState>()
        .and_then(|s| *lock_unpoisoned(&s.last_capture_rect));
    if let Some((x, y, w, h)) = rect {
        if let Ok(img) = capture_region_rgba(x, y, w as i32, h as i32) {
            if let Ok(png) = encode_rgba_to_png(&img.data, img.width, img.height) {
                if let Some(st) = app.try_state::<AppState>() {
                    if let Ok(p) = save_capture_png(&st.app_data, &png) {
                        let scale = win32_window::monitor_work_area_and_scale_at(x + w as i32 / 2, y + h as i32 / 2)
                            .map(|m| m.scale)
                            .unwrap_or(1.0)
                            .clamp(1.0, 4.0);
                        let lw = ((w as f64) / scale).round().max(80.0) as u32;
                        let lh = ((h as f64) / scale).round().max(60.0) as u32;
                        let _ = write_clipboard_image_png(&png);
                        if let Ok(id) = st.clipboard.ingest_image_bytes(&st.store, &png, "ScreenMind", None) {
                            let _ = app.emit("clipboard-updated", id);
                        }
                        let _ = windows_pool::create_pin_window(
                            &app,
                            p.to_string_lossy().to_string(),
                            Some(x),
                            Some(y),
                            lw,
                            lh,
                        );
                        return Ok(());
                    }
                }
            }
        }
    }
    let _ = windows_pool::open_selection_overlay(&app, "capture")?;
    Ok(())
}

#[tauri::command]
fn save_last_capture_rect(state: State<'_, AppState>, x: i32, y: i32, width: u32, height: u32) {
    *lock_unpoisoned(&state.last_capture_rect) = Some((x, y, width, height));
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let _single_instance = match win32_window::acquire_single_instance_mutex() {
        Some(guard) => guard,
        None => return,
    };

    let app_data = std::env::var_os("LOCALAPPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir)
        .join("ScreenMind");
    let settings_path = app_data.join("settings.json");
    let initial_settings = AppSettings::load_from_file(&settings_path);
    let store = SqliteStore::open(&app_data)
        .unwrap_or_else(|_| SqliteStore::open_in_memory().expect("in-memory sqlite"));
    let _ = store.sweep_orphaned_clipboard_media(std::time::Duration::from_secs(30));
    sweep_stale_temp_media(app_data.clone());

    let secrets: Arc<dyn SecretStorage> = {
        #[cfg(windows)]
        {
            Arc::new(WindowsCredentialStore::default())
        }
        #[cfg(not(windows))]
        {
            Arc::new(screenmind_core::MemorySecretStore::default())
        }
    };
    let capabilities = win32_window::detect_capabilities();

    let app = tauri::Builder::default()
        .setup(move |app| {
            let is_en = matches!(initial_settings.language, AppLanguage::En);
            let popover_item = MenuItem::with_id(app, "popover", if is_en { "Control Center" } else { "控制中心" }, true, None::<&str>)?;
            let settings_item = MenuItem::with_id(app, "settings", if is_en { "Preferences…" } else { "偏好设置…" }, true, None::<&str>)?;
            let quit_item = MenuItem::with_id(app, "quit", if is_en { "Quit" } else { "退出" }, true, None::<&str>)?;
            let menu = Menu::with_items(app, &[&popover_item, &settings_item, &quit_item])?;

            let icon_theme = if initial_settings.sync_icon_with_theme {
                initial_settings.theme
            } else {
                AppTheme::AppleMonochrome
            };
            let tray_icon_img = Image::new_owned(
                render_theme_icon_rgba(icon_theme, initial_settings.logo_style, 32),
                32,
                32,
            );

            let tray = TrayIconBuilder::new()
                .icon(tray_icon_img)
                .menu(&menu)
                .show_menu_on_left_click(false)
                .tooltip("ScreenMind")
                .on_menu_event(|app, event| match event.id.as_ref() {
                    "popover" => {
                        let _ = windows_pool::toggle_tray_popover(app);
                    }
                    "settings" => {
                        let _ = windows_pool::open_settings_window(app, None);
                    }
                    "quit" => {
                        shutdown_app(app);
                        app.exit(0);
                    }
                    _ => {}
                })
                .on_tray_icon_event(|tray, event| match event {
                    TrayIconEvent::Click {
                        button: MouseButton::Left,
                        button_state: MouseButtonState::Down,
                        ..
                    } => {
                        windows_pool::note_tray_click_down(tray.app_handle());
                    }
                    TrayIconEvent::Click {
                        button: MouseButton::Left,
                        button_state: MouseButtonState::Up,
                        position,
                        ..
                    } => {
                        let _ = windows_pool::handle_tray_click_up(
                            tray.app_handle(),
                            position.x.round() as i32,
                            position.y.round() as i32,
                        );
                    }
                    _ => {}
                })
                .build(app)?;

            let hk_handle = app.handle().clone();
            let hotkeys = HotkeyService::start(
                app.handle().clone(),
                resolved_bindings(&initial_settings),
                Arc::new(move |action| {
                    let app_h = hk_handle.clone();
                    match action {
                        HotkeyAction::CaptureArea => {
                            let _ = windows_pool::open_selection_overlay(&app_h, "capture");
                        }
                        HotkeyAction::OcrArea => {
                            let _ = windows_pool::open_selection_overlay(&app_h, "ocr");
                        }
                        HotkeyAction::RecordScreen => {
                            let is_rec = app_h
                                .try_state::<AppState>()
                                .map(|s| lock_unpoisoned(&s.recording).is_some())
                                .unwrap_or(false);
                            if is_rec {
                                let app_stop = app_h.clone();
                                tauri::async_runtime::spawn(async move {
                                    if let Some(st) = app_stop.try_state::<AppState>() {
                                        let _ = stop_and_export_recording(app_stop.clone(), st, Some("mp4".into()), None, None).await;
                                    }
                                });
                            } else {
                                let _ = windows_pool::open_selection_overlay(&app_h, "record");
                            }
                        }
                        HotkeyAction::ClipboardHistory => {
                            let _ = windows_pool::toggle_clipboard_panel(&app_h);
                        }
                        HotkeyAction::AskActiveWindow => {
                            let _ = windows_pool::open_active_window_ai(&app_h);
                        }
                        HotkeyAction::TogglePins => {
                            let _ = windows_pool::toggle_all_pins(&app_h);
                        }
                        HotkeyAction::RepeatLastCapture => {
                            let rect = app_h
                                .try_state::<AppState>()
                                .and_then(|s| *lock_unpoisoned(&s.last_capture_rect));
                            if let Some((x, y, w, h)) = rect {
                                if let Ok(img) = capture_region_rgba(x, y, w as i32, h as i32) {
                                    if let Ok(png) = encode_rgba_to_png(&img.data, img.width, img.height) {
                                        if let Some(st) = app_h.try_state::<AppState>() {
                                            if let Ok(p) = save_capture_png(&st.app_data, &png) {
                                                let scale = win32_window::monitor_work_area_and_scale_at(
                                                    x + w as i32 / 2,
                                                    y + h as i32 / 2,
                                                )
                                                .map(|m| m.scale)
                                                .unwrap_or(1.0)
                                                .clamp(1.0, 4.0);
                                                let lw = ((w as f64) / scale).round().max(80.0) as u32;
                                                let lh = ((h as f64) / scale).round().max(60.0) as u32;
                                                let _ = write_clipboard_image_png(&png);
                                                if let Ok(id) = st.clipboard.ingest_image_bytes(&st.store, &png, "ScreenMind", None) {
                                                    let _ = app_h.emit("clipboard-updated", id);
                                                }
                                                let _ = windows_pool::create_pin_window(
                                                    &app_h,
                                                    p.to_string_lossy().to_string(),
                                                    Some(x),
                                                    Some(y),
                                                    lw,
                                                    lh,
                                                );
                                            }
                                        }
                                    }
                                }
                            } else {
                                let _ = windows_pool::open_selection_overlay(&app_h, "capture");
                            }
                        }
                        HotkeyAction::ColorPicker => {
                            let _ = windows_pool::open_selection_overlay(&app_h, "colorPicker");
                        }
                    }
                }),
            );

            let app_handle_cb = app.handle().clone();
            let clipboard = ClipboardService::start(
                store.clone(),
                initial_settings.ignored_process_names.clone(),
                initial_settings.clipboard_background_image_ocr,
                Arc::new(move |id| {
                    let _ = app_handle_cb.emit("clipboard-updated", id);
                }),
            );
            clipboard.update_retention(
                initial_settings.clipboard_retention_days,
                initial_settings.clipboard_max_items,
            );

            let state = AppState {
                app_data: app_data.clone(),
                settings: Mutex::new(initial_settings.clone()),
                settings_path: settings_path.clone(),
                store: store.clone(),
                secrets: Arc::clone(&secrets),
                capabilities: capabilities.clone(),
                hotkeys,
                clipboard,
                recording: Mutex::new(None),
                recording_started_at: Mutex::new(None),
                recording_paused: AtomicBool::new(false),
                recording_audio: Mutex::new(None),
                recording_mic: Mutex::new(None),
                recording_hooks: Mutex::new(None),
                recording_config: Mutex::new(None),
                completed_recording: Mutex::new(None),
                recording_gen: AtomicU64::new(0),
                recording_live_brush: AtomicBool::new(false),
                voice: Mutex::new(None),
                search_broker: WebSearchBroker::default(),
                ai_cancels: Arc::new(Mutex::new(HashMap::new())),
                ai_cancel_gen: AtomicU64::new(0),
                mcp_approvals: Mutex::new(HashMap::new()),
                session_allowed_mcp_tools: Mutex::new(HashSet::new()),
                pins: Mutex::new(Vec::new()),
                pin_groups: Mutex::new(HashMap::new()),
                click_through_pins: Mutex::new(Vec::new()),
                pins_visible: AtomicBool::new(true),
                last_capture_rect: Mutex::new(None),
                last_selection_payload: Mutex::new(None),
                last_active_window_payload: Mutex::new(None),
                last_split_payload: Mutex::new(None),
                last_long_image_context: Mutex::new(None),
                scroll_session: Mutex::new(None),
                last_recording_info: Mutex::new(None),
                reopen_ocr_split_on_cancel: AtomicBool::new(false),
                tray_popover_last_show: Mutex::new(None),
                tray_popover_last_blur: Mutex::new(None),
                tray_popover_closing_on_click: AtomicBool::new(false),
                tray_popover_show_gen: AtomicU64::new(0),
                shutting_down: AtomicBool::new(false),
                tray: Mutex::new(Some(tray)),
                #[cfg(windows)]
                _job: win32_window::ChildProcessJob::new().ok(),
            };

            app.manage(state);

            if let Some(win) = app.get_webview_window("main") {
                let _ = win.set_background_color(Some(tauri::window::Color(0, 0, 0, 0)));
                let _ = win.set_shadow(false);
                windows_pool::normalize_webview_zoom(&win);
                let win_icon_img = Image::new_owned(
                    render_taskbar_icon_rgba(icon_theme, initial_settings.logo_style, 64),
                    64,
                    64,
                );
                let _ = win.set_icon(win_icon_img);
                #[cfg(windows)]
                if let Ok(hwnd) = win.hwnd() {
                    win32_window::apply_window_backdrop(
                        hwnd.0 as isize,
                        initial_settings.theme.is_glass(),
                        initial_settings.theme.is_dark_surface(),
                    );
                }
            }
            // Pre-warm the tray Control Center hidden so the app starts cleanly in the system tray
            // and opens only when the user clicks the tray icon (and hides immediately on outside click).
            let _ = windows_pool::prewarm_tray_popover_hidden(app.handle());
            Ok(())
        })
        .on_page_load(|webview, payload| {
            if matches!(payload.event(), tauri::webview::PageLoadEvent::Finished) {
                #[cfg(windows)]
                {
                    let ts = win32_window::windows_text_scale_factor();
                    if ts > 1.01 {
                        let _ = webview.set_zoom(1.0 / ts);
                    }
                }
                #[cfg(not(windows))]
                let _ = webview;
            }
        })
        .on_window_event(|window, event| {
            match event {
                tauri::WindowEvent::CloseRequested { api, .. } => {
                    let label = window.label();
                    if label == "main" {
                        if let Some(state) = window.app_handle().try_state::<AppState>() {
                            // Never leak background WASAPI mic test capture when Settings closes.
                            let _ = lock_unpoisoned(&state.voice).take();
                        }
                    }
                    if matches!(
                        label,
                        "main"
                            | "tray-popover"
                            | "ocr-split"
                            | "recorder-studio"
                            | "long-image-studio"
                            | "clipboard-panel"
                            | "active-window-ai"
                            | "selection-overlay"
                    ) {
                        api.prevent_close();
                        let _ = window.hide();
                    }
                }
                tauri::WindowEvent::Destroyed => {
                    let label = window.label();
                    if label.starts_with("pin-") && label != "pin-ct-exit" {
                        win32_pin_zoom::finish_pin_native_zoom(label.to_string(), true);
                        windows_pool::cleanup_destroyed_pin(window.app_handle(), label);
                    }
                }
                tauri::WindowEvent::Resized(_) | tauri::WindowEvent::ScaleFactorChanged { .. } => {
                    let label = window.label();
                    if matches!(
                        label,
                        "main"
                            | "tray-popover"
                            | "ocr-split"
                            | "recorder-studio"
                            | "long-image-studio"
                            | "clipboard-panel"
                            | "active-window-ai"
                    ) {
                        #[cfg(windows)]
                        if let Some(state) = window.app_handle().try_state::<AppState>() {
                            let is_glass = lock_unpoisoned(&state.settings).theme.is_glass();
                            if let Ok(hwnd) = window.hwnd() {
                                win32_window::sync_window_rounded_region(hwnd.0 as isize, is_glass);
                            }
                        }
                    }
                }
                tauri::WindowEvent::Focused(false) if window.label() == "tray-popover" => {
                    if let Some(state) = window.app_handle().try_state::<AppState>() {
                        let recently_shown = lock_unpoisoned(&state.tray_popover_last_show)
                            .map(|t| t.elapsed() < std::time::Duration::from_millis(200))
                            .unwrap_or(false);
                        if !recently_shown && window.is_visible().unwrap_or(false) {
                            state.tray_popover_show_gen.fetch_add(1, Ordering::SeqCst);
                            *lock_unpoisoned(&state.tray_popover_last_blur) =
                                Some(std::time::Instant::now());
                            let _ = window.hide();
                        }
                    }
                }
                _ => {}
            }
        })
        .invoke_handler(tauri::generate_handler![
            get_bootstrap_info,
            get_tray_status,
            exit_all_click_through_pins,
            open_long_image_studio_window,
            get_long_image_context,
            apply_long_image_writeback,
            get_last_selection_payload,
            get_last_active_window_payload,
            get_last_split_payload,
            get_last_recording_info,
            get_settings,
            save_settings,
            get_hotkey_conflicts,
            set_hotkeys_suspended,
            get_capabilities,
            resolve_export_directory,
            pick_export_directory,
            reset_export_directory,
            export_payload,
            reveal_in_explorer,
            open_external_url,
            move_to_recycle_bin,
            pick_local_file,
            read_local_text_file,
            get_app_data_dir,
            save_secret,
            has_secret,
            delete_secret,
            list_monitors,
            list_visible_windows,
            capture_region_png,
            capture_virtual_screen,
            capture_frontmost_window,
            sample_eyedropper,
            compute_long_image_cuts,
            compute_smart_split_cuts,
            export_long_image_pdf,
            export_long_image_slices,
            start_scroll_capture,
            set_scroll_capture_options,
            reset_scroll_capture,
            finish_scroll_capture,
            list_ocr_languages,
            run_ocr_on_file,
            get_onnx_model_status,
            delete_onnx_model_cmd,
            download_onnx_model,
            merge_ocr_line_breaks,
            clean_ocr_whitespace,
            search_clipboard_items,
            set_clipboard_item_pinned,
            delete_clipboard_item,
            clear_unpinned_clipboard,
            clear_all_clipboard,
            prune_clipboard_now,
            write_text_to_clipboard,
            write_image_to_clipboard,
            write_files_to_clipboard,
            read_clipboard_image_temp,
            extract_app_icon,
            list_running_processes,
            paste_clipboard_item,
            build_clipboard_ai_context,
            list_ai_prompts,
            upsert_ai_prompt,
            delete_ai_prompt,
            list_ai_conversations,
            load_ai_conversation,
            save_ai_conversation,
            set_ai_conversation_pinned,
            delete_ai_conversation,
            list_selection_search_engines,
            cancel_ai_stream,
            respond_mcp_approval,
            ai_agent_chat,
            ai_vlm_enhance_ocr,
            ai_translate_text,
            list_ai_models,
            test_ai_connectivity,
            list_mcp_servers,
            save_mcp_server,
            toggle_mcp_server_state,
            delete_mcp_server,
            confirm_mcp_json_import,
            probe_mcp_server_cmd,
            start_mcp_oauth_flow,
            preview_mcp_import,
            create_oauth_pkce,
            get_web_search_extract_script,
            run_web_search,
            test_web_search_engine,
            list_audio_input_devices_cmd,
            start_voice_input,
            get_voice_rms,
            stop_voice_test,
            stop_voice_and_transcribe,
            estimate_recording_size,
            start_screen_recording,
            get_recording_live_status,
            pause_screen_recording,
            resume_screen_recording,
            restart_screen_recording,
            toggle_recorder_live_brush,
            clear_recorder_live_strokes,
            stop_and_export_recording,
            export_recorded_clip,
            extract_recording_frame,
            discard_recording,
            minimize_main_window,
            restore_main_window,
            quit_app,
            open_selection_overlay,
            complete_ocr_selection,
            notify_selection_cancelled,
            toggle_clipboard_panel,
            open_active_window_ai,
            save_base64_png_temp,
            ingest_capture_to_clipboard,
            get_image_dimensions,
            create_pin_window,
            update_pin_window,
            prewarm_pin_native_zoom,
            start_pin_native_zoom,
            finish_pin_native_zoom,
            set_pin_group_visibility,
            list_pin_groups,
            toggle_all_pins,
            set_pin_click_through,
            close_pin_window,
            open_recorder_hud,
            close_recorder_hud,
            open_scroll_overlay_windows,
            close_scroll_overlay_windows,
            expand_active_ai_to_split,
            open_settings_window,
            sync_window_min_size,
            toggle_window_maximize,
            is_window_maximized_state,
            open_ocr_split_window,
            open_recorder_studio_window,
            hide_tray_popover,
            trigger_repeat_last_capture,
            save_last_capture_rect,
        ])
        .build(tauri::generate_context!())
        .expect("error while building ScreenMind Windows");

    app.run(|app_handle, event| {
        if let tauri::RunEvent::Exit = event {
            shutdown_app(app_handle);
        }
    });
}

fn resolve_mcp_tool<'a>(
    servers: &'a [McpServerRecord],
    requested: &str,
) -> Option<(&'a McpServerRecord, &'a str)> {
    let req = requested.trim();
    if req.is_empty() {
        return None;
    }
    // 1. Exact bare tool name match
    for srv in servers {
        if let Some(tl) = srv
            .tools
            .iter()
            .find(|t| !srv.disabled_tools.contains(&t.name) && t.name == req)
        {
            return Some((srv, tl.name.as_str()));
        }
    }
    // 2. Standard `mcp__<server>__<tool>` namespace (with `-`/`_` normalization on server name)
    if let Some(rest) = req.strip_prefix("mcp__") {
        if let Some((srv_part, tool_part)) = rest.split_once("__") {
            let norm_srv = srv_part.replace('-', "_").to_ascii_lowercase();
            for srv in servers {
                let candidate_srv = srv.name.replace('-', "_").to_ascii_lowercase();
                if candidate_srv == norm_srv {
                    if let Some(tl) = srv
                        .tools
                        .iter()
                        .find(|t| !srv.disabled_tools.contains(&t.name) && t.name == tool_part)
                    {
                        return Some((srv, tl.name.as_str()));
                    }
                }
            }
            // Fallback: unambiguous tool name across enabled servers
            for srv in servers {
                if let Some(tl) = srv
                    .tools
                    .iter()
                    .find(|t| !srv.disabled_tools.contains(&t.name) && t.name == tool_part)
                {
                    return Some((srv, tl.name.as_str()));
                }
            }
        }
    }
    // 3. `<server>/<tool>` or `<server>.<tool>` namespace
    for sep in ['/', '.'] {
        if let Some((srv_part, tool_part)) = req.split_once(sep) {
            let norm_srv = srv_part.replace('-', "_").to_ascii_lowercase();
            for srv in servers {
                if srv.name.replace('-', "_").to_ascii_lowercase() == norm_srv {
                    if let Some(tl) = srv
                        .tools
                        .iter()
                        .find(|t| !srv.disabled_tools.contains(&t.name) && t.name == tool_part)
                    {
                        return Some((srv, tl.name.as_str()));
                    }
                }
            }
        }
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resolves_bare_and_namespaced_mcp_tool_names() {
        use screenmind_ai::mcp::{McpToolInfo, McpTransportKind};
        let srv = McpServerRecord {
            id: "qa-mock".into(),
            name: "qa-mock".into(),
            transport: McpTransportKind::StreamableHttp,
            endpoint_or_command: "http://127.0.0.1:18923/mcp".into(),
            args: Vec::new(),
            public_env: HashMap::new(),
            secret_env_keys: Vec::new(),
            public_headers: HashMap::new(),
            secret_header_keys: Vec::new(),
            auth_mode: "none".into(),
            enabled: true,
            disabled_tools: vec!["blocked_tool".into()],
            status: "connected".into(),
            last_error: None,
            latency_ms: None,
            last_verified_at: None,
            tools: vec![
                McpToolInfo {
                    name: "create_demo_note".into(),
                    description: "write".into(),
                    read_only_hint: Some(false),
                    destructive_hint: Some(true),
                    is_mutating: true,
                },
                McpToolInfo {
                    name: "blocked_tool".into(),
                    description: "disabled".into(),
                    read_only_hint: Some(true),
                    destructive_hint: Some(false),
                    is_mutating: false,
                },
            ],
        };
        let list = [srv];
        assert_eq!(resolve_mcp_tool(&list, "create_demo_note").map(|(_, t)| t), Some("create_demo_note"));
        assert_eq!(resolve_mcp_tool(&list, "mcp__qa-mock__create_demo_note").map(|(_, t)| t), Some("create_demo_note"));
        assert_eq!(resolve_mcp_tool(&list, "mcp__qa_mock__create_demo_note").map(|(_, t)| t), Some("create_demo_note"));
        assert_eq!(resolve_mcp_tool(&list, "qa-mock/create_demo_note").map(|(_, t)| t), Some("create_demo_note"));
        assert!(resolve_mcp_tool(&list, "mcp__qa-mock__blocked_tool").is_none());
    }

    #[test]
    fn resolves_relative_clipboard_media_paths_against_app_data() {
        let root = std::path::PathBuf::from(r"C:\Temp\ScreenMindTest");
        let rel = resolve_app_media_path(&root, "media/clipboard/abc.png");
        assert_eq!(rel, root.join("media/clipboard/abc.png"));
        let abs = resolve_app_media_path(&root, r"C:\Other\img.png");
        assert_eq!(abs, std::path::PathBuf::from(r"C:\Other\img.png"));
    }

    #[test]
    fn unified_search_order_honors_user_priority_and_vertical_routing() {
        let mut s = AppSettings::default();
        // Put tavily first and disable bing
        for e in &mut s.unified_search_engines {
            if e.id == "bing" {
                e.enabled = false;
            }
            if e.id == "tavily" {
                e.enabled = true;
            }
        }
        let tav_pos = s.unified_search_engines.iter().position(|e| e.id == "tavily").unwrap();
        let tav = s.unified_search_engines.remove(tav_pos);
        s.unified_search_engines.insert(0, tav);

        let order = WebSearchBroker::resolve_unified_order("rust tauri", &s);
        assert_eq!(order[0], "tavily");
        assert!(!order.contains(&"bing".to_string()));

        let zhihu_order = WebSearchBroker::resolve_unified_order("知乎 Rust 异步", &s);
        assert_eq!(zhihu_order[0], "zhihu");
    }

    #[test]
    fn ai_cancel_guard_only_removes_matching_generation() {
        let cancels: Arc<Mutex<HashMap<String, (u64, Arc<AtomicBool>, Arc<tokio::sync::Notify>)>>> =
            Arc::new(Mutex::new(HashMap::new()));
        let gen_counter = AtomicU64::new(0);

        let g1 = gen_counter.fetch_add(1, Ordering::SeqCst) + 1;
        let f1 = Arc::new(AtomicBool::new(false));
        let n1 = Arc::new(tokio::sync::Notify::new());
        cancels.lock().unwrap().insert("split".into(), (g1, f1.clone(), n1));
        let guard1 = AiCancelGuard {
            map: cancels.clone(),
            stream_id: "split".into(),
            gen_id: g1,
        };

        // Second stream replaces generation for "split"
        let g2 = gen_counter.fetch_add(1, Ordering::SeqCst) + 1;
        let f2 = Arc::new(AtomicBool::new(false));
        let n2 = Arc::new(tokio::sync::Notify::new());
        cancels.lock().unwrap().insert("split".into(), (g2, f2.clone(), n2));

        // Dropping old guard1 must NOT remove new stream g2
        drop(guard1);
        let guard = cancels.lock().unwrap();
        let entry = guard.get("split").expect("new stream generation must remain");
        assert_eq!(entry.0, g2);
        assert!(Arc::ptr_eq(&entry.1, &f2));
    }

    #[cfg(feature = "custom-protocol")]
    #[test]
    fn custom_protocol_embeds_frontend_index_html() {
        use tauri::utils::assets::AssetKey;
        let ctx: tauri::Context<tauri::Wry> = tauri::generate_context!();
        let asset = ctx.assets().get(&AssetKey::from("index.html"));
        assert!(
            asset.is_some(),
            "expected index.html to be embedded in Release binary via custom-protocol"
        );
    }
}
