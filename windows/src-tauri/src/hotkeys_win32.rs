//! Real Win32 `RegisterHotKey` service running on a dedicated message-loop thread.
//! Supports live re-registration, internal duplicate detection, OS conflict reporting
//! (`ERROR_HOTKEY_ALREADY_REGISTERED`), and Tauri event dispatch.

use screenmind_core::{detect_internal_conflicts, HotkeyAction, HotkeyConflict, HotkeyStatus, KeyCombo};
use std::collections::HashMap;
use std::sync::{mpsc, Arc, Mutex};
use tauri::{AppHandle, Emitter};

pub fn key_name_to_vk(key: &str) -> Option<u32> {
    let upper = key.trim().to_ascii_uppercase();
    if upper.len() == 1 {
        let b = upper.as_bytes()[0];
        if b.is_ascii_uppercase() || b.is_ascii_digit() {
            return Some(b as u32);
        }
    }
    if let Some(num) = upper.strip_prefix('F') {
        if let Ok(n) = num.parse::<u32>() {
            if (1..=12).contains(&n) {
                return Some(0x70 + (n - 1));
            }
        }
    }
    match upper.as_str() {
        "SPACE" | " " => Some(0x20),
        "COMMA" | "," => Some(0xBC),
        "PERIOD" | "." => Some(0xBE),
        "SLASH" | "/" => Some(0xBF),
        "MINUS" | "-" => Some(0xBD),
        "EQUAL" | "EQUALS" | "=" => Some(0xBB),
        "SEMICOLON" | ";" => Some(0xBA),
        "QUOTE" | "'" => Some(0xDE),
        "BRACKETLEFT" | "[" => Some(0xDB),
        "BRACKETRIGHT" | "]" => Some(0xDD),
        "BACKSLASH" | "\\" => Some(0xDC),
        "BACKQUOTE" | "`" => Some(0xC0),
        "TAB" => Some(0x09),
        "ENTER" | "RETURN" => Some(0x0D),
        "BACKSPACE" => Some(0x08),
        "DELETE" | "DEL" => Some(0x2E),
        "INSERT" | "INS" => Some(0x2D),
        "HOME" => Some(0x24),
        "END" => Some(0x23),
        "PAGEUP" => Some(0x21),
        "PAGEDOWN" => Some(0x22),
        "ARROWUP" | "UP" => Some(0x26),
        "ARROWDOWN" | "DOWN" => Some(0x28),
        "ARROWLEFT" | "LEFT" => Some(0x25),
        "ARROWRIGHT" | "RIGHT" => Some(0x27),
        _ => None,
    }
}

pub fn combo_modifiers(combo: &KeyCombo) -> u32 {
    let mut mods = 0x4000u32; // MOD_NOREPEAT
    if combo.alt {
        mods |= 0x0001; // MOD_ALT
    }
    if combo.ctrl {
        mods |= 0x0002; // MOD_CONTROL
    }
    if combo.shift {
        mods |= 0x0004; // MOD_SHIFT
    }
    if combo.win {
        mods |= 0x0008; // MOD_WIN
    }
    mods
}

pub struct HotkeyService {
    conflicts: Arc<Mutex<Vec<HotkeyConflict>>>,
    #[cfg(windows)]
    tx: mpsc::Sender<HotkeyCmd>,
    #[cfg(windows)]
    thread_id: u32,
    #[cfg(windows)]
    join: Mutex<Option<std::thread::JoinHandle<()>>>,
}

#[cfg(windows)]
enum HotkeyCmd {
    RegisterAll {
        bindings: HashMap<HotkeyAction, KeyCombo>,
        reply: mpsc::Sender<Vec<HotkeyConflict>>,
    },
    SetSuspended {
        suspended: bool,
        reply: mpsc::Sender<()>,
    },
    Shutdown,
}

impl HotkeyService {
    pub fn start(
        app: AppHandle,
        initial_bindings: HashMap<HotkeyAction, KeyCombo>,
        on_trigger: Arc<dyn Fn(HotkeyAction) + Send + Sync>,
    ) -> Self {
        let conflicts = Arc::new(Mutex::new(Vec::new()));
        #[cfg(windows)]
        {
            let (tx, rx) = mpsc::channel::<HotkeyCmd>();
            let (ready_tx, ready_rx) = mpsc::channel::<u32>();
            let conflicts_clone = Arc::clone(&conflicts);
            let join = std::thread::Builder::new()
                .name("sm-hotkey-loop".into())
                .spawn(move || {
                    run_hotkey_loop(app, rx, conflicts_clone, ready_tx, on_trigger);
                })
                .ok();
            let thread_id = ready_rx
                .recv_timeout(std::time::Duration::from_millis(800))
                .unwrap_or(0);
            let svc = Self {
                conflicts,
                tx,
                thread_id,
                join: Mutex::new(join),
            };
            let _ = svc.reregister_all(initial_bindings);
            svc
        }
        #[cfg(not(windows))]
        {
            let _ = (app, initial_bindings, on_trigger);
            Self { conflicts }
        }
    }

    pub fn current_conflicts(&self) -> Vec<HotkeyConflict> {
        self.conflicts.lock().unwrap_or_else(|e| e.into_inner()).clone()
    }

    pub fn reregister_all(&self, bindings: HashMap<HotkeyAction, KeyCombo>) -> Vec<HotkeyConflict> {
        #[cfg(windows)]
        {
            let (rtx, rrx) = mpsc::channel();
            if self.tx.send(HotkeyCmd::RegisterAll { bindings, reply: rtx }).is_ok() {
                if self.thread_id != 0 {
                    unsafe {
                        let _ = windows::Win32::UI::WindowsAndMessaging::PostThreadMessageW(
                            self.thread_id,
                            windows::Win32::UI::WindowsAndMessaging::WM_APP + 1,
                            windows::Win32::Foundation::WPARAM(0),
                            windows::Win32::Foundation::LPARAM(0),
                        );
                    }
                }
                if let Ok(res) = rrx.recv_timeout(std::time::Duration::from_secs(2)) {
                    return res;
                }
            }
            self.current_conflicts()
        }
        #[cfg(not(windows))]
        {
            detect_internal_conflicts(&bindings)
        }
    }

    pub fn set_suspended(&self, suspended: bool) {
        #[cfg(windows)]
        {
            let (rtx, rrx) = mpsc::channel();
            if self
                .tx
                .send(HotkeyCmd::SetSuspended {
                    suspended,
                    reply: rtx,
                })
                .is_ok()
            {
                if self.thread_id != 0 {
                    unsafe {
                        let _ = windows::Win32::UI::WindowsAndMessaging::PostThreadMessageW(
                            self.thread_id,
                            windows::Win32::UI::WindowsAndMessaging::WM_APP + 1,
                            windows::Win32::Foundation::WPARAM(0),
                            windows::Win32::Foundation::LPARAM(0),
                        );
                    }
                }
                let _ = rrx.recv_timeout(std::time::Duration::from_secs(2));
            }
        }
        #[cfg(not(windows))]
        {
            let _ = suspended;
        }
    }

    pub fn shutdown(&self) {
        #[cfg(windows)]
        {
            let _ = self.tx.send(HotkeyCmd::Shutdown);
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
            if let Some(h) = self.join.lock().unwrap_or_else(|e| e.into_inner()).take() {
                let _ = h.join();
            }
        }
    }
}

#[cfg(windows)]
impl Drop for HotkeyService {
    fn drop(&mut self) {
        self.shutdown();
    }
}

#[cfg(windows)]
fn run_hotkey_loop(
    app: AppHandle,
    rx: mpsc::Receiver<HotkeyCmd>,
    shared_conflicts: Arc<Mutex<Vec<HotkeyConflict>>>,
    ready_tx: mpsc::Sender<u32>,
    on_trigger: Arc<dyn Fn(HotkeyAction) + Send + Sync>,
) {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::System::Threading::GetCurrentThreadId;
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        RegisterHotKey, UnregisterHotKey, HOT_KEY_MODIFIERS,
    };
    use windows::Win32::UI::WindowsAndMessaging::{
        GetMessageW, PeekMessageW, MSG, PM_NOREMOVE, WM_APP, WM_HOTKEY,
    };

    unsafe {
        // Force message queue creation BEFORE signaling ready with thread ID.
        let mut init_msg = MSG::default();
        let _ = PeekMessageW(&mut init_msg, HWND::default(), 0, 0, PM_NOREMOVE);
        let _ = ready_tx.send(GetCurrentThreadId());
    }

    let mut registered_ids: Vec<i32> = Vec::new();
    let mut id_to_action: HashMap<i32, HotkeyAction> = HashMap::new();
    let mut last_bindings: HashMap<HotkeyAction, KeyCombo> = HashMap::new();
    let mut is_suspended = false;

    let unregister_all = |registered: &mut Vec<i32>, map: &mut HashMap<i32, HotkeyAction>| {
        for id in registered.drain(..) {
            unsafe {
                let _ = UnregisterHotKey(HWND::default(), id);
            }
        }
        map.clear();
    };

    let register_bindings = |bindings: &HashMap<HotkeyAction, KeyCombo>,
                             registered: &mut Vec<i32>,
                             map: &mut HashMap<i32, HotkeyAction>|
     -> Vec<HotkeyConflict> {
        unregister_all(registered, map);
        let mut conflicts = detect_internal_conflicts(bindings);
        let blocked: std::collections::HashSet<HotkeyAction> =
            conflicts.iter().map(|c| c.action).collect();

        for (idx, action) in HotkeyAction::ALL.iter().enumerate() {
            if blocked.contains(action) {
                continue;
            }
            let combo = bindings
                .get(action)
                .cloned()
                .unwrap_or_else(|| action.default_combo());
            let Some(vk) = key_name_to_vk(&combo.key) else {
                conflicts.push(HotkeyConflict {
                    action: *action,
                    combo: combo.display(),
                    status: HotkeyStatus::InvalidCombo,
                    conflicts_with: None,
                });
                continue;
            };
            let id = (idx as i32) + 1;
            let mods = HOT_KEY_MODIFIERS(combo_modifiers(&combo));
            let ok = unsafe { RegisterHotKey(HWND::default(), id, mods, vk).is_ok() };
            if ok {
                registered.push(id);
                map.insert(id, *action);
            } else {
                conflicts.push(HotkeyConflict {
                    action: *action,
                    combo: combo.display(),
                    status: HotkeyStatus::SystemConflict,
                    conflicts_with: None,
                });
            }
        }

        *shared_conflicts.lock().unwrap_or_else(|e| e.into_inner()) = conflicts.clone();
        let _ = app.emit("screenmind://hotkey-conflicts", &conflicts);
        conflicts
    };

    let mut process_cmds = |registered: &mut Vec<i32>, map: &mut HashMap<i32, HotkeyAction>| -> bool {
        while let Ok(cmd) = rx.try_recv() {
            match cmd {
                HotkeyCmd::Shutdown => return false,
                HotkeyCmd::SetSuspended { suspended, reply } => {
                    is_suspended = suspended;
                    if suspended {
                        unregister_all(registered, map);
                    } else if !last_bindings.is_empty() {
                        let _ = register_bindings(&last_bindings, registered, map);
                    }
                    let _ = reply.send(());
                }
                HotkeyCmd::RegisterAll { bindings, reply } => {
                    last_bindings = bindings.clone();
                    let conflicts = if is_suspended {
                        let internal = detect_internal_conflicts(&bindings);
                        *shared_conflicts.lock().unwrap_or_else(|e| e.into_inner()) =
                            internal.clone();
                        internal
                    } else {
                        register_bindings(&bindings, registered, map)
                    };
                    let _ = reply.send(conflicts);
                }
            }
        }
        true
    };

    if !process_cmds(&mut registered_ids, &mut id_to_action) {
        return;
    }

    let mut msg = MSG::default();
    loop {
        let ret = unsafe { GetMessageW(&mut msg, HWND::default(), 0, 0) };
        if ret.0 <= 0 {
            break;
        }
        if msg.message == WM_HOTKEY {
            let id = msg.wParam.0 as i32;
            if let Some(&action) = id_to_action.get(&id) {
                // Offload callback off the Win32 hotkey loop so it can never AB-BA deadlock with `reregister_all`.
                let cb = Arc::clone(&on_trigger);
                tauri::async_runtime::spawn(async move {
                    cb(action);
                });
            }
        } else if msg.message == WM_APP + 1 {
            if !process_cmds(&mut registered_ids, &mut id_to_action) {
                break;
            }
        }
    }

    for id in registered_ids.drain(..) {
        unsafe {
            let _ = UnregisterHotKey(HWND::default(), id);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn maps_letters_digits_and_function_keys_to_vk() {
        assert_eq!(key_name_to_vk("a"), Some(b'A' as u32));
        assert_eq!(key_name_to_vk("F1"), Some(0x70));
        assert_eq!(key_name_to_vk("F12"), Some(0x7B));
        assert_eq!(key_name_to_vk("Space"), Some(0x20));
        assert_eq!(key_name_to_vk("UNKNOWN_KEY"), None);
    }

    #[test]
    fn assembles_win32_modifier_flags_with_norepeat() {
        let combo = KeyCombo::new(true, true, false, false, "A");
        let mods = combo_modifiers(&combo);
        assert_eq!(mods, 0x4000 | 0x0002 | 0x0004);

        let win_combo = KeyCombo::new(false, false, true, true, "F8");
        assert_eq!(combo_modifiers(&win_combo), 0x4000 | 0x0001 | 0x0008);
        assert!(win_combo.is_valid_global());

        let bare_fn = KeyCombo::new(false, false, false, false, "F9");
        assert_eq!(combo_modifiers(&bare_fn), 0x4000);
        assert!(bare_fn.is_valid_global());
    }
}
