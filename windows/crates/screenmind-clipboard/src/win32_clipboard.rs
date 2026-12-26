//! Event-driven Win32 clipboard monitor (`AddClipboardFormatListener` / `WM_CLIPBOARDUPDATE`),
//! UIPI-aware `SendInput` `Ctrl+V` auto-paste, and serial background image OCR worker.

use crate::{classify_text_content, sha256_hex, should_ignore_formats, should_ignore_process};
use screenmind_ocr::windows_ocr::recognize_png_bytes;
use screenmind_storage::{ClipboardRecord, SqliteStore};
use serde::{Deserialize, Serialize};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{self, Sender};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use uuid::Uuid;

/// Pure-Rust nearest-neighbor thumbnail generator (`<= max_side` px) for clipboard image previews.
pub fn generate_thumbnail_png(png_bytes: &[u8], max_side: u32) -> Result<Vec<u8>, String> {
    let mut decoder = png::Decoder::new(std::io::Cursor::new(png_bytes));
    decoder.set_transformations(png::Transformations::EXPAND | png::Transformations::STRIP_16);
    let mut reader = decoder.read_info().map_err(|e| e.to_string())?;
    let mut buf = vec![0u8; reader.output_buffer_size()];
    let info = reader.next_frame(&mut buf).map_err(|e| e.to_string())?;
    let raw = &buf[..info.buffer_size()];
    let w = info.width.max(1);
    let h = info.height.max(1);
    let rgba: Vec<u8> = match info.color_type {
        png::ColorType::Rgba => raw.to_vec(),
        png::ColorType::Rgb => raw.chunks_exact(3).flat_map(|c| [c[0], c[1], c[2], 255]).collect(),
        png::ColorType::GrayscaleAlpha => raw.chunks_exact(2).flat_map(|c| [c[0], c[0], c[0], c[1]]).collect(),
        png::ColorType::Grayscale => raw.iter().flat_map(|&g| [g, g, g, 255]).collect(),
        other => return Err(format!("unsupported color type: {other:?}")),
    };
    let longest = w.max(h);
    if longest <= max_side.max(1) {
        return Ok(png_bytes.to_vec());
    }
    let scale = max_side.max(1) as f64 / longest as f64;
    let tw = ((w as f64 * scale).round() as u32).max(1);
    let th = ((h as f64 * scale).round() as u32).max(1);
    let mut out_rgba = vec![0u8; (tw * th * 4) as usize];
    for y in 0..th {
        let sy = ((y as u64 * h as u64) / th as u64).min(h as u64 - 1) as usize;
        for x in 0..tw {
            let sx = ((x as u64 * w as u64) / tw as u64).min(w as u64 - 1) as usize;
            let si = (sy * w as usize + sx) * 4;
            let di = (y as usize * tw as usize + x as usize) * 4;
            out_rgba[di..di + 4].copy_from_slice(&rgba[si..si + 4]);
        }
    }
    let mut out_png = Vec::new();
    {
        let mut enc = png::Encoder::new(std::io::Cursor::new(&mut out_png), tw, th);
        enc.set_color(png::ColorType::Rgba);
        enc.set_depth(png::BitDepth::Eight);
        let mut writer = enc.write_header().map_err(|e| e.to_string())?;
        writer.write_image_data(&out_rgba).map_err(|e| e.to_string())?;
    }
    Ok(out_png)
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum AutoPasteOutcome {
    Pasted,
    /// Target window is elevated (higher integrity level) or refused input; copied to clipboard only.
    CopiedOnlyUipiFallback,
    CopiedOnlyNoTarget,
}

fn now_millis() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

#[derive(Debug, Clone)]
pub enum ClipboardPayload {
    Text {
        text: String,
        formats: Vec<String>,
        source_exe: String,
        source_name: String,
    },
    ImagePng {
        png_bytes: Vec<u8>,
        width: u32,
        height: u32,
        formats: Vec<String>,
        source_exe: String,
        source_name: String,
    },
}

/// Writes UTF-16 text into the Windows clipboard cleanly.
#[cfg(windows)]
pub fn write_clipboard_text(text: &str) -> Result<(), String> {
    use windows::Win32::Foundation::{HANDLE, HWND};
    use windows::Win32::System::DataExchange::{
        CloseClipboard, EmptyClipboard, OpenClipboard, SetClipboardData,
    };
    use windows::Win32::System::Memory::{GlobalAlloc, GlobalLock, GlobalUnlock, GMEM_MOVEABLE};

    const CF_UNICODETEXT: u32 = 13;
    let wide: Vec<u16> = text.encode_utf16().chain(std::iter::once(0)).collect();
    let bytes_len = wide.len() * 2;
    unsafe {
        if OpenClipboard(HWND::default()).is_err() {
            return Err("OpenClipboard failed".into());
        }
        let _ = EmptyClipboard();
        let hmem = match GlobalAlloc(GMEM_MOVEABLE, bytes_len) {
            Ok(h) => h,
            Err(e) => {
                let _ = CloseClipboard();
                return Err(e.to_string());
            }
        };
        let ptr = GlobalLock(hmem) as *mut u16;
        if ptr.is_null() {
            let _ = CloseClipboard();
            return Err("GlobalLock returned null".into());
        }
        std::ptr::copy_nonoverlapping(wide.as_ptr(), ptr, wide.len());
        let _ = GlobalUnlock(hmem);
        let res = SetClipboardData(CF_UNICODETEXT, HANDLE(hmem.0));
        let _ = CloseClipboard();
        res.map(|_| ()).map_err(|e| e.to_string())
    }
}

#[cfg(not(windows))]
pub fn write_clipboard_text(_text: &str) -> Result<(), String> {
    Err("clipboard requires Windows".into())
}

/// Attempts to write text and paste into `target_hwnd` via `SetForegroundWindow` + `SendInput` `Ctrl+V`.
/// Gracefully reports `CopiedOnlyUipiFallback` if the target process rejects synthesized input.
#[cfg(windows)]
pub fn paste_text_to_target(text: &str, target_hwnd: Option<isize>) -> Result<AutoPasteOutcome, String> {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        SendInput, INPUT, INPUT_0, INPUT_KEYBOARD, KEYBDINPUT, KEYEVENTF_KEYUP, VK_CONTROL, VK_V,
    };
    use windows::Win32::UI::WindowsAndMessaging::SetForegroundWindow;

    write_clipboard_text(text)?;
    let Some(hwnd_raw) = target_hwnd.filter(|&h| h != 0) else {
        return Ok(AutoPasteOutcome::CopiedOnlyNoTarget);
    };
    unsafe {
        let hwnd = HWND(hwnd_raw as *mut _);
        let focused = SetForegroundWindow(hwnd).as_bool();
        if !focused {
            return Ok(AutoPasteOutcome::CopiedOnlyUipiFallback);
        }
        let inputs = [
            INPUT {
                r#type: INPUT_KEYBOARD,
                Anonymous: INPUT_0 {
                    ki: KEYBDINPUT {
                        wVk: VK_CONTROL,
                        ..Default::default()
                    },
                },
            },
            INPUT {
                r#type: INPUT_KEYBOARD,
                Anonymous: INPUT_0 {
                    ki: KEYBDINPUT {
                        wVk: VK_V,
                        ..Default::default()
                    },
                },
            },
            INPUT {
                r#type: INPUT_KEYBOARD,
                Anonymous: INPUT_0 {
                    ki: KEYBDINPUT {
                        wVk: VK_V,
                        dwFlags: KEYEVENTF_KEYUP,
                        ..Default::default()
                    },
                },
            },
            INPUT {
                r#type: INPUT_KEYBOARD,
                Anonymous: INPUT_0 {
                    ki: KEYBDINPUT {
                        wVk: VK_CONTROL,
                        dwFlags: KEYEVENTF_KEYUP,
                        ..Default::default()
                    },
                },
            },
        ];
        let sent = SendInput(&inputs, std::mem::size_of::<INPUT>() as i32);
        if sent == inputs.len() as u32 {
            Ok(AutoPasteOutcome::Pasted)
        } else {
            Ok(AutoPasteOutcome::CopiedOnlyUipiFallback)
        }
    }
}

#[cfg(not(windows))]
pub fn paste_text_to_target(
    _text: &str,
    _target_hwnd: Option<isize>,
) -> Result<AutoPasteOutcome, String> {
    Ok(AutoPasteOutcome::CopiedOnlyNoTarget)
}

#[cfg(windows)]
fn foreground_app_info() -> (String, String) {
    use windows::core::PWSTR;
    use windows::Win32::Foundation::CloseHandle;
    use windows::Win32::System::Threading::{
        OpenProcess, QueryFullProcessImageNameW, PROCESS_NAME_WIN32,
        PROCESS_QUERY_LIMITED_INFORMATION,
    };
    use windows::Win32::UI::WindowsAndMessaging::{GetForegroundWindow, GetWindowThreadProcessId};
    unsafe {
        let hwnd = GetForegroundWindow();
        if hwnd.0.is_null() {
            return (String::new(), String::new());
        }
        let mut pid = 0u32;
        GetWindowThreadProcessId(hwnd, Some(&mut pid));
        if pid == 0 {
            return (String::new(), String::new());
        }
        let Ok(proc_h) = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid) else {
            return (String::new(), String::new());
        };
        let mut buf = [0u16; 512];
        let mut size = buf.len() as u32;
        let ok = QueryFullProcessImageNameW(
            proc_h,
            PROCESS_NAME_WIN32,
            PWSTR(buf.as_mut_ptr()),
            &mut size,
        )
        .is_ok();
        let _ = CloseHandle(proc_h);
        if !ok {
            return (String::new(), String::new());
        }
        let full = String::from_utf16_lossy(&buf[..size as usize]);
        let exe = full.rsplit(['\\', '/']).next().unwrap_or(&full).to_string();
        let name = exe.strip_suffix(".exe").unwrap_or(&exe).to_string();
        (exe, name)
    }
}

#[cfg(windows)]
fn read_clipboard_payload() -> Option<ClipboardPayload> {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::System::DataExchange::{
        CloseClipboard, EnumClipboardFormats, GetClipboardData, GetClipboardFormatNameW,
        IsClipboardFormatAvailable, OpenClipboard, RegisterClipboardFormatW,
    };
    use windows::Win32::System::Memory::{GlobalLock, GlobalSize, GlobalUnlock};

    const CF_UNICODETEXT: u32 = 13;
    let (source_exe, source_name) = foreground_app_info();

    unsafe {
        if OpenClipboard(HWND::default()).is_err() {
            return None;
        }
        let mut formats = Vec::new();
        let mut fmt = EnumClipboardFormats(0);
        while fmt != 0 {
            if fmt >= 0xC000 {
                let mut name_buf = [0u16; 128];
                let len = GetClipboardFormatNameW(fmt, &mut name_buf);
                if len > 0 {
                    formats.push(String::from_utf16_lossy(&name_buf[..len as usize]));
                }
            }
            fmt = EnumClipboardFormats(fmt);
        }

        if should_ignore_formats(&formats) {
            let _ = CloseClipboard();
            return None;
        }

        let png_name: Vec<u16> = "PNG".encode_utf16().chain(std::iter::once(0)).collect();
        let cf_png = RegisterClipboardFormatW(windows::core::PCWSTR(png_name.as_ptr()));
        if cf_png != 0 && IsClipboardFormatAvailable(cf_png).is_ok() {
            if let Ok(handle) = GetClipboardData(cf_png) {
                let hglob = windows::Win32::Foundation::HGLOBAL(handle.0);
                let size = GlobalSize(hglob);
                let ptr = GlobalLock(hglob) as *const u8;
                if !ptr.is_null() && size > 8 {
                    let bytes = std::slice::from_raw_parts(ptr, size).to_vec();
                    let _ = GlobalUnlock(hglob);
                    let _ = CloseClipboard();
                    let dims = png::Decoder::new(std::io::Cursor::new(&bytes))
                        .read_info()
                        .map(|r| (r.info().width, r.info().height))
                        .unwrap_or((0, 0));
                    return Some(ClipboardPayload::ImagePng {
                        png_bytes: bytes,
                        width: dims.0,
                        height: dims.1,
                        formats,
                        source_exe,
                        source_name,
                    });
                }
                let _ = GlobalUnlock(hglob);
            }
        }

        if IsClipboardFormatAvailable(CF_UNICODETEXT).is_ok() {
            if let Ok(handle) = GetClipboardData(CF_UNICODETEXT) {
                let hglob = windows::Win32::Foundation::HGLOBAL(handle.0);
                let ptr = GlobalLock(hglob) as *const u16;
                if !ptr.is_null() {
                    let size = GlobalSize(hglob) / 2;
                    let slice = std::slice::from_raw_parts(ptr, size);
                    let len = slice.iter().position(|&c| c == 0).unwrap_or(slice.len());
                    let text = String::from_utf16_lossy(&slice[..len]);
                    let _ = GlobalUnlock(hglob);
                    let _ = CloseClipboard();
                    if !text.trim().is_empty() {
                        return Some(ClipboardPayload::Text {
                            text,
                            formats,
                            source_exe,
                            source_name,
                        });
                    }
                    return None;
                }
                let _ = GlobalUnlock(hglob);
            }
        }

        let _ = CloseClipboard();
        None
    }
}

pub struct ClipboardService {
    ignored_apps: Arc<Mutex<Vec<String>>>,
    bg_ocr_enabled: Arc<Mutex<bool>>,
    retention: Arc<Mutex<(u32, u32)>>,
    stop_flag: Arc<AtomicBool>,
    ocr_tx: Sender<(String, Vec<u8>)>,
    last_target_hwnd: Arc<Mutex<Option<isize>>>,
    #[cfg(windows)]
    listener_hwnd: Arc<Mutex<Option<isize>>>,
}

impl ClipboardService {
    /// Starts the background clipboard listener (`AddClipboardFormatListener`),
    /// `EVENT_SYSTEM_FOREGROUND` target-window tracker, serial OCR worker, and 6h retention pruner.
    pub fn start(
        store: SqliteStore,
        ignored_apps: Vec<String>,
        bg_ocr_enabled: bool,
        on_change: Arc<dyn Fn(&str) + Send + Sync>,
    ) -> Self {
        let ignored_arc = Arc::new(Mutex::new(ignored_apps));
        let ocr_arc = Arc::new(Mutex::new(bg_ocr_enabled));
        let retention_arc = Arc::new(Mutex::new((30u32, 1000u32)));
        let stop_flag = Arc::new(AtomicBool::new(false));
        let last_target = Arc::new(Mutex::new(None::<isize>));
        let (ocr_tx, ocr_rx) = mpsc::channel::<(String, Vec<u8>)>();

        // Serial background OCR worker: images never block ingestion or UI.
        let store_ocr = store.clone();
        let cb_ocr = Arc::clone(&on_change);
        thread::Builder::new()
            .name("sm-clipboard-ocr".into())
            .spawn(move || {
                while let Ok((id, png_bytes)) = ocr_rx.recv() {
                    if let Ok(res) = recognize_png_bytes(&png_bytes, None) {
                        if !res.text.trim().is_empty() {
                            let _ = store_ocr.update_clipboard_ocr_text(&id, &res.text);
                            cb_ocr(&id);
                        }
                    }
                }
            })
            .ok();

        // Background 6-hour retention pruning scheduler (protects pinned items + 30s orphan sweep).
        let store_prune = store.clone();
        let ret_clone = Arc::clone(&retention_arc);
        let stop_prune = Arc::clone(&stop_flag);
        thread::Builder::new()
            .name("sm-clipboard-pruner".into())
            .spawn(move || {
                const SIX_HOURS_SECS: u64 = 6 * 3600;
                let mut elapsed = 0u64;
                while !stop_prune.load(Ordering::Relaxed) {
                    thread::sleep(Duration::from_secs(10));
                    elapsed += 10;
                    if elapsed >= SIX_HOURS_SECS {
                        elapsed = 0;
                        let (days, max_items) = *ret_clone.lock().unwrap();
                        let _ = store_prune.prune_clipboard(days, max_items);
                        let _ = store_prune.sweep_orphaned_clipboard_media(Duration::from_secs(30));
                    }
                }
            })
            .ok();

        #[cfg(windows)]
        let listener_hwnd = Arc::new(Mutex::new(None::<isize>));

        #[cfg(windows)]
        {
            let store_l = store.clone();
            let ignored_l = Arc::clone(&ignored_arc);
            let ocr_enabled_l = Arc::clone(&ocr_arc);
            let ocr_tx_l = ocr_tx.clone();
            let cb_l = Arc::clone(&on_change);
            let hwnd_slot = Arc::clone(&listener_hwnd);
            let target_slot = Arc::clone(&last_target);
            let _ = thread::Builder::new()
                .name("sm-clipboard-listener".into())
                .spawn(move || {
                    run_win32_clipboard_loop(
                        store_l,
                        ignored_l,
                        ocr_enabled_l,
                        ocr_tx_l,
                        cb_l,
                        hwnd_slot,
                        target_slot,
                    );
                });
        }

        Self {
            ignored_apps: ignored_arc,
            bg_ocr_enabled: ocr_arc,
            retention: retention_arc,
            stop_flag,
            ocr_tx,
            last_target_hwnd: last_target,
            #[cfg(windows)]
            listener_hwnd,
        }
    }

    pub fn update_config(&self, ignored_apps: Vec<String>, bg_ocr_enabled: bool) {
        *self.ignored_apps.lock().unwrap() = ignored_apps;
        *self.bg_ocr_enabled.lock().unwrap() = bg_ocr_enabled;
    }

    pub fn update_retention(&self, retention_days: u32, max_items: u32) {
        *self.retention.lock().unwrap() = (retention_days, max_items);
    }

    pub fn record_target_hwnd(&self, hwnd: isize) {
        if hwnd != 0 {
            *self.last_target_hwnd.lock().unwrap() = Some(hwnd);
        }
    }

    pub fn last_target_hwnd(&self) -> Option<isize> {
        *self.last_target_hwnd.lock().unwrap()
    }

    pub fn enqueue_ocr(&self, item_id: String, png_bytes: Vec<u8>) {
        let _ = self.ocr_tx.send((item_id, png_bytes));
    }
}

impl Drop for ClipboardService {
    fn drop(&mut self) {
        self.stop_flag.store(true, Ordering::Relaxed);
        #[cfg(windows)]
        if let Some(raw) = *self.listener_hwnd.lock().unwrap() {
            use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
            use windows::Win32::UI::WindowsAndMessaging::{PostMessageW, WM_QUIT};
            unsafe {
                let _ = PostMessageW(HWND(raw as *mut _), WM_QUIT, WPARAM(0), LPARAM(0));
            }
        }
    }
}

#[cfg(windows)]
struct ListenerCtx {
    store: SqliteStore,
    ignored_apps: Arc<Mutex<Vec<String>>>,
    bg_ocr_enabled: Arc<Mutex<bool>>,
    ocr_tx: Sender<(String, Vec<u8>)>,
    on_change: Arc<dyn Fn(&str) + Send + Sync>,
}

#[cfg(windows)]
thread_local! {
    static LISTENER_CTX: std::cell::RefCell<Option<ListenerCtx>> = const { std::cell::RefCell::new(None) };
    static TARGET_HWND_SLOT: std::cell::RefCell<Option<Arc<Mutex<Option<isize>>>>> = const { std::cell::RefCell::new(None) };
}

#[cfg(windows)]
fn ingest_payload(ctx: &ListenerCtx, payload: ClipboardPayload) {
    let ts = now_millis();
    let ignored = ctx.ignored_apps.lock().unwrap().clone();
    match payload {
        ClipboardPayload::Text {
            text,
            formats,
            source_exe,
            source_name,
        } => {
            if should_ignore_formats(&formats) || should_ignore_process(&source_exe, &ignored) {
                return;
            }
            let hash = sha256_hex(text.as_bytes());
            let content_type = classify_text_content(&text).to_string();
            let id = Uuid::new_v4().to_string();
            let rec = ClipboardRecord {
                id: id.clone(),
                content_type,
                content_hash: hash,
                meta_summary: format!("{} chars", text.chars().count()),
                text_content: Some(text),
                ocr_text: None,
                media_path: None,
                thumb_path: None,
                source_app_id: if source_exe.is_empty() { None } else { Some(source_exe) },
                source_app_name: source_name,
                is_pinned: false,
                copy_count: 1,
                created_at: ts,
                last_used_at: ts,
            };
            if ctx.store.upsert_clipboard(&rec).is_ok() {
                (ctx.on_change)(&id);
            }
        }
        ClipboardPayload::ImagePng {
            png_bytes,
            width,
            height,
            formats,
            source_exe,
            source_name,
        } => {
            if should_ignore_formats(&formats) || should_ignore_process(&source_exe, &ignored) {
                return;
            }
            let hash = sha256_hex(&png_bytes);
            let media_pair = if !ctx.store.root_dir().as_os_str().is_empty() {
                let thumb = generate_thumbnail_png(&png_bytes, 160).unwrap_or_else(|_| png_bytes.clone());
                ctx.store.save_clipboard_media(&png_bytes, &thumb).ok()
            } else {
                None
            };
            let id = Uuid::new_v4().to_string();
            let (media_path, thumb_path) = match media_pair {
                Some((m, t)) => (Some(m), Some(t)),
                None => (None, None),
            };
            let rec = ClipboardRecord {
                id: id.clone(),
                content_type: "image".into(),
                content_hash: hash,
                text_content: None,
                ocr_text: None,
                media_path,
                thumb_path,
                source_app_id: if source_exe.is_empty() { None } else { Some(source_exe) },
                source_app_name: source_name,
                meta_summary: format!("{width}×{height}"),
                is_pinned: false,
                copy_count: 1,
                created_at: ts,
                last_used_at: ts,
            };
            if ctx.store.upsert_clipboard(&rec).is_ok() {
                (ctx.on_change)(&id);
                if *ctx.bg_ocr_enabled.lock().unwrap() {
                    let _ = ctx.ocr_tx.send((id, png_bytes));
                }
            }
        }
    }
}

#[cfg(windows)]
fn run_win32_clipboard_loop(
    store: SqliteStore,
    ignored_apps: Arc<Mutex<Vec<String>>>,
    bg_ocr_enabled: Arc<Mutex<bool>>,
    ocr_tx: Sender<(String, Vec<u8>)>,
    on_change: Arc<dyn Fn(&str) + Send + Sync>,
    hwnd_slot: Arc<Mutex<Option<isize>>>,
    target_slot: Arc<Mutex<Option<isize>>>,
) {
    use windows::core::PCWSTR;
    use windows::Win32::Foundation::{HWND, LPARAM, LRESULT, WPARAM};
    use windows::Win32::System::DataExchange::{
        AddClipboardFormatListener, RemoveClipboardFormatListener,
    };
    use windows::Win32::System::LibraryLoader::GetModuleHandleW;
    use windows::Win32::UI::Accessibility::{SetWinEventHook, UnhookWinEvent, HWINEVENTHOOK};
    use windows::Win32::UI::WindowsAndMessaging::{
        CreateWindowExW, DefWindowProcW, DestroyWindow, DispatchMessageW, GetMessageW,
        GetWindowThreadProcessId, RegisterClassExW, TranslateMessage, EVENT_SYSTEM_FOREGROUND,
        HWND_MESSAGE, MSG, WINEVENT_OUTOFCONTEXT, WINEVENT_SKIPOWNPROCESS, WM_CLIPBOARDUPDATE,
        WINDOW_EX_STYLE, WINDOW_STYLE, WNDCLASSEXW,
    };

    unsafe extern "system" fn win_event_proc(
        _hook: HWINEVENTHOOK,
        event: u32,
        hwnd: HWND,
        _id_object: i32,
        _id_child: i32,
        _thread_id: u32,
        _event_time: u32,
    ) {
        if event != EVENT_SYSTEM_FOREGROUND || hwnd.0.is_null() {
            return;
        }
        let mut pid = 0u32;
        GetWindowThreadProcessId(hwnd, Some(&mut pid));
        if pid != 0 && pid != std::process::id() {
            TARGET_HWND_SLOT.with(|cell| {
                if let Some(slot) = cell.borrow().as_ref() {
                    *slot.lock().unwrap() = Some(hwnd.0 as isize);
                }
            });
        }
    }

    unsafe extern "system" fn wnd_proc(
        hwnd: HWND,
        msg: u32,
        wparam: WPARAM,
        lparam: LPARAM,
    ) -> LRESULT {
        if msg == WM_CLIPBOARDUPDATE {
            if let Some(payload) = read_clipboard_payload() {
                LISTENER_CTX.with(|cell| {
                    if let Some(ctx) = cell.borrow().as_ref() {
                        ingest_payload(ctx, payload);
                    }
                });
            }
            return LRESULT(0);
        }
        DefWindowProcW(hwnd, msg, wparam, lparam)
    }

    LISTENER_CTX.with(|cell| {
        *cell.borrow_mut() = Some(ListenerCtx {
            store,
            ignored_apps,
            bg_ocr_enabled,
            ocr_tx,
            on_change,
        });
    });
    TARGET_HWND_SLOT.with(|cell| {
        *cell.borrow_mut() = Some(target_slot);
    });

    let class_name: Vec<u16> = "ScreenMindClipboardListener"
        .encode_utf16()
        .chain(std::iter::once(0))
        .collect();
    unsafe {
        let hinst = GetModuleHandleW(None).unwrap_or_default();
        let wc = WNDCLASSEXW {
            cbSize: std::mem::size_of::<WNDCLASSEXW>() as u32,
            lpfnWndProc: Some(wnd_proc),
            hInstance: hinst.into(),
            lpszClassName: PCWSTR(class_name.as_ptr()),
            ..Default::default()
        };
        let _ = RegisterClassExW(&wc);
        let Ok(hwnd) = CreateWindowExW(
            WINDOW_EX_STYLE(0),
            PCWSTR(class_name.as_ptr()),
            PCWSTR(class_name.as_ptr()),
            WINDOW_STYLE(0),
            0,
            0,
            0,
            0,
            HWND_MESSAGE,
            None,
            hinst,
            None,
        ) else {
            return;
        };
        let _ = AddClipboardFormatListener(hwnd);
        let hook = SetWinEventHook(
            EVENT_SYSTEM_FOREGROUND,
            EVENT_SYSTEM_FOREGROUND,
            None,
            Some(win_event_proc),
            0,
            0,
            WINEVENT_OUTOFCONTEXT | WINEVENT_SKIPOWNPROCESS,
        );
        *hwnd_slot.lock().unwrap() = Some(hwnd.0 as isize);

        let mut msg = MSG::default();
        while GetMessageW(&mut msg, HWND::default(), 0, 0).into() {
            let _ = TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        if !hook.0.is_null() {
            let _ = UnhookWinEvent(hook);
        }
        let _ = RemoveClipboardFormatListener(hwnd);
        let _ = DestroyWindow(hwnd);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use screenmind_storage::ClipboardFilterKind;

    #[test]
    fn paste_without_target_returns_no_target_safely() {
        #[cfg(not(windows))]
        assert_eq!(
            paste_text_to_target("hello", None).unwrap(),
            AutoPasteOutcome::CopiedOnlyNoTarget
        );
    }

    #[cfg(windows)]
    #[test]
    fn ingest_payload_filters_privacy_and_dedups_in_sqlite() {
        let store = SqliteStore::open_in_memory().unwrap();
        let (tx, _rx) = mpsc::channel();
        let ctx = ListenerCtx {
            store: store.clone(),
            ignored_apps: Arc::new(Mutex::new(vec!["1Password.exe".into()])),
            bg_ocr_enabled: Arc::new(Mutex::new(false)),
            ocr_tx: tx,
            on_change: Arc::new(|_| {}),
        };
        ingest_payload(
            &ctx,
            ClipboardPayload::Text {
                text: "secret-password".into(),
                formats: vec!["ExcludeClipboardContentFromMonitorProcessing".into()],
                source_exe: "notepad.exe".into(),
                source_name: "Notepad".into(),
            },
        );
        ingest_payload(
            &ctx,
            ClipboardPayload::Text {
                text: "vault-token".into(),
                formats: vec![],
                source_exe: "1Password.exe".into(),
                source_name: "1Password".into(),
            },
        );
        assert!(store
            .search_clipboard("", ClipboardFilterKind::All, false, 10)
            .unwrap()
            .is_empty());

        ingest_payload(
            &ctx,
            ClipboardPayload::Text {
                text: "ScreenMind Rust".into(),
                formats: vec![],
                source_exe: "notepad.exe".into(),
                source_name: "Notepad".into(),
            },
        );
        ingest_payload(
            &ctx,
            ClipboardPayload::Text {
                text: "ScreenMind Rust".into(),
                formats: vec![],
                source_exe: "notepad.exe".into(),
                source_name: "Notepad".into(),
            },
        );
        let hits = store
            .search_clipboard("ScreenMind", ClipboardFilterKind::Text, false, 10)
            .unwrap();
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].copy_count, 2);
    }

    #[cfg(windows)]
    #[test]
    fn synthetic_text_png_ocr_ingests_and_is_searchable_via_fts5() {
        // 5x7 crisp bitmap glyphs for "HELLO" scaled 8x onto a white PNG.
        const H: [&str; 7] = ["#   #", "#   #", "#   #", "#####", "#   #", "#   #", "#   #"];
        const E: [&str; 7] = ["#####", "#    ", "#    ", "#### ", "#    ", "#    ", "#####"];
        const L: [&str; 7] = ["#    ", "#    ", "#    ", "#    ", "#    ", "#    ", "#####"];
        const O: [&str; 7] = [" ### ", "#   #", "#   #", "#   #", "#   #", "#   #", " ### "];
        let word = [H, E, L, L, O];
        let scale = 8u32;
        let pad_x = 32u32;
        let pad_y = 32u32;
        let gap = 12u32;
        let glyph_w = 5 * scale;
        let glyph_h = 7 * scale;
        let width = pad_x * 2 + word.len() as u32 * glyph_w + (word.len() as u32 - 1) * gap;
        let height = pad_y * 2 + glyph_h;
        let mut rgba = vec![255u8; (width * height * 4) as usize];

        for (gi, glyph) in word.iter().enumerate() {
            let ox = pad_x + gi as u32 * (glyph_w + gap);
            for (ry, row) in glyph.iter().enumerate() {
                for (rx, ch) in row.chars().enumerate() {
                    if ch == '#' {
                        for sy in 0..scale {
                            for sx in 0..scale {
                                let px = ox + rx as u32 * scale + sx;
                                let py = pad_y + ry as u32 * scale + sy;
                                let idx = ((py * width + px) * 4) as usize;
                                rgba[idx] = 0;
                                rgba[idx + 1] = 0;
                                rgba[idx + 2] = 0;
                                rgba[idx + 3] = 255;
                            }
                        }
                    }
                }
            }
        }

        let mut png_bytes = Vec::new();
        {
            let mut enc = png::Encoder::new(std::io::Cursor::new(&mut png_bytes), width, height);
            enc.set_color(png::ColorType::Rgba);
            enc.set_depth(png::BitDepth::Eight);
            let mut w = enc.write_header().unwrap();
            w.write_image_data(&rgba).unwrap();
        }

        let ocr = recognize_png_bytes(&png_bytes, Some("en-US"))
            .or_else(|_| recognize_png_bytes(&png_bytes, None))
            .expect("Windows.Media.Ocr should succeed on synthetic HELLO PNG");
        assert!(
            ocr.text.to_uppercase().contains("HELLO"),
            "expected OCR text to contain HELLO, got: {:?}",
            ocr.text
        );

        let store = SqliteStore::open_in_memory().unwrap();
        let (tx, _rx) = mpsc::channel();
        let ctx = ListenerCtx {
            store: store.clone(),
            ignored_apps: Arc::new(Mutex::new(vec![])),
            bg_ocr_enabled: Arc::new(Mutex::new(false)),
            ocr_tx: tx,
            on_change: Arc::new(|_| {}),
        };
        ingest_payload(
            &ctx,
            ClipboardPayload::ImagePng {
                png_bytes,
                width,
                height,
                formats: vec!["PNG".into()],
                source_exe: "snip.exe".into(),
                source_name: "Snip".into(),
            },
        );
        let all = store
            .search_clipboard("", ClipboardFilterKind::Image, false, 10)
            .unwrap();
        assert_eq!(all.len(), 1);
        store
            .update_clipboard_ocr_text(&all[0].id, &ocr.text)
            .unwrap();

        let hits = store
            .search_clipboard("HELLO", ClipboardFilterKind::Image, false, 10)
            .unwrap();
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].id, all[0].id);
    }

    #[test]
    fn generates_scaled_thumbnail_png_within_max_side() {
        let w = 400u32;
        let h = 200u32;
        let rgba = vec![120u8; (w * h * 4) as usize];
        let mut src = Vec::new();
        {
            let mut enc = png::Encoder::new(std::io::Cursor::new(&mut src), w, h);
            enc.set_color(png::ColorType::Rgba);
            enc.set_depth(png::BitDepth::Eight);
            enc.write_header().unwrap().write_image_data(&rgba).unwrap();
        }
        let thumb = generate_thumbnail_png(&src, 160).unwrap();
        let dec = png::Decoder::new(std::io::Cursor::new(&thumb));
        let reader = dec.read_info().unwrap();
        assert_eq!(reader.info().width, 160);
        assert_eq!(reader.info().height, 80);
    }
}
