pub mod hotkeys;
pub mod layout;
pub mod secrets;
pub mod settings;
pub mod theme;

pub use hotkeys::{detect_internal_conflicts, HotkeyAction, HotkeyConflict, HotkeyStatus, KeyCombo};
pub use layout::{
    clamp_split_ratio, divider_center_x, left_pane_width, normalize_translation_source,
    normalize_translation_target, segmented_center_x, tray_popover_position, ScreenRect,
    TaskbarEdge, SPLIT_DEFAULT_RATIO, SPLIT_DIVIDER_WIDTH, SPLIT_MAX_RATIO, SPLIT_MIN_RATIO,
};
pub use secrets::{MemorySecretStore, SecretKey, SecretStorage, SecretStoreError, WindowsCredentialStore};
#[cfg(windows)]
pub use secrets::{dpapi_protect, dpapi_unprotect};
pub use settings::{
    AppSettings, ClipboardInitialLayout, ClipboardSortOrder, ExportCategory, ExportSaveMode,
    MaskBlurStyle, OcrEngineKind, UnifiedSearchEngineConfig, VoiceInputEngineKind,
    WebSearchEngineItem, WebSearchEngineKind,
};
pub use theme::{AppLanguage, AppLogoStyle, AppTheme, ThemePalette};

pub const APP_NAME: &str = "ScreenMind";
pub const APP_IDENTIFIER: &str = "com.screenmind.app";
pub const APP_VERSION: &str = env!("CARGO_PKG_VERSION");

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashMap;
    use std::path::Path;

    #[test]
    fn all_six_themes_have_unique_ids_and_correct_polarity() {
        assert_eq!(AppTheme::ALL.len(), 6);
        let ids: std::collections::HashSet<&str> = AppTheme::ALL.iter().map(|t| t.id()).collect();
        assert_eq!(ids.len(), 6);
        assert!(!AppTheme::AppleMonochrome.is_glass());
        assert!(!AppTheme::CitrusFrost.is_glass());
        assert!(AppTheme::LiquidCrystal.is_glass());
        assert!(AppTheme::LiquidCrystal.is_dark_surface());
        assert!(AppTheme::LiquidCrystal.palette().has_luminous_rim);
        assert!(AppTheme::MistFrosted.is_glass());
        assert!(!AppTheme::MistFrosted.is_dark_surface());
        assert!(AppTheme::ObsidianSmoked.is_glass());
        assert!(AppTheme::ObsidianSmoked.is_dark_surface());
        assert!(AppTheme::SakuraMist.is_glass());
        assert!(!AppTheme::SakuraMist.is_dark_surface());
        assert_eq!(AppTheme::SakuraMist.palette().accent_ink_hex, 0xB83264);
    }

    #[test]
    fn default_eight_hotkeys_have_zero_internal_conflicts() {
        let mut map = HashMap::new();
        for action in HotkeyAction::ALL {
            let combo = action.default_combo();
            assert!(combo.is_valid_global());
            map.insert(action, combo);
        }
        assert_eq!(HotkeyAction::ALL.len(), 8);
        assert!(detect_internal_conflicts(&map).is_empty());
        assert_eq!(HotkeyAction::CaptureArea.default_combo().display(), "Ctrl+Shift+A");
        assert_eq!(HotkeyAction::AskActiveWindow.default_combo().display(), "Ctrl+Alt+A");
    }

    #[test]
    fn internal_hotkey_conflict_is_reported() {
        let mut map = HashMap::new();
        for action in HotkeyAction::ALL {
            map.insert(action, action.default_combo());
        }
        map.insert(HotkeyAction::OcrArea, HotkeyAction::CaptureArea.default_combo());
        let conflicts = detect_internal_conflicts(&map);
        assert_eq!(conflicts.len(), 1);
        assert_eq!(conflicts[0].action, HotkeyAction::OcrArea);
        assert_eq!(conflicts[0].status, HotkeyStatus::InternalConflict);
        assert_eq!(conflicts[0].conflicts_with, Some(HotkeyAction::CaptureArea));
    }

    #[test]
    fn settings_defaults_ocr_to_windows_media_ocr_and_preserves_provider_urls() {
        let mut s = AppSettings::default();
        assert_eq!(s.ocr_engine, OcrEngineKind::WindowsMediaOcr);
        assert_eq!(s.web_search_engines.len(), 5);
        assert_eq!(s.vertical_search_engines.len(), 4);
        s.default_ai_provider_id = "openAICompatible".into();
        s.custom_ai_base_url = "http://127.0.0.1:8000/v1".into();
        s.default_ai_model_name = "openai/gpt-4o".into();
        s.switch_active_provider("claude");
        assert_eq!(s.custom_ai_base_url, "https://api.anthropic.com");
        s.switch_active_provider("openAICompatible");
        assert_eq!(s.custom_ai_base_url, "http://127.0.0.1:8000/v1");
        assert_eq!(s.default_ai_model_name, "openai/gpt-4o");
    }

    #[test]
    fn legacy_settings_json_decodes_with_safe_defaults() {
        let raw = r#"{"theme":"sakura_mist","autoCopyAfterOcr":false}"#;
        let decoded: AppSettings = serde_json::from_str(raw).unwrap();
        assert_eq!(decoded.theme, AppTheme::SakuraMist);
        assert!(!decoded.auto_copy_after_ocr);
        assert_eq!(decoded.ocr_engine, OcrEngineKind::WindowsMediaOcr);
        assert_eq!(decoded.clipboard_retention_days, 30);
    }

    #[test]
    fn load_from_file_strips_utf8_bom() {
        let tmp = std::env::temp_dir().join(format!(
            "sm_bom_settings_{}.json",
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap_or_default()
                .as_nanos()
        ));
        let json_with_bom = "\u{feff}{\"theme\":\"liquid_crystal\",\"defaultAiModelName\":\"test-bom-model\"}";
        std::fs::write(&tmp, json_with_bom.as_bytes()).unwrap();
        let loaded = AppSettings::load_from_file(&tmp);
        let _ = std::fs::remove_file(&tmp);
        assert_eq!(loaded.theme, AppTheme::LiquidCrystal);
        assert_eq!(loaded.default_ai_model_name, "test-bom-model");
    }

    #[test]
    fn export_dirs_resolve_and_reset_cleanly() {
        let profile = Path::new("C:/MockUser");
        let s = AppSettings::default();
        assert!(s
            .resolved_export_dir(ExportCategory::Screenshot, profile)
            .ends_with("Pictures/ScreenMind"));
        assert!(s
            .resolved_export_dir(ExportCategory::Recording, profile)
            .ends_with("Videos/ScreenMind"));
        assert!(s
            .resolved_export_dir(ExportCategory::OcrText, profile)
            .ends_with("Documents/ScreenMind"));
    }

    #[test]
    fn secret_key_namespaces_and_memory_store_roundtrip() {
        let store = MemorySecretStore::default();
        let k = SecretKey::McpEnvSecret {
            server_name: "github".into(),
            key_name: "TOKEN".into(),
        };
        assert_eq!(k.account_name(), "mcp.server.github.env.TOKEN");
        assert!(!store.has(&k));
        store.save(&k, "dummy-test-value").unwrap();
        assert_eq!(store.read(&k).unwrap().as_deref(), Some("dummy-test-value"));
        store.delete(&k).unwrap();
        assert!(!store.has(&k));
    }

    #[test]
    fn split_pane_and_tray_popover_layout_math() {
        assert!((divider_center_x(1080.0, 0.5) - 540.0).abs() <= 1.0);
        assert!((segmented_center_x(1080.0, 0.5, 198.0, 170.0, 110.0) - divider_center_x(1080.0, 0.5)).abs() < 0.01);
        assert_eq!(clamp_split_ratio(0.1, 1080.0, 340.0), SPLIT_MIN_RATIO);
        assert_eq!(clamp_split_ratio(0.95, 1080.0, 340.0), SPLIT_MAX_RATIO);

        let area = ScreenRect { x: 0, y: 0, width: 1920, height: 1040 };
        let (px, py) = tray_popover_position(1900, 1040, area, 312, 420, 10);
        assert!(px + 312 <= 1910);
        assert!(py + 420 <= 1030);
    }

    #[test]
    fn translation_language_normalizer_handles_legacy_labels() {
        assert_eq!(normalize_translation_target("英文"), "English");
        assert_eq!(normalize_translation_target("traditional"), "繁體中文");
        assert_eq!(normalize_translation_source(""), "自动检测");
        assert_eq!(normalize_translation_source("Japanese"), "日本語");
    }
}
