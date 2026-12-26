pub mod hotkeys_win32;
pub mod icon_renderer;
pub mod web_search_worker;
pub mod win32_window;
pub mod windows_pool;

use hotkeys_win32::HotkeyService;
use icon_renderer::{render_taskbar_icon_rgba, render_theme_icon_rgba};
use screenmind_capture::{
    capture_win32::{
        capture_frontmost_window_png, capture_region_rgba, capture_virtual_screen_png,
        encode_rgba_to_png, enumerate_monitors, enumerate_visible_windows, sample_pixel_and_loupe,
        LoupeSample, MonitorInfo,
    },
    compute_equal_split_cuts, DetectedWindow,
};
use screenmind_clipboard::{
    build_ai_context_from_clipboard,
    win32_clipboard::{
        paste_text_to_target, write_clipboard_text, AutoPasteOutcome, ClipboardService,
    },
};
use screenmind_core::{
    AppLanguage, AppLogoStyle, AppSettings, AppTheme, ExportCategory, HotkeyAction,
    HotkeyConflict, KeyCombo, SecretKey, SecretStorage, ThemePalette, WindowsCredentialStore,
    APP_NAME, APP_VERSION,
};
use screenmind_ocr::{
    builtin_selection_search_engines, default_onnx_model_dir, delete_onnx_model,
    inspect_onnx_model,
    windows_ocr::{list_installed_ocr_languages, recognize_png_bytes},
    OcrResult, OnnxModelStatus, SelectionSearchEngine,
};
use screenmind_ai::{
    mcp::{generate_oauth_pkce, preview_mcp_json_import, McpServerPreview, OAuthPkcePair},
    providers::{build_translation_prompt, fetch_models, stream_chat, ChatMessageInput, ChatRequestSpec},
    voice_win32::{transcribe_whisper_wav, VoiceRecorder},
    web_search::{extract_script_for_engine, SearchResultItem},
};
use web_search_worker::WebSearchBroker;
use screenmind_recorder::{
    audio_wasapi::WasapiLoopbackCapture,
    capture_loop::RecordingSession,
    estimate_output_bytes,
    export::{
        export_av_to_mp4_mf, export_frames_to_gif, export_frames_to_mp4_mf,
        generate_synthetic_frames, GifExportStats,
    },
    FrameBeautifyBackdrop, FrameBeautifyOptions,
};
use screenmind_storage::{AiPromptTemplate, ClipboardFilterKind, ClipboardRecord, SqliteStore};
use serde::Serialize;
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::atomic::AtomicBool;
use std::sync::{Arc, Mutex};
use tauri::{
    image::Image,
    menu::{Menu, MenuItem},
    tray::{MouseButton, MouseButtonState, TrayIcon, TrayIconBuilder, TrayIconEvent},
    Emitter, Manager, State,
};
use uuid::Uuid;
use win32_window::WindowsCapabilities;
use windows_pool::{ActiveWindowReadyPayload, SelectionReadyPayload, SplitHandoffPayload};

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
    pub voice: Mutex<Option<VoiceRecorder>>,
    pub search_broker: WebSearchBroker,
    pub pins: Mutex<Vec<String>>,
    pub click_through_pins: Mutex<Vec<String>>,
    pub pins_visible: AtomicBool,
    pub last_capture_rect: Mutex<Option<(i32, i32, u32, u32)>>,
    pub last_selection_payload: Mutex<Option<SelectionReadyPayload>>,
    pub last_active_window_payload: Mutex<Option<ActiveWindowReadyPayload>>,
    pub last_split_payload: Mutex<Option<SplitHandoffPayload>>,
    pub last_recording_info: Mutex<Option<RecordingFinishedPayload>>,
    pub tray_popover_last_show: Mutex<Option<std::time::Instant>>,
    pub tray_popover_last_blur: Mutex<Option<std::time::Instant>>,
    pub tray_popover_closing_on_click: AtomicBool,
    pub tray_popover_show_gen: std::sync::atomic::AtomicU64,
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
    pub path: String,
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub duration_secs: f64,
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
    pub click_through_count: usize,
    pub is_recording: bool,
    pub is_recording_paused: bool,
    pub recording_elapsed_secs: u64,
    pub active_window_title: String,
}

#[tauri::command]
fn get_tray_status(state: State<'_, AppState>) -> TrayStatusSnapshot {
    let pin_count = state.pins.lock().unwrap().len();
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
async fn open_long_image_studio_window(app: tauri::AppHandle) -> Result<(), String> {
    windows_pool::open_long_image_studio_window(&app)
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
    *state.settings.lock().unwrap() = next.clone();
    let _ = app.emit("screenmind://settings-changed", &next);
    Ok(conflicts)
}

#[tauri::command]
fn get_hotkey_conflicts(state: State<'_, AppState>) -> Vec<HotkeyConflict> {
    state.hotkeys.current_conflicts()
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
        _ => Err(format!("unknown secret namespace: {namespace}")),
    }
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

// MARK: - OCR & Opt-in ONNX Model Lifecycle

#[tauri::command]
fn list_ocr_languages() -> Vec<String> {
    list_installed_ocr_languages()
}

#[tauri::command]
async fn run_ocr_on_file(path: String, lang_tag: Option<String>) -> Result<OcrResult, String> {
    let bytes = std::fs::read(&path).map_err(|e| e.to_string())?;
    tokio::task::spawn_blocking(move || {
        recognize_png_bytes(&bytes, lang_tag.as_deref()).map_err(|e| e.to_string())
    })
    .await
    .map_err(|e| e.to_string())?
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
fn search_clipboard_items(
    state: State<'_, AppState>,
    query: String,
    filter: ClipboardFilterKind,
    sort_by_added: bool,
    limit: usize,
) -> Result<Vec<ClipboardRecord>, String> {
    state
        .store
        .search_clipboard(&query, filter, sort_by_added, limit)
        .map_err(|e| e.to_string())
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
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn clear_unpinned_clipboard(state: State<'_, AppState>) -> Result<usize, String> {
    state
        .store
        .clear_unpinned_clipboard()
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn write_text_to_clipboard(text: String) -> Result<(), String> {
    write_clipboard_text(&text)
}

#[tauri::command]
fn paste_clipboard_item(
    state: State<'_, AppState>,
    text: String,
    id: Option<String>,
) -> Result<AutoPasteOutcome, String> {
    if let Some(ref item_id) = id {
        let _ = state.store.record_clipboard_usage(item_id);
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
fn list_selection_search_engines() -> Vec<SelectionSearchEngine> {
    builtin_selection_search_engines()
}

// MARK: - AI Streaming, Translation, MCP & Web Search

#[tauri::command]
async fn ai_stream_chat(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    provider_id: String,
    base_url: String,
    model: String,
    messages: Vec<ChatMessageInput>,
    system_prompt: Option<String>,
) -> Result<(String, String), String> {
    let api_key = state
        .secrets
        .read(&SecretKey::AiProviderApiKey(provider_id.clone()))
        .ok()
        .flatten();
    let spec = ChatRequestSpec {
        provider_id,
        base_url,
        api_key,
        model,
        messages,
        system_prompt,
        stream: true,
        temperature: None,
    };
    stream_chat(&spec, |delta| {
        let _ = app.emit("ai-stream-delta", delta);
    })
    .await
    .map_err(|e| e.to_string())
}

#[tauri::command]
async fn ai_translate_text(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    provider_id: String,
    base_url: String,
    model: String,
    target_lang: String,
    style: String,
    source_text: String,
) -> Result<String, String> {
    let (sys, user) = build_translation_prompt(&target_lang, &style, &source_text);
    let (full, _) = ai_stream_chat(
        app,
        state,
        provider_id,
        base_url,
        model,
        vec![ChatMessageInput {
            role: "user".into(),
            content: user,
        }],
        Some(sys),
    )
    .await?;
    Ok(full)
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
    fetch_models(&provider_id, &base_url, api_key.as_deref())
        .await
        .map_err(|e| e.to_string())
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
    let settings = state.settings.lock().unwrap().clone();
    Ok(state.search_broker.execute_order(&app, &query, &settings).await)
}

#[tauri::command]
fn submit_web_search_results(state: State<'_, AppState>, items: Vec<SearchResultItem>) {
    state.search_broker.submit(items);
}

// MARK: - Voice Input (WASAPI 16kHz WAV + Whisper)

#[tauri::command]
fn start_voice_input(state: State<'_, AppState>, silence_secs: Option<f32>) -> Result<(), String> {
    let mut slot = state.voice.lock().unwrap();
    if slot.is_some() {
        return Err("voice capture already running".into());
    }
    *slot = Some(VoiceRecorder::start(silence_secs.unwrap_or(2.5)));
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
    let (base_url, model, locale) = {
        let s = state.settings.lock().unwrap();
        (
            s.voice_whisper_base_url.clone(),
            s.voice_whisper_model_name.clone(),
            s.voice_input_locale_id.clone(),
        )
    };
    let api_key = state
        .secrets
        .read(&SecretKey::VoiceApiKey)
        .ok()
        .flatten()
        .or_else(|| {
            let pid = state.settings.lock().unwrap().default_ai_provider_id.clone();
            state.secrets.read(&SecretKey::AiProviderApiKey(pid)).ok().flatten()
        });
    let capture = tokio::task::spawn_blocking(move || recorder.stop())
        .await
        .map_err(|e| e.to_string())?;
    if capture.wav_bytes.len() <= 44 {
        return Ok(String::new());
    }
    let lang = locale.split('-').next().map(str::to_string);
    transcribe_whisper_wav(&base_url, api_key.as_deref(), &model, lang.as_deref(), capture.wav_bytes).await
}

// MARK: - Recorder Studio Export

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
fn start_screen_recording(
    state: State<'_, AppState>,
    x: i32,
    y: i32,
    width: u32,
    height: u32,
    fps: u32,
) -> Result<(u32, u32, u32), String> {
    let mut slot = state.recording.lock().unwrap();
    if slot.is_some() {
        return Err("recording already in progress".into());
    }
    let session = RecordingSession::start_region(x, y, width, height, fps);
    let dims = session.dimensions();
    *slot = Some(session);
    *state.recording_started_at.lock().unwrap() = Some(std::time::Instant::now());
    state.recording_paused.store(false, std::sync::atomic::Ordering::Relaxed);
    if state.settings.lock().unwrap().capture_system_audio_by_default {
        *state.recording_audio.lock().unwrap() = Some(WasapiLoopbackCapture::start());
    }
    Ok(dims)
}

#[tauri::command]
fn pause_screen_recording(state: State<'_, AppState>) -> bool {
    if let Some(sess) = state.recording.lock().unwrap().as_ref() {
        sess.pause();
        state.recording_paused.store(true, std::sync::atomic::Ordering::Relaxed);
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
        true
    } else {
        false
    }
}

#[tauri::command]
async fn stop_and_export_recording(
    app: tauri::AppHandle,
    state: State<'_, AppState>,
    format: String,
    rate: Option<f64>,
    backdrop: Option<String>,
) -> Result<String, String> {
    let session = state
        .recording
        .lock()
        .unwrap()
        .take()
        .ok_or_else(|| "no active recording session".to_string())?;
    let elapsed_secs = state
        .recording_started_at
        .lock()
        .unwrap()
        .take()
        .map(|s| s.elapsed().as_secs_f64())
        .unwrap_or(1.0);
    state.recording_paused.store(false, std::sync::atomic::Ordering::Relaxed);
    let audio_cap = state.recording_audio.lock().unwrap().take();
    let profile = std::env::var_os("USERPROFILE")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir);
    let out_dir = state
        .settings
        .lock()
        .unwrap()
        .resolved_export_dir(ExportCategory::Recording, &profile);
    let file_name = format!(
        "ScreenMind-{}.{}",
        Uuid::new_v4().simple(),
        if format == "gif" { "gif" } else { "mp4" }
    );
    let out_path = out_dir.join(file_name);
    let beautify_opts = backdrop.as_deref().and_then(|b| match b {
        "soft_gray" => Some(FrameBeautifyOptions {
            backdrop: FrameBeautifyBackdrop::SoftGray,
            padding_px: 24,
            corner_radius_px: 12,
            shadow_enabled: true,
        }),
        "obsidian" => Some(FrameBeautifyOptions {
            backdrop: FrameBeautifyBackdrop::Obsidian,
            padding_px: 24,
            corner_radius_px: 12,
            shadow_enabled: true,
        }),
        "warm_apricot" => Some(FrameBeautifyOptions {
            backdrop: FrameBeautifyBackdrop::WarmApricot,
            padding_px: 24,
            corner_radius_px: 12,
            shadow_enabled: true,
        }),
        _ => None,
    });
    let speed = rate.unwrap_or(1.0);
    let finished = tokio::task::spawn_blocking(move || {
        let clip = session.stop();
        let pcm16 = audio_cap.map(|a| a.stop()).unwrap_or_default();
        if clip.frames_rgba.is_empty() {
            return Err("no frames captured".into());
        }
        let duration_secs = (clip.frames_rgba.len() as f64 / clip.fps.max(1) as f64).max(elapsed_secs.min(0.5));
        let path = if format == "gif" {
            let stats: GifExportStats = export_frames_to_gif(
                &clip.frames_rgba,
                clip.width.min(u16::MAX as u32) as u16,
                clip.height.min(u16::MAX as u32) as u16,
                clip.fps,
                &out_path,
            )?;
            stats.path
        } else {
            let _bytes = export_av_to_mp4_mf(
                &clip.frames_rgba,
                &pcm16,
                clip.width,
                clip.height,
                clip.fps,
                beautify_opts.as_ref(),
                None,
                speed,
                &out_path,
            )?;
            out_path.to_string_lossy().to_string()
        };
        Ok::<RecordingFinishedPayload, String>(RecordingFinishedPayload {
            path,
            width: clip.width,
            height: clip.height,
            fps: clip.fps,
            duration_secs,
        })
    })
    .await
    .map_err(|e| e.to_string())??;
    *state.last_recording_info.lock().unwrap() = Some(finished.clone());
    let _ = app.emit("screenmind://recording-finished", &finished);
    Ok(finished.path)
}

#[tauri::command]
async fn export_demo_recording(
    state: State<'_, AppState>,
    format: String,
    fps: u32,
) -> Result<String, String> {
    let profile = std::env::var_os("USERPROFILE")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir);
    let out_dir = state
        .settings
        .lock()
        .unwrap()
        .resolved_export_dir(ExportCategory::Recording, &profile);
    let file_name = format!(
        "ScreenMind-{}.{}",
        Uuid::new_v4().simple(),
        if format == "gif" { "gif" } else { "mp4" }
    );
    let out_path = out_dir.join(file_name);
    tokio::task::spawn_blocking(move || {
        let frames = generate_synthetic_frames(160, 120, 8);
        if format == "gif" {
            let stats: GifExportStats = export_frames_to_gif(&frames, 160, 120, fps, &out_path)?;
            Ok(stats.path)
        } else {
            let _bytes = export_frames_to_mp4_mf(&frames, 160, 120, fps, &out_path)?;
            Ok(out_path.to_string_lossy().to_string())
        }
    })
    .await
    .map_err(|e| e.to_string())?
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
    app.exit(0);
}

// MARK: - Multi-HWND Floating Window Pool (ALL async fn to avoid Tauri 2 Windows WebView2 main-thread deadlock!)

#[tauri::command]
async fn open_selection_overlay(
    app: tauri::AppHandle,
    mode: Option<String>,
) -> Result<SelectionReadyPayload, String> {
    windows_pool::open_selection_overlay(&app, mode.as_deref().unwrap_or("capture"))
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
async fn toggle_all_pins(app: tauri::AppHandle) -> bool {
    windows_pool::toggle_all_pins(&app)
}

#[tauri::command]
async fn set_pin_click_through(app: tauri::AppHandle, label: String, enabled: bool) -> Result<(), String> {
    windows_pool::set_pin_click_through(&app, &label, enabled)
}

#[tauri::command]
async fn close_pin_window(app: tauri::AppHandle, label: String) -> Result<(), String> {
    windows_pool::close_pin_window(&app, &label)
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
        .and_then(|s| *s.last_capture_rect.lock().unwrap());
    if let Some((x, y, w, h)) = rect {
        if let Ok(img) = capture_region_rgba(x, y, w as i32, h as i32) {
            if let Ok(png) = encode_rgba_to_png(&img.data, img.width, img.height) {
                if let Some(st) = app.try_state::<AppState>() {
                    if let Ok(p) = save_capture_png(&st.app_data, &png) {
                        let _ = windows_pool::create_pin_window(
                            &app,
                            p.to_string_lossy().to_string(),
                            Some(x),
                            Some(y),
                            w,
                            h,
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
    *state.last_capture_rect.lock().unwrap() = Some((x, y, width, height));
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

    tauri::Builder::default()
        .setup(move |app| {
            let popover_item = MenuItem::with_id(app, "popover", "控制中心", true, None::<&str>)?;
            let settings_item = MenuItem::with_id(app, "settings", "偏好设置…", true, None::<&str>)?;
            let quit_item = MenuItem::with_id(app, "quit", "退出", true, None::<&str>)?;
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
                            let _ = windows_pool::open_selection_overlay(&app_h, "record");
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
                                .and_then(|s| *s.last_capture_rect.lock().unwrap());
                            if let Some((x, y, w, h)) = rect {
                                if let Ok(img) = capture_region_rgba(x, y, w as i32, h as i32) {
                                    if let Ok(png) = encode_rgba_to_png(&img.data, img.width, img.height) {
                                        if let Some(st) = app_h.try_state::<AppState>() {
                                            if let Ok(p) = save_capture_png(&st.app_data, &png) {
                                                let _ = windows_pool::create_pin_window(
                                                    &app_h,
                                                    p.to_string_lossy().to_string(),
                                                    Some(x),
                                                    Some(y),
                                                    w,
                                                    h,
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
                voice: Mutex::new(None),
                search_broker: WebSearchBroker::default(),
                pins: Mutex::new(Vec::new()),
                click_through_pins: Mutex::new(Vec::new()),
                pins_visible: AtomicBool::new(true),
                last_capture_rect: Mutex::new(None),
                last_selection_payload: Mutex::new(None),
                last_active_window_payload: Mutex::new(None),
                last_split_payload: Mutex::new(None),
                last_recording_info: Mutex::new(None),
                tray_popover_last_show: Mutex::new(None),
                tray_popover_last_blur: Mutex::new(None),
                tray_popover_closing_on_click: AtomicBool::new(false),
                tray_popover_show_gen: std::sync::atomic::AtomicU64::new(0),
                tray: Mutex::new(Some(tray)),
                #[cfg(windows)]
                _job: win32_window::ChildProcessJob::new().ok(),
            };

            app.manage(state);

            if let Some(win) = app.get_webview_window("main") {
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
                tauri::WindowEvent::Focused(false) if window.label() == "tray-popover" => {
                    if let Some(state) = window.app_handle().try_state::<AppState>() {
                        let recently_shown = state
                            .tray_popover_last_show
                            .lock()
                            .unwrap()
                            .map(|t| t.elapsed() < std::time::Duration::from_millis(200))
                            .unwrap_or(false);
                        if !recently_shown && window.is_visible().unwrap_or(false) {
                            *state.tray_popover_last_blur.lock().unwrap() =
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
            get_last_selection_payload,
            get_last_active_window_payload,
            get_last_split_payload,
            get_last_recording_info,
            get_settings,
            save_settings,
            get_hotkey_conflicts,
            get_capabilities,
            resolve_export_directory,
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
            list_ocr_languages,
            run_ocr_on_file,
            get_onnx_model_status,
            delete_onnx_model_cmd,
            download_onnx_model,
            search_clipboard_items,
            set_clipboard_item_pinned,
            delete_clipboard_item,
            clear_unpinned_clipboard,
            write_text_to_clipboard,
            paste_clipboard_item,
            build_clipboard_ai_context,
            list_ai_prompts,
            list_selection_search_engines,
            ai_stream_chat,
            ai_translate_text,
            list_ai_models,
            preview_mcp_import,
            create_oauth_pkce,
            get_web_search_extract_script,
            run_web_search,
            submit_web_search_results,
            start_voice_input,
            get_voice_rms,
            stop_voice_and_transcribe,
            estimate_recording_size,
            start_screen_recording,
            pause_screen_recording,
            resume_screen_recording,
            stop_and_export_recording,
            export_demo_recording,
            minimize_main_window,
            restore_main_window,
            quit_app,
            open_selection_overlay,
            toggle_clipboard_panel,
            open_active_window_ai,
            create_pin_window,
            toggle_all_pins,
            set_pin_click_through,
            close_pin_window,
            open_recorder_hud,
            close_recorder_hud,
            expand_active_ai_to_split,
            open_settings_window,
            open_ocr_split_window,
            open_recorder_studio_window,
            hide_tray_popover,
            trigger_repeat_last_capture,
            save_last_capture_rect,
        ])
        .run(tauri::generate_context!())
        .expect("error while running ScreenMind Windows");
}

#[cfg(test)]
mod tests {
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
