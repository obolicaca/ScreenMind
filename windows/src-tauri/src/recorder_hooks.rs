//! Lightweight Win32 low-level mouse (`WH_MOUSE_LL`) & keyboard (`WH_KEYBOARD_LL`) hooks
//! active ONLY during screen recording when Click Ripple or Keystroke HUD is enabled.
//! Emits region-relative events to the capturable `recorder-live-overlay` window so effects
//! burn directly into the recorded video and unhooks immediately on stop/drop.

use serde::Serialize;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use tauri::{AppHandle, Emitter};

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ClickRippleEvent {
    pub x: f64,
    pub y: f64,
    pub button: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct KeystrokeEvent {
    pub label: String,
}

pub struct RecorderInputHooks {
    stop_flag: Arc<AtomicBool>,
    #[cfg(windows)]
    thread_id: Arc<Mutex<u32>>,
}

#[cfg(windows)]
struct HookRuntime {
    app: AppHandle,
    region: (i32, i32, u32, u32),
    scale: f64,
    click_ripple: bool,
    keystroke_hud: bool,
}

#[cfg(windows)]
static HOOK_RT: Mutex<Option<HookRuntime>> = Mutex::new(None);

#[cfg(windows)]
fn vk_to_key_label(vk: u32) -> Option<String> {
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        GetAsyncKeyState, VK_CONTROL, VK_LWIN, VK_MENU, VK_RWIN, VK_SHIFT,
    };
    let is_down = |v: u16| -> bool { unsafe { (GetAsyncKeyState(v as i32) as u16 & 0x8000) != 0 } };
    // Ignore bare modifier press events so we emit crisp combo capsules like "Ctrl+C"
    if matches!(vk, 0x10 | 0x11 | 0x12 | 0xA0..=0xA5 | 0x5B | 0x5C) {
        return None;
    }
    let key_name = match vk {
        0x41..=0x5A => (vk as u8 as char).to_string(),
        0x30..=0x39 => (vk as u8 as char).to_string(),
        0x70..=0x7B => format!("F{}", vk - 0x6F),
        0x20 => "Space".into(),
        0x0D => "Enter".into(),
        0x1B => "Esc".into(),
        0x09 => "Tab".into(),
        0x08 => "⌫".into(),
        0x2E => "Del".into(),
        0x25 => "←".into(),
        0x26 => "↑".into(),
        0x27 => "→".into(),
        0x28 => "↓".into(),
        _ => return None,
    };
    let mut parts = Vec::new();
    if is_down(VK_CONTROL.0) {
        parts.push("Ctrl".to_string());
    }
    if is_down(VK_MENU.0) {
        parts.push("Alt".to_string());
    }
    if is_down(VK_SHIFT.0) {
        parts.push("Shift".to_string());
    }
    if is_down(VK_LWIN.0) || is_down(VK_RWIN.0) {
        parts.push("Win".to_string());
    }
    parts.push(key_name);
    Some(parts.join("+"))
}

#[cfg(windows)]
unsafe extern "system" fn mouse_ll_proc(
    code: i32,
    wparam: windows::Win32::Foundation::WPARAM,
    lparam: windows::Win32::Foundation::LPARAM,
) -> windows::Win32::Foundation::LRESULT {
    use windows::Win32::UI::WindowsAndMessaging::{
        CallNextHookEx, MSLLHOOKSTRUCT, WM_LBUTTONDOWN, WM_RBUTTONDOWN,
    };
    if code >= 0 && (wparam.0 as u32 == WM_LBUTTONDOWN || wparam.0 as u32 == WM_RBUTTONDOWN) {
        let info = *(lparam.0 as *const MSLLHOOKSTRUCT);
        if let Ok(guard) = HOOK_RT.try_lock() {
            if let Some(rt) = guard.as_ref() {
                if rt.click_ripple {
                    let (rx, ry, rw, rh) = rt.region;
                    let px = info.pt.x - rx;
                    let py = info.pt.y - ry;
                    if px >= 0 && py >= 0 && px <= rw as i32 && py <= rh as i32 {
                        let ev = ClickRippleEvent {
                            x: (px as f64) / rt.scale,
                            y: (py as f64) / rt.scale,
                            button: if wparam.0 as u32 == WM_RBUTTONDOWN {
                                "right".into()
                            } else {
                                "left".into()
                            },
                        };
                        let _ = rt.app.emit("screenmind://recorder-click-ripple", &ev);
                    }
                }
            }
        }
    }
    CallNextHookEx(None, code, wparam, lparam)
}

#[cfg(windows)]
unsafe extern "system" fn keyboard_ll_proc(
    code: i32,
    wparam: windows::Win32::Foundation::WPARAM,
    lparam: windows::Win32::Foundation::LPARAM,
) -> windows::Win32::Foundation::LRESULT {
    use windows::Win32::UI::WindowsAndMessaging::{
        CallNextHookEx, KBDLLHOOKSTRUCT, WM_KEYDOWN, WM_SYSKEYDOWN,
    };
    if code >= 0 && (wparam.0 as u32 == WM_KEYDOWN || wparam.0 as u32 == WM_SYSKEYDOWN) {
        let info = *(lparam.0 as *const KBDLLHOOKSTRUCT);
        if let Ok(guard) = HOOK_RT.try_lock() {
            if let Some(rt) = guard.as_ref() {
                if rt.keystroke_hud {
                    if let Some(label) = vk_to_key_label(info.vkCode) {
                        let _ = rt
                            .app
                            .emit("screenmind://recorder-keystroke", &KeystrokeEvent { label });
                    }
                }
            }
        }
    }
    CallNextHookEx(None, code, wparam, lparam)
}

impl RecorderInputHooks {
    pub fn start(
        app: AppHandle,
        region: (i32, i32, u32, u32),
        scale: f64,
        click_ripple: bool,
        keystroke_hud: bool,
    ) -> Self {
        let stop_flag = Arc::new(AtomicBool::new(false));
        #[cfg(windows)]
        {
            let thread_id = Arc::new(Mutex::new(0u32));
            if click_ripple || keystroke_hud {
                *HOOK_RT.lock().unwrap() = Some(HookRuntime {
                    app,
                    region,
                    scale: scale.clamp(1.0, 4.0),
                    click_ripple,
                    keystroke_hud,
                });
                let stop_bg = Arc::clone(&stop_flag);
                let tid_bg = Arc::clone(&thread_id);
                let _ = std::thread::Builder::new()
                    .name("sm-recorder-hooks".into())
                    .spawn(move || {
                        use windows::Win32::Foundation::HWND;
                        use windows::Win32::System::Threading::GetCurrentThreadId;
                        use windows::Win32::UI::WindowsAndMessaging::{
                            DispatchMessageW, GetMessageW, PeekMessageW, SetWindowsHookExW,
                            TranslateMessage, UnhookWindowsHookEx, MSG, PM_NOREMOVE,
                            WH_KEYBOARD_LL, WH_MOUSE_LL,
                        };
                        unsafe {
                            let mut init_msg = MSG::default();
                            let _ = PeekMessageW(&mut init_msg, HWND::default(), 0, 0, PM_NOREMOVE);
                            *tid_bg.lock().unwrap() = GetCurrentThreadId();
                            let m_hook = if click_ripple {
                                SetWindowsHookExW(WH_MOUSE_LL, Some(mouse_ll_proc), None, 0).ok()
                            } else {
                                None
                            };
                            let k_hook = if keystroke_hud {
                                SetWindowsHookExW(WH_KEYBOARD_LL, Some(keyboard_ll_proc), None, 0).ok()
                            } else {
                                None
                            };
                            let mut msg = MSG::default();
                            while !stop_bg.load(Ordering::Relaxed)
                                && GetMessageW(&mut msg, HWND::default(), 0, 0).0 > 0
                            {
                                let _ = TranslateMessage(&msg);
                                DispatchMessageW(&msg);
                            }
                            if let Some(h) = m_hook {
                                let _ = UnhookWindowsHookEx(h);
                            }
                            if let Some(h) = k_hook {
                                let _ = UnhookWindowsHookEx(h);
                            }
                        }
                    });
            }
            Self {
                stop_flag,
                thread_id,
            }
        }
        #[cfg(not(windows))]
        {
            let _ = (app, region, scale, click_ripple, keystroke_hud);
            Self { stop_flag }
        }
    }
}

impl Drop for RecorderInputHooks {
    fn drop(&mut self) {
        self.stop_flag.store(true, Ordering::Relaxed);
        #[cfg(windows)]
        {
            *HOOK_RT.lock().unwrap() = None;
            let tid = *self.thread_id.lock().unwrap();
            if tid != 0 {
                unsafe {
                    let _ = windows::Win32::UI::WindowsAndMessaging::PostThreadMessageW(
                        tid,
                        windows::Win32::UI::WindowsAndMessaging::WM_QUIT,
                        windows::Win32::Foundation::WPARAM(0),
                        windows::Win32::Foundation::LPARAM(0),
                    );
                }
            }
        }
    }
}
