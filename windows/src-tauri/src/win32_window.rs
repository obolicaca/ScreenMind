//! Direct Win32 `HWND` native bridge for ScreenMind Windows:
//! - Win11 22H2+ Mica/Acrylic & Win10 1903+ fallback composition backdrop
//! - `WDA_EXCLUDEFROMCAPTURE` (Win10 2004+ / Build 19041+) with 1903 graceful detection
//! - `WS_EX_NOACTIVATE` (Super Clipboard click-to-paste without stealing focus)
//! - `WS_EX_TRANSPARENT` (Pin click-through & recording frame pass-through)
//! - `SetForegroundWindow` & `SendInput` `Ctrl+V` with UIPI awareness
//! - Win32 Job Object (`JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE`) for orphan-free STDIO MCP children
//! - Current-user Run registry helper for Launch at Login

#[derive(Debug, Clone, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct WindowsCapabilities {
    pub os_build: u32,
    pub supports_capture_exclusion: bool,
    pub supports_win11_backdrop: bool,
    pub is_elevated: bool,
    pub webview2_available: bool,
    pub mic_permission_granted: bool,
    pub has_hw_video_encoder: bool,
}

#[cfg(windows)]
fn detect_webview2_available() -> bool {
    use windows::core::PCWSTR;
    use windows::Win32::System::Registry::{
        RegCloseKey, RegOpenKeyExW, HKEY, HKEY_CURRENT_USER, HKEY_LOCAL_MACHINE, KEY_READ,
    };
    let paths = [
        (HKEY_LOCAL_MACHINE, "SOFTWARE\\WOW6432Node\\Microsoft\\EdgeUpdate\\Clients\\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}"),
        (HKEY_LOCAL_MACHINE, "SOFTWARE\\Microsoft\\EdgeUpdate\\Clients\\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}"),
        (HKEY_CURRENT_USER, "Software\\Microsoft\\EdgeUpdate\\Clients\\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}"),
    ];
    for (root, sub) in paths {
        let w: Vec<u16> = sub.encode_utf16().chain(std::iter::once(0)).collect();
        let mut hkey = HKEY::default();
        unsafe {
            if RegOpenKeyExW(root, PCWSTR(w.as_ptr()), 0, KEY_READ, &mut hkey).is_ok() {
                let _ = RegCloseKey(hkey);
                return true;
            }
        }
    }
    // We are running inside WebView2 already if launched; fallback check EdgeWebView folder
    std::path::Path::new("C:\\Program Files (x86)\\Microsoft\\EdgeWebView\\Application").exists()
}

#[cfg(windows)]
fn detect_mic_privacy_granted() -> bool {
    use windows::core::PCWSTR;
    use windows::Win32::System::Registry::{
        RegCloseKey, RegOpenKeyExW, RegQueryValueExW, HKEY, HKEY_CURRENT_USER, KEY_READ,
    };
    let sub: Vec<u16> = "Software\\Microsoft\\Windows\\CurrentVersion\\CapabilityAccessManager\\ConsentStore\\microphone"
        .encode_utf16()
        .chain(std::iter::once(0))
        .collect();
    let val_name: Vec<u16> = "Value".encode_utf16().chain(std::iter::once(0)).collect();
    unsafe {
        let mut hkey = HKEY::default();
        if RegOpenKeyExW(HKEY_CURRENT_USER, PCWSTR(sub.as_ptr()), 0, KEY_READ, &mut hkey).is_err() {
            return true;
        }
        let mut buf = [0u16; 32];
        let mut size = (buf.len() * 2) as u32;
        let ok = RegQueryValueExW(
            hkey,
            PCWSTR(val_name.as_ptr()),
            None,
            None,
            Some(buf.as_mut_ptr() as *mut u8),
            Some(&mut size),
        )
        .is_ok();
        let _ = RegCloseKey(hkey);
        if !ok {
            return true;
        }
        let len = (size as usize / 2).saturating_sub(1);
        let s = String::from_utf16_lossy(&buf[..len]);
        s.trim().eq_ignore_ascii_case("Allow")
    }
}

#[cfg(windows)]
fn detect_hw_video_encoder() -> bool {
    // Check Media Foundation core + H.264 encoder DLL presence (absent on Windows N editions without Media Feature Pack)
    let sys32 = std::env::var_os("WINDIR")
        .map(std::path::PathBuf::from)
        .unwrap_or_else(|| std::path::PathBuf::from("C:\\Windows"))
        .join("System32");
    sys32.join("mfplat.dll").exists()
        && (sys32.join("mfh264enc.dll").exists() || sys32.join("msmpeg2vdec.dll").exists())
}

#[derive(Debug, Clone, Copy)]
pub struct MonitorWorkArea {
    pub x: i32,
    pub y: i32,
    pub width: i32,
    pub height: i32,
    pub scale: f64,
}

/// Queries the physical work area (`rcWork`, excluding taskbar) and Per-Monitor DPI scale factor
/// for the monitor containing physical screen coordinate `(px, py)` (supports negative multi-monitor coords!).
#[cfg(windows)]
pub fn monitor_work_area_and_scale_at(px: i32, py: i32) -> Option<MonitorWorkArea> {
    use windows::Win32::Foundation::POINT;
    use windows::Win32::Graphics::Gdi::{
        GetMonitorInfoW, MonitorFromPoint, MONITORINFO, MONITOR_DEFAULTTONEAREST,
    };
    use windows::Win32::UI::HiDpi::{GetDpiForMonitor, MDT_EFFECTIVE_DPI};

    unsafe {
        let hmon = MonitorFromPoint(POINT { x: px, y: py }, MONITOR_DEFAULTTONEAREST);
        if hmon.0.is_null() {
            return None;
        }
        let mut info = MONITORINFO {
            cbSize: std::mem::size_of::<MONITORINFO>() as u32,
            ..Default::default()
        };
        if !GetMonitorInfoW(hmon, &mut info).as_bool() {
            return None;
        }
        let mut dpi_x: u32 = 96;
        let mut dpi_y: u32 = 96;
        let _ = GetDpiForMonitor(hmon, MDT_EFFECTIVE_DPI, &mut dpi_x, &mut dpi_y);
        let rc = info.rcWork;
        Some(MonitorWorkArea {
            x: rc.left,
            y: rc.top,
            width: (rc.right - rc.left).max(1),
            height: (rc.bottom - rc.top).max(1),
            scale: (dpi_x as f64 / 96.0).clamp(0.5, 4.0),
        })
    }
}

#[cfg(not(windows))]
pub fn monitor_work_area_and_scale_at(_px: i32, _py: i32) -> Option<MonitorWorkArea> {
    None
}

/// Returns the primary monitor's physical work area and DPI scale factor.
pub fn primary_monitor_work_area_and_scale() -> MonitorWorkArea {
    monitor_work_area_and_scale_at(0, 0).unwrap_or(MonitorWorkArea {
        x: 0,
        y: 0,
        width: 1920,
        height: 1040,
        scale: 1.0,
    })
}

#[cfg(windows)]
fn is_current_process_elevated() -> bool {
    use windows::Win32::Foundation::{CloseHandle, HANDLE};
    use windows::Win32::Security::{
        GetTokenInformation, TokenElevation, TOKEN_ELEVATION, TOKEN_QUERY,
    };
    use windows::Win32::System::Threading::{GetCurrentProcess, OpenProcessToken};
    unsafe {
        let mut token = HANDLE::default();
        if OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut token).is_err() {
            return false;
        }
        let mut elev = TOKEN_ELEVATION::default();
        let mut ret_len = 0u32;
        let ok = GetTokenInformation(
            token,
            TokenElevation,
            Some(&mut elev as *mut _ as *mut _),
            std::mem::size_of::<TOKEN_ELEVATION>() as u32,
            &mut ret_len,
        )
        .is_ok();
        let _ = CloseHandle(token);
        ok && elev.TokenIsElevated != 0
    }
}

#[cfg(windows)]
pub fn detect_capabilities() -> WindowsCapabilities {
    let os_build = windows_build_number();
    WindowsCapabilities {
        os_build,
        supports_capture_exclusion: os_build >= 19041,
        supports_win11_backdrop: os_build >= 22621,
        is_elevated: is_current_process_elevated(),
        webview2_available: detect_webview2_available(),
        mic_permission_granted: detect_mic_privacy_granted(),
        has_hw_video_encoder: detect_hw_video_encoder(),
    }
}

#[cfg(not(windows))]
pub fn detect_capabilities() -> WindowsCapabilities {
    WindowsCapabilities {
        os_build: 0,
        supports_capture_exclusion: false,
        supports_win11_backdrop: false,
        is_elevated: false,
        webview2_available: false,
        mic_permission_granted: false,
        has_hw_video_encoder: false,
    }
}

#[cfg(windows)]
fn windows_build_number() -> u32 {
    use windows::core::PCWSTR;
    use windows::Win32::System::Registry::{
        RegCloseKey, RegOpenKeyExW, RegQueryValueExW, HKEY, HKEY_LOCAL_MACHINE, KEY_READ,
    };

    let subkey: Vec<u16> = "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion"
        .encode_utf16()
        .chain(std::iter::once(0))
        .collect();
    let val_name: Vec<u16> = "CurrentBuildNumber"
        .encode_utf16()
        .chain(std::iter::once(0))
        .collect();

    unsafe {
        let mut hkey = HKEY::default();
        if RegOpenKeyExW(HKEY_LOCAL_MACHINE, PCWSTR(subkey.as_ptr()), 0, KEY_READ, &mut hkey).is_err()
        {
            return 0;
        }
        let mut buf = [0u16; 32];
        let mut size = (buf.len() * 2) as u32;
        let ok = RegQueryValueExW(
            hkey,
            PCWSTR(val_name.as_ptr()),
            None,
            None,
            Some(buf.as_mut_ptr() as *mut u8),
            Some(&mut size),
        )
        .is_ok();
        let _ = RegCloseKey(hkey);
        if !ok {
            return 0;
        }
        let len = (size as usize / 2).saturating_sub(1);
        String::from_utf16_lossy(&buf[..len])
            .trim()
            .parse::<u32>()
            .unwrap_or(0)
    }
}

/// Reads Windows Accessibility "Make text bigger" (`TextScaleFactor`, 100..225) from HKCU.
/// Edge WebView2 multiplies page scale by `TextScaleFactor / 100.0` on top of display DPI,
/// which overflows fixed-geometry desktop utility windows unless compensated via `set_zoom(1.0 / scale)`.
#[cfg(windows)]
pub fn windows_text_scale_factor() -> f64 {
    use windows::core::PCWSTR;
    use windows::Win32::System::Registry::{
        RegCloseKey, RegOpenKeyExW, RegQueryValueExW, HKEY, HKEY_CURRENT_USER, KEY_READ,
    };

    let subkey: Vec<u16> = "Software\\Microsoft\\Accessibility"
        .encode_utf16()
        .chain(std::iter::once(0))
        .collect();
    let val_name: Vec<u16> = "TextScaleFactor"
        .encode_utf16()
        .chain(std::iter::once(0))
        .collect();

    unsafe {
        let mut hkey = HKEY::default();
        if RegOpenKeyExW(HKEY_CURRENT_USER, PCWSTR(subkey.as_ptr()), 0, KEY_READ, &mut hkey).is_err()
        {
            return 1.0;
        }
        let mut val: u32 = 100;
        let mut size = std::mem::size_of::<u32>() as u32;
        let ok = RegQueryValueExW(
            hkey,
            PCWSTR(val_name.as_ptr()),
            None,
            None,
            Some(&mut val as *mut u32 as *mut u8),
            Some(&mut size),
        )
        .is_ok();
        let _ = RegCloseKey(hkey);
        if !ok || val < 100 {
            return 1.0;
        }
        (val as f64 / 100.0).clamp(1.0, 2.5)
    }
}

#[cfg(not(windows))]
pub fn windows_text_scale_factor() -> f64 {
    1.0
}

/// Applies `WDA_EXCLUDEFROMCAPTURE` on Win10 2004+ / Win11 so recording border/HUD stay invisible in video.
#[cfg(windows)]
pub fn set_exclude_from_capture(hwnd_raw: isize, exclude: bool) -> bool {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::UI::WindowsAndMessaging::{
        SetWindowDisplayAffinity, WDA_EXCLUDEFROMCAPTURE, WDA_NONE,
    };
    let affinity = if exclude && windows_build_number() >= 19041 {
        WDA_EXCLUDEFROMCAPTURE
    } else {
        WDA_NONE
    };
    unsafe { SetWindowDisplayAffinity(HWND(hwnd_raw as *mut _), affinity).is_ok() }
}

/// Applies `WS_EX_NOACTIVATE` for Super Clipboard floating panel so clicks paste back to the previous cursor
/// while keeping normal taskbar presence for minimize / maximize / restore.
#[cfg(windows)]
pub fn set_no_activate(hwnd_raw: isize, enabled: bool) {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::UI::WindowsAndMessaging::{
        GetWindowLongPtrW, SetWindowLongPtrW, SetWindowPos, GWL_EXSTYLE, SWP_FRAMECHANGED,
        SWP_NOACTIVATE, SWP_NOMOVE, SWP_NOSIZE, SWP_NOZORDER, WS_EX_NOACTIVATE,
    };
    unsafe {
        let hwnd = HWND(hwnd_raw as *mut _);
        let style = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
        let flag = WS_EX_NOACTIVATE.0 as isize;
        let next = if enabled { style | flag } else { style & !flag };
        SetWindowLongPtrW(hwnd, GWL_EXSTYLE, next);
        let _ = SetWindowPos(
            hwnd,
            None,
            0,
            0,
            0,
            0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED,
        );
    }
}

/// Applies `WS_EX_TRANSPARENT` click-through mode for pinned screenshots and recording frame borders.
#[cfg(windows)]
pub fn set_click_through(hwnd_raw: isize, enabled: bool) {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::UI::WindowsAndMessaging::{
        GetWindowLongPtrW, SetWindowLongPtrW, SetWindowPos, GWL_EXSTYLE, SWP_FRAMECHANGED,
        SWP_NOACTIVATE, SWP_NOMOVE, SWP_NOSIZE, SWP_NOZORDER, WS_EX_LAYERED, WS_EX_TRANSPARENT,
    };
    unsafe {
        let hwnd = HWND(hwnd_raw as *mut _);
        let style = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
        let flags = (WS_EX_TRANSPARENT.0 | WS_EX_LAYERED.0) as isize;
        let next = if enabled {
            style | flags
        } else {
            style & !(WS_EX_TRANSPARENT.0 as isize)
        };
        SetWindowLongPtrW(hwnd, GWL_EXSTYLE, next);
        let _ = SetWindowPos(
            hwnd,
            None,
            0,
            0,
            0,
            0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED,
        );
    }
}

/// Strips Windows 11 DWM rectangular window frame, rounded border, backdrop, and thick-frame border
/// from a transparent overlay/Pin HWND so expanded floating toolbars never show an unwanted outer box.
#[cfg(windows)]
pub fn make_frameless_transparent(hwnd_raw: isize) {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::Graphics::Dwm::{
        DwmSetWindowAttribute, DWMWA_BORDER_COLOR, DWMWA_COLOR_NONE, DWMWA_SYSTEMBACKDROP_TYPE,
        DWMWA_WINDOW_CORNER_PREFERENCE, DWMSBT_NONE, DWMWCP_DONOTROUND,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        GetWindowLongPtrW, SetWindowLongPtrW, SetWindowPos, GWL_STYLE, SWP_FRAMECHANGED,
        SWP_NOACTIVATE, SWP_NOMOVE, SWP_NOSIZE, SWP_NOZORDER, WS_BORDER, WS_CAPTION, WS_THICKFRAME,
    };
    unsafe {
        let hwnd = HWND(hwnd_raw as *mut _);
        let style = GetWindowLongPtrW(hwnd, GWL_STYLE);
        let strip = (WS_THICKFRAME.0 | WS_CAPTION.0 | WS_BORDER.0) as isize;
        if (style & strip) != 0 {
            SetWindowLongPtrW(hwnd, GWL_STYLE, style & !strip);
        }
        let corner = DWMWCP_DONOTROUND;
        let _ = DwmSetWindowAttribute(
            hwnd,
            DWMWA_WINDOW_CORNER_PREFERENCE,
            &corner as *const _ as *const _,
            std::mem::size_of_val(&corner) as u32,
        );
        let border_none: u32 = DWMWA_COLOR_NONE;
        let _ = DwmSetWindowAttribute(
            hwnd,
            DWMWA_BORDER_COLOR,
            &border_none as *const _ as *const _,
            std::mem::size_of_val(&border_none) as u32,
        );
        if windows_build_number() >= 22621 {
            let backdrop = DWMSBT_NONE;
            let _ = DwmSetWindowAttribute(
                hwnd,
                DWMWA_SYSTEMBACKDROP_TYPE,
                &backdrop as *const _ as *const _,
                std::mem::size_of_val(&backdrop) as u32,
            );
        }
        let _ = SetWindowPos(
            hwnd,
            None,
            0,
            0,
            0,
            0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED,
        );
    }
}

#[cfg(not(windows))]
pub fn make_frameless_transparent(_hwnd_raw: isize) {}

/// Atomically moves and resizes a Win32 window in a single `SetWindowPos` transaction
/// (`SWP_NOZORDER | SWP_NOACTIVATE`) so centered Pin zoom never jitters between separate
/// `set_size` and `set_position` frames.
#[cfg(windows)]
pub fn set_window_bounds_atomic(hwnd_raw: isize, x: i32, y: i32, width: i32, height: i32) {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::UI::WindowsAndMessaging::{SetWindowPos, SWP_NOACTIVATE, SWP_NOZORDER};
    unsafe {
        let _ = SetWindowPos(
            HWND(hwnd_raw as *mut _),
            None,
            x,
            y,
            width.max(1),
            height.max(1),
            SWP_NOZORDER | SWP_NOACTIVATE,
        );
    }
}

#[cfg(not(windows))]
pub fn set_window_bounds_atomic(_hwnd_raw: isize, _x: i32, _y: i32, _width: i32, _height: i32) {}

/// Clears any legacy Win32 GDI clip region so DirectComposition per-pixel alpha transparency
/// renders GPU anti-aliased `16px` CSS corners (`0px` when maximized) with zero stair-stepping
/// and zero rectangular DWM corner bleed.
#[cfg(windows)]
pub fn sync_window_rounded_region(hwnd_raw: isize, _is_glass: bool) {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::Graphics::Gdi::{SetWindowRgn, HRGN};
    unsafe {
        let _ = SetWindowRgn(HWND(hwnd_raw as *mut _), HRGN::default(), true);
    }
}

#[cfg(not(windows))]
pub fn sync_window_rounded_region(_hwnd_raw: isize, _is_glass: bool) {}

/// Configures Win11 DWM attributes for borderless `16px` concentric corners:
/// - Disables Win11's hardcoded `8px` corner cap (`DWMWCP_DONOTROUND`)
/// - Removes Win11's harsh grey/white outer DWM border (`DWMWA_BORDER_COLOR = DWMWA_COLOR_NONE`)
/// - Disables Win11's rectangular `DWMSBT_TRANSIENTWINDOW` backdrop (which ignores `16px` CSS
///   transparency and bleeds dark rectangular triangles outside the 4 corners) so WebView2's
///   DirectComposition per-pixel alpha renders razor-sharp, sub-pixel anti-aliased `16px` corners
///   across all 6 themes (and transitions cleanly to `0px` when maximized).
#[cfg(windows)]
pub fn apply_window_backdrop(hwnd_raw: isize, _is_glass: bool, is_dark: bool) {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::Graphics::Dwm::{
        DwmSetWindowAttribute, DWMWA_BORDER_COLOR, DWMWA_COLOR_NONE, DWMWA_SYSTEMBACKDROP_TYPE,
        DWMWA_USE_IMMERSIVE_DARK_MODE, DWMWA_WINDOW_CORNER_PREFERENCE, DWMSBT_NONE,
        DWMWCP_DONOTROUND,
    };
    unsafe {
        let hwnd = HWND(hwnd_raw as *mut _);
        let dark_val: i32 = if is_dark { 1 } else { 0 };
        let _ = DwmSetWindowAttribute(
            hwnd,
            DWMWA_USE_IMMERSIVE_DARK_MODE,
            &dark_val as *const _ as *const _,
            std::mem::size_of::<i32>() as u32,
        );
        let corner = DWMWCP_DONOTROUND;
        let _ = DwmSetWindowAttribute(
            hwnd,
            DWMWA_WINDOW_CORNER_PREFERENCE,
            &corner as *const _ as *const _,
            std::mem::size_of_val(&corner) as u32,
        );
        let border_none: u32 = DWMWA_COLOR_NONE;
        let _ = DwmSetWindowAttribute(
            hwnd,
            DWMWA_BORDER_COLOR,
            &border_none as *const _ as *const _,
            std::mem::size_of_val(&border_none) as u32,
        );
        if windows_build_number() >= 22621 {
            let backdrop = DWMSBT_NONE;
            let _ = DwmSetWindowAttribute(
                hwnd,
                DWMWA_SYSTEMBACKDROP_TYPE,
                &backdrop as *const _ as *const _,
                std::mem::size_of_val(&backdrop) as u32,
            );
        }
        sync_window_rounded_region(hwnd_raw, false);
    }
}

/// Registers or removes current-user Run entry for Launch at Login (zero admin required).
#[cfg(windows)]
pub fn set_launch_at_login(enabled: bool) -> Result<(), String> {
    use windows::core::PCWSTR;
    use windows::Win32::System::Registry::{
        RegCloseKey, RegDeleteValueW, RegOpenKeyExW, RegSetValueExW, HKEY, HKEY_CURRENT_USER,
        KEY_SET_VALUE, REG_SZ,
    };
    let subkey: Vec<u16> = "Software\\Microsoft\\Windows\\CurrentVersion\\Run"
        .encode_utf16()
        .chain(std::iter::once(0))
        .collect();
    let name: Vec<u16> = "ScreenMind"
        .encode_utf16()
        .chain(std::iter::once(0))
        .collect();
    let exe_value: Option<Vec<u16>> = if enabled {
        let exe = std::env::current_exe().map_err(|e| e.to_string())?;
        Some(
            format!("\"{}\"", exe.to_string_lossy())
                .encode_utf16()
                .chain(std::iter::once(0))
                .collect(),
        )
    } else {
        None
    };
    unsafe {
        let mut hkey = HKEY::default();
        if RegOpenKeyExW(HKEY_CURRENT_USER, PCWSTR(subkey.as_ptr()), 0, KEY_SET_VALUE, &mut hkey)
            .is_err()
        {
            return Err("failed to open HKCU Run registry key".into());
        }
        let result = if let Some(value_wide) = exe_value {
            let byte_slice = std::slice::from_raw_parts(
                value_wide.as_ptr() as *const u8,
                value_wide.len() * 2,
            );
            let err = RegSetValueExW(hkey, PCWSTR(name.as_ptr()), 0, REG_SZ, Some(byte_slice));
            if err.0 == 0 {
                Ok(())
            } else {
                Err(format!("RegSetValueExW failed with code {}", err.0))
            }
        } else {
            let _ = RegDeleteValueW(hkey, PCWSTR(name.as_ptr()));
            Ok(())
        };
        let _ = RegCloseKey(hkey);
        result
    }
}

/// Process Job Object guard ensuring all STDIO MCP subprocesses terminate when ScreenMind exits.
#[cfg(windows)]
pub struct ChildProcessJob {
    handle: windows::Win32::Foundation::HANDLE,
}

#[cfg(windows)]
unsafe impl Send for ChildProcessJob {}
#[cfg(windows)]
unsafe impl Sync for ChildProcessJob {}

#[cfg(windows)]
impl ChildProcessJob {
    pub fn new() -> Result<Self, String> {
        use windows::Win32::Foundation::CloseHandle;
        use windows::Win32::System::JobObjects::{
            CreateJobObjectW, JobObjectExtendedLimitInformation, SetInformationJobObject,
            JOBOBJECT_EXTENDED_LIMIT_INFORMATION, JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE,
        };
        unsafe {
            let handle = CreateJobObjectW(None, None).map_err(|e| e.to_string())?;
            let mut info = JOBOBJECT_EXTENDED_LIMIT_INFORMATION::default();
            info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
            if let Err(e) = SetInformationJobObject(
                handle,
                JobObjectExtendedLimitInformation,
                &info as *const _ as *const _,
                std::mem::size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32,
            ) {
                let _ = CloseHandle(handle);
                return Err(e.to_string());
            }
            Ok(Self { handle })
        }
    }

    pub fn handle(&self) -> windows::Win32::Foundation::HANDLE {
        self.handle
    }

    /// Binds a spawned child process handle (e.g. STDIO MCP server) into this Job Object
    /// so the entire child process tree terminates cleanly if ScreenMind exits or crashes.
    pub fn assign_process_raw_handle(&self, proc_raw_handle: isize) -> Result<(), String> {
        use windows::Win32::Foundation::HANDLE;
        use windows::Win32::System::JobObjects::AssignProcessToJobObject;
        if proc_raw_handle == 0 {
            return Err("invalid process handle".into());
        }
        unsafe {
            AssignProcessToJobObject(self.handle, HANDLE(proc_raw_handle as *mut _))
                .map_err(|e| e.to_string())
        }
    }
}

/// Acquires a per-user named Win32 mutex so only one ScreenMind instance owns the tray & 8 hotkeys.
/// Returns `Some(handle)` if this process is the primary instance, or `None` if another instance is already running.
///
/// IMPORTANT: When a second launch occurs (e.g. user double-clicks `ScreenMind.exe` while it is already
/// resident in the system tray), we MUST NEVER `ShowWindow` the hidden `tray-popover` ("ScreenMind")
/// — doing so would pop an unpositioned control center in the top-left corner without the dismiss watcher.
/// Only already-open/minimized business windows may be restored; otherwise the duplicate process exits quietly.
#[cfg(windows)]
pub fn acquire_single_instance_mutex() -> Option<isize> {
    use windows::core::PCWSTR;
    use windows::Win32::Foundation::{CloseHandle, GetLastError, ERROR_ALREADY_EXISTS};
    use windows::Win32::System::Threading::CreateMutexW;
    use windows::Win32::UI::WindowsAndMessaging::{
        FindWindowW, IsIconic, IsWindowVisible, SetForegroundWindow, ShowWindow, SW_RESTORE,
    };

    let name: Vec<u16> = "Local\\ScreenMind_Windows_SingleInstance_v1"
        .encode_utf16()
        .chain(std::iter::once(0))
        .collect();
    unsafe {
        let handle = CreateMutexW(None, false, PCWSTR(name.as_ptr())).ok()?;
        if GetLastError() == ERROR_ALREADY_EXISTS {
            let _ = CloseHandle(handle);
            // Only bring forward an already-open or minimized business window — NEVER touch hidden `tray-popover`.
            let business_titles = [
                "ScreenMind 设置\0",
                "ScreenMind — OCR & AI\0",
                "ScreenMind 超级剪贴板\0",
                "ScreenMind — 录屏工作台\0",
                "ScreenMind — 长图编辑与分割工作台\0",
                "ScreenMind Active Window AI\0",
            ];
            for title_str in business_titles {
                let title: Vec<u16> = title_str.encode_utf16().collect();
                if let Ok(hwnd) = FindWindowW(None, PCWSTR(title.as_ptr())) {
                    if !hwnd.0.is_null() && (IsIconic(hwnd).as_bool() || IsWindowVisible(hwnd).as_bool()) {
                        if IsIconic(hwnd).as_bool() {
                            let _ = ShowWindow(hwnd, SW_RESTORE);
                        }
                        let _ = SetForegroundWindow(hwnd);
                        break;
                    }
                }
            }
            return None;
        }
        Some(handle.0 as isize)
    }
}

#[cfg(not(windows))]
pub fn acquire_single_instance_mutex() -> Option<isize> {
    Some(1)
}

/// Forces a transient popup window (such as the tray control center) into the foreground
/// reliably even when invoked from a Windows taskbar / notification-area click.
#[cfg(windows)]
pub fn force_foreground_window(hwnd_raw: isize) {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::System::Threading::{AttachThreadInput, GetCurrentThreadId};
    use windows::Win32::UI::WindowsAndMessaging::{
        AllowSetForegroundWindow, BringWindowToTop, GetForegroundWindow, GetWindowThreadProcessId,
        SetForegroundWindow, ASFW_ANY,
    };
    unsafe {
        let hwnd = HWND(hwnd_raw as *mut _);
        let _ = AllowSetForegroundWindow(ASFW_ANY);
        let fg = GetForegroundWindow();
        let cur_tid = GetCurrentThreadId();
        let fg_tid = if !fg.0.is_null() {
            GetWindowThreadProcessId(fg, None)
        } else {
            0
        };
        let attached = fg_tid != 0 && fg_tid != cur_tid && AttachThreadInput(fg_tid, cur_tid, true).as_bool();
        let _ = BringWindowToTop(hwnd);
        let _ = SetForegroundWindow(hwnd);
        if attached {
            let _ = AttachThreadInput(fg_tid, cur_tid, false);
        }
    }
}

#[cfg(not(windows))]
pub fn force_foreground_window(_hwnd_raw: isize) {}

/// Returns true if the current cursor screen coordinate lies within the window's bounding rectangle.
#[cfg(windows)]
pub fn is_cursor_inside_hwnd(hwnd_raw: isize) -> bool {
    use windows::Win32::Foundation::{HWND, POINT, RECT};
    use windows::Win32::UI::WindowsAndMessaging::{GetCursorPos, GetWindowRect};
    unsafe {
        let mut pt = POINT::default();
        let mut rect = RECT::default();
        if GetCursorPos(&mut pt).is_ok() && GetWindowRect(HWND(hwnd_raw as *mut _), &mut rect).is_ok() {
            return pt.x >= rect.left && pt.x <= rect.right && pt.y >= rect.top && pt.y <= rect.bottom;
        }
        false
    }
}

#[cfg(not(windows))]
pub fn is_cursor_inside_hwnd(_hwnd_raw: isize) -> bool {
    false
}

/// Returns true if either primary or secondary mouse button is currently pressed.
#[cfg(windows)]
pub fn is_mouse_button_down() -> bool {
    use windows::Win32::UI::Input::KeyboardAndMouse::{GetAsyncKeyState, VK_LBUTTON, VK_RBUTTON};
    unsafe {
        (GetAsyncKeyState(VK_LBUTTON.0 as i32) as u16 & 0x8000) != 0
            || (GetAsyncKeyState(VK_RBUTTON.0 as i32) as u16 & 0x8000) != 0
    }
}

#[cfg(not(windows))]
pub fn is_mouse_button_down() -> bool {
    false
}

/// Returns the current Win32 foreground HWND (or 0 if none).
#[cfg(windows)]
pub fn foreground_hwnd() -> isize {
    use windows::Win32::UI::WindowsAndMessaging::GetForegroundWindow;
    unsafe { GetForegroundWindow().0 as isize }
}

#[cfg(not(windows))]
pub fn foreground_hwnd() -> isize {
    0
}

#[cfg(windows)]
impl Drop for ChildProcessJob {
    fn drop(&mut self) {
        unsafe {
            let _ = windows::Win32::Foundation::CloseHandle(self.handle);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn text_scale_factor_stays_within_supported_bounds() {
        let s = windows_text_scale_factor();
        assert!(s.is_finite());
        assert!((1.0..=2.5).contains(&s), "unexpected text scale factor: {s}");
    }
}
