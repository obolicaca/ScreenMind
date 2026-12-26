//! Lightweight Win32 low-level mouse (`WH_MOUSE_LL`) & keyboard (`WH_KEYBOARD_LL`) hooks
//! active ONLY during screen recording when Click Ripple or Keystroke HUD is enabled.
//! Hook callbacks NEVER perform IPC (`app.emit`) directly: they push into a bounded non-blocking
//! `sync_channel` drained by a dedicated emitter thread so Windows never stalls or unhooks input.

use serde::Serialize;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{mpsc, Arc, Mutex};
use std::thread::JoinHandle;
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

#[cfg(windows)]
enum HookEvent {
    Click(ClickRippleEvent),
    Key(KeystrokeEvent),
}

pub struct RecorderInputHooks {
    stop_flag: Arc<AtomicBool>,
    #[cfg(windows)]
    gen_id: u64,
    #[cfg(windows)]
    thread_id: u32,
    #[cfg(windows)]
    hook_join: Option<JoinHandle<()>>,
    #[cfg(windows)]
    emitter_join: Option<JoinHandle<()>>,
}

#[cfg(windows)]
struct HookRuntime {
    gen_id: u64,
    tx: mpsc::SyncSender<HookEvent>,
    region: (i32, i32, u32, u32),
    scale: f64,
    click_ripple: bool,
    keystroke_hud: bool,
}

#[cfg(windows)]
static HOOK_GEN: AtomicU64 = AtomicU64::new(1);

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
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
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
                            let _ = rt.tx.try_send(HookEvent::Click(ev));
                        }
                    }
                }
            }
        }
    }));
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
    let _ = std::panic::catch_unwind(std::panic::AssertUnwindSafe(|| {
        if code >= 0 && (wparam.0 as u32 == WM_KEYDOWN || wparam.0 as u32 == WM_SYSKEYDOWN) {
            let info = *(lparam.0 as *const KBDLLHOOKSTRUCT);
            if let Ok(guard) = HOOK_RT.try_lock() {
                if let Some(rt) = guard.as_ref() {
                    if rt.keystroke_hud {
                        if let Some(label) = vk_to_key_label(info.vkCode) {
                            let _ = rt.tx.try_send(HookEvent::Key(KeystrokeEvent { label }));
                        }
                    }
                }
            }
        }
    }));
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
            if !click_ripple && !keystroke_hud {
                return Self {
                    stop_flag,
                    gen_id: 0,
                    thread_id: 0,
                    hook_join: None,
                    emitter_join: None,
                };
            }
            let gen_id = HOOK_GEN.fetch_add(1, Ordering::SeqCst);
            let (tx, rx) = mpsc::sync_channel::<HookEvent>(128);
            {
                let mut guard = HOOK_RT.lock().unwrap_or_else(|e| e.into_inner());
                *guard = Some(HookRuntime {
                    gen_id,
                    tx,
                    region,
                    scale: scale.clamp(1.0, 4.0),
                    click_ripple,
                    keystroke_hud,
                });
            }

            let emitter_join = std::thread::Builder::new()
                .name("sm-recorder-hook-emitter".into())
                .spawn(move || {
                    while let Ok(ev) = rx.recv() {
                        match ev {
                            HookEvent::Click(c) => {
                                let _ = app.emit("screenmind://recorder-click-ripple", &c);
                            }
                            HookEvent::Key(k) => {
                                let _ = app.emit("screenmind://recorder-keystroke", &k);
                            }
                        }
                    }
                })
                .ok();

            let (ready_tx, ready_rx) = mpsc::channel::<u32>();
            let stop_bg = Arc::clone(&stop_flag);
            let hook_join = std::thread::Builder::new()
                .name("sm-recorder-hooks".into())
                .spawn(move || {
                    use windows::Win32::Foundation::HWND;
                    use windows::Win32::System::Threading::GetCurrentThreadId;
                    use windows::Win32::UI::WindowsAndMessaging::{
                        DispatchMessageW, GetMessageW, PeekMessageW, SetWindowsHookExW,
                        TranslateMessage, UnhookWindowsHookEx, MSG, PM_NOREMOVE, WH_KEYBOARD_LL,
                        WH_MOUSE_LL,
                    };
                    unsafe {
                        let mut init_msg = MSG::default();
                        let _ = PeekMessageW(&mut init_msg, HWND::default(), 0, 0, PM_NOREMOVE);
                        let _ = ready_tx.send(GetCurrentThreadId());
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
                })
                .ok();

            let thread_id = ready_rx
                .recv_timeout(std::time::Duration::from_millis(500))
                .unwrap_or(0);

            Self {
                stop_flag,
                gen_id,
                thread_id,
                hook_join,
                emitter_join,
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
        self.stop_flag.store(true, Ordering::SeqCst);
        #[cfg(windows)]
        {
            if self.gen_id != 0 {
                let mut guard = HOOK_RT.lock().unwrap_or_else(|e| e.into_inner());
                if guard.as_ref().is_some_and(|rt| rt.gen_id == self.gen_id) {
                    *guard = None;
                }
            }
            if self.thread_id != 0 {
                unsafe {
                    let _ = windows::Win32::UI::WindowsAndMessaging::PostThreadMessageW(
                        self.thread_id,
                        windows::Win32::UI::WindowsAndMessaging::WM_QUIT,
                        windows::Win32::Foundation::WPARAM(0),
                        windows::Win32::Foundation::LPARAM(0),
                    );
                }
            }
            if let Some(h) = self.hook_join.take() {
                let _ = h.join();
            }
            if let Some(h) = self.emitter_join.take() {
                let _ = h.join();
            }
        }
    }
}
