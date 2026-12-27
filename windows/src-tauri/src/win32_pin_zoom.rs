//! Native Win32 `UpdateLayeredWindow` fixed-center zoom proxy for desktop `PinWindow`.
//!
//! Why this exists:
//! On Windows 11, resizing an out-of-process WebView2 HWND on every mouse-wheel tick causes
//! a 1-frame asynchronous mismatch between DWM's top-left `SetWindowPos` move and Chromium's
//! DirectComposition swapchain resize, producing visible diagonal jitter.
//!
//! During an active wheel-zoom gesture, this module displays a frameless `WS_EX_LAYERED`
//! topmost window directly over the Pin, locks its exact floating-point physical center
//! `(center_x, center_y)`, handles `WM_MOUSEWHEEL` natively at 120 FPS via `UpdateLayeredWindow`
//! (atomic position + size + premultiplied BGRA pixels in a single kernel DWM commit), and then
//! seamlessly hands the final settled bounds back to the WebView2 `PinWindow` with zero flash.

use serde::Serialize;

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct PinZoomCommitPayload {
    pub label: String,
    pub zoom: f64,
}

/// Computes exact uniform Pin dimensions and top-left origin around a strictly fixed physical center.
pub fn compute_centered_pin_bounds(
    center_x: f64,
    center_y: f64,
    fit_w: f64,
    fit_h: f64,
    zoom: f64,
    scale_factor: f64,
    pad_logical: f64,
) -> (i32, i32, i32, i32, i32, i32, i32) {
    let z = zoom.clamp(0.25, 2.5);
    let raw_w = (fit_w.max(1.0)) * z;
    let raw_h = (fit_h.max(1.0)) * z;
    let max_fit = (2200.0 / raw_w).min(2200.0 / raw_h).min(1.0);
    let fitted_w = raw_w * max_fit;
    let fitted_h = raw_h * max_fit;
    let min_fit = (80.0 / fitted_w.max(1.0))
        .max(80.0 / fitted_h.max(1.0))
        .max(1.0);
    let uniform = max_fit * min_fit;
    let img_logical_w = (raw_w * uniform).round().max(1.0);
    let img_logical_h = (raw_h * uniform).round().max(1.0);

    let sf = scale_factor.clamp(1.0, 4.0);
    let pad_px = (pad_logical * sf).round() as i32;
    let img_pw = (img_logical_w * sf).round().max(1.0) as i32;
    let img_ph = (img_logical_h * sf).round().max(1.0) as i32;
    let win_pw = img_pw + pad_px * 2;
    let win_ph = img_ph + pad_px * 2;
    let win_x = (center_x - (win_pw as f64) * 0.5).round() as i32;
    let win_y = (center_y - (win_ph as f64) * 0.5).round() as i32;
    (win_x, win_y, win_pw, win_ph, img_pw, img_ph, pad_px)
}

#[cfg(windows)]
mod imp {
    use super::{compute_centered_pin_bounds, PinZoomCommitPayload};
    use crate::win32_window;
    use std::cell::RefCell;
    use std::sync::mpsc::{self, Sender};
    use std::sync::{Mutex, OnceLock};
    use tauri::{AppHandle, Emitter, Manager};
    use windows::core::{w, PCWSTR};
    use windows::Win32::Foundation::{COLORREF, HINSTANCE, HWND, LPARAM, LRESULT, POINT, SIZE, WPARAM};
    use windows::Win32::Graphics::Gdi::{
        CreateCompatibleDC, CreateDIBSection, CreateFontW, DeleteDC, DeleteObject, GetDC,
        GetTextExtentPoint32W, ReleaseDC, SelectObject, SetBkMode, SetTextColor, TextOutW,
        AC_SRC_ALPHA, AC_SRC_OVER, ANTIALIASED_QUALITY, BITMAPINFO, BITMAPINFOHEADER, BI_RGB,
        BLENDFUNCTION, CLIP_DEFAULT_PRECIS, DEFAULT_CHARSET, DEFAULT_PITCH, DIB_RGB_COLORS,
        FF_SWISS, FW_SEMIBOLD, OUT_TT_PRECIS, TRANSPARENT,
    };
    use windows::Win32::System::LibraryLoader::GetModuleHandleW;
    use windows::Win32::UI::WindowsAndMessaging::{
        CreateWindowExW, DefWindowProcW, DispatchMessageW, GetMessageW, GetWindowLongW, KillTimer,
        LoadCursorW, PeekMessageW, PostMessageW, RegisterClassW, SetTimer, SetWindowPos,
        ShowWindow, TranslateMessage, UpdateLayeredWindow, GWL_EXSTYLE, HWND_NOTOPMOST,
        HWND_TOPMOST, IDC_ARROW, MSG, PM_REMOVE, SWP_NOACTIVATE, SWP_NOMOVE, SWP_NOSIZE,
        SWP_SHOWWINDOW, SW_HIDE, ULW_ALPHA, WM_APP, WM_LBUTTONDOWN, WM_MOUSEWHEEL, WM_RBUTTONDOWN,
        WM_TIMER, WNDCLASSW, WS_EX_LAYERED, WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW, WS_EX_TOPMOST,
        WS_POPUP,
    };

    const WM_PROXY_CMD: u32 = WM_APP + 41;
    const TIMER_COMMIT: usize = 1;
    const TIMER_SAFETY_HIDE: usize = 2;
    const PIN_SHADOW_PAD_LOGICAL: f64 = 12.0;
    const COMMIT_IDLE_MS: u32 = 240;

    enum ProxyCommand {
        Prewarm {
            image_path: String,
            rotation: i32,
            flip_h: bool,
            flip_v: bool,
            grayscale: bool,
        },
        StartOrWheel {
            app: AppHandle,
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
            ack: Option<Sender<bool>>,
        },
        FinishHide {
            label: String,
            force: bool,
        },
    }

    struct CachedSource {
        key: (String, i32, bool, bool, bool),
        w: u32,
        h: u32,
        rgba: Vec<u8>,
    }

    struct ActiveSession {
        app: AppHandle,
        label: String,
        pin_hwnd_raw: isize,
        pin_hidden: bool,
        center_x: f64,
        center_y: f64,
        fit_w: f64,
        fit_h: f64,
        scale_factor: f64,
        zoom: f64,
        opacity: f64,
        shadow_enabled: bool,
        last_bounds: (i32, i32, i32, i32),
        committed: bool,
    }

    struct ProxyThreadState {
        rx: mpsc::Receiver<ProxyCommand>,
        cache: Option<CachedSource>,
        session: Option<ActiveSession>,
    }

    thread_local! {
        static PROXY_STATE: RefCell<Option<ProxyThreadState>> = const { RefCell::new(None) };
    }

    struct ProxyHandle {
        tx: Sender<ProxyCommand>,
        hwnd_raw: isize,
    }

    static PROXY_HANDLE: OnceLock<Mutex<Option<ProxyHandle>>> = OnceLock::new();

    fn ensure_proxy() -> Result<(Sender<ProxyCommand>, isize), String> {
        let cell = PROXY_HANDLE.get_or_init(|| Mutex::new(None));
        let mut guard = cell.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(ref h) = *guard {
            return Ok((h.tx.clone(), h.hwnd_raw));
        }
        let (tx, rx) = mpsc::channel::<ProxyCommand>();
        let (ready_tx, ready_rx) = mpsc::channel::<Result<isize, String>>();
        std::thread::Builder::new()
            .name("screenmind-pin-zoom-proxy".into())
            .spawn(move || unsafe {
                let hinst = GetModuleHandleW(None).unwrap_or_default();
                let class_name = w!("ScreenMindPinZoomProxy");
                let wc = WNDCLASSW {
                    lpfnWndProc: Some(proxy_wnd_proc),
                    hInstance: HINSTANCE(hinst.0),
                    hCursor: LoadCursorW(None, IDC_ARROW).unwrap_or_default(),
                    lpszClassName: class_name,
                    ..Default::default()
                };
                let _ = RegisterClassW(&wc);
                let hwnd = match CreateWindowExW(
                    WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW,
                    class_name,
                    PCWSTR::null(),
                    WS_POPUP,
                    0,
                    0,
                    1,
                    1,
                    None,
                    None,
                    hinst,
                    None,
                ) {
                    Ok(h) => h,
                    Err(e) => {
                        let _ = ready_tx.send(Err(e.to_string()));
                        return;
                    }
                };
                PROXY_STATE.with(|st| {
                    *st.borrow_mut() = Some(ProxyThreadState {
                        rx,
                        cache: None,
                        session: None,
                    });
                });
                let _ = ready_tx.send(Ok(hwnd.0 as isize));
                let mut msg = MSG::default();
                while GetMessageW(&mut msg, None, 0, 0).as_bool() {
                    let _ = TranslateMessage(&msg);
                    DispatchMessageW(&msg);
                }
            })
            .map_err(|e| e.to_string())?;
        let hwnd_raw = ready_rx
            .recv()
            .map_err(|_| "pin zoom proxy thread exited early".to_string())??;
        *guard = Some(ProxyHandle {
            tx: tx.clone(),
            hwnd_raw,
        });
        Ok((tx, hwnd_raw))
    }

    pub fn prewarm(
        image_path: String,
        rotation: i32,
        flip_h: bool,
        flip_v: bool,
        grayscale: bool,
    ) {
        if let Ok((tx, hwnd_raw)) = ensure_proxy() {
            let _ = tx.send(ProxyCommand::Prewarm {
                image_path,
                rotation,
                flip_h,
                flip_v,
                grayscale,
            });
            unsafe {
                let _ = PostMessageW(HWND(hwnd_raw as *mut _), WM_PROXY_CMD, WPARAM(0), LPARAM(0));
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub fn start_or_wheel(
        app: AppHandle,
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
        let (tx, hwnd_raw) = ensure_proxy()?;
        let (ack_tx, ack_rx) = mpsc::channel::<bool>();
        tx.send(ProxyCommand::StartOrWheel {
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
            ack: Some(ack_tx),
        })
        .map_err(|e| e.to_string())?;
        unsafe {
            let _ = PostMessageW(HWND(hwnd_raw as *mut _), WM_PROXY_CMD, WPARAM(0), LPARAM(0));
        }
        Ok(ack_rx
            .recv_timeout(std::time::Duration::from_millis(600))
            .unwrap_or(false))
    }

    pub fn finish_hide(label: String, force: bool) {
        let Some(cell) = PROXY_HANDLE.get() else {
            return;
        };
        let guard = cell.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(ref h) = *guard {
            let _ = h.tx.send(ProxyCommand::FinishHide { label, force });
            unsafe {
                let _ = PostMessageW(HWND(h.hwnd_raw as *mut _), WM_PROXY_CMD, WPARAM(0), LPARAM(0));
            }
        }
    }

    fn decode_and_transform_source(
        path: &str,
        rotation: i32,
        flip_h: bool,
        flip_v: bool,
        grayscale: bool,
    ) -> Option<(u32, u32, Vec<u8>)> {
        let bytes = std::fs::read(path).ok()?;
        let img = screenmind_capture::capture_win32::decode_png_to_rgba(&bytes).ok()?;
        let (w, h, mut rgba) = (img.width, img.height, img.data);
        if w == 0 || h == 0 {
            return None;
        }
        if grayscale {
            for px in rgba.chunks_exact_mut(4) {
                let lum = ((px[0] as u32 * 77 + px[1] as u32 * 150 + px[2] as u32 * 29) >> 8) as u8;
                px[0] = lum;
                px[1] = lum;
                px[2] = lum;
            }
        }
        let rot = ((rotation % 360) + 360) % 360;
        if rot == 0 && !flip_h && !flip_v {
            return Some((w, h, rgba));
        }
        let (out_w, out_h) = if rot == 90 || rot == 270 { (h, w) } else { (w, h) };
        let mut out = vec![0u8; (out_w * out_h * 4) as usize];
        for sy in 0..h {
            for sx in 0..w {
                let fx = if flip_h { w - 1 - sx } else { sx };
                let fy = if flip_v { h - 1 - sy } else { sy };
                let (dx, dy) = match rot {
                    90 => (h - 1 - fy, fx),
                    180 => (w - 1 - fx, h - 1 - fy),
                    270 => (fy, w - 1 - fx),
                    _ => (fx, fy),
                };
                let si = ((sy * w + sx) * 4) as usize;
                let di = ((dy * out_w + dx) * 4) as usize;
                out[di..di + 4].copy_from_slice(&rgba[si..si + 4]);
            }
        }
        Some((out_w, out_h, out))
    }

    /// Rasterizes crisp anti-aliased Windows UI text (`Segoe UI Variable Text`, matching the
    /// Settings UI font stack) into an 8-bit alpha coverage mask so the zoom `%` HUD pill blends
    /// cleanly onto the premultiplied layered DIB with zero pixel-font blockiness and zero GDI alpha artifacts.
    pub(super) fn rasterize_hud_text_mask(text: &str, scale_factor: f32) -> Option<(i32, i32, Vec<u8>)> {
        let wide: Vec<u16> = text.encode_utf16().collect();
        if wide.is_empty() {
            return None;
        }
        unsafe {
            let hdc_screen = GetDC(None);
            let hdc = CreateCompatibleDC(hdc_screen);
            let font_px = -(12.5 * scale_factor.clamp(1.0, 4.0)).round() as i32;
            let hfont = CreateFontW(
                font_px,
                0,
                0,
                0,
                FW_SEMIBOLD.0 as i32,
                0,
                0,
                0,
                DEFAULT_CHARSET.0 as u32,
                OUT_TT_PRECIS.0 as u32,
                CLIP_DEFAULT_PRECIS.0 as u32,
                ANTIALIASED_QUALITY.0 as u32,
                (DEFAULT_PITCH.0 | FF_SWISS.0) as u32,
                w!("Segoe UI Variable Text"),
            );
            let old_font = SelectObject(hdc, hfont);
            let mut extent = SIZE::default();
            let measured = GetTextExtentPoint32W(hdc, &wide, &mut extent).as_bool();
            if !measured || extent.cx <= 0 || extent.cy <= 0 {
                let _ = SelectObject(hdc, old_font);
                let _ = DeleteObject(hfont);
                let _ = DeleteDC(hdc);
                let _ = ReleaseDC(None, hdc_screen);
                return None;
            }
            let tw = extent.cx + 2;
            let th = extent.cy + 2;
            let bmi = BITMAPINFO {
                bmiHeader: BITMAPINFOHEADER {
                    biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
                    biWidth: tw,
                    biHeight: -th,
                    biPlanes: 1,
                    biBitCount: 32,
                    biCompression: BI_RGB.0,
                    ..Default::default()
                },
                ..Default::default()
            };
            let mut bits_ptr: *mut std::ffi::c_void = std::ptr::null_mut();
            let Ok(hbmp) = CreateDIBSection(hdc, &bmi, DIB_RGB_COLORS, &mut bits_ptr, None, 0) else {
                let _ = SelectObject(hdc, old_font);
                let _ = DeleteObject(hfont);
                let _ = DeleteDC(hdc);
                let _ = ReleaseDC(None, hdc_screen);
                return None;
            };
            if bits_ptr.is_null() {
                let _ = DeleteObject(hbmp);
                let _ = SelectObject(hdc, old_font);
                let _ = DeleteObject(hfont);
                let _ = DeleteDC(hdc);
                let _ = ReleaseDC(None, hdc_screen);
                return None;
            }
            let old_bmp = SelectObject(hdc, hbmp);
            let raw = std::slice::from_raw_parts_mut(bits_ptr as *mut u8, (tw * th * 4) as usize);
            raw.fill(0);
            let _ = SetBkMode(hdc, TRANSPARENT);
            let _ = SetTextColor(hdc, COLORREF(0x00FF_FFFF));
            let _ = TextOutW(hdc, 1, 1, &wide);

            let mut mask = vec![0u8; (tw * th) as usize];
            for i in 0..(tw * th) as usize {
                // Grayscale anti-aliased white-on-black text: RGB channels equal exact glyph coverage.
                mask[i] = raw[i * 4 + 1];
            }

            let _ = SelectObject(hdc, old_bmp);
            let _ = DeleteObject(hbmp);
            let _ = SelectObject(hdc, old_font);
            let _ = DeleteObject(hfont);
            let _ = DeleteDC(hdc);
            let _ = ReleaseDC(None, hdc_screen);
            Some((tw, th, mask))
        }
    }

    #[inline]
    fn blend_over_premul_bgra(dst: &mut [u8], sr: f32, sg: f32, sb: f32, sa: f32) {
        if sa <= 0.001 {
            return;
        }
        let inv = 1.0 - sa;
        let db = dst[0] as f32;
        let dg = dst[1] as f32;
        let dr = dst[2] as f32;
        let da = dst[3] as f32;
        dst[0] = (sb * sa + db * inv).round().clamp(0.0, 255.0) as u8;
        dst[1] = (sg * sa + dg * inv).round().clamp(0.0, 255.0) as u8;
        dst[2] = (sr * sa + dr * inv).round().clamp(0.0, 255.0) as u8;
        dst[3] = (255.0 * sa + da * inv).round().clamp(0.0, 255.0) as u8;
    }

    #[inline]
    fn rounded_rect_sdf(px: f32, py: f32, left: f32, top: f32, w: f32, h: f32, r: f32) -> f32 {
        let cx = left + w * 0.5;
        let cy = top + h * 0.5;
        let hx = (w * 0.5 - r).max(0.0);
        let hy = (h * 0.5 - r).max(0.0);
        let dx = (px - cx).abs() - hx;
        let dy = (py - cy).abs() - hy;
        let outside = (dx.max(0.0).powi(2) + dy.max(0.0).powi(2)).sqrt();
        let inside = dx.max(dy).min(0.0);
        outside + inside - r
    }

    /// Per-theme luminous rim + 2-layer glow recipe matching `themes.css` (`--sm-pin-rim-border` / `--sm-pin-glow-shadow`).
    #[derive(Clone, Copy)]
    pub(super) struct PinThemeGlow {
        pub rim_rgb: (f32, f32, f32),
        pub rim_a: f32,
        pub outer_rgb: (f32, f32, f32),
        pub outer_blur_dp: f32,
        pub outer_a: f32,
        pub inner_rgb: (f32, f32, f32),
        pub inner_blur_dp: f32,
        pub inner_a: f32,
    }

    pub(super) fn theme_pin_glow(theme: screenmind_core::AppTheme) -> PinThemeGlow {
        match theme {
            screenmind_core::AppTheme::AppleMonochrome => PinThemeGlow {
                rim_rgb: (210.0, 214.0, 222.0),
                rim_a: 0.56,
                outer_rgb: (210.0, 214.0, 222.0),
                outer_blur_dp: 8.0,
                outer_a: 0.26,
                inner_rgb: (255.0, 255.0, 255.0),
                inner_blur_dp: 2.0,
                inner_a: 0.20,
            },
            screenmind_core::AppTheme::CitrusFrost => PinThemeGlow {
                rim_rgb: (234.0, 88.0, 12.0),
                rim_a: 0.52,
                outer_rgb: (234.0, 88.0, 12.0),
                outer_blur_dp: 8.0,
                outer_a: 0.28,
                inner_rgb: (251.0, 146.0, 60.0),
                inner_blur_dp: 2.0,
                inner_a: 0.22,
            },
            screenmind_core::AppTheme::LiquidCrystal => PinThemeGlow {
                rim_rgb: (56.0, 189.0, 248.0),
                rim_a: 0.54,
                outer_rgb: (56.0, 189.0, 248.0),
                outer_blur_dp: 9.0,
                outer_a: 0.30,
                inner_rgb: (125.0, 211.0, 252.0),
                inner_blur_dp: 2.0,
                inner_a: 0.24,
            },
            screenmind_core::AppTheme::MistFrosted => PinThemeGlow {
                rim_rgb: (10.0, 132.0, 255.0),
                rim_a: 0.48,
                outer_rgb: (10.0, 132.0, 255.0),
                outer_blur_dp: 8.0,
                outer_a: 0.26,
                inner_rgb: (96.0, 165.0, 250.0),
                inner_blur_dp: 2.0,
                inner_a: 0.22,
            },
            screenmind_core::AppTheme::ObsidianSmoked => PinThemeGlow {
                rim_rgb: (56.0, 189.0, 248.0),
                rim_a: 0.58,
                outer_rgb: (56.0, 189.0, 248.0),
                outer_blur_dp: 9.0,
                outer_a: 0.32,
                inner_rgb: (125.0, 211.0, 252.0),
                inner_blur_dp: 2.5,
                inner_a: 0.24,
            },
            screenmind_core::AppTheme::SakuraMist => PinThemeGlow {
                rim_rgb: (242.0, 139.0, 176.0),
                rim_a: 0.56,
                outer_rgb: (242.0, 139.0, 176.0),
                outer_blur_dp: 8.0,
                outer_a: 0.30,
                inner_rgb: (249.0, 168.0, 212.0),
                inner_blur_dp: 2.0,
                inner_a: 0.24,
            },
        }
    }

    /// Analytical complementary error function `0.5 * erfc(d / (sigma * sqrt(2)))` matching
    /// Chromium/Skia CSS `box-shadow` Gaussian blur across ALL signed distances `d` (both `d <= 0`
    /// inside an offset shadow rect and `d > 0` outside). Strictly monotonically decreasing and C∞
    /// smooth — eliminates the bright-gap + double-bottom-border artifact caused by skipping `d <= 0`.
    #[inline]
    fn gaussian_shadow_weight(d: f32, sigma: f32) -> f32 {
        let z = d / (sigma.max(0.25) * std::f32::consts::SQRT_2);
        let ax = z.abs();
        if ax >= 5.0 {
            return if z < 0.0 { 1.0 } else { 0.0 };
        }
        // Abramowitz & Stegun 7.1.26 (max error < 1.5e-7, branch-free & strictly monotonic).
        let t = 1.0 / (1.0 + 0.3275911 * ax);
        let poly = t
            * (0.254829592
                + t * (-0.284496736
                    + t * (1.421413741 + t * (-1.453152027 + t * 1.061405429))));
        let erfc_abs = poly * (-ax * ax).exp();
        if z >= 0.0 {
            0.5 * erfc_abs
        } else {
            1.0 - 0.5 * erfc_abs
        }
    }

    /// Smooth outer window-edge taper over the final `2.5dp` of the transparent shadow pad so
    /// the shadow fades cleanly to `0.0` before the window boundary with zero clipping seam.
    #[inline]
    fn pad_edge_taper(d_img: f32, pad_px: f32, sf: f32) -> f32 {
        let fade_end = (pad_px - 0.5).max(1.0);
        let fade_start = (fade_end - 2.5 * sf).max(0.0);
        if d_img <= fade_start {
            1.0
        } else if d_img >= fade_end {
            0.0
        } else {
            let u = (d_img - fade_start) / (fade_end - fade_start).max(0.5);
            let s = 1.0 - u;
            s * s * (3.0 - 2.0 * s)
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub(super) fn render_pin_frame_bgra(
        buf: &mut [u8],
        src_rgba: &[u8],
        src_w: u32,
        src_h: u32,
        win_pw: i32,
        win_ph: i32,
        img_pw: i32,
        img_ph: i32,
        pad_px: i32,
        sf: f32,
        shadow_enabled: bool,
        glow: PinThemeGlow,
        hud_text: Option<(i32, i32, &[u8])>,
    ) {
        buf.fill(0);

        let radius = 6.0 * sf;
        let left = pad_px as f32;
        let top = pad_px as f32;
        let iw = img_pw as f32;
        let ih = img_ph as f32;

        // 1. Exact 4-layer CSS `box-shadow` parity (`0 3px 10px 0.20`, `0 1px 3px 0.12`,
        //    outer theme glow `8..9px`, tight inner glow `2..2.5px`) using analytical Gaussian
        //    blur across all `d` (including `d <= 0` below the bottom edge!).
        if shadow_enabled {
            let shadow_far_y = 3.0 * sf;
            let shadow_near_y = 1.0 * sf;
            let far_sigma = (4.4 * sf).max(1.5);
            let near_sigma = (1.5 * sf).max(0.75);
            let outer_glow_sigma = (glow.outer_blur_dp * 0.5 * sf).max(1.2);
            let inner_glow_sigma = (glow.inner_blur_dp * 0.5 * sf).max(0.6);
            let pad_f = pad_px as f32;
            let inner_l = (left + radius + 1.5).ceil() as i32;
            let inner_r = (left + iw - radius - 1.5).floor() as i32;
            let inner_t = (top + radius + 1.5).ceil() as i32;
            let inner_b = (top + ih - radius - 1.5).floor() as i32;
            for y in 0..win_ph {
                let fy = y as f32 + 0.5;
                let in_mid_y = y > inner_t && y < inner_b && inner_r > inner_l;
                let mut x = 0;
                while x < win_pw {
                    if in_mid_y && x == inner_l {
                        x = inner_r;
                        continue;
                    }
                    let fx = x as f32 + 0.5;
                    let d_img = rounded_rect_sdf(fx, fy, left, top, iw, ih, radius);
                    // Skip strictly interior pixels (opaque image overwrites them anyway, and
                    // semi-transparent PNGs must never receive an interior shadow smear).
                    if d_img <= -1.0 {
                        x += 1;
                        continue;
                    }
                    let taper = pad_edge_taper(d_img, pad_f, sf);
                    if taper <= 0.0005 {
                        x += 1;
                        continue;
                    }
                    let idx = ((y * win_pw + x) * 4) as usize;

                    // Accumulate all 4 CSS shadow+glow layers in full `f32` premultiplied RGBA
                    // (back-to-front: dark drop shadows -> outer theme glow -> tight inner glow)
                    // and quantize once to `u8` to eliminate intermediate 8-bit truncation noise.
                    let d_far = rounded_rect_sdf(fx, fy - shadow_far_y, left, top, iw, ih, radius);
                    let a_far = gaussian_shadow_weight(d_far, far_sigma) * 0.20 * taper;
                    let d_near = rounded_rect_sdf(fx, fy - shadow_near_y, left, top, iw, ih, radius);
                    let a_near = gaussian_shadow_weight(d_near, near_sigma) * 0.12 * taper;
                    let mut pr = 0.0f32;
                    let mut pg = 0.0f32;
                    let mut pb = 0.0f32;
                    let mut pa = (1.0 - (1.0 - a_far) * (1.0 - a_near)).clamp(0.0, 0.36);

                    let outer_a = gaussian_shadow_weight(d_img, outer_glow_sigma) * glow.outer_a * taper;
                    if outer_a > 0.0002 {
                        let inv = 1.0 - outer_a;
                        pr = glow.outer_rgb.0 * outer_a + pr * inv;
                        pg = glow.outer_rgb.1 * outer_a + pg * inv;
                        pb = glow.outer_rgb.2 * outer_a + pb * inv;
                        pa = outer_a + pa * inv;
                    }
                    let inner_a = gaussian_shadow_weight(d_img, inner_glow_sigma) * glow.inner_a * taper;
                    if inner_a > 0.0002 {
                        let inv = 1.0 - inner_a;
                        pr = glow.inner_rgb.0 * inner_a + pr * inv;
                        pg = glow.inner_rgb.1 * inner_a + pg * inv;
                        pb = glow.inner_rgb.2 * inner_a + pb * inv;
                        pa = inner_a + pa * inv;
                    }
                    if pa > 0.0005 {
                        let a_f = (pa * 255.0).clamp(0.0, 255.0);
                        let a_u8 = a_f.round() as u8;
                        if a_u8 > 0 {
                            // Preserve exact straight-color luminance when quantizing low-alpha pixels
                            // (prevents a light glow with `a_u8=1` from rounding `r,g,b` down to black `0`).
                            let scale = (a_u8 as f32) / a_f.max(0.001);
                            buf[idx] = (pb * scale).round().clamp(0.0, a_u8 as f32) as u8;
                            buf[idx + 1] = (pg * scale).round().clamp(0.0, a_u8 as f32) as u8;
                            buf[idx + 2] = (pr * scale).round().clamp(0.0, a_u8 as f32) as u8;
                            buf[idx + 3] = a_u8;
                        }
                    }
                    x += 1;
                }
            }
        }

        // 2. High-speed integer fixed-point bilinear resampling with precomputed X LUT (~10x faster, true 120Hz on 4K!)
        let sw = src_w as f32;
        let sh = src_h as f32;
        let src = src_rgba;
        let max_sx = src_w.saturating_sub(1) as i32;
        let max_sy = src_h.saturating_sub(1) as i32;
        let inv_iw = sw / iw.max(1.0);
        let inv_ih = sh / ih.max(1.0);
        let border_w = (1.0 * sf).max(1.0);
        let edge_band = (radius as i32 + 2).max(3);

        let mut sx0_lut = Vec::with_capacity(img_pw as usize);
        let mut sx1_lut = Vec::with_capacity(img_pw as usize);
        let mut wx1_lut = Vec::with_capacity(img_pw as usize);
        for ix in 0..img_pw {
            let sx_f = ((ix as f32 + 0.5) * inv_iw - 0.5).clamp(0.0, max_sx as f32);
            let s0 = sx_f.floor() as i32;
            let s1 = (s0 + 1).min(max_sx);
            let wx = ((sx_f - s0 as f32) * 256.0).round() as u32;
            sx0_lut.push(s0 as usize);
            sx1_lut.push(s1 as usize);
            wx1_lut.push(wx);
        }

        for iy in 0..img_ph {
            let py = pad_px + iy;
            let fy = py as f32 + 0.5;
            let sy_f = ((iy as f32 + 0.5) * inv_ih - 0.5).clamp(0.0, max_sy as f32);
            let sy0 = sy_f.floor() as i32;
            let sy1 = (sy0 + 1).min(max_sy);
            let wy1 = ((sy_f - sy0 as f32) * 256.0).round() as u32;
            let wy0 = 256 - wy1;
            let row0 = (sy0 as u32 * src_w) as usize;
            let row1 = (sy1 as u32 * src_w) as usize;
            let row_near_y = iy < edge_band || iy >= img_ph - edge_band;
            let dst_row = (py * win_pw + pad_px) as usize;

            for ix in 0..img_pw {
                let uix = ix as usize;
                let s0 = sx0_lut[uix];
                let s1 = sx1_lut[uix];
                let wx1 = wx1_lut[uix];
                let wx0 = 256 - wx1;

                let w00 = wx0 * wy0;
                let w10 = wx1 * wy0;
                let w01 = wx0 * wy1;
                let w11 = wx1 * wy1;

                let i00 = (row0 + s0) * 4;
                let i10 = (row0 + s1) * 4;
                let i01 = (row1 + s0) * 4;
                let i11 = (row1 + s1) * 4;

                let r = (src[i00] as u32 * w00 + src[i10] as u32 * w10 + src[i01] as u32 * w01 + src[i11] as u32 * w11) >> 16;
                let g = (src[i00 + 1] as u32 * w00 + src[i10 + 1] as u32 * w10 + src[i01 + 1] as u32 * w01 + src[i11 + 1] as u32 * w11) >> 16;
                let b = (src[i00 + 2] as u32 * w00 + src[i10 + 2] as u32 * w10 + src[i01 + 2] as u32 * w01 + src[i11 + 2] as u32 * w11) >> 16;
                let a_u32 = (src[i00 + 3] as u32 * w00 + src[i10 + 3] as u32 * w10 + src[i01 + 3] as u32 * w01 + src[i11 + 3] as u32 * w11) >> 16;

                let di = (dst_row + uix) * 4;
                let near_edge = row_near_y || ix < edge_band || ix >= img_pw - edge_band;
                if !near_edge && a_u32 == 255 {
                    buf[di] = b as u8;
                    buf[di + 1] = g as u8;
                    buf[di + 2] = r as u8;
                    buf[di + 3] = 255;
                    continue;
                }

                let mut cov = 1.0f32;
                let mut is_border = false;
                if near_edge {
                    let fx = (pad_px + ix) as f32 + 0.5;
                    let d = rounded_rect_sdf(fx, fy, left, top, iw, ih, radius);
                    if d >= 0.5 {
                        continue;
                    }
                    if d > -0.5 {
                        cov = (0.5 - d).clamp(0.0, 1.0);
                    }
                    if d > -border_w {
                        is_border = true;
                    }
                }
                let a = (a_u32 as f32 / 255.0) * cov;
                blend_over_premul_bgra(&mut buf[di..di + 4], r as f32, g as f32, b as f32, a);
                if is_border && shadow_enabled {
                    blend_over_premul_bgra(
                        &mut buf[di..di + 4],
                        glow.rim_rgb.0,
                        glow.rim_rgb.1,
                        glow.rim_rgb.2,
                        glow.rim_a * cov,
                    );
                }
            }
        }

        // 3. Crisp centered dark `%` HUD pill (`124%`) using unified anti-aliased Windows UI font
        if let Some((text_w, text_h, mask)) = hud_text {
            let pill_pad_x = (10.0 * sf).round() as i32;
            let pill_pad_y = (4.0 * sf).round() as i32;
            let pill_w = text_w + pill_pad_x * 2;
            let pill_h = text_h + pill_pad_y * 2;
            if pill_w + 8 < img_pw && pill_h + 8 < img_ph {
                let pill_l = (win_pw - pill_w) as f32 * 0.5;
                let pill_t = (win_ph - pill_h) as f32 * 0.5;
                let pill_r = pill_h as f32 * 0.5;
                let rim_w = (0.8 * sf).max(0.8);
                let y0 = (pill_t.floor() as i32 - 1).max(0);
                let y1 = ((pill_t + pill_h as f32).ceil() as i32 + 1).min(win_ph);
                let x0 = (pill_l.floor() as i32 - 1).max(0);
                let x1 = ((pill_l + pill_w as f32).ceil() as i32 + 1).min(win_pw);
                for y in y0..y1 {
                    for x in x0..x1 {
                        let d = rounded_rect_sdf(
                            x as f32 + 0.5,
                            y as f32 + 0.5,
                            pill_l,
                            pill_t,
                            pill_w as f32,
                            pill_h as f32,
                            pill_r,
                        );
                        if d < 0.5 {
                            let cov = (0.5 - d).clamp(0.0, 1.0);
                            let di = ((y * win_pw + x) * 4) as usize;
                            blend_over_premul_bgra(&mut buf[di..di + 4], 24.0, 24.0, 27.0, 0.90 * cov);
                            if d > -rim_w {
                                blend_over_premul_bgra(&mut buf[di..di + 4], 255.0, 255.0, 255.0, 0.14 * cov);
                            }
                        }
                    }
                }
                let tx0 = pill_l.round() as i32 + pill_pad_x;
                let ty0 = pill_t.round() as i32 + pill_pad_y;
                for my in 0..text_h {
                    let py = ty0 + my;
                    if py < 0 || py >= win_ph {
                        continue;
                    }
                    let mrow = (my * text_w) as usize;
                    for mx in 0..text_w {
                        let cov_u8 = mask[mrow + mx as usize];
                        if cov_u8 == 0 {
                            continue;
                        }
                        let px = tx0 + mx;
                        if px >= 0 && px < win_pw {
                            let di = ((py * win_pw + px) * 4) as usize;
                            blend_over_premul_bgra(
                                &mut buf[di..di + 4],
                                255.0,
                                255.0,
                                255.0,
                                (cov_u8 as f32 / 255.0) * 0.96,
                            );
                        }
                    }
                }
            }
        }
    }

    unsafe fn render_proxy_frame(hwnd: HWND, cache: &CachedSource, sess: &mut ActiveSession) {
        let (win_x, win_y, win_pw, win_ph, img_pw, img_ph, pad_px) = compute_centered_pin_bounds(
            sess.center_x,
            sess.center_y,
            sess.fit_w,
            sess.fit_h,
            sess.zoom,
            sess.scale_factor,
            PIN_SHADOW_PAD_LOGICAL,
        );
        sess.last_bounds = (win_x, win_y, win_pw, win_ph);

        let hdc_screen = GetDC(None);
        let hdc_mem = CreateCompatibleDC(hdc_screen);
        let bmi = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
                biWidth: win_pw,
                biHeight: -win_ph, // top-down
                biPlanes: 1,
                biBitCount: 32,
                biCompression: BI_RGB.0,
                ..Default::default()
            },
            ..Default::default()
        };
        let mut bits_ptr: *mut std::ffi::c_void = std::ptr::null_mut();
        let Ok(hbmp) = CreateDIBSection(hdc_mem, &bmi, DIB_RGB_COLORS, &mut bits_ptr, None, 0) else {
            let _ = DeleteDC(hdc_mem);
            let _ = ReleaseDC(None, hdc_screen);
            return;
        };
        if bits_ptr.is_null() {
            let _ = DeleteObject(hbmp);
            let _ = DeleteDC(hdc_mem);
            let _ = ReleaseDC(None, hdc_screen);
            return;
        }
        let old_obj = SelectObject(hdc_mem, hbmp);
        let buf = std::slice::from_raw_parts_mut(bits_ptr as *mut u8, (win_pw * win_ph * 4) as usize);

        let sf = sess.scale_factor as f32;
        let theme = sess
            .app
            .try_state::<crate::AppState>()
            .map(|st| st.settings.lock().unwrap_or_else(|e| e.into_inner()).theme)
            .unwrap_or(screenmind_core::AppTheme::ObsidianSmoked);
        let glow = theme_pin_glow(theme);
        let pct_text = format!("{}%", (sess.zoom * 100.0).round() as i32);
        let hud_mask = rasterize_hud_text_mask(&pct_text, sf);
        let hud_ref = hud_mask.as_ref().map(|(w, h, m)| (*w, *h, m.as_slice()));

        render_pin_frame_bgra(
            buf,
            &cache.rgba,
            cache.w,
            cache.h,
            win_pw,
            win_ph,
            img_pw,
            img_ph,
            pad_px,
            sf,
            sess.shadow_enabled,
            glow,
            hud_ref,
        );

        let pt_dst = POINT { x: win_x, y: win_y };
        let sz = SIZE {
            cx: win_pw,
            cy: win_ph,
        };
        let pt_src = POINT { x: 0, y: 0 };
        let alpha = (sess.opacity.clamp(0.2, 1.0) * 255.0).round() as u8;
        let blend = BLENDFUNCTION {
            BlendOp: AC_SRC_OVER as u8,
            BlendFlags: 0,
            SourceConstantAlpha: alpha,
            AlphaFormat: AC_SRC_ALPHA as u8,
        };
        let _ = UpdateLayeredWindow(
            hwnd,
            hdc_screen,
            Some(&pt_dst),
            Some(&sz),
            hdc_mem,
            Some(&pt_src),
            COLORREF(0),
            Some(&blend),
            ULW_ALPHA,
        );
        let _ = SetWindowPos(
            hwnd,
            HWND_TOPMOST,
            0,
            0,
            0,
            0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW,
        );
        // Hide the underlying WebView2 Pin HWND immediately after the proxy frame is committed to DWM
        // so ONLY ONE Pin window is ever visible during zoom (100% eliminates double-border / ghosting!).
        if !sess.pin_hidden && sess.pin_hwnd_raw != 0 {
            let _ = ShowWindow(HWND(sess.pin_hwnd_raw as *mut _), SW_HIDE);
            sess.pin_hidden = true;
        }

        let _ = SelectObject(hdc_mem, old_obj);
        let _ = DeleteObject(hbmp);
        let _ = DeleteDC(hdc_mem);
        let _ = ReleaseDC(None, hdc_screen);
    }

    unsafe fn reveal_hidden_pin_if_needed(
        sess: &mut ActiveSession,
        proxy_hwnd: HWND,
        bounds: Option<(i32, i32, i32, i32)>,
    ) {
        if sess.pin_hidden && sess.pin_hwnd_raw != 0 {
            let pin_hwnd = HWND(sess.pin_hwnd_raw as *mut _);
            let is_topmost = (GetWindowLongW(pin_hwnd, GWL_EXSTYLE) as u32 & WS_EX_TOPMOST.0) != 0;
            // Atomically insert `pin_hwnd` strictly BELOW `proxy_hwnd` in Z-order and show it
            // without ever popping in front of `proxy_hwnd` even for a single microsecond!
            let insert_after = if is_topmost { proxy_hwnd } else { HWND_NOTOPMOST };
            if let Some((x, y, w, h)) = bounds {
                let _ = SetWindowPos(
                    pin_hwnd,
                    insert_after,
                    x,
                    y,
                    w,
                    h,
                    SWP_NOACTIVATE | SWP_SHOWWINDOW,
                );
            } else {
                let _ = SetWindowPos(
                    pin_hwnd,
                    insert_after,
                    0,
                    0,
                    0,
                    0,
                    SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW,
                );
            }
            sess.pin_hidden = false;
        }
    }

    unsafe fn commit_session(hwnd: HWND, st: &mut ProxyThreadState) {
        let _ = KillTimer(hwnd, TIMER_COMMIT);
        let Some(ref mut sess) = st.session else {
            let _ = ShowWindow(hwnd, SW_HIDE);
            return;
        };
        if sess.committed {
            return;
        }
        sess.committed = true;
        let (x, y, w, h) = sess.last_bounds;
        if let Some(pin_win) = sess.app.get_webview_window(&sess.label) {
            if sess.pin_hidden {
                // Single atomic Win32 call: resize + move + Z-order below proxy + show
                reveal_hidden_pin_if_needed(sess, hwnd, Some((x, y, w, h)));
            } else if let Ok(pin_hwnd) = pin_win.hwnd() {
                win32_window::set_window_bounds_atomic(pin_hwnd.0 as isize, x, y, w, h);
            }
            let _ = pin_win.emit(
                "screenmind://pin-zoom-commit",
                PinZoomCommitPayload {
                    label: sess.label.clone(),
                    zoom: sess.zoom,
                },
            );
        } else {
            reveal_hidden_pin_if_needed(sess, hwnd, None);
        }
        // Keep proxy on top until PinWindow paints 2 RAF frames and calls `finish_hide`,
        // with a 350ms safety fallback so the proxy can never get stuck visible.
        let _ = SetTimer(hwnd, TIMER_SAFETY_HIDE, 350, None);
    }

    unsafe fn process_commands(hwnd: HWND, st: &mut ProxyThreadState) {
        while let Ok(cmd) = st.rx.try_recv() {
            match cmd {
                ProxyCommand::Prewarm {
                    image_path,
                    rotation,
                    flip_h,
                    flip_v,
                    grayscale,
                } => {
                    let key = (image_path.clone(), rotation, flip_h, flip_v, grayscale);
                    let needs_decode = st.cache.as_ref().map(|c| c.key != key).unwrap_or(true);
                    if needs_decode {
                        if let Some((w, h, rgba)) =
                            decode_and_transform_source(&image_path, rotation, flip_h, flip_v, grayscale)
                        {
                            st.cache = Some(CachedSource { key, w, h, rgba });
                        }
                    }
                }
                ProxyCommand::FinishHide { label, force } => {
                    let should_hide = match st.session.as_ref() {
                        Some(s) => s.label == label && (force || s.committed),
                        None => true,
                    };
                    if should_hide {
                        let _ = KillTimer(hwnd, TIMER_COMMIT);
                        let _ = KillTimer(hwnd, TIMER_SAFETY_HIDE);
                        if !force {
                            if let Some(ref mut sess) = st.session {
                                reveal_hidden_pin_if_needed(sess, hwnd, None);
                            }
                        }
                        let _ = ShowWindow(hwnd, SW_HIDE);
                        st.session = None;
                    }
                }
                ProxyCommand::StartOrWheel {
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
                    ack,
                } => {
                    let key = (image_path.clone(), rotation, flip_h, flip_v, grayscale);
                    let needs_decode = st.cache.as_ref().map(|c| c.key != key).unwrap_or(true);
                    if needs_decode {
                        if let Some((w, h, rgba)) =
                            decode_and_transform_source(&image_path, rotation, flip_h, flip_v, grayscale)
                        {
                            st.cache = Some(CachedSource { key, w, h, rgba });
                        } else {
                            if let Some(tx) = ack {
                                let _ = tx.send(false);
                            }
                            continue;
                        }
                    }

                    // If previous session was for another Pin, reveal it before switching.
                    if let Some(ref mut prev) = st.session {
                        if prev.label != label {
                            reveal_hidden_pin_if_needed(prev, hwnd, None);
                        }
                    }

                    let same_active = st
                        .session
                        .as_ref()
                        .map(|s| s.label == label && !s.committed)
                        .unwrap_or(false);
                    if !same_active {
                        let Some(pin_win) = app.get_webview_window(&label) else {
                            if let Some(tx) = ack {
                                let _ = tx.send(false);
                            }
                            continue;
                        };
                        let (Ok(pos), Ok(size)) = (pin_win.outer_position(), pin_win.outer_size()) else {
                            if let Some(tx) = ack {
                                let _ = tx.send(false);
                            }
                            continue;
                        };
                        let pin_hwnd_raw = pin_win.hwnd().map(|h| h.0 as isize).unwrap_or(0);
                        let sf = pin_win.scale_factor().unwrap_or(1.0).clamp(1.0, 4.0);
                        let pad_px = (PIN_SHADOW_PAD_LOGICAL * sf).round();
                        let cur_img_pw = (size.width as f64 - pad_px * 2.0).max(16.0);
                        let cur_img_ph = (size.height as f64 - pad_px * 2.0).max(16.0);
                        let z0 = initial_zoom.clamp(0.25, 2.5);
                        // Derive fit_w / fit_h directly from pin_win's ACTUAL physical pixels so tick-1 & commit
                        // have strictly 0.00px size/aspect mismatch regardless of Windows TextScaleFactor!
                        let exact_fit_w = (cur_img_pw / sf / z0).max(1.0);
                        let exact_fit_h = (cur_img_ph / sf / z0).max(1.0);
                        let _ = (fit_w, fit_h);
                        let cx = pos.x as f64 + (size.width as f64) * 0.5;
                        let cy = pos.y as f64 + (size.height as f64) * 0.5;
                        st.session = Some(ActiveSession {
                            app,
                            label,
                            pin_hwnd_raw,
                            pin_hidden: false,
                            center_x: cx,
                            center_y: cy,
                            fit_w: exact_fit_w,
                            fit_h: exact_fit_h,
                            scale_factor: sf,
                            zoom: z0,
                            opacity,
                            shadow_enabled,
                            last_bounds: (pos.x, pos.y, size.width as i32, size.height as i32),
                            committed: false,
                        });
                    }

                    if let (Some(cache), Some(sess)) = (st.cache.as_ref(), st.session.as_mut()) {
                        // Browser wheel `deltaY < 0` means zoom IN (+); Chromium reports ±100px per notch
                        let notches = (-delta_y) / 100.0;
                        let clamped_notches = notches.clamp(-1.0, 1.0);
                        let factor = 1.035_f64.powf(clamped_notches);
                        sess.zoom = (sess.zoom * factor).clamp(0.25, 2.5);
                        sess.opacity = opacity;
                        sess.shadow_enabled = shadow_enabled;
                        let _ = KillTimer(hwnd, TIMER_SAFETY_HIDE);
                        render_proxy_frame(hwnd, cache, sess);
                        let _ = SetTimer(hwnd, TIMER_COMMIT, COMMIT_IDLE_MS, None);
                        if let Some(tx) = ack {
                            let _ = tx.send(true);
                        }
                    } else if let Some(tx) = ack {
                        let _ = tx.send(false);
                    }
                }
            }
        }
    }

    unsafe extern "system" fn proxy_wnd_proc(
        hwnd: HWND,
        msg: u32,
        wparam: WPARAM,
        lparam: LPARAM,
    ) -> LRESULT {
        match msg {
            WM_PROXY_CMD => {
                PROXY_STATE.with(|cell| {
                    if let Some(st) = cell.borrow_mut().as_mut() {
                        process_commands(hwnd, st);
                    }
                });
                LRESULT(0)
            }
            WM_MOUSEWHEEL => {
                // Direct native 120Hz wheel handling — coalesce any queued wheel ticks so fast flicks
                // render ONCE at the exact target zoom with zero backlog or runaway scrolling!
                let mut total_delta = ((wparam.0 >> 16) as u16) as i16 as f64;
                let mut next_msg = MSG::default();
                while PeekMessageW(&mut next_msg, hwnd, WM_MOUSEWHEEL, WM_MOUSEWHEEL, PM_REMOVE).as_bool() {
                    total_delta += ((next_msg.wParam.0 >> 16) as u16) as i16 as f64;
                }
                PROXY_STATE.with(|cell| {
                    if let Some(st) = cell.borrow_mut().as_mut() {
                        if let (Some(cache), Some(sess)) = (st.cache.as_ref(), st.session.as_mut()) {
                            // Seamlessly resume even if user scrolls right during the 33ms handoff window
                            if sess.committed {
                                sess.committed = false;
                                let _ = KillTimer(hwnd, TIMER_SAFETY_HIDE);
                            }
                            let notches = (total_delta / 120.0).clamp(-3.0, 3.0);
                            let factor = 1.035_f64.powf(notches);
                            sess.zoom = (sess.zoom * factor).clamp(0.25, 2.5);
                            render_proxy_frame(hwnd, cache, sess);
                            let _ = SetTimer(hwnd, TIMER_COMMIT, COMMIT_IDLE_MS, None);
                        }
                    }
                });
                LRESULT(0)
            }
            WM_LBUTTONDOWN | WM_RBUTTONDOWN => {
                PROXY_STATE.with(|cell| {
                    if let Some(st) = cell.borrow_mut().as_mut() {
                        commit_session(hwnd, st);
                    }
                });
                LRESULT(0)
            }
            WM_TIMER => {
                if wparam.0 == TIMER_COMMIT {
                    PROXY_STATE.with(|cell| {
                        if let Some(st) = cell.borrow_mut().as_mut() {
                            commit_session(hwnd, st);
                        }
                    });
                } else if wparam.0 == TIMER_SAFETY_HIDE {
                    let _ = KillTimer(hwnd, TIMER_SAFETY_HIDE);
                    PROXY_STATE.with(|cell| {
                        if let Some(st) = cell.borrow_mut().as_mut() {
                            if let Some(ref mut sess) = st.session {
                                reveal_hidden_pin_if_needed(sess, hwnd, None);
                            }
                            let _ = ShowWindow(hwnd, SW_HIDE);
                            st.session = None;
                        }
                    });
                }
                LRESULT(0)
            }
            _ => DefWindowProcW(hwnd, msg, wparam, lparam),
        }
    }
}

#[cfg(windows)]
pub fn prewarm_pin_native_zoom(
    image_path: String,
    rotation: i32,
    flip_h: bool,
    flip_v: bool,
    grayscale: bool,
) {
    imp::prewarm(image_path, rotation, flip_h, flip_v, grayscale);
}

#[cfg(not(windows))]
pub fn prewarm_pin_native_zoom(
    _image_path: String,
    _rotation: i32,
    _flip_h: bool,
    _flip_v: bool,
    _grayscale: bool,
) {}

#[cfg(windows)]
#[allow(clippy::too_many_arguments)]
pub fn start_or_wheel_pin_native_zoom(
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
    imp::start_or_wheel(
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
}

#[cfg(not(windows))]
#[allow(clippy::too_many_arguments)]
pub fn start_or_wheel_pin_native_zoom(
    _app: tauri::AppHandle,
    _label: String,
    _image_path: String,
    _rotation: i32,
    _flip_h: bool,
    _flip_v: bool,
    _grayscale: bool,
    _fit_w: f64,
    _fit_h: f64,
    _initial_zoom: f64,
    _delta_y: f64,
    _opacity: f64,
    _shadow_enabled: bool,
) -> Result<bool, String> {
    Ok(false)
}

#[cfg(windows)]
pub fn finish_pin_native_zoom(label: String, force: bool) {
    imp::finish_hide(label, force);
}

#[cfg(not(windows))]
pub fn finish_pin_native_zoom(_label: String, _force: bool) {}

#[cfg(test)]
mod tests {
    use super::compute_centered_pin_bounds;

    #[test]
    fn centered_pin_bounds_preserves_exact_center_and_aspect_ratio_across_zooms() {
        let cx = 960.0;
        let cy = 540.0;
        for &z in &[0.25, 0.5, 0.85, 1.0, 1.35, 2.0, 2.5] {
            let (x, y, ww, wh, iw, ih, _pad) =
                compute_centered_pin_bounds(cx, cy, 400.0, 800.0, z, 1.5, 12.0);
            let actual_cx = x as f64 + ww as f64 * 0.5;
            let actual_cy = y as f64 + wh as f64 * 0.5;
            assert!(
                (actual_cx - cx).abs() <= 0.51,
                "center X drifted at zoom {z}: {actual_cx} vs {cx}"
            );
            assert!(
                (actual_cy - cy).abs() <= 0.51,
                "center Y drifted at zoom {z}: {actual_cy} vs {cy}"
            );
            let ratio = (iw as f64) / (ih as f64);
            assert!(
                (ratio - 0.5).abs() < 0.02,
                "aspect ratio distorted at zoom {z}: {ratio}"
            );
        }
    }

    #[cfg(windows)]
    #[test]
    fn hud_text_uses_smooth_antialiased_ui_font_not_pixel_bitmap() {
        let (w, h, mask) = super::imp::rasterize_hud_text_mask("125%", 1.5)
            .expect("Windows GDI should rasterize Segoe UI Variable Text cleanly");
        assert!(w > 20 && h > 10);
        let has_lit = mask.iter().any(|&v| v > 180);
        let has_antialiased_edge = mask.iter().any(|&v| v > 10 && v < 240);
        assert!(has_lit, "expected lit text pixels");
        assert!(
            has_antialiased_edge,
            "expected smooth grayscale anti-aliased edge pixels (not 1-bit pixel font)"
        );
    }

    #[cfg(windows)]
    #[test]
    fn pin_zoom_shadow_is_strictly_monotonic_with_zero_double_border_on_all_edges_and_themes() {
        use screenmind_core::AppTheme;

        let themes = [
            AppTheme::AppleMonochrome,
            AppTheme::CitrusFrost,
            AppTheme::LiquidCrystal,
            AppTheme::MistFrosted,
            AppTheme::ObsidianSmoked,
            AppTheme::SakuraMist,
        ];
        // Synthetic opaque pure-white Pin image (exact worst-case scenario from user screenshot)
        let src_w = 240u32;
        let src_h = 160u32;
        let src_rgba = vec![255u8; (src_w * src_h * 4) as usize];

        for &sf in &[1.0f32, 1.5f32, 2.0f32] {
            let pad_px = (12.0 * sf).round() as i32;
            let img_pw = (240.0 * sf).round() as i32;
            let img_ph = (160.0 * sf).round() as i32;
            let win_pw = img_pw + pad_px * 2;
            let win_ph = img_ph + pad_px * 2;
            let mut buf = vec![0u8; (win_pw * win_ph * 4) as usize];

            for theme in themes {
                let glow = super::imp::theme_pin_glow(theme);
                super::imp::render_pin_frame_bgra(
                    &mut buf,
                    &src_rgba,
                    src_w,
                    src_h,
                    win_pw,
                    win_ph,
                    img_pw,
                    img_ph,
                    pad_px,
                    sf,
                    true,
                    glow,
                    None,
                );

                // Composite premultiplied BGRA over a pure white (255,255,255) background and return luma
                let luma_over_white = |x: i32, y: i32| -> f32 {
                    let i = ((y * win_pw + x) * 4) as usize;
                    let b = buf[i] as f32;
                    let g = buf[i + 1] as f32;
                    let r = buf[i + 2] as f32;
                    let a = buf[i + 3] as f32 / 255.0;
                    let inv = 1.0 - a;
                    let cr = r + 255.0 * inv;
                    let cg = g + 255.0 * inv;
                    let cb = b + 255.0 * inv;
                    0.299 * cr + 0.587 * cg + 0.114 * cb
                };

                let mid_x = win_pw / 2;
                let mid_y = win_ph / 2;

                // 1) Bottom edge outward (`y = pad + img_ph .. win_ph`):
                //    Must brighten monotonically toward 255 with ZERO dark dip/double border!
                let mut prev = luma_over_white(mid_x, pad_px + img_ph);
                assert!(
                    prev < 245.0,
                    "bottom shadow should be visibly present immediately below rim ({theme:?} sf={sf}, luma={prev})"
                );
                for y in (pad_px + img_ph + 1)..win_ph {
                    let cur = luma_over_white(mid_x, y);
                    assert!(
                        cur + 0.5 >= prev,
                        "DOUBLE-BORDER DIP on BOTTOM edge at y={y} ({theme:?} sf={sf}): prev={prev:.2}, cur={cur:.2}"
                    );
                    prev = cur;
                }
                // Outer boundary pixel must cleanly fade to 0 (no clipping edge)
                let bot_edge_a = buf[(((win_ph - 1) * win_pw + mid_x) * 4 + 3) as usize];
                assert!(
                    bot_edge_a <= 2,
                    "bottom shadow clipped at window edge ({theme:?} sf={sf}): alpha={bot_edge_a}"
                );

                // 2) Top edge outward (`y = pad - 1` down to `0`)
                let mut prev_top = luma_over_white(mid_x, pad_px - 1);
                for y in (0..(pad_px - 1)).rev() {
                    let cur = luma_over_white(mid_x, y);
                    assert!(
                        cur + 0.5 >= prev_top,
                        "DOUBLE-BORDER DIP on TOP edge at y={y} ({theme:?} sf={sf}): prev={prev_top:.2}, cur={cur:.2}"
                    );
                    prev_top = cur;
                }

                // 3) Left edge outward (`x = pad - 1` down to `0`)
                let mut prev_left = luma_over_white(pad_px - 1, mid_y);
                for x in (0..(pad_px - 1)).rev() {
                    let cur = luma_over_white(x, mid_y);
                    assert!(
                        cur + 0.5 >= prev_left,
                        "DOUBLE-BORDER DIP on LEFT edge at x={x} ({theme:?} sf={sf}): prev={prev_left:.2}, cur={cur:.2}"
                    );
                    prev_left = cur;
                }

                // 4) Right edge outward (`x = pad + img_pw .. win_pw`)
                let mut prev_right = luma_over_white(pad_px + img_pw, mid_y);
                for x in (pad_px + img_pw + 1)..win_pw {
                    let cur = luma_over_white(x, mid_y);
                    assert!(
                        cur + 0.5 >= prev_right,
                        "DOUBLE-BORDER DIP on RIGHT edge at x={x} ({theme:?} sf={sf}): prev={prev_right:.2}, cur={cur:.2}"
                    );
                    prev_right = cur;
                }
            }

            // 5) Shadow-disabled mode: outer pad must be 100% transparent AND no rim drawn
            super::imp::render_pin_frame_bgra(
                &mut buf,
                &src_rgba,
                src_w,
                src_h,
                win_pw,
                win_ph,
                img_pw,
                img_ph,
                pad_px,
                sf,
                false,
                super::imp::theme_pin_glow(AppTheme::ObsidianSmoked),
                None,
            );
            let mid_x = win_pw / 2;
            for y in (pad_px + img_ph)..win_ph {
                let a = buf[((y * win_pw + mid_x) * 4 + 3) as usize];
                assert_eq!(a, 0, "shadow-off mode must have zero outer pixels at y={y}");
            }
            let rim_idx = (((pad_px + img_ph - 1) * win_pw + mid_x) * 4) as usize;
            assert_eq!(
                (buf[rim_idx], buf[rim_idx + 1], buf[rim_idx + 2], buf[rim_idx + 3]),
                (255, 255, 255, 255),
                "shadow-off mode must preserve pure image edge color with zero rim"
            );
        }
    }
}
