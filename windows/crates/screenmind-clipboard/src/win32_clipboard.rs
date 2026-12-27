//! Event-driven Win32 clipboard monitor (`AddClipboardFormatListener` / `WM_CLIPBOARDUPDATE`),
//! UIPI-aware `SendInput` `Ctrl+V` auto-paste, and serial background image OCR worker.

use crate::{classify_text_content, sha256_hex, should_ignore_formats, should_ignore_process};
use screenmind_ocr::windows_ocr::recognize_png_bytes;
use screenmind_storage::{ClipboardRecord, SqliteStore};
use serde::{Deserialize, Serialize};
use std::path::Path;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::mpsc::{self, Sender};
use std::sync::{Arc, Condvar, Mutex};
use std::thread::{self, JoinHandle};
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use uuid::Uuid;

fn lock_unpoisoned<T>(m: &Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

#[cfg(windows)]
fn open_clipboard_with_retry() -> Result<(), String> {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::System::DataExchange::OpenClipboard;
    for attempt in 0..5 {
        if unsafe { OpenClipboard(HWND::default()) }.is_ok() {
            return Ok(());
        }
        if attempt < 4 {
            thread::sleep(Duration::from_millis(10));
        }
    }
    Err("OpenClipboard failed after retries".into())
}

/// Sequence number + brief time window recorded when ScreenMind writes to the Windows clipboard,
/// preventing `WM_CLIPBOARDUPDATE` (including post-`CloseClipboard` format synthesis) from echoing
/// duplicate records or overwriting source app metadata.
static SELF_WRITE_SEQ: AtomicU32 = AtomicU32::new(0);
static SELF_WRITE_SUPPRESS_UNTIL_MS: std::sync::atomic::AtomicU64 =
    std::sync::atomic::AtomicU64::new(0);

fn now_epoch_ms() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0)
}

#[cfg(windows)]
fn mark_self_clipboard_write() {
    use windows::Win32::System::DataExchange::GetClipboardSequenceNumber;
    SELF_WRITE_SUPPRESS_UNTIL_MS.store(now_epoch_ms().saturating_add(450), Ordering::SeqCst);
    unsafe {
        SELF_WRITE_SEQ.store(GetClipboardSequenceNumber(), Ordering::SeqCst);
    }
}

/// Converts PNG bytes into a Windows `CF_DIB` (`BITMAPINFOHEADER` + bottom-up 32-bit BGRA pixels).
pub fn png_bytes_to_cf_dib(png_bytes: &[u8]) -> Result<(Vec<u8>, u32, u32), String> {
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
    let img_bytes = (w as usize) * (h as usize) * 4;
    let mut dib = Vec::with_capacity(40 + img_bytes);
    // BITMAPINFOHEADER (40 bytes)
    dib.extend_from_slice(&40u32.to_le_bytes()); // biSize
    dib.extend_from_slice(&(w as i32).to_le_bytes()); // biWidth
    dib.extend_from_slice(&(h as i32).to_le_bytes()); // biHeight (>0 = bottom-up)
    dib.extend_from_slice(&1u16.to_le_bytes()); // biPlanes
    dib.extend_from_slice(&32u16.to_le_bytes()); // biBitCount
    dib.extend_from_slice(&0u32.to_le_bytes()); // biCompression = BI_RGB
    dib.extend_from_slice(&(img_bytes as u32).to_le_bytes()); // biSizeImage
    dib.extend_from_slice(&0i32.to_le_bytes()); // biXPelsPerMeter
    dib.extend_from_slice(&0i32.to_le_bytes()); // biYPelsPerMeter
    dib.extend_from_slice(&0u32.to_le_bytes()); // biClrUsed
    dib.extend_from_slice(&0u32.to_le_bytes()); // biClrImportant
    for y in (0..h as usize).rev() {
        let row = &rgba[y * w as usize * 4..(y + 1) * w as usize * 4];
        for px in row.chunks_exact(4) {
            dib.extend_from_slice(&[px[2], px[1], px[0], px[3]]); // BGRA
        }
    }
    Ok((dib, w, h))
}

/// Converts a 24-bit or 32-bit uncompressed Windows `CF_DIB` buffer back into RGBA PNG bytes.
pub fn cf_dib_to_png_bytes(dib: &[u8]) -> Result<(Vec<u8>, u32, u32), String> {
    const MAX_DIB_DIM: u32 = 16_384;
    const MAX_DIB_BYTES: usize = 128 * 1024 * 1024;
    if dib.len() < 40 {
        return Err("CF_DIB too short".into());
    }
    let header_size = u32::from_le_bytes(dib[0..4].try_into().map_err(|_| "bad header")?) as usize;
    if header_size < 40 || header_size > dib.len() {
        return Err(format!("invalid CF_DIB header size: {header_size}"));
    }
    let w = i32::from_le_bytes(dib[4..8].try_into().map_err(|_| "bad width")?).unsigned_abs();
    let h_raw = i32::from_le_bytes(dib[8..12].try_into().map_err(|_| "bad height")?);
    let h = h_raw.unsigned_abs();
    let top_down = h_raw < 0;
    let bpp = u16::from_le_bytes(dib[14..16].try_into().map_err(|_| "bad bpp")?);
    let compression = u32::from_le_bytes(dib[16..20].try_into().map_err(|_| "bad comp")?);
    if w == 0 || h == 0 || w > MAX_DIB_DIM || h > MAX_DIB_DIM || (bpp != 24 && bpp != 32) {
        return Err(format!("unsupported CF_DIB format: {w}x{h} {bpp}bpp"));
    }
    let extra_masks: usize = if compression == 3 && header_size == 40 { 12 } else { 0 };
    let pixel_off = header_size
        .checked_add(extra_masks)
        .ok_or_else(|| "CF_DIB offset overflow".to_string())?;
    if dib.len() < pixel_off {
        return Err("CF_DIB pixel offset out of range".into());
    }
    let pixels = &dib[pixel_off..];
    let stride = (w as usize)
        .checked_mul(bpp as usize)
        .and_then(|bits| bits.checked_add(31))
        .map(|bits| (bits / 32) * 4)
        .ok_or_else(|| "CF_DIB stride overflow".to_string())?;
    let required_src = stride
        .checked_mul(h as usize)
        .ok_or_else(|| "CF_DIB buffer size overflow".to_string())?;
    if required_src > MAX_DIB_BYTES || pixels.len() < required_src {
        return Err("CF_DIB pixel buffer truncated or exceeds limit".into());
    }
    let rgba_len = (w as usize)
        .checked_mul(h as usize)
        .and_then(|n| n.checked_mul(4))
        .ok_or_else(|| "CF_DIB RGBA size overflow".to_string())?;
    if rgba_len > MAX_DIB_BYTES {
        return Err("CF_DIB decoded RGBA exceeds 128 MB limit".into());
    }
    let mut rgba = vec![255u8; rgba_len];
    for y in 0..h as usize {
        let src_y = if top_down { y } else { h as usize - 1 - y };
        let row = &pixels[src_y * stride..src_y * stride + stride];
        for x in 0..w as usize {
            let di = (y * w as usize + x) * 4;
            if bpp == 32 {
                let si = x * 4;
                rgba[di] = row[si + 2];
                rgba[di + 1] = row[si + 1];
                rgba[di + 2] = row[si];
                rgba[di + 3] = if row[si + 3] == 0 { 255 } else { row[si + 3] };
            } else {
                let si = x * 3;
                rgba[di] = row[si + 2];
                rgba[di + 1] = row[si + 1];
                rgba[di + 2] = row[si];
                rgba[di + 3] = 255;
            }
        }
    }
    let mut out = Vec::new();
    {
        let mut enc = png::Encoder::new(std::io::Cursor::new(&mut out), w, h);
        enc.set_color(png::ColorType::Rgba);
        enc.set_depth(png::BitDepth::Eight);
        enc.write_header()
            .map_err(|e| e.to_string())?
            .write_image_data(&rgba)
            .map_err(|e| e.to_string())?;
    }
    Ok((out, w, h))
}

/// Builds a Windows `CF_HDROP` `DROPFILES` UTF-16 buffer for copying file paths to Explorer/WeChat.
pub fn build_hdrop_bytes(paths: &[String]) -> Vec<u8> {
    let mut out = Vec::new();
    // DROPFILES struct (20 bytes): pFiles=20, pt=(0,0), fNC=0, fWide=1
    out.extend_from_slice(&20u32.to_le_bytes());
    out.extend_from_slice(&0i32.to_le_bytes());
    out.extend_from_slice(&0i32.to_le_bytes());
    out.extend_from_slice(&0u32.to_le_bytes());
    out.extend_from_slice(&1u32.to_le_bytes());
    for p in paths {
        for u in p.encode_utf16() {
            out.extend_from_slice(&u.to_le_bytes());
        }
        out.extend_from_slice(&0u16.to_le_bytes());
    }
    out.extend_from_slice(&0u16.to_le_bytes()); // double-null terminator
    out
}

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
    Files {
        paths: Vec<String>,
        formats: Vec<String>,
        source_exe: String,
        source_name: String,
    },
}

/// Writes UTF-16 text into the Windows clipboard cleanly.
#[cfg(windows)]
pub fn write_clipboard_text(text: &str) -> Result<(), String> {
    use windows::Win32::Foundation::{GlobalFree, HANDLE};
    use windows::Win32::System::DataExchange::{CloseClipboard, EmptyClipboard, SetClipboardData};
    use windows::Win32::System::Memory::{GlobalAlloc, GlobalLock, GlobalUnlock, GMEM_MOVEABLE};

    const CF_UNICODETEXT: u32 = 13;
    let wide: Vec<u16> = text.encode_utf16().chain(std::iter::once(0)).collect();
    let bytes_len = wide.len() * 2;
    open_clipboard_with_retry()?;
    unsafe {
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
            let _ = GlobalFree(hmem);
            let _ = CloseClipboard();
            return Err("GlobalLock returned null".into());
        }
        std::ptr::copy_nonoverlapping(wide.as_ptr(), ptr, wide.len());
        let _ = GlobalUnlock(hmem);
        let res = SetClipboardData(CF_UNICODETEXT, HANDLE(hmem.0));
        if res.is_ok() {
            mark_self_clipboard_write();
        } else {
            let _ = GlobalFree(hmem);
        }
        let _ = CloseClipboard();
        res.map(|_| ()).map_err(|e| e.to_string())
    }
}

#[cfg(not(windows))]
pub fn write_clipboard_text(_text: &str) -> Result<(), String> {
    Err("clipboard requires Windows".into())
}

/// Writes PNG image bytes to the Windows clipboard as BOTH `CF_DIB` (universal compatibility)
/// and registered `"PNG"` (lossless alpha preservation), updating `SELF_WRITE_SEQ` to prevent loop echo.
#[cfg(windows)]
pub fn write_clipboard_image_png(png_bytes: &[u8]) -> Result<(), String> {
    use windows::Win32::Foundation::{GlobalFree, HANDLE, HGLOBAL};
    use windows::Win32::System::DataExchange::{
        CloseClipboard, EmptyClipboard, RegisterClipboardFormatW, SetClipboardData,
    };
    use windows::Win32::System::Memory::{GlobalAlloc, GlobalLock, GlobalUnlock, GMEM_MOVEABLE};

    const CF_DIB: u32 = 8;
    let (dib, _, _) = png_bytes_to_cf_dib(png_bytes)?;

    let alloc_copy = |bytes: &[u8]| -> Result<HGLOBAL, String> {
        unsafe {
            let hmem = GlobalAlloc(GMEM_MOVEABLE, bytes.len()).map_err(|e| e.to_string())?;
            let ptr = GlobalLock(hmem) as *mut u8;
            if ptr.is_null() {
                let _ = GlobalFree(hmem);
                return Err("GlobalLock returned null".into());
            }
            std::ptr::copy_nonoverlapping(bytes.as_ptr(), ptr, bytes.len());
            let _ = GlobalUnlock(hmem);
            Ok(hmem)
        }
    };

    open_clipboard_with_retry()?;
    unsafe {
        let _ = EmptyClipboard();
        let h_dib = match alloc_copy(&dib) {
            Ok(h) => h,
            Err(e) => {
                let _ = CloseClipboard();
                return Err(e);
            }
        };
        let res_dib = SetClipboardData(CF_DIB, HANDLE(h_dib.0));
        if res_dib.is_err() {
            let _ = GlobalFree(h_dib);
        }

        let png_name: Vec<u16> = "PNG\0".encode_utf16().collect();
        let cf_png = RegisterClipboardFormatW(windows::core::PCWSTR(png_name.as_ptr()));
        if cf_png != 0 {
            if let Ok(h_png) = alloc_copy(png_bytes) {
                if SetClipboardData(cf_png, HANDLE(h_png.0)).is_err() {
                    let _ = GlobalFree(h_png);
                }
            }
        }
        if res_dib.is_ok() {
            mark_self_clipboard_write();
        }
        let _ = CloseClipboard();
        res_dib.map(|_| ()).map_err(|e| e.to_string())
    }
}

#[cfg(not(windows))]
pub fn write_clipboard_image_png(_png_bytes: &[u8]) -> Result<(), String> {
    Err("clipboard requires Windows".into())
}

/// Writes one or more file paths to the Windows clipboard via `CF_HDROP`
/// so users can directly paste exported MP4/GIF/PNG files into Explorer, WeChat, or Feishu.
#[cfg(windows)]
pub fn write_clipboard_files(paths: &[String]) -> Result<(), String> {
    use windows::Win32::Foundation::{GlobalFree, HANDLE};
    use windows::Win32::System::DataExchange::{CloseClipboard, EmptyClipboard, SetClipboardData};
    use windows::Win32::System::Memory::{GlobalAlloc, GlobalLock, GlobalUnlock, GMEM_MOVEABLE};

    const CF_HDROP: u32 = 15;
    if paths.is_empty() {
        return Err("no file paths provided".into());
    }
    let buf = build_hdrop_bytes(paths);
    open_clipboard_with_retry()?;
    unsafe {
        let _ = EmptyClipboard();
        let hmem = match GlobalAlloc(GMEM_MOVEABLE, buf.len()) {
            Ok(h) => h,
            Err(e) => {
                let _ = CloseClipboard();
                return Err(e.to_string());
            }
        };
        let ptr = GlobalLock(hmem) as *mut u8;
        if ptr.is_null() {
            let _ = GlobalFree(hmem);
            let _ = CloseClipboard();
            return Err("GlobalLock returned null".into());
        }
        std::ptr::copy_nonoverlapping(buf.as_ptr(), ptr, buf.len());
        let _ = GlobalUnlock(hmem);
        let res = SetClipboardData(CF_HDROP, HANDLE(hmem.0));
        if res.is_ok() {
            mark_self_clipboard_write();
        } else {
            let _ = GlobalFree(hmem);
        }
        let _ = CloseClipboard();
        res.map(|_| ()).map_err(|e| e.to_string())
    }
}

#[cfg(not(windows))]
pub fn write_clipboard_files(_paths: &[String]) -> Result<(), String> {
    Err("clipboard requires Windows".into())
}

/// Reads an image currently on the Windows clipboard (`PNG`, `CF_DIB`, or first `CF_HDROP` PNG file)
/// and returns PNG bytes + dimensions `(png_bytes, width, height)`.
#[cfg(windows)]
pub fn read_clipboard_image_png() -> Result<Option<(Vec<u8>, u32, u32)>, String> {
    use windows::Win32::Foundation::HGLOBAL;
    use windows::Win32::System::DataExchange::{
        CloseClipboard, GetClipboardData, IsClipboardFormatAvailable, RegisterClipboardFormatW,
    };
    use windows::Win32::System::Memory::{GlobalLock, GlobalSize, GlobalUnlock};
    use windows::Win32::UI::Shell::{DragQueryFileW, HDROP};

    const CF_DIB: u32 = 8;
    const CF_HDROP: u32 = 15;

    open_clipboard_with_retry()?;
    unsafe {
        let png_name: Vec<u16> = "PNG\0".encode_utf16().collect();
        let cf_png = RegisterClipboardFormatW(windows::core::PCWSTR(png_name.as_ptr()));
        if cf_png != 0 && IsClipboardFormatAvailable(cf_png).is_ok() {
            if let Ok(handle) = GetClipboardData(cf_png) {
                let hglob = HGLOBAL(handle.0);
                let sz = GlobalSize(hglob);
                let ptr = GlobalLock(hglob) as *const u8;
                if !ptr.is_null() {
                    let bytes_opt = if sz > 8 {
                        Some(std::slice::from_raw_parts(ptr, sz).to_vec())
                    } else {
                        None
                    };
                    let _ = GlobalUnlock(hglob);
                    if let Some(bytes) = bytes_opt {
                        let _ = CloseClipboard();
                        let dims = png::Decoder::new(std::io::Cursor::new(&bytes))
                            .read_info()
                            .map(|r| (r.info().width, r.info().height))
                            .unwrap_or((0, 0));
                        return Ok(Some((bytes, dims.0, dims.1)));
                    }
                }
            }
        }
        if IsClipboardFormatAvailable(CF_DIB).is_ok() {
            if let Ok(handle) = GetClipboardData(CF_DIB) {
                let hglob = HGLOBAL(handle.0);
                let sz = GlobalSize(hglob);
                let ptr = GlobalLock(hglob) as *const u8;
                if !ptr.is_null() {
                    let dib_opt = if sz >= 40 {
                        Some(std::slice::from_raw_parts(ptr, sz).to_vec())
                    } else {
                        None
                    };
                    let _ = GlobalUnlock(hglob);
                    if let Some(dib) = dib_opt {
                        let _ = CloseClipboard();
                        return Ok(Some(cf_dib_to_png_bytes(&dib)?));
                    }
                }
            }
        }
        if IsClipboardFormatAvailable(CF_HDROP).is_ok() {
            if let Ok(handle) = GetClipboardData(CF_HDROP) {
                let hdrop = HDROP(handle.0);
                let count = DragQueryFileW(hdrop, 0xFFFF_FFFF, None);
                if count > 0 {
                    let mut buf = [0u16; 512];
                    let len = DragQueryFileW(hdrop, 0, Some(&mut buf));
                    if len > 0 {
                        let path_str = String::from_utf16_lossy(&buf[..len as usize]);
                        let _ = CloseClipboard();
                        let lower = path_str.to_ascii_lowercase();
                        if lower.ends_with(".png") {
                            if let Ok(bytes) = std::fs::read(&path_str) {
                                let dims = png::Decoder::new(std::io::Cursor::new(&bytes))
                                    .read_info()
                                    .map(|r| (r.info().width, r.info().height))
                                    .unwrap_or((0, 0));
                                return Ok(Some((bytes, dims.0, dims.1)));
                            }
                        }
                        return Ok(None);
                    }
                }
            }
        }
        let _ = CloseClipboard();
        Ok(None)
    }
}

#[cfg(not(windows))]
pub fn read_clipboard_image_png() -> Result<Option<(Vec<u8>, u32, u32)>, String> {
    Ok(None)
}

/// Pastes an image (PNG bytes) to the target window via `write_clipboard_image_png` + `SendInput Ctrl+V`.
#[cfg(windows)]
pub fn paste_image_to_target(
    png_bytes: &[u8],
    target_hwnd: Option<isize>,
) -> Result<AutoPasteOutcome, String> {
    write_clipboard_image_png(png_bytes)?;
    send_ctrl_v_to_target(target_hwnd)
}

#[cfg(not(windows))]
pub fn paste_image_to_target(
    _png_bytes: &[u8],
    _target_hwnd: Option<isize>,
) -> Result<AutoPasteOutcome, String> {
    Ok(AutoPasteOutcome::CopiedOnlyNoTarget)
}

#[cfg(windows)]
fn is_hwnd_uipi_blocked(hwnd_raw: isize) -> bool {
    use windows::Win32::Foundation::{CloseHandle, HANDLE, HWND};
    use windows::Win32::Security::{
        GetTokenInformation, TokenElevation, TOKEN_ELEVATION, TOKEN_QUERY,
    };
    use windows::Win32::System::Threading::{
        GetCurrentProcess, OpenProcess, OpenProcessToken, PROCESS_QUERY_LIMITED_INFORMATION,
    };
    use windows::Win32::UI::WindowsAndMessaging::GetWindowThreadProcessId;

    unsafe {
        let mut self_tok = HANDLE::default();
        let self_elevated = if OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut self_tok).is_ok() {
            let mut elev = TOKEN_ELEVATION::default();
            let mut len = 0u32;
            let ok = GetTokenInformation(
                self_tok,
                TokenElevation,
                Some(&mut elev as *mut _ as *mut _),
                std::mem::size_of::<TOKEN_ELEVATION>() as u32,
                &mut len,
            )
            .is_ok();
            let _ = CloseHandle(self_tok);
            ok && elev.TokenIsElevated != 0
        } else {
            false
        };
        if self_elevated {
            return false;
        }
        let mut pid = 0u32;
        GetWindowThreadProcessId(HWND(hwnd_raw as *mut _), Some(&mut pid));
        if pid == 0 {
            return false;
        }
        let Ok(proc_h) = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid) else {
            // Access denied on OpenProcess from a non-elevated process indicates an elevated / protected target.
            return true;
        };
        let mut tok = HANDLE::default();
        let target_elevated = if OpenProcessToken(proc_h, TOKEN_QUERY, &mut tok).is_ok() {
            let mut elev = TOKEN_ELEVATION::default();
            let mut len = 0u32;
            let ok = GetTokenInformation(
                tok,
                TokenElevation,
                Some(&mut elev as *mut _ as *mut _),
                std::mem::size_of::<TOKEN_ELEVATION>() as u32,
                &mut len,
            )
            .is_ok();
            let _ = CloseHandle(tok);
            ok && elev.TokenIsElevated != 0
        } else {
            true
        };
        let _ = CloseHandle(proc_h);
        target_elevated
    }
}

/// Returns true if `hwnd_raw` is a valid, visible external application window (not ScreenMind,
/// not the Windows taskbar/desktop shell) suitable as a direct Ctrl+V paste target.
#[cfg(windows)]
fn is_valid_external_paste_target(hwnd_raw: isize) -> bool {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::UI::WindowsAndMessaging::{
        GetClassNameW, GetWindowThreadProcessId, IsIconic, IsWindow, IsWindowVisible,
    };
    if hwnd_raw == 0 {
        return false;
    }
    unsafe {
        let hwnd = HWND(hwnd_raw as *mut _);
        if !IsWindow(hwnd).as_bool() || !IsWindowVisible(hwnd).as_bool() || IsIconic(hwnd).as_bool()
        {
            return false;
        }
        let mut pid = 0u32;
        GetWindowThreadProcessId(hwnd, Some(&mut pid));
        if pid == 0 || pid == std::process::id() {
            return false;
        }
        let mut cls = [0u16; 64];
        let len = GetClassNameW(hwnd, &mut cls) as usize;
        let cls_name = String::from_utf16_lossy(&cls[..len]);
        !matches!(
            cls_name.as_str(),
            "Shell_TrayWnd"
                | "Shell_SecondaryTrayWnd"
                | "Progman"
                | "WorkerW"
                | "NotifyIconOverflowWindow"
                | "TopLevelWindowForOverflowXamlIsland"
        )
    }
}

/// Captures the current external foreground window HWND (if not ScreenMind or the taskbar).
#[cfg(windows)]
pub fn capture_external_foreground_hwnd() -> Option<isize> {
    use windows::Win32::UI::WindowsAndMessaging::GetForegroundWindow;
    unsafe {
        let fg = GetForegroundWindow().0 as isize;
        if is_valid_external_paste_target(fg) {
            Some(fg)
        } else {
            None
        }
    }
}

#[cfg(not(windows))]
pub fn capture_external_foreground_hwnd() -> Option<isize> {
    None
}

/// Resolves the best external paste target:
/// 1. Live foreground window (with `WS_EX_NOACTIVATE`, this is still the user's active input app!)
/// 2. Saved target HWND recorded when SuperClipboard opened
/// 3. Topmost visible external non-shell window in Z-order directly behind SuperClipboard.
#[cfg(windows)]
fn resolve_paste_target_hwnd(saved_target: Option<isize>) -> Option<isize> {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::UI::WindowsAndMessaging::{
        GetForegroundWindow, GetTopWindow, GetWindow, GW_HWNDNEXT,
    };
    unsafe {
        let fg = GetForegroundWindow().0 as isize;
        if is_valid_external_paste_target(fg) {
            return Some(fg);
        }
        if let Some(saved) = saved_target {
            if is_valid_external_paste_target(saved) {
                return Some(saved);
            }
        }
        let mut cur = GetTopWindow(HWND(std::ptr::null_mut())).unwrap_or(HWND(std::ptr::null_mut()));
        let mut guard = 0;
        while !cur.0.is_null() && guard < 120 {
            guard += 1;
            let raw = cur.0 as isize;
            if is_valid_external_paste_target(raw) {
                return Some(raw);
            }
            cur = GetWindow(cur, GW_HWNDNEXT).unwrap_or(HWND(std::ptr::null_mut()));
        }
        None
    }
}

#[cfg(windows)]
fn send_ctrl_v_to_target(target_hwnd: Option<isize>) -> Result<AutoPasteOutcome, String> {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        SendInput, INPUT, INPUT_0, INPUT_KEYBOARD, KEYBDINPUT, KEYEVENTF_KEYUP, VK_CONTROL, VK_V,
    };
    use windows::Win32::UI::WindowsAndMessaging::{GetForegroundWindow, SetForegroundWindow};

    let Some(hwnd_raw) = resolve_paste_target_hwnd(target_hwnd) else {
        return Ok(AutoPasteOutcome::CopiedOnlyNoTarget);
    };
    if is_hwnd_uipi_blocked(hwnd_raw) {
        return Ok(AutoPasteOutcome::CopiedOnlyUipiFallback);
    }
    unsafe {
        let hwnd = HWND(hwnd_raw as *mut _);
        if GetForegroundWindow().0 as isize != hwnd_raw {
            let _ = SetForegroundWindow(hwnd);
            std::thread::sleep(std::time::Duration::from_millis(45));
        } else {
            std::thread::sleep(std::time::Duration::from_millis(15));
        }
        let inputs = [
            INPUT {
                r#type: INPUT_KEYBOARD,
                Anonymous: INPUT_0 { ki: KEYBDINPUT { wVk: VK_CONTROL, ..Default::default() } },
            },
            INPUT {
                r#type: INPUT_KEYBOARD,
                Anonymous: INPUT_0 { ki: KEYBDINPUT { wVk: VK_V, ..Default::default() } },
            },
            INPUT {
                r#type: INPUT_KEYBOARD,
                Anonymous: INPUT_0 { ki: KEYBDINPUT { wVk: VK_V, dwFlags: KEYEVENTF_KEYUP, ..Default::default() } },
            },
            INPUT {
                r#type: INPUT_KEYBOARD,
                Anonymous: INPUT_0 { ki: KEYBDINPUT { wVk: VK_CONTROL, dwFlags: KEYEVENTF_KEYUP, ..Default::default() } },
            },
        ];
        if SendInput(&inputs, std::mem::size_of::<INPUT>() as i32) == inputs.len() as u32 {
            Ok(AutoPasteOutcome::Pasted)
        } else {
            Ok(AutoPasteOutcome::CopiedOnlyUipiFallback)
        }
    }
}

/// Lists unique running `.exe` process names on Windows (for Privacy Blacklist picker).
#[cfg(windows)]
pub fn list_running_process_names() -> Vec<String> {
    use std::collections::BTreeSet;
    use windows::Win32::Foundation::CloseHandle;
    use windows::Win32::System::Diagnostics::ToolHelp::{
        CreateToolhelp32Snapshot, Process32FirstW, Process32NextW, PROCESSENTRY32W,
        TH32CS_SNAPPROCESS,
    };
    let mut set = BTreeSet::new();
    unsafe {
        let Ok(snap) = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) else {
            return Vec::new();
        };
        let mut entry = PROCESSENTRY32W {
            dwSize: std::mem::size_of::<PROCESSENTRY32W>() as u32,
            ..Default::default()
        };
        if Process32FirstW(snap, &mut entry).is_ok() {
            loop {
                let len = entry
                    .szExeFile
                    .iter()
                    .position(|&c| c == 0)
                    .unwrap_or(entry.szExeFile.len());
                let name = String::from_utf16_lossy(&entry.szExeFile[..len]);
                if name.to_ascii_lowercase().ends_with(".exe") {
                    set.insert(name);
                }
                if Process32NextW(snap, &mut entry).is_err() {
                    break;
                }
            }
        }
        let _ = CloseHandle(snap);
    }
    set.into_iter().collect()
}

#[cfg(not(windows))]
pub fn list_running_process_names() -> Vec<String> {
    Vec::new()
}

/// Resolves an `.exe` full path by scanning running processes when only a filename like `Code.exe` is known.
#[cfg(windows)]
fn resolve_exe_full_path(exe_name_or_path: &str) -> Option<String> {
    if Path::new(exe_name_or_path).exists() {
        return Some(exe_name_or_path.to_string());
    }
    let needle = exe_name_or_path.to_ascii_lowercase();
    use windows::core::PWSTR;
    use windows::Win32::Foundation::CloseHandle;
    use windows::Win32::System::Diagnostics::ToolHelp::{
        CreateToolhelp32Snapshot, Process32FirstW, Process32NextW, PROCESSENTRY32W,
        TH32CS_SNAPPROCESS,
    };
    use windows::Win32::System::Threading::{
        OpenProcess, QueryFullProcessImageNameW, PROCESS_NAME_WIN32,
        PROCESS_QUERY_LIMITED_INFORMATION,
    };
    unsafe {
        let Ok(snap) = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) else {
            return None;
        };
        let mut entry = PROCESSENTRY32W {
            dwSize: std::mem::size_of::<PROCESSENTRY32W>() as u32,
            ..Default::default()
        };
        let mut found = None;
        if Process32FirstW(snap, &mut entry).is_ok() {
            loop {
                let len = entry
                    .szExeFile
                    .iter()
                    .position(|&c| c == 0)
                    .unwrap_or(entry.szExeFile.len());
                let name = String::from_utf16_lossy(&entry.szExeFile[..len]);
                if name.to_ascii_lowercase() == needle {
                    if let Ok(ph) = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, entry.th32ProcessID) {
                        let mut buf = [0u16; 512];
                        let mut sz = buf.len() as u32;
                        if QueryFullProcessImageNameW(ph, PROCESS_NAME_WIN32, PWSTR(buf.as_mut_ptr()), &mut sz).is_ok() {
                            found = Some(String::from_utf16_lossy(&buf[..sz as usize]));
                        }
                        let _ = CloseHandle(ph);
                        if found.is_some() {
                            break;
                        }
                    }
                }
                if Process32NextW(snap, &mut entry).is_err() {
                    break;
                }
            }
        }
        let _ = CloseHandle(snap);
        found
    }
}

#[cfg(windows)]
fn prune_icon_cache_dir(icons_dir: &Path) {
    let Ok(rd) = std::fs::read_dir(icons_dir) else {
        return;
    };
    let mut entries: Vec<(std::path::PathBuf, std::time::SystemTime)> = rd
        .flatten()
        .filter_map(|e| {
            let p = e.path();
            if p.extension().and_then(|s| s.to_str()) == Some("png") {
                let mtime = e
                    .metadata()
                    .and_then(|m| m.modified())
                    .unwrap_or(SystemTime::UNIX_EPOCH);
                Some((p, mtime))
            } else {
                None
            }
        })
        .collect();
    if entries.len() <= 200 {
        return;
    }
    entries.sort_by_key(|(_, t)| *t);
    let remove_count = entries.len().saturating_sub(150);
    for (p, _) in entries.into_iter().take(remove_count) {
        let _ = std::fs::remove_file(p);
    }
}

/// Extracts a 32x32 RGBA PNG icon from a Windows executable (`ExtractIconExW` + `DrawIconEx`
/// onto a dedicated 32x32 DIB bitmap so >100% DPI 48x48/64x64 HICONs never overflow the buffer)
/// and caches it under `cache_dir/app_icons/<hash>.png`.
#[cfg(windows)]
pub fn extract_exe_icon_png(exe_name_or_path: &str, cache_dir: &Path) -> Option<String> {
    let trimmed = exe_name_or_path.trim();
    if trimmed.is_empty() {
        return None;
    }
    let icons_dir = cache_dir.join("app_icons");
    let _ = std::fs::create_dir_all(&icons_dir);
    let key_hash = sha256_hex(trimmed.to_ascii_lowercase().as_bytes());
    let dest = icons_dir.join(format!("{}.png", &key_hash[..16]));
    if dest.exists() {
        return Some(dest.to_string_lossy().to_string());
    }
    let full_path = resolve_exe_full_path(trimmed)?;
    let wide: Vec<u16> = full_path.encode_utf16().chain(std::iter::once(0)).collect();

    use windows::core::PCWSTR;
    use windows::Win32::Foundation::HWND;
    use windows::Win32::Graphics::Gdi::{
        CreateCompatibleBitmap, CreateCompatibleDC, DeleteDC, DeleteObject, GetDC, GetDIBits,
        ReleaseDC, SelectObject, SetDIBits, BITMAPINFO, BITMAPINFOHEADER, BI_RGB, DIB_RGB_COLORS,
    };
    use windows::Win32::UI::Shell::ExtractIconExW;
    use windows::Win32::UI::WindowsAndMessaging::{DestroyIcon, DrawIconEx, DI_NORMAL, HICON};

    unsafe {
        let mut hicon = HICON::default();
        let count = ExtractIconExW(PCWSTR(wide.as_ptr()), 0, Some(&mut hicon), None, 1);
        if count == 0 || hicon.0.is_null() {
            return None;
        }
        let w = 32usize;
        let h = 32usize;
        let mut bmi = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
                biWidth: w as i32,
                biHeight: -(h as i32), // top-down 32bpp BGRA
                biPlanes: 1,
                biBitCount: 32,
                biCompression: BI_RGB.0,
                ..Default::default()
            },
            ..Default::default()
        };
        let screen_dc = GetDC(HWND::default());
        if screen_dc.0.is_null() {
            let _ = DestroyIcon(hicon);
            return None;
        }
        let mem_dc = CreateCompatibleDC(screen_dc);
        if mem_dc.0.is_null() {
            ReleaseDC(HWND::default(), screen_dc);
            let _ = DestroyIcon(hicon);
            return None;
        }
        let hbmp = CreateCompatibleBitmap(screen_dc, w as i32, h as i32);
        if hbmp.0.is_null() {
            let _ = DeleteDC(mem_dc);
            ReleaseDC(HWND::default(), screen_dc);
            let _ = DestroyIcon(hicon);
            return None;
        }

        // Clear to transparent black, render HICON scaled cleanly to 32x32 via DrawIconEx,
        // deselect bitmap before GetDIBits per Win32 GDI contract.
        let mut bgra = vec![0u8; w * h * 4];
        let _ = SetDIBits(mem_dc, hbmp, 0, h as u32, bgra.as_ptr() as *const _, &bmi, DIB_RGB_COLORS);
        let old = SelectObject(mem_dc, hbmp);
        let draw_ok = DrawIconEx(mem_dc, 0, 0, hicon, w as i32, h as i32, 0, None, DI_NORMAL).is_ok();
        SelectObject(mem_dc, old);
        let ok = draw_ok
            && GetDIBits(
                mem_dc,
                hbmp,
                0,
                h as u32,
                Some(bgra.as_mut_ptr() as *mut _),
                &mut bmi,
                DIB_RGB_COLORS,
            ) > 0;
        let _ = DeleteObject(hbmp);
        let _ = DeleteDC(mem_dc);
        ReleaseDC(HWND::default(), screen_dc);
        let _ = DestroyIcon(hicon);
        if !ok {
            return None;
        }
        let mut has_alpha = false;
        let mut rgba = vec![0u8; w * h * 4];
        for i in 0..(w * h) {
            let b = bgra[i * 4];
            let g = bgra[i * 4 + 1];
            let r = bgra[i * 4 + 2];
            let a = bgra[i * 4 + 3];
            if a != 0 {
                has_alpha = true;
            }
            rgba[i * 4] = r;
            rgba[i * 4 + 1] = g;
            rgba[i * 4 + 2] = b;
            rgba[i * 4 + 3] = a;
        }
        if !has_alpha {
            // Non-alpha icon drawn onto black: make non-zero pixels opaque.
            for px in rgba.chunks_exact_mut(4) {
                if px[0] != 0 || px[1] != 0 || px[2] != 0 {
                    px[3] = 255;
                }
            }
        }
        let mut png_out = Vec::new();
        {
            let mut enc = png::Encoder::new(std::io::Cursor::new(&mut png_out), w as u32, h as u32);
            enc.set_color(png::ColorType::Rgba);
            enc.set_depth(png::BitDepth::Eight);
            if enc.write_header().and_then(|mut wr| wr.write_image_data(&rgba)).is_err() {
                return None;
            }
        }
        std::fs::write(&dest, &png_out).ok()?;
        prune_icon_cache_dir(&icons_dir);
        Some(dest.to_string_lossy().to_string())
    }
}

#[cfg(not(windows))]
pub fn extract_exe_icon_png(_exe_name_or_path: &str, _cache_dir: &Path) -> Option<String> {
    None
}

/// Attempts to write text and paste into `target_hwnd` via `SetForegroundWindow` + `SendInput` `Ctrl+V`.
/// Gracefully reports `CopiedOnlyUipiFallback` if the target process rejects synthesized input.
#[cfg(windows)]
pub fn paste_text_to_target(text: &str, target_hwnd: Option<isize>) -> Result<AutoPasteOutcome, String> {
    write_clipboard_text(text)?;
    send_ctrl_v_to_target(target_hwnd)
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
    use windows::Win32::System::DataExchange::{
        CloseClipboard, EnumClipboardFormats, GetClipboardData, GetClipboardFormatNameW,
        IsClipboardFormatAvailable, RegisterClipboardFormatW,
    };
    use windows::Win32::System::Memory::{GlobalLock, GlobalSize, GlobalUnlock};

    const CF_DIB: u32 = 8;
    const CF_UNICODETEXT: u32 = 13;
    const CF_HDROP: u32 = 15;
    let (source_exe, source_name) = foreground_app_info();

    if open_clipboard_with_retry().is_err() {
        return None;
    }
    unsafe {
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
                if !ptr.is_null() {
                    let bytes_opt = if size > 8 {
                        Some(std::slice::from_raw_parts(ptr, size).to_vec())
                    } else {
                        None
                    };
                    let _ = GlobalUnlock(hglob);
                    if let Some(bytes) = bytes_opt {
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
                }
            }
        }

        if IsClipboardFormatAvailable(CF_DIB).is_ok() {
            if let Ok(handle) = GetClipboardData(CF_DIB) {
                let hglob = windows::Win32::Foundation::HGLOBAL(handle.0);
                let size = GlobalSize(hglob);
                let ptr = GlobalLock(hglob) as *const u8;
                if !ptr.is_null() {
                    let dib_opt = if size >= 40 {
                        Some(std::slice::from_raw_parts(ptr, size).to_vec())
                    } else {
                        None
                    };
                    let _ = GlobalUnlock(hglob);
                    if let Some(dib) = dib_opt {
                        if let Ok((png_bytes, width, height)) = cf_dib_to_png_bytes(&dib) {
                            let _ = CloseClipboard();
                            return Some(ClipboardPayload::ImagePng {
                                png_bytes,
                                width,
                                height,
                                formats,
                                source_exe,
                                source_name,
                            });
                        }
                    }
                }
            }
        }

        if IsClipboardFormatAvailable(CF_HDROP).is_ok() {
            use windows::Win32::UI::Shell::{DragQueryFileW, HDROP};
            if let Ok(handle) = GetClipboardData(CF_HDROP) {
                let hdrop = HDROP(handle.0);
                let count = DragQueryFileW(hdrop, u32::MAX, None);
                let mut paths = Vec::new();
                for i in 0..count.min(32) {
                    let len = DragQueryFileW(hdrop, i, None);
                    if len > 0 {
                        let mut buf = vec![0u16; (len + 1) as usize];
                        let copied = DragQueryFileW(hdrop, i, Some(&mut buf));
                        if copied > 0 {
                            paths.push(String::from_utf16_lossy(&buf[..copied as usize]));
                        }
                    }
                }
                if !paths.is_empty() {
                    let _ = CloseClipboard();
                    return Some(ClipboardPayload::Files {
                        paths,
                        formats,
                        source_exe,
                        source_name,
                    });
                }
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
    prune_wake: Arc<(Mutex<bool>, Condvar)>,
    ocr_tx: Sender<(String, Vec<u8>)>,
    last_target_hwnd: Arc<Mutex<Option<isize>>>,
    #[cfg(windows)]
    listener_state: Arc<Mutex<(Option<isize>, bool)>>,
    pruner_join: Mutex<Option<JoinHandle<()>>>,
    #[cfg(windows)]
    listener_join: Mutex<Option<JoinHandle<()>>>,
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
        let prune_wake = Arc::new((Mutex::new(false), Condvar::new()));
        let last_target = Arc::new(Mutex::new(None::<isize>));
        let (ocr_tx, ocr_rx) = mpsc::channel::<(String, Vec<u8>)>();

        // Serial background OCR worker: images never block ingestion or UI.
        let store_ocr = store.clone();
        let cb_ocr = Arc::clone(&on_change);
        let _ = thread::Builder::new()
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
            });

        // Background 6-hour retention pruning scheduler parked on a Condvar for instant shutdown.
        let store_prune = store.clone();
        let ret_clone = Arc::clone(&retention_arc);
        let wake_clone = Arc::clone(&prune_wake);
        let pruner_join = thread::Builder::new()
            .name("sm-clipboard-pruner".into())
            .spawn(move || {
                const SIX_HOURS: Duration = Duration::from_secs(6 * 3600);
                let (lock, cvar) = &*wake_clone;
                let mut stopped = lock_unpoisoned(lock);
                while !*stopped {
                    let (guard, timeout_res) = cvar
                        .wait_timeout(stopped, SIX_HOURS)
                        .unwrap_or_else(|e| e.into_inner());
                    stopped = guard;
                    if *stopped {
                        break;
                    }
                    if timeout_res.timed_out() {
                        drop(stopped);
                        let (days, max_items) = *lock_unpoisoned(&ret_clone);
                        let _ = store_prune.prune_clipboard(days, max_items);
                        let _ = store_prune.sweep_orphaned_clipboard_media(Duration::from_secs(30));
                        stopped = lock_unpoisoned(lock);
                    }
                }
            })
            .ok();

        #[cfg(windows)]
        let listener_state = Arc::new(Mutex::new((None::<isize>, false)));

        #[cfg(windows)]
        let listener_join = {
            let store_l = store.clone();
            let ignored_l = Arc::clone(&ignored_arc);
            let ocr_enabled_l = Arc::clone(&ocr_arc);
            let ocr_tx_l = ocr_tx.clone();
            let cb_l = Arc::clone(&on_change);
            let state_slot = Arc::clone(&listener_state);
            let target_slot = Arc::clone(&last_target);
            thread::Builder::new()
                .name("sm-clipboard-listener".into())
                .spawn(move || {
                    run_win32_clipboard_loop(
                        store_l,
                        ignored_l,
                        ocr_enabled_l,
                        ocr_tx_l,
                        cb_l,
                        state_slot,
                        target_slot,
                    );
                })
                .ok()
        };

        Self {
            ignored_apps: ignored_arc,
            bg_ocr_enabled: ocr_arc,
            retention: retention_arc,
            stop_flag,
            prune_wake,
            ocr_tx,
            last_target_hwnd: last_target,
            #[cfg(windows)]
            listener_state,
            pruner_join: Mutex::new(pruner_join),
            #[cfg(windows)]
            listener_join: Mutex::new(listener_join),
        }
    }

    pub fn update_config(&self, ignored_apps: Vec<String>, bg_ocr_enabled: bool) {
        *lock_unpoisoned(&self.ignored_apps) = ignored_apps;
        *lock_unpoisoned(&self.bg_ocr_enabled) = bg_ocr_enabled;
    }

    pub fn update_retention(&self, retention_days: u32, max_items: u32) {
        *lock_unpoisoned(&self.retention) = (retention_days, max_items);
    }

    pub fn record_target_hwnd(&self, hwnd: isize) {
        if hwnd != 0 {
            *lock_unpoisoned(&self.last_target_hwnd) = Some(hwnd);
        }
    }

    pub fn last_target_hwnd(&self) -> Option<isize> {
        *lock_unpoisoned(&self.last_target_hwnd)
    }

    pub fn enqueue_ocr(&self, item_id: String, png_bytes: Vec<u8>) {
        let _ = self.ocr_tx.send((item_id, png_bytes));
    }

    /// Directly ingests a ScreenMind screenshot / OCR / Pin PNG into Super Clipboard SQLite,
    /// bypassing the self-write sequence guard and optionally enqueueing background OCR.
    pub fn ingest_image_bytes(
        &self,
        store: &SqliteStore,
        png_bytes: &[u8],
        source_name: &str,
        ocr_text: Option<String>,
    ) -> Result<String, String> {
        let dims = png::Decoder::new(std::io::Cursor::new(png_bytes))
            .read_info()
            .map(|r| (r.info().width, r.info().height))
            .unwrap_or((0, 0));
        let thumb = generate_thumbnail_png(png_bytes, 160).unwrap_or_else(|_| png_bytes.to_vec());
        let (media_path, thumb_path) = if !store.root_dir().as_os_str().is_empty() {
            let (m, t) = store
                .save_clipboard_media(png_bytes, &thumb)
                .map_err(|e| e.to_string())?;
            (Some(m), Some(t))
        } else {
            (None, None)
        };
        let ts = now_millis();
        let id = Uuid::new_v4().to_string();
        let rec = ClipboardRecord {
            id: id.clone(),
            content_type: "image".into(),
            content_hash: sha256_hex(png_bytes),
            text_content: None,
            ocr_text: ocr_text.clone(),
            media_path,
            thumb_path,
            source_app_id: Some("ScreenMind.exe".into()),
            source_app_name: source_name.to_string(),
            meta_summary: format!("{}×{}", dims.0, dims.1),
            is_pinned: false,
            copy_count: 1,
            created_at: ts,
            last_used_at: ts,
        };
        store.upsert_clipboard(&rec).map_err(|e| e.to_string())?;
        if ocr_text.is_none() && *lock_unpoisoned(&self.bg_ocr_enabled) {
            self.enqueue_ocr(id.clone(), png_bytes.to_vec());
        }
        Ok(id)
    }

    /// Directly ingests an exported file path (e.g. MP4 / MOV / GIF / PDF) into Super Clipboard.
    pub fn ingest_file_entry(
        &self,
        store: &SqliteStore,
        file_path: &str,
        summary: &str,
        source_name: &str,
    ) -> Result<String, String> {
        let ts = now_millis();
        let id = Uuid::new_v4().to_string();
        let rec = ClipboardRecord {
            id: id.clone(),
            content_type: "file".into(),
            content_hash: sha256_hex(file_path.as_bytes()),
            text_content: Some(file_path.to_string()),
            ocr_text: None,
            media_path: Some(file_path.to_string()),
            thumb_path: None,
            source_app_id: Some("ScreenMind.exe".into()),
            source_app_name: source_name.to_string(),
            meta_summary: summary.to_string(),
            is_pinned: false,
            copy_count: 1,
            created_at: ts,
            last_used_at: ts,
        };
        store.upsert_clipboard(&rec).map_err(|e| e.to_string())?;
        Ok(id)
    }

    /// Gracefully stops the clipboard listener, WinEvent hook, and background retention pruner.
    pub fn shutdown(&self) {
        self.stop_flag.store(true, Ordering::SeqCst);
        {
            let (lock, cvar) = &*self.prune_wake;
            *lock_unpoisoned(lock) = true;
            cvar.notify_all();
        }
        #[cfg(windows)]
        {
            let hwnd_opt = {
                let mut guard = lock_unpoisoned(&self.listener_state);
                guard.1 = true;
                guard.0.take()
            };
            if let Some(raw) = hwnd_opt {
                use windows::Win32::Foundation::{HWND, LPARAM, WPARAM};
                use windows::Win32::UI::WindowsAndMessaging::{PostMessageW, WM_CLOSE};
                unsafe {
                    let _ = PostMessageW(HWND(raw as *mut _), WM_CLOSE, WPARAM(0), LPARAM(0));
                }
            }
            if let Some(h) = lock_unpoisoned(&self.listener_join).take() {
                let _ = h.join();
            }
        }
        if let Some(h) = lock_unpoisoned(&self.pruner_join).take() {
            let _ = h.join();
        }
    }
}

impl Drop for ClipboardService {
    fn drop(&mut self) {
        self.shutdown();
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
    let ignored = lock_unpoisoned(&ctx.ignored_apps).clone();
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
                if *lock_unpoisoned(&ctx.bg_ocr_enabled) {
                    let _ = ctx.ocr_tx.send((id, png_bytes));
                }
            }
        }
        ClipboardPayload::Files {
            paths,
            formats,
            source_exe,
            source_name,
        } => {
            if should_ignore_formats(&formats) || should_ignore_process(&source_exe, &ignored) || paths.is_empty() {
                return;
            }
            let joined = paths.join("\n");
            let hash = sha256_hex(joined.as_bytes());
            let first = paths[0].clone();
            let first_name = Path::new(&first)
                .file_name()
                .and_then(|n| n.to_str())
                .unwrap_or(&first)
                .to_string();
            let summary = if paths.len() == 1 {
                first_name
            } else {
                format!("{first_name} (+{} files)", paths.len() - 1)
            };
            let id = Uuid::new_v4().to_string();
            let rec = ClipboardRecord {
                id: id.clone(),
                content_type: "file".into(),
                content_hash: hash,
                text_content: Some(joined),
                ocr_text: None,
                media_path: Some(first),
                thumb_path: None,
                source_app_id: if source_exe.is_empty() { None } else { Some(source_exe) },
                source_app_name: source_name,
                meta_summary: summary,
                is_pinned: false,
                copy_count: 1,
                created_at: ts,
                last_used_at: ts,
            };
            if ctx.store.upsert_clipboard(&rec).is_ok() {
                (ctx.on_change)(&id);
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
    state_slot: Arc<Mutex<(Option<isize>, bool)>>,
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
        GetWindowThreadProcessId, PostQuitMessage, RegisterClassExW, TranslateMessage,
        EVENT_SYSTEM_FOREGROUND, HWND_MESSAGE, MSG, WINEVENT_OUTOFCONTEXT, WINEVENT_SKIPOWNPROCESS,
        WM_CLIPBOARDUPDATE, WM_CLOSE, WM_DESTROY, WINDOW_EX_STYLE, WINDOW_STYLE, WNDCLASSEXW,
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
        let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
            if event != EVENT_SYSTEM_FOREGROUND || hwnd.0.is_null() {
                return;
            }
            let mut pid = 0u32;
            GetWindowThreadProcessId(hwnd, Some(&mut pid));
            if pid != 0 && pid != std::process::id() {
                TARGET_HWND_SLOT.with(|cell| {
                    if let Some(slot) = cell.borrow().as_ref() {
                        *lock_unpoisoned(slot) = Some(hwnd.0 as isize);
                    }
                });
            }
        }));
    }

    unsafe extern "system" fn wnd_proc(
        hwnd: HWND,
        msg: u32,
        wparam: WPARAM,
        lparam: LPARAM,
    ) -> LRESULT {
        let res = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| match msg {
            WM_CLIPBOARDUPDATE => {
                use windows::Win32::System::DataExchange::GetClipboardSequenceNumber;
                let cur_seq = GetClipboardSequenceNumber();
                if now_epoch_ms() <= SELF_WRITE_SUPPRESS_UNTIL_MS.load(Ordering::SeqCst)
                    || (cur_seq != 0 && cur_seq == SELF_WRITE_SEQ.load(Ordering::SeqCst))
                {
                    return Some(LRESULT(0));
                }
                if let Some(payload) = read_clipboard_payload() {
                    LISTENER_CTX.with(|cell| {
                        if let Some(ctx) = cell.borrow().as_ref() {
                            ingest_payload(ctx, payload);
                        }
                    });
                }
                Some(LRESULT(0))
            }
            WM_CLOSE => {
                let _ = DestroyWindow(hwnd);
                Some(LRESULT(0))
            }
            WM_DESTROY => {
                PostQuitMessage(0);
                Some(LRESULT(0))
            }
            _ => None,
        }));
        match res {
            Ok(Some(lres)) => lres,
            _ => DefWindowProcW(hwnd, msg, wparam, lparam),
        }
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
        {
            let mut guard = lock_unpoisoned(&state_slot);
            if guard.1 {
                drop(guard);
                let _ = DestroyWindow(hwnd);
                return;
            }
            guard.0 = Some(hwnd.0 as isize);
        }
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

        let mut msg = MSG::default();
        // Win32 GetMessageW returns >0 for messages, 0 for WM_QUIT, and -1 on error.
        while GetMessageW(&mut msg, HWND::default(), 0, 0).0 > 0 {
            let _ = TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
        if !hook.0.is_null() {
            let _ = UnhookWinEvent(hook);
        }
        let _ = RemoveClipboardFormatListener(hwnd);
        let _ = DestroyWindow(hwnd);
        lock_unpoisoned(&state_slot).0 = None;
    }
    LISTENER_CTX.with(|cell| {
        *cell.borrow_mut() = None;
    });
    TARGET_HWND_SLOT.with(|cell| {
        *cell.borrow_mut() = None;
    });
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

    #[test]
    fn png_cf_dib_roundtrip_and_hdrop_layout() {
        let w = 8u32;
        let h = 6u32;
        let mut rgba = vec![0u8; (w * h * 4) as usize];
        for i in 0..(w * h) as usize {
            rgba[i * 4] = (i * 5) as u8;
            rgba[i * 4 + 1] = 120;
            rgba[i * 4 + 2] = 240;
            rgba[i * 4 + 3] = 255;
        }
        let mut png_src = Vec::new();
        {
            let mut enc = png::Encoder::new(std::io::Cursor::new(&mut png_src), w, h);
            enc.set_color(png::ColorType::Rgba);
            enc.set_depth(png::BitDepth::Eight);
            enc.write_header().unwrap().write_image_data(&rgba).unwrap();
        }
        let (dib, dw, dh) = png_bytes_to_cf_dib(&png_src).unwrap();
        assert_eq!((dw, dh), (w, h));
        let (png_back, bw, bh) = cf_dib_to_png_bytes(&dib).unwrap();
        assert_eq!((bw, bh), (w, h));
        assert!(png_back.len() > 24);

        let hdrop = build_hdrop_bytes(&["D:\\test\\clip.mp4".into()]);
        assert_eq!(u32::from_le_bytes(hdrop[0..4].try_into().unwrap()), 20);
        assert_eq!(u32::from_le_bytes(hdrop[16..20].try_into().unwrap()), 1);
        assert!(hdrop.ends_with(&[0, 0, 0, 0]));
    }

    #[test]
    fn cf_dib_rejects_malformed_and_oversized_headers() {
        assert!(cf_dib_to_png_bytes(&[0u8; 16]).is_err());
        // Header claiming 100000 x 100000 32-bpp must be rejected cleanly
        let mut huge = vec![0u8; 64];
        huge[0..4].copy_from_slice(&40u32.to_le_bytes());
        huge[4..8].copy_from_slice(&100_000i32.to_le_bytes());
        huge[8..12].copy_from_slice(&100_000i32.to_le_bytes());
        huge[12..14].copy_from_slice(&1u16.to_le_bytes());
        huge[14..16].copy_from_slice(&32u16.to_le_bytes());
        assert!(cf_dib_to_png_bytes(&huge).is_err());
        // Header with biSize < 40 must be rejected
        let mut bad_hdr = vec![0u8; 64];
        bad_hdr[0..4].copy_from_slice(&12u32.to_le_bytes());
        assert!(cf_dib_to_png_bytes(&bad_hdr).is_err());
    }

    #[cfg(windows)]
    #[test]
    fn extract_exe_icon_png_safe_32x32_for_system_exe() {
        let dir = std::env::temp_dir().join(format!("sm-icon-test-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&dir).unwrap();
        let out = extract_exe_icon_png("explorer.exe", &dir);
        if let Some(path) = out {
            let bytes = std::fs::read(&path).unwrap();
            let reader = png::Decoder::new(std::io::Cursor::new(&bytes))
                .read_info()
                .unwrap();
            assert_eq!(reader.info().width, 32);
            assert_eq!(reader.info().height, 32);
        }
        let _ = std::fs::remove_dir_all(&dir);
    }
}
