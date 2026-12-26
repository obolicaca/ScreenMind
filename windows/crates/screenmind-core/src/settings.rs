use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::path::{Path, PathBuf};

use crate::hotkeys::{HotkeyAction, KeyCombo};
use crate::theme::{AppLanguage, AppLogoStyle, AppTheme};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum ExportSaveMode {
    #[default]
    DefaultDirectory,
    AskEveryTime,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ExportCategory {
    Screenshot,
    Recording,
    OcrText,
}

impl ExportCategory {
    pub fn default_folder_name(self) -> &'static str {
        match self {
            Self::Screenshot => "Pictures/ScreenMind",
            Self::Recording => "Videos/ScreenMind",
            Self::OcrText => "Documents/ScreenMind",
        }
    }

    pub fn resolve_default_dir(self, user_profile: &Path) -> PathBuf {
        match self {
            Self::Screenshot => user_profile.join("Pictures").join("ScreenMind"),
            Self::Recording => user_profile.join("Videos").join("ScreenMind"),
            Self::OcrText => user_profile.join("Documents").join("ScreenMind"),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum ClipboardInitialLayout {
    #[default]
    SlimList,
    SplitPreview,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum ClipboardSortOrder {
    #[default]
    AddedTime,
    RecentUsed,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum MaskBlurStyle {
    #[default]
    FrostedGaussian,
    PixelMosaic,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum OcrEngineKind {
    /// Default zero-bloat Windows built-in `Windows.Media.Ocr`.
    #[default]
    WindowsMediaOcr,
    /// Optional user-downloaded offline PaddleOCR / RapidOCR ONNX model.
    OnnxOffline,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, Default)]
#[serde(rename_all = "snake_case")]
pub enum VoiceInputEngineKind {
    #[default]
    WindowsSpeech,
    OpenAiWhisper,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum WebSearchEngineKind {
    BuiltInWeb,
    CustomWeb,
    TavilyApi,
    PerplexityApi,
    BraveApi,
    Searxng,
    McpSearch,
}

impl WebSearchEngineKind {
    pub fn requires_api_key(self) -> bool {
        matches!(self, Self::TavilyApi | Self::PerplexityApi | Self::BraveApi)
    }

    pub fn secret_backend_id(self) -> Option<&'static str> {
        match self {
            Self::TavilyApi => Some("tavily"),
            Self::PerplexityApi => Some("perplexitySonar"),
            Self::BraveApi => Some("brave"),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WebSearchEngineItem {
    pub id: String,
    pub name: String,
    pub url_template: String,
    #[serde(default)]
    pub when_hint: String,
    #[serde(default)]
    pub extract_script: String,
    #[serde(default = "default_true")]
    pub is_enabled: bool,
    #[serde(default)]
    pub is_built_in: bool,
    #[serde(default)]
    pub is_vertical: bool,
    pub kind: WebSearchEngineKind,
}

fn default_true() -> bool {
    true
}

impl WebSearchEngineItem {
    pub fn default_general_engines() -> Vec<Self> {
        vec![
            Self {
                id: "bing".into(),
                name: "Bing".into(),
                url_template: "https://www.bing.com/search?q={query}".into(),
                when_hint: "General & CJK fallback".into(),
                extract_script: String::new(),
                is_enabled: true,
                is_built_in: true,
                is_vertical: false,
                kind: WebSearchEngineKind::BuiltInWeb,
            },
            Self {
                id: "google".into(),
                name: "Google".into(),
                url_template: "https://www.google.com/search?q={query}".into(),
                when_hint: "Global technical & docs".into(),
                extract_script: String::new(),
                is_enabled: true,
                is_built_in: true,
                is_vertical: false,
                kind: WebSearchEngineKind::BuiltInWeb,
            },
            Self {
                id: "baidu".into(),
                name: "百度".into(),
                url_template: "https://www.baidu.com/s?wd={query}".into(),
                when_hint: "Chinese general web".into(),
                extract_script: String::new(),
                is_enabled: true,
                is_built_in: true,
                is_vertical: false,
                kind: WebSearchEngineKind::BuiltInWeb,
            },
            Self {
                id: "duckduckgo".into(),
                name: "DuckDuckGo".into(),
                url_template: "https://html.duckduckgo.com/html/?q={query}".into(),
                when_hint: "Privacy web search".into(),
                extract_script: String::new(),
                is_enabled: true,
                is_built_in: true,
                is_vertical: false,
                kind: WebSearchEngineKind::BuiltInWeb,
            },
            Self {
                id: "brave".into(),
                name: "Brave".into(),
                url_template: "https://search.brave.com/search?q={query}".into(),
                when_hint: "Independent index".into(),
                extract_script: String::new(),
                is_enabled: true,
                is_built_in: true,
                is_vertical: false,
                kind: WebSearchEngineKind::BuiltInWeb,
            },
        ]
    }

    pub fn default_vertical_engines() -> Vec<Self> {
        vec![
            Self {
                id: "so360".into(),
                name: "360 搜索".into(),
                url_template: "https://www.so.com/s?q={query}".into(),
                when_hint: "Chinese secondary fallback".into(),
                extract_script: String::new(),
                is_enabled: true,
                is_built_in: true,
                is_vertical: true,
                kind: WebSearchEngineKind::BuiltInWeb,
            },
            Self {
                id: "wechat".into(),
                name: "搜狗微信".into(),
                url_template: "https://weixin.sogou.com/weixin?type=2&query={query}".into(),
                when_hint: "WeChat Official Accounts".into(),
                extract_script: String::new(),
                is_enabled: true,
                is_built_in: true,
                is_vertical: true,
                kind: WebSearchEngineKind::BuiltInWeb,
            },
            Self {
                id: "zhihu".into(),
                name: "知乎".into(),
                url_template: "https://www.zhihu.com/search?q={query}&type=content".into(),
                when_hint: "Zhihu Q&A & articles".into(),
                extract_script: String::new(),
                is_enabled: true,
                is_built_in: true,
                is_vertical: true,
                kind: WebSearchEngineKind::BuiltInWeb,
            },
            Self {
                id: "toutiao".into(),
                name: "今日头条".into(),
                url_template: "https://so.toutiao.com/search?keyword={query}".into(),
                when_hint: "Chinese news & articles".into(),
                extract_script: String::new(),
                is_enabled: true,
                is_built_in: true,
                is_vertical: true,
                kind: WebSearchEngineKind::BuiltInWeb,
            },
        ]
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UnifiedSearchEngineConfig {
    pub id: String,
    pub name_zh: String,
    pub name_en: String,
    pub host: String,
    /// `"free"` | `"api"` | `"selfhost"` | `"mcp"` | `"custom"`
    pub kind: String,
    #[serde(default = "default_true")]
    pub enabled: bool,
    #[serde(default)]
    pub url_template: String,
    #[serde(default)]
    pub model_name: String,
    #[serde(default)]
    pub mcp_tool_name: String,
    #[serde(default)]
    pub when_hint: String,
    #[serde(default)]
    pub extract_script: String,
}

impl UnifiedSearchEngineConfig {
    pub fn default_fourteen() -> Vec<Self> {
        let rows: &[(&str, &str, &str, &str, &str, bool, &str)] = &[
            ("bing", "Bing", "Bing", "bing.com", "free", true, "https://www.bing.com/search?q={query}"),
            ("google", "Google", "Google", "google.com", "free", true, "https://www.google.com/search?q={query}"),
            ("baidu", "百度", "Baidu", "baidu.com · 中文查询", "free", true, "https://www.baidu.com/s?wd={query}"),
            ("duckduckgo", "DuckDuckGo", "DuckDuckGo", "html.duckduckgo.com", "free", true, "https://html.duckduckgo.com/html/?q={query}"),
            ("brave", "Brave", "Brave", "search.brave.com", "free", true, "https://search.brave.com/search?q={query}"),
            ("so360", "360 搜索", "360 Search", "so.com · 垂直", "free", true, "https://www.so.com/s?q={query}"),
            ("wechat", "搜狗微信", "WeChat Articles", "weixin.sogou.com · 公众号", "free", true, "https://weixin.sogou.com/weixin?type=2&query={query}"),
            ("zhihu", "知乎", "Zhihu", "zhihu.com · 问答", "free", true, "https://www.zhihu.com/search?q={query}&type=content"),
            ("toutiao", "今日头条", "Toutiao", "so.toutiao.com · 资讯", "free", true, "https://so.toutiao.com/search?keyword={query}"),
            ("tavily", "Tavily AI Search", "Tavily AI Search", "api.tavily.com/search", "api", false, "https://api.tavily.com/search"),
            ("perplexity", "Perplexity Sonar", "Perplexity Sonar", "api.perplexity.ai", "api", false, "https://api.perplexity.ai/chat/completions"),
            ("brave_api", "Brave Search API", "Brave Search API", "api.search.brave.com", "api", false, "https://api.search.brave.com/res/v1/web/search"),
            ("searxng", "SearXNG", "SearXNG", "http://127.0.0.1:8080", "selfhost", false, "http://127.0.0.1:8080/search?q={query}&format=json"),
            ("mcp_search", "MCP 搜索工具", "MCP Search Tool", "来自已连接 MCP 服务器", "mcp", false, ""),
        ];
        rows.iter()
            .map(|&(id, zh, en, host, kind, enabled, url)| Self {
                id: id.into(),
                name_zh: zh.into(),
                name_en: en.into(),
                host: host.into(),
                kind: kind.into(),
                enabled,
                url_template: url.into(),
                model_name: if id == "perplexity" { "sonar".into() } else { String::new() },
                mcp_tool_name: String::new(),
                when_hint: String::new(),
                extract_script: String::new(),
            })
            .collect()
    }
}

/// Non-sensitive application preferences persisted atomically to JSON.
/// Secrets (API keys, MCP tokens, OAuth bundles) MUST NEVER be stored here.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct AppSettings {
    // 1. Appearance
    pub theme: AppTheme,
    pub logo_style: AppLogoStyle,
    pub language: AppLanguage,
    pub sync_icon_with_theme: bool,
    pub launch_at_login: bool,
    pub remember_window_geometry: bool,

    // 2. AI Models
    pub default_ai_provider_id: String,
    pub default_ai_model_name: String,
    pub custom_ai_base_url: String,
    pub provider_base_urls: HashMap<String, String>,
    pub provider_default_models: HashMap<String, String>,
    pub provider_fetched_models: HashMap<String, Vec<String>>,
    pub active_window_ai_only_frontmost: bool,
    pub enable_ai_streaming: bool,

    // 3. MCP
    pub confirm_before_write_mcp_tool: bool,
    pub enabled_mcp_server_names: Vec<String>,

    // 4. OCR & Translate (dual-tier offline OCR per ADR-0006)
    pub ocr_engine: OcrEngineKind,
    pub auto_copy_after_ocr: bool,
    pub merge_ocr_line_breaks_by_default: bool,
    pub default_vlm_model_name: String,
    pub default_translate_source_language: String,
    pub default_translate_target: String,
    pub default_translate_style: String,

    // 5. Web Search
    pub default_ai_search_backend: String,
    pub searxng_base_url: String,
    pub ai_web_search_enabled_by_default: bool,
    pub include_search_citations: bool,
    pub enable_chinese_vertical_search_routing: bool,
    pub web_search_engines: Vec<WebSearchEngineItem>,
    pub vertical_search_engines: Vec<WebSearchEngineItem>,
    pub unified_search_engines: Vec<UnifiedSearchEngineConfig>,

    // 6. Voice Input
    pub voice_input_engine: VoiceInputEngineKind,
    pub voice_input_locale_id: String,
    pub voice_prefer_offline: bool,
    pub voice_auto_send_after_recognition: bool,
    pub voice_auto_stop_silence_seconds: f64,
    pub voice_preferred_microphone_uid: Option<String>,
    pub voice_whisper_reuse_ai_provider: bool,
    pub voice_whisper_base_url: String,
    pub voice_whisper_model_name: String,

    // 7. Capture & Record + Dual-Mode Export
    pub complete_action_pin_and_copy: bool,
    pub default_mask_style: MaskBlurStyle,
    pub enable_pin_space_inline_edit: bool,
    pub export_save_mode: ExportSaveMode,
    pub custom_screenshot_directory_path: Option<String>,
    pub custom_recording_directory_path: Option<String>,
    pub custom_ocr_directory_path: Option<String>,
    pub default_recording_format: String,
    pub default_recording_fps: u32,
    pub capture_system_audio_by_default: bool,

    // 8. Clipboard & Privacy
    pub clipboard_initial_layout: ClipboardInitialLayout,
    pub clipboard_single_click_copies: bool,
    pub clipboard_sort_order: ClipboardSortOrder,
    pub clipboard_background_image_ocr: bool,
    pub clipboard_retention_days: u32,
    pub clipboard_max_items: u32,
    pub ignored_process_names: Vec<String>,

    // 9. Hotkeys & Geometry
    pub custom_hotkeys: HashMap<String, KeyCombo>,
    pub split_window_ratio: f64,
    pub split_window_width: f64,
    pub split_window_height: f64,
}

impl Default for AppSettings {
    fn default() -> Self {
        Self {
            theme: AppTheme::AppleMonochrome,
            logo_style: AppLogoStyle::SFlowFlame,
            language: AppLanguage::ZhHans,
            sync_icon_with_theme: true,
            launch_at_login: true,
            remember_window_geometry: true,
            default_ai_provider_id: "openAICompatible".into(),
            default_ai_model_name: String::new(),
            custom_ai_base_url: String::new(),
            provider_base_urls: HashMap::new(),
            provider_default_models: HashMap::new(),
            provider_fetched_models: HashMap::new(),
            active_window_ai_only_frontmost: true,
            enable_ai_streaming: true,
            confirm_before_write_mcp_tool: true,
            enabled_mcp_server_names: Vec::new(),
            ocr_engine: OcrEngineKind::WindowsMediaOcr,
            auto_copy_after_ocr: true,
            merge_ocr_line_breaks_by_default: false,
            default_vlm_model_name: String::new(),
            default_translate_source_language: "自动检测".into(),
            default_translate_target: "简体中文".into(),
            default_translate_style: "技术文档 · 精准直白".into(),
            default_ai_search_backend: "builtInBrowser".into(),
            searxng_base_url: "http://127.0.0.1:8080".into(),
            ai_web_search_enabled_by_default: false,
            include_search_citations: true,
            enable_chinese_vertical_search_routing: true,
            web_search_engines: WebSearchEngineItem::default_general_engines(),
            vertical_search_engines: WebSearchEngineItem::default_vertical_engines(),
            unified_search_engines: UnifiedSearchEngineConfig::default_fourteen(),
            voice_input_engine: VoiceInputEngineKind::WindowsSpeech,
            voice_input_locale_id: "zh-CN".into(),
            voice_prefer_offline: true,
            voice_auto_send_after_recognition: false,
            voice_auto_stop_silence_seconds: 2.5,
            voice_preferred_microphone_uid: None,
            voice_whisper_reuse_ai_provider: true,
            voice_whisper_base_url: "https://api.openai.com/v1".into(),
            voice_whisper_model_name: "whisper-1".into(),
            complete_action_pin_and_copy: true,
            default_mask_style: MaskBlurStyle::FrostedGaussian,
            enable_pin_space_inline_edit: true,
            export_save_mode: ExportSaveMode::DefaultDirectory,
            custom_screenshot_directory_path: None,
            custom_recording_directory_path: None,
            custom_ocr_directory_path: None,
            default_recording_format: "mp4_h264".into(),
            default_recording_fps: 60,
            capture_system_audio_by_default: true,
            clipboard_initial_layout: ClipboardInitialLayout::SlimList,
            clipboard_single_click_copies: true,
            clipboard_sort_order: ClipboardSortOrder::AddedTime,
            clipboard_background_image_ocr: true,
            clipboard_retention_days: 30,
            clipboard_max_items: 1000,
            ignored_process_names: vec![
                "1Password.exe".into(),
                "Bitwarden.exe".into(),
                "KeePassXC.exe".into(),
                "KeePass.exe".into(),
                "LastPass.exe".into(),
            ],
            custom_hotkeys: HashMap::new(),
            split_window_ratio: 0.5,
            split_window_width: 1080.0,
            split_window_height: 700.0,
        }
    }
}

impl AppSettings {
    pub fn default_base_url(provider_id: &str) -> &'static str {
        match provider_id {
            "claude" => "https://api.anthropic.com",
            "openAI" => "https://api.openai.com/v1",
            "gemini" => "https://generativelanguage.googleapis.com",
            "ollama" => "http://127.0.0.1:11434",
            "lmStudio" => "http://127.0.0.1:1234/v1",
            _ => "",
        }
    }

    pub fn default_model(provider_id: &str) -> &'static str {
        match provider_id {
            "claude" => "claude-3-7-sonnet-latest",
            "openAI" => "gpt-4o",
            "gemini" => "gemini-2.5-flash",
            "ollama" => "llama3.2",
            _ => "",
        }
    }

    pub fn switch_active_provider(&mut self, new_provider_id: &str) {
        let prev = self.default_ai_provider_id.clone();
        if !prev.is_empty() {
            if !self.custom_ai_base_url.trim().is_empty() {
                self.provider_base_urls
                    .insert(prev.clone(), self.custom_ai_base_url.trim().to_string());
            }
            if !self.default_ai_model_name.trim().is_empty() {
                self.provider_default_models
                    .insert(prev, self.default_ai_model_name.trim().to_string());
            }
        }
        self.default_ai_provider_id = new_provider_id.to_string();
        self.custom_ai_base_url = self
            .provider_base_urls
            .get(new_provider_id)
            .cloned()
            .unwrap_or_else(|| Self::default_base_url(new_provider_id).to_string());
        self.default_ai_model_name = self
            .provider_default_models
            .get(new_provider_id)
            .cloned()
            .unwrap_or_else(|| Self::default_model(new_provider_id).to_string());
    }

    pub fn resolved_hotkey(&self, action: HotkeyAction) -> KeyCombo {
        self.custom_hotkeys
            .get(action.id())
            .cloned()
            .unwrap_or_else(|| action.default_combo())
    }

    pub fn set_custom_export_dir(&mut self, category: ExportCategory, path: Option<String>) {
        let cleaned = path.and_then(|s| {
            let t = s.trim().to_string();
            if t.is_empty() { None } else { Some(t) }
        });
        match category {
            ExportCategory::Screenshot => self.custom_screenshot_directory_path = cleaned,
            ExportCategory::Recording => self.custom_recording_directory_path = cleaned,
            ExportCategory::OcrText => self.custom_ocr_directory_path = cleaned,
        }
    }

    pub fn resolved_export_dir(&self, category: ExportCategory, user_profile: &Path) -> PathBuf {
        let custom = match category {
            ExportCategory::Screenshot => &self.custom_screenshot_directory_path,
            ExportCategory::Recording => &self.custom_recording_directory_path,
            ExportCategory::OcrText => &self.custom_ocr_directory_path,
        };
        if let Some(p) = custom.as_ref().map(|s| s.trim()).filter(|s| !s.is_empty()) {
            PathBuf::from(p)
        } else {
            category.resolve_default_dir(user_profile)
        }
    }

    pub fn load_from_file(path: &Path) -> Self {
        let mut s = match std::fs::read_to_string(path) {
            Ok(raw) => serde_json::from_str::<Self>(raw.trim_start_matches('\u{feff}'))
                .unwrap_or_default(),
            Err(_) => Self::default(),
        };
        // Normalize legacy display-label recording format values to canonical IDs.
        if !matches!(s.default_recording_format.as_str(), "mp4_h264" | "mp4_hevc" | "mov" | "gif") {
            let lower = s.default_recording_format.to_ascii_lowercase();
            s.default_recording_format = if lower.contains("hevc") || lower.contains("h.265") {
                "mp4_hevc".into()
            } else if lower.contains("mov") {
                "mov".into()
            } else if lower.contains("gif") {
                "gif".into()
            } else {
                "mp4_h264".into()
            };
        }
        s
    }

    pub fn save_to_file(&self, path: &Path) -> std::io::Result<()> {
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let tmp = path.with_extension("json.tmp");
        let data = serde_json::to_vec_pretty(self)
            .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))?;
        std::fs::write(&tmp, data)?;
        std::fs::rename(&tmp, path)?;
        Ok(())
    }
}
