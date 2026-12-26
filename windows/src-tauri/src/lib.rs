pub mod hotkeys_win32;
pub mod icon_renderer;
pub mod win32_window;

use hotkeys_win32::HotkeyService;
use icon_renderer::render_theme_icon_rgba;
use screenmind_core::{
    AppLanguage, AppLogoStyle, AppSettings, AppTheme, ExportCategory, HotkeyAction,
    HotkeyConflict, KeyCombo, SecretKey, SecretStorage, ThemePalette,
    WindowsCredentialStore, APP_NAME, APP_VERSION,
};
use screenmind_ocr::{builtin_selection_search_engines, SelectionSearchEngine};
use screenmind_storage::{AiPromptTemplate, ClipboardFilterKind, ClipboardRecord, SqliteStore};
use serde::Serialize;
use std::collections::HashMap;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use tauri::{
    image::Image,
    menu::{Menu, MenuItem},
    tray::{MouseButton, MouseButtonState, TrayIcon, TrayIconBuilder, TrayIconEvent},
    Manager, State,
};
use win32_window::WindowsCapabilities;

pub struct AppState {
    pub settings: Mutex<AppSettings>,
    pub settings_path: PathBuf,
    pub store: SqliteStore,
    pub secrets: Arc<dyn SecretStorage>,
    pub capabilities: WindowsCapabilities,
    pub hotkeys: HotkeyService,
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
    let rgba_64 = render_theme_icon_rgba(icon_theme, settings.logo_style, 64);
    let win_img = Image::new_owned(rgba_64, 64, 64);
    if let Some(win) = app.get_webview_window("main") {
        let _ = win.set_icon(win_img);
    }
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
    #[cfg(windows)]
    {
        if let Some(win) = app.get_webview_window("main") {
            if let Ok(hwnd) = win.hwnd() {
                win32_window::apply_window_backdrop(
                    hwnd.0 as isize,
                    next.theme.is_glass(),
                    next.theme.is_dark_surface(),
                );
            }
        }
        let _ = win32_window::set_launch_at_login(next.launch_at_login);
    }
    let conflicts = state.hotkeys.reregister_all(resolved_bindings(&next));
    *state.settings.lock().unwrap() = next;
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
fn list_ai_prompts(state: State<'_, AppState>) -> Result<Vec<AiPromptTemplate>, String> {
    state.store.list_prompts().map_err(|e| e.to_string())
}

#[tauri::command]
fn list_selection_search_engines() -> Vec<SelectionSearchEngine> {
    builtin_selection_search_engines()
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

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let app_data = std::env::var_os("LOCALAPPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(std::env::temp_dir)
        .join("ScreenMind");
    let settings_path = app_data.join("settings.json");
    let initial_settings = AppSettings::load_from_file(&settings_path);
    let store = SqliteStore::open(&app_data)
        .unwrap_or_else(|_| SqliteStore::open_in_memory().expect("in-memory sqlite"));
    let secrets: Arc<dyn SecretStorage> = {
        #[cfg(windows)]
        {
            Arc::new(WindowsCredentialStore::default())
        }
        #[cfg(not(windows))]
        {
            Arc::new(MemorySecretStore::default())
        }
    };
    let capabilities = win32_window::detect_capabilities();

    tauri::Builder::default()
        .setup(move |app| {
            let show_item = MenuItem::with_id(app, "show", "打开 ScreenMind", true, None::<&str>)?;
            let quit_item = MenuItem::with_id(app, "quit", "退出", true, None::<&str>)?;
            let menu = Menu::with_items(app, &[&show_item, &quit_item])?;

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
                .tooltip("ScreenMind")
                .on_menu_event(|app, event| match event.id.as_ref() {
                    "show" => {
                        if let Some(win) = app.get_webview_window("main") {
                            let _ = win.show();
                            let _ = win.unminimize();
                            let _ = win.set_focus();
                        }
                    }
                    "quit" => {
                        app.exit(0);
                    }
                    _ => {}
                })
                .on_tray_icon_event(|tray, event| {
                    if let TrayIconEvent::Click {
                        button: MouseButton::Left,
                        button_state: MouseButtonState::Up,
                        ..
                    } = event
                    {
                        if let Some(win) = tray.app_handle().get_webview_window("main") {
                            let _ = win.show();
                            let _ = win.unminimize();
                            let _ = win.set_focus();
                        }
                    }
                })
                .build(app)?;

            let hotkeys = HotkeyService::start(
                app.handle().clone(),
                resolved_bindings(&initial_settings),
            );

            let state = AppState {
                settings: Mutex::new(initial_settings.clone()),
                settings_path: settings_path.clone(),
                store: store.clone(),
                secrets: Arc::clone(&secrets),
                capabilities: capabilities.clone(),
                hotkeys,
                tray: Mutex::new(Some(tray)),
                #[cfg(windows)]
                _job: win32_window::ChildProcessJob::new().ok(),
            };

            app.manage(state);

            if let Some(win) = app.get_webview_window("main") {
                let win_icon_img = Image::new_owned(
                    render_theme_icon_rgba(icon_theme, initial_settings.logo_style, 64),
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
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            get_bootstrap_info,
            get_settings,
            save_settings,
            get_hotkey_conflicts,
            get_capabilities,
            resolve_export_directory,
            save_secret,
            has_secret,
            delete_secret,
            search_clipboard_items,
            list_ai_prompts,
            list_selection_search_engines,
            minimize_main_window,
            restore_main_window,
            quit_app,
        ])
        .run(tauri::generate_context!())
        .expect("error while running ScreenMind Windows");
}
