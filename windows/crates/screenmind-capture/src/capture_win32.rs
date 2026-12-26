//! Win32 multi-monitor enumeration, DWM window snap, region screenshot capture,
//! and 11x11 pixel loupe / eyedropper for ScreenMind Windows.

use crate::DetectedWindow;
use serde::{Deserialize, Serialize};
use std::io::Cursor;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MonitorInfo {
    pub id: String,
    pub name: String,
    pub left: i32,
    pub top: i32,
    pub width: i32,
    pub height: i32,
    pub scale: f64,
    pub is_primary: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LoupeSample {
    pub x: i32,
    pub y: i32,
    pub hex: String,
    pub r: u8,
    pub g: u8,
    pub b: u8,
    pub grid_size: usize,
    /// Row-major `grid_size * grid_size` `#RRGGBB` pixel values centered at `(x, y)`.
    pub pixels: Vec<String>,
}

#[derive(Debug, Clone)]
pub struct RgbaImage {
    pub width: u32,
    pub height: u32,
    pub data: Vec<u8>,
}

/// Encodes an RGBA8 buffer to PNG bytes using the `png` crate.
pub fn encode_rgba_to_png(rgba: &[u8], width: u32, height: u32) -> Result<Vec<u8>, String> {
    let expected = (width as usize)
        .checked_mul(height as usize)
        .and_then(|n| n.checked_mul(4))
        .ok_or_else(|| "image dimensions overflow".to_string())?;
    if rgba.len() != expected {
        return Err(format!(
            "RGBA buffer length mismatch: got {}, expected {expected}",
            rgba.len()
        ));
    }
    let mut out = Vec::new();
    {
        let mut encoder = png::Encoder::new(Cursor::new(&mut out), width, height);
        encoder.set_color(png::ColorType::Rgba);
        encoder.set_depth(png::BitDepth::Eight);
        let mut writer = encoder.write_header().map_err(|e| e.to_string())?;
        writer.write_image_data(rgba).map_err(|e| e.to_string())?;
    }
    Ok(out)
}

/// Decodes PNG bytes into RGBA8 pixels.
pub fn decode_png_to_rgba(png_bytes: &[u8]) -> Result<RgbaImage, String> {
    let mut decoder = png::Decoder::new(Cursor::new(png_bytes));
    decoder.set_transformations(png::Transformations::EXPAND | png::Transformations::STRIP_16);
    let mut reader = decoder.read_info().map_err(|e| e.to_string())?;
    let mut buf = vec![0; reader.output_buffer_size()];
    let info = reader.next_frame(&mut buf).map_err(|e| e.to_string())?;
    let raw = &buf[..info.buffer_size()];
    let cap = (info.width as usize)
        .checked_mul(info.height as usize)
        .and_then(|n| n.checked_mul(4))
        .ok_or_else(|| "PNG dimensions overflow".to_string())?;
    let rgba = match info.color_type {
        png::ColorType::Rgba => raw.to_vec(),
        png::ColorType::Rgb => {
            let mut v = Vec::with_capacity(cap);
            for c in raw.chunks_exact(3) {
                v.extend_from_slice(&[c[0], c[1], c[2], 255]);
            }
            v
        }
        png::ColorType::GrayscaleAlpha => {
            let mut v = Vec::with_capacity(cap);
            for c in raw.chunks_exact(2) {
                v.extend_from_slice(&[c[0], c[0], c[0], c[1]]);
            }
            v
        }
        png::ColorType::Grayscale => {
            let mut v = Vec::with_capacity(cap);
            for &g in raw {
                v.extend_from_slice(&[g, g, g, 255]);
            }
            v
        }
        other => return Err(format!("unsupported PNG color type: {other:?}")),
    };
    Ok(RgbaImage {
        width: info.width,
        height: info.height,
        data: rgba,
    })
}

/// Enumerates all connected monitors with PerMonitorV2 DPI scale factors.
#[cfg(windows)]
pub fn enumerate_monitors() -> Vec<MonitorInfo> {
    use windows::Win32::Foundation::{BOOL, LPARAM, RECT};
    use windows::Win32::Graphics::Gdi::{
        EnumDisplayMonitors, GetMonitorInfoW, HDC, HMONITOR, MONITORINFOEXW,
    };
    use windows::Win32::UI::HiDpi::{GetDpiForMonitor, MDT_EFFECTIVE_DPI};

    unsafe extern "system" fn callback(
        hmonitor: HMONITOR,
        _hdc: HDC,
        _rect: *mut RECT,
        lparam: LPARAM,
    ) -> BOOL {
        let out = &mut *(lparam.0 as *mut Vec<MonitorInfo>);
        let mut info = MONITORINFOEXW::default();
        info.monitorInfo.cbSize = std::mem::size_of::<MONITORINFOEXW>() as u32;
        if GetMonitorInfoW(hmonitor, &mut info.monitorInfo as *mut _).as_bool() {
            let rc = info.monitorInfo.rcMonitor;
            let mut dpi_x: u32 = 96;
            let mut dpi_y: u32 = 96;
            let _ = GetDpiForMonitor(hmonitor, MDT_EFFECTIVE_DPI, &mut dpi_x, &mut dpi_y);
            let nul_pos = info
                .szDevice
                .iter()
                .position(|&c| c == 0)
                .unwrap_or(info.szDevice.len());
            let name = String::from_utf16_lossy(&info.szDevice[..nul_pos]);
            let is_primary = (info.monitorInfo.dwFlags & 1) != 0;
            out.push(MonitorInfo {
                id: format!("monitor-{}", out.len()),
                name,
                left: rc.left,
                top: rc.top,
                width: (rc.right - rc.left).max(1),
                height: (rc.bottom - rc.top).max(1),
                scale: (dpi_x as f64 / 96.0).max(0.5),
                is_primary,
            });
        }
        BOOL(1)
    }

    let mut monitors = Vec::new();
    unsafe {
        let _ = EnumDisplayMonitors(
            HDC::default(),
            None,
            Some(callback),
            LPARAM(&mut monitors as *mut _ as isize),
        );
    }
    monitors
}

#[cfg(not(windows))]
pub fn enumerate_monitors() -> Vec<MonitorInfo> {
    Vec::new()
}

/// Enumerates visible top-level windows using `DWMWA_EXTENDED_FRAME_BOUNDS` and `DWMWA_CLOAKED`.
#[cfg(windows)]
pub fn enumerate_visible_windows(exclude_self_pid: u32) -> Vec<DetectedWindow> {
    use windows::Win32::Foundation::{BOOL, HWND, LPARAM, RECT};
    use windows::Win32::Graphics::Dwm::{
        DwmGetWindowAttribute, DWMWA_CLOAKED, DWMWA_EXTENDED_FRAME_BOUNDS,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        EnumWindows, GetWindowLongW, GetWindowTextLengthW, GetWindowTextW,
        GetWindowThreadProcessId, IsIconic, IsWindowVisible, GWL_EXSTYLE, WS_EX_TOOLWINDOW,
    };

    unsafe extern "system" fn callback(hwnd: HWND, lparam: LPARAM) -> BOOL {
        let out = &mut *(lparam.0 as *mut Vec<DetectedWindow>);
        if !IsWindowVisible(hwnd).as_bool() || IsIconic(hwnd).as_bool() {
            return BOOL(1);
        }
        let ex_style = GetWindowLongW(hwnd, GWL_EXSTYLE) as u32;
        let is_tool_window = (ex_style & WS_EX_TOOLWINDOW.0) != 0;

        let mut cloaked: u32 = 0;
        let _ = DwmGetWindowAttribute(
            hwnd,
            DWMWA_CLOAKED,
            &mut cloaked as *mut _ as *mut _,
            std::mem::size_of::<u32>() as u32,
        );
        let is_cloaked = cloaked != 0;

        let mut rect = RECT::default();
        let hr = DwmGetWindowAttribute(
            hwnd,
            DWMWA_EXTENDED_FRAME_BOUNDS,
            &mut rect as *mut _ as *mut _,
            std::mem::size_of::<RECT>() as u32,
        );
        if hr.is_err() {
            return BOOL(1);
        }
        let mut pid: u32 = 0;
        GetWindowThreadProcessId(hwnd, Some(&mut pid));
        let len = GetWindowTextLengthW(hwnd);
        let title = if len > 0 {
            let mut buf = vec![0u16; (len + 1) as usize];
            let copied = GetWindowTextW(hwnd, &mut buf);
            String::from_utf16_lossy(&buf[..copied as usize])
        } else {
            String::new()
        };
        out.push(DetectedWindow {
            hwnd: hwnd.0 as isize,
            pid,
            title,
            left: rect.left,
            top: rect.top,
            right: rect.right,
            bottom: rect.bottom,
            is_cloaked,
            is_tool_window,
        });
        BOOL(1)
    }

    let mut windows = Vec::new();
    unsafe {
        let _ = EnumWindows(Some(callback), LPARAM(&mut windows as *mut _ as isize));
    }
    crate::filter_eligible_windows(windows, exclude_self_pid)
}

#[cfg(not(windows))]
pub fn enumerate_visible_windows(_exclude_self_pid: u32) -> Vec<DetectedWindow> {
    Vec::new()
}

/// Captures a screen rectangle `(x, y, width, height)` in physical pixels via GDI BitBlt.
#[cfg(windows)]
pub fn capture_region_rgba(x: i32, y: i32, width: i32, height: i32) -> Result<RgbaImage, String> {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::Graphics::Gdi::{
        BitBlt, CreateCompatibleBitmap, CreateCompatibleDC, DeleteDC, DeleteObject, GetDC,
        GetDIBits, ReleaseDC, SelectObject, BITMAPINFO, BITMAPINFOHEADER, BI_RGB, CAPTUREBLT,
        DIB_RGB_COLORS, HBITMAP, HDC, SRCCOPY,
    };

    struct ScreenDcGuard(HDC);
    impl Drop for ScreenDcGuard {
        fn drop(&mut self) {
            if !self.0.0.is_null() {
                unsafe { ReleaseDC(HWND::default(), self.0) };
            }
        }
    }
    struct MemDcGuard(HDC);
    impl Drop for MemDcGuard {
        fn drop(&mut self) {
            if !self.0.0.is_null() {
                unsafe {
                    let _ = DeleteDC(self.0);
                }
            }
        }
    }
    struct HbitmapGuard(HBITMAP);
    impl Drop for HbitmapGuard {
        fn drop(&mut self) {
            if !self.0.0.is_null() {
                unsafe {
                    let _ = DeleteObject(self.0);
                }
            }
        }
    }

    let w = width.max(1);
    let h = height.max(1);
    let byte_len = (w as usize)
        .checked_mul(h as usize)
        .and_then(|n| n.checked_mul(4))
        .ok_or_else(|| "capture region dimensions overflow".to_string())?;
    unsafe {
        let screen_dc = GetDC(HWND::default());
        if screen_dc.0.is_null() {
            return Err("GetDC(screen) returned null".into());
        }
        let _screen_guard = ScreenDcGuard(screen_dc);

        let mem_dc = CreateCompatibleDC(screen_dc);
        if mem_dc.0.is_null() {
            return Err("CreateCompatibleDC failed".into());
        }
        let _mem_guard = MemDcGuard(mem_dc);

        let hbmp = CreateCompatibleBitmap(screen_dc, w, h);
        if hbmp.0.is_null() {
            return Err("CreateCompatibleBitmap failed".into());
        }
        let _bmp_guard = HbitmapGuard(hbmp);

        let old = SelectObject(mem_dc, hbmp);
        let blt_ok = BitBlt(mem_dc, 0, 0, w, h, screen_dc, x, y, SRCCOPY | CAPTUREBLT);
        // Win32 GDI contract: deselect hbmp from mem_dc BEFORE calling GetDIBits!
        SelectObject(mem_dc, old);
        if blt_ok.is_err() {
            return Err("BitBlt failed".into());
        }

        let mut bi = BITMAPINFO::default();
        bi.bmiHeader = BITMAPINFOHEADER {
            biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
            biWidth: w,
            biHeight: -h, // top-down DIB
            biPlanes: 1,
            biBitCount: 32,
            biCompression: BI_RGB.0,
            ..Default::default()
        };
        let mut bgra = vec![0u8; byte_len];
        let lines = GetDIBits(
            mem_dc,
            hbmp,
            0,
            h as u32,
            Some(bgra.as_mut_ptr() as *mut _),
            &mut bi,
            DIB_RGB_COLORS,
        );

        if lines == 0 {
            return Err("GetDIBits returned 0 scanlines".into());
        }
        // Convert BGRA -> RGBA with opaque alpha.
        for px in bgra.chunks_exact_mut(4) {
            px.swap(0, 2);
            px[3] = 255;
        }
        Ok(RgbaImage {
            width: w as u32,
            height: h as u32,
            data: bgra,
        })
    }
}

#[cfg(not(windows))]
pub fn capture_region_rgba(_x: i32, _y: i32, _width: i32, _height: i32) -> Result<RgbaImage, String> {
    Err("screen capture requires Windows".into())
}

/// Captures the primary virtual desktop bounds as PNG bytes.
#[cfg(windows)]
pub fn capture_virtual_screen_png() -> Result<(Vec<u8>, i32, i32, u32, u32), String> {
    use windows::Win32::UI::WindowsAndMessaging::{
        GetSystemMetrics, SM_CXVIRTUALSCREEN, SM_CYVIRTUALSCREEN, SM_XVIRTUALSCREEN,
        SM_YVIRTUALSCREEN,
    };
    let (x, y, w, h) = unsafe {
        (
            GetSystemMetrics(SM_XVIRTUALSCREEN),
            GetSystemMetrics(SM_YVIRTUALSCREEN),
            GetSystemMetrics(SM_CXVIRTUALSCREEN).max(1),
            GetSystemMetrics(SM_CYVIRTUALSCREEN).max(1),
        )
    };
    let img = capture_region_rgba(x, y, w, h)?;
    let png = encode_rgba_to_png(&img.data, img.width, img.height)?;
    Ok((png, x, y, img.width, img.height))
}

#[cfg(not(windows))]
pub fn capture_virtual_screen_png() -> Result<(Vec<u8>, i32, i32, u32, u32), String> {
    Err("screen capture requires Windows".into())
}

/// Captures the current foreground window (automatically skipping ScreenMind's own process
/// by walking Z-order when a ScreenMind window is focused) as PNG bytes and title.
#[cfg(windows)]
pub fn capture_frontmost_window_png() -> Result<(Vec<u8>, String), String> {
    use windows::Win32::Foundation::{HWND, RECT};
    use windows::Win32::Graphics::Dwm::{
        DwmGetWindowAttribute, DWMWA_CLOAKED, DWMWA_EXTENDED_FRAME_BOUNDS,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        GetForegroundWindow, GetWindow, GetWindowLongW, GetWindowTextLengthW, GetWindowTextW,
        GetWindowThreadProcessId, IsIconic, IsWindowVisible, GWL_EXSTYLE, GW_HWNDNEXT,
        WS_EX_TOOLWINDOW,
    };
    let self_pid = std::process::id();
    let mut hwnd: HWND = unsafe { GetForegroundWindow() };
    let mut target: Option<(HWND, RECT, String)> = None;

    // Walk Z-order from foreground window until we find the top visible non-ScreenMind window
    let mut guard = 0;
    while !hwnd.0.is_null() && guard < 128 {
        guard += 1;
        let eligible = unsafe {
            let mut pid: u32 = 0;
            GetWindowThreadProcessId(hwnd, Some(&mut pid));
            if pid == self_pid || !IsWindowVisible(hwnd).as_bool() || IsIconic(hwnd).as_bool() {
                false
            } else {
                let ex = GetWindowLongW(hwnd, GWL_EXSTYLE) as u32;
                let mut cloaked: u32 = 0;
                let _ = DwmGetWindowAttribute(
                    hwnd,
                    DWMWA_CLOAKED,
                    &mut cloaked as *mut _ as *mut _,
                    std::mem::size_of::<u32>() as u32,
                );
                (ex & WS_EX_TOOLWINDOW.0) == 0 && cloaked == 0
            }
        };
        if eligible {
            let mut rect = RECT::default();
            let hr = unsafe {
                DwmGetWindowAttribute(
                    hwnd,
                    DWMWA_EXTENDED_FRAME_BOUNDS,
                    &mut rect as *mut _ as *mut _,
                    std::mem::size_of::<RECT>() as u32,
                )
            };
            if hr.is_ok() && (rect.right - rect.left) >= 80 && (rect.bottom - rect.top) >= 60 {
                let title = unsafe {
                    let len = GetWindowTextLengthW(hwnd);
                    if len > 0 {
                        let mut buf = vec![0u16; (len + 1) as usize];
                        let copied = GetWindowTextW(hwnd, &mut buf);
                        String::from_utf16_lossy(&buf[..copied as usize])
                    } else {
                        String::new()
                    }
                };
                if !title.is_empty() && title != "Program Manager" {
                    target = Some((hwnd, rect, title));
                    break;
                }
            }
        }
        hwnd = unsafe { GetWindow(hwnd, GW_HWNDNEXT).unwrap_or(HWND::default()) };
    }

    let (_hwnd, rect, title) = target.ok_or_else(|| "no eligible foreground window".to_string())?;
    let w = (rect.right - rect.left).max(1);
    let h = (rect.bottom - rect.top).max(1);
    let img = capture_region_rgba(rect.left, rect.top, w, h)?;
    let png = encode_rgba_to_png(&img.data, img.width, img.height)?;
    Ok((png, title))
}

#[cfg(not(windows))]
pub fn capture_frontmost_window_png() -> Result<(Vec<u8>, String), String> {
    Err("window capture requires Windows".into())
}

/// Samples an `11x11` pixel patch centered at `(x, y)` (or current cursor if `None`).
#[cfg(windows)]
pub fn sample_pixel_and_loupe(coord: Option<(i32, i32)>) -> Result<LoupeSample, String> {
    use windows::Win32::Foundation::POINT;
    use windows::Win32::UI::WindowsAndMessaging::GetCursorPos;

    let (cx, cy) = match coord {
        Some(p) => p,
        None => unsafe {
            let mut pt = POINT::default();
            GetCursorPos(&mut pt).map_err(|e| e.to_string())?;
            (pt.x, pt.y)
        },
    };
    let grid: usize = 11;
    let half = (grid / 2) as i32;
    let img = capture_region_rgba(cx - half, cy - half, grid as i32, grid as i32)?;
    let mut pixels = Vec::with_capacity(grid * grid);
    for px in img.data.chunks_exact(4) {
        pixels.push(format!("#{:02X}{:02X}{:02X}", px[0], px[1], px[2]));
    }
    let center_idx = (half as usize * grid + half as usize) * 4;
    let r = img.data[center_idx];
    let g = img.data[center_idx + 1];
    let b = img.data[center_idx + 2];
    Ok(LoupeSample {
        x: cx,
        y: cy,
        hex: format!("#{:02X}{:02X}{:02X}", r, g, b),
        r,
        g,
        b,
        grid_size: grid,
        pixels,
    })
}

#[cfg(not(windows))]
pub fn sample_pixel_and_loupe(_coord: Option<(i32, i32)>) -> Result<LoupeSample, String> {
    Err("loupe sampling requires Windows".into())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn png_encode_decode_roundtrip() {
        let w = 4u32;
        let h = 4u32;
        let mut rgba = Vec::with_capacity((w * h * 4) as usize);
        for y in 0..h {
            for x in 0..w {
                rgba.extend_from_slice(&[(x * 60) as u8, (y * 60) as u8, 128, 255]);
            }
        }
        let png = encode_rgba_to_png(&rgba, w, h).unwrap();
        assert!(png.starts_with(&[137, 80, 78, 71]));
        let decoded = decode_png_to_rgba(&png).unwrap();
        assert_eq!(decoded.width, w);
        assert_eq!(decoded.height, h);
        assert_eq!(decoded.data, rgba);
    }

    #[cfg(windows)]
    #[test]
    fn enumerates_monitors_and_windows_on_windows() {
        let monitors = enumerate_monitors();
        assert!(!monitors.is_empty());
        assert!(monitors.iter().any(|m| m.is_primary));
        let _wins = enumerate_visible_windows(std::process::id());
    }
}
