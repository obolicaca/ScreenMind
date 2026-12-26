use serde::{Deserialize, Serialize};
use std::collections::HashMap;

/// Exact 1:1 mirror of macOS `HotkeyAction` mapped with `⌘ → Ctrl` defaults.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum HotkeyAction {
    CaptureArea,
    OcrArea,
    RecordScreen,
    ClipboardHistory,
    AskActiveWindow,
    TogglePins,
    RepeatLastCapture,
    ColorPicker,
}

impl HotkeyAction {
    pub const ALL: [HotkeyAction; 8] = [
        Self::CaptureArea,
        Self::OcrArea,
        Self::RecordScreen,
        Self::ClipboardHistory,
        Self::AskActiveWindow,
        Self::TogglePins,
        Self::RepeatLastCapture,
        Self::ColorPicker,
    ];

    pub fn id(self) -> &'static str {
        match self {
            Self::CaptureArea => "captureArea",
            Self::OcrArea => "ocrArea",
            Self::RecordScreen => "recordScreen",
            Self::ClipboardHistory => "clipboardHistory",
            Self::AskActiveWindow => "askActiveWindow",
            Self::TogglePins => "togglePins",
            Self::RepeatLastCapture => "repeatLastCapture",
            Self::ColorPicker => "colorPicker",
        }
    }

    pub fn default_combo(self) -> KeyCombo {
        match self {
            Self::CaptureArea => KeyCombo::new(true, true, false, false, "A"),
            Self::OcrArea => KeyCombo::new(true, true, false, false, "O"),
            Self::RecordScreen => KeyCombo::new(true, true, false, false, "R"),
            Self::ClipboardHistory => KeyCombo::new(true, true, false, false, "V"),
            Self::AskActiveWindow => KeyCombo::new(true, false, true, false, "A"),
            Self::TogglePins => KeyCombo::new(true, false, true, false, "P"),
            Self::RepeatLastCapture => KeyCombo::new(true, true, true, false, "A"),
            Self::ColorPicker => KeyCombo::new(true, true, false, false, "C"),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct KeyCombo {
    pub ctrl: bool,
    pub shift: bool,
    pub alt: bool,
    pub win: bool,
    pub key: String,
}

impl KeyCombo {
    pub fn new(ctrl: bool, shift: bool, alt: bool, win: bool, key: &str) -> Self {
        Self {
            ctrl,
            shift,
            alt,
            win,
            key: key.to_ascii_uppercase(),
        }
    }

    pub fn is_valid_global(&self) -> bool {
        let has_modifier = self.ctrl || self.alt || self.win;
        let is_fn_key = self.key.starts_with('F')
            && self.key[1..].parse::<u8>().map(|n| (1..=12).contains(&n)).unwrap_or(false);
        (has_modifier || is_fn_key) && !self.key.trim().is_empty()
    }

    pub fn display(&self) -> String {
        let mut parts = Vec::new();
        if self.ctrl {
            parts.push("Ctrl");
        }
        if self.shift {
            parts.push("Shift");
        }
        if self.alt {
            parts.push("Alt");
        }
        if self.win {
            parts.push("Win");
        }
        parts.push(&self.key);
        parts.join("+")
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum HotkeyStatus {
    Registered,
    SystemConflict,
    InternalConflict,
    InvalidCombo,
    Disabled,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HotkeyConflict {
    pub action: HotkeyAction,
    pub combo: String,
    pub status: HotkeyStatus,
    pub conflicts_with: Option<HotkeyAction>,
}

/// Pure conflict detector for internal duplicate bindings before calling Win32 `RegisterHotKey`.
pub fn detect_internal_conflicts(
    bindings: &HashMap<HotkeyAction, KeyCombo>,
) -> Vec<HotkeyConflict> {
    let mut conflicts = Vec::new();
    let mut seen: HashMap<KeyCombo, HotkeyAction> = HashMap::new();
    for action in HotkeyAction::ALL {
        let combo = bindings
            .get(&action)
            .cloned()
            .unwrap_or_else(|| action.default_combo());
        if !combo.is_valid_global() {
            conflicts.push(HotkeyConflict {
                action,
                combo: combo.display(),
                status: HotkeyStatus::InvalidCombo,
                conflicts_with: None,
            });
            continue;
        }
        if let Some(&prev) = seen.get(&combo) {
            conflicts.push(HotkeyConflict {
                action,
                combo: combo.display(),
                status: HotkeyStatus::InternalConflict,
                conflicts_with: Some(prev),
            });
        } else {
            seen.insert(combo, action);
        }
    }
    conflicts
}
