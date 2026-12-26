pub mod onnx_download;
pub mod windows_ocr;

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::path::{Path, PathBuf};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum OcrError {
    #[error("OCR engine unavailable: {0}")]
    Unavailable(String),
    #[error("image decode error: {0}")]
    ImageDecode(String),
    #[error("model checksum mismatch: expected {expected}, got {actual}")]
    ChecksumMismatch { expected: String, actual: String },
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OcrTextBlock {
    pub text: String,
    pub confidence: f32,
    /// Normalized [0..1] bounding box (top-left origin).
    pub x: f32,
    pub y: f32,
    pub width: f32,
    pub height: f32,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OcrResult {
    pub text: String,
    pub blocks: Vec<OcrTextBlock>,
    pub detected_languages: Vec<String>,
    pub engine_used: String,
    pub duration_ms: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SelectionSearchEngine {
    pub id: String,
    pub name: String,
    pub url_template: String,
}

/// Exact 7 built-in left-pane OCR selection lookup engines matching macOS `OCRTextProcessor`.
pub fn builtin_selection_search_engines() -> Vec<SelectionSearchEngine> {
    vec![
        SelectionSearchEngine { id: "google".into(), name: "Google".into(), url_template: "https://www.google.com/search?q={query}".into() },
        SelectionSearchEngine { id: "bing".into(), name: "Bing".into(), url_template: "https://www.bing.com/search?q={query}".into() },
        SelectionSearchEngine { id: "baidu".into(), name: "百度".into(), url_template: "https://www.baidu.com/s?wd={query}".into() },
        SelectionSearchEngine { id: "github".into(), name: "GitHub".into(), url_template: "https://github.com/search?q={query}".into() },
        SelectionSearchEngine { id: "stackoverflow".into(), name: "Stack Overflow".into(), url_template: "https://stackoverflow.com/search?q={query}".into() },
        SelectionSearchEngine { id: "zhihu".into(), name: "知乎".into(), url_template: "https://www.zhihu.com/search?type=content&q={query}".into() },
        SelectionSearchEngine { id: "wikipedia".into(), name: "Wikipedia".into(), url_template: "https://zh.wikipedia.org/w/index.php?search={query}".into() },
    ]
}

fn rfc3986_encode(input: &str) -> String {
    let mut out = String::with_capacity(input.len() * 2);
    for b in input.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(b as char);
            }
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

pub fn build_search_url(template: &str, query: &str) -> String {
    let trimmed = query.trim();
    let encoded = rfc3986_encode(trimmed);
    template.replace("{query}", &encoded)
}

fn is_cjk(ch: char) -> bool {
    matches!(
        ch as u32,
        0x4E00..=0x9FFF | 0x3400..=0x4DBF | 0x3040..=0x30FF | 0xAC00..=0xD7AF
    )
}

fn is_markdown_block_start(line: &str) -> bool {
    let t = line.trim_start();
    t.starts_with('#')
        || t.starts_with("```")
        || t.starts_with('|')
        || t.starts_with('>')
        || t.starts_with("- ")
        || t.starts_with("* ")
        || t.starts_with("+ ")
        || t.starts_with("$$")
}

/// Markdown-aware paragraph line-break merger mirroring macOS `OCRTextProcessor`.
pub fn merge_paragraph_line_breaks(raw: &str) -> String {
    let normalized = raw.replace("\r\n", "\n").replace('\r', "\n");
    let mut result = Vec::<String>::new();
    let mut in_fence = false;

    for line in normalized.split('\n') {
        let trimmed = line.trim();
        if trimmed.starts_with("```") {
            in_fence = !in_fence;
            result.push(line.to_string());
            continue;
        }
        if in_fence || trimmed.is_empty() || is_markdown_block_start(trimmed) {
            result.push(line.to_string());
            continue;
        }
        if let Some(prev) = result.last_mut() {
            let prev_trim = prev.trim();
            let ends_sentence = matches!(
                prev_trim.chars().last(),
                Some('。' | '！' | '？' | '.' | '!' | '?' | '；' | ';' | ':' | '：')
            );
            if !prev_trim.is_empty() && !is_markdown_block_start(prev_trim) && !ends_sentence {
                let prev_last = prev_trim.chars().last().unwrap_or(' ');
                let cur_first = trimmed.chars().next().unwrap_or(' ');
                if is_cjk(prev_last) && is_cjk(cur_first) {
                    prev.push_str(trimmed);
                } else {
                    prev.push(' ');
                    prev.push_str(trimmed);
                }
                continue;
            }
        }
        result.push(trimmed.to_string());
    }
    result.join("\n")
}

pub fn clean_extra_whitespace(raw: &str) -> String {
    let normalized = raw.replace("\r\n", "\n").replace('\r', "\n");
    let mut lines = Vec::new();
    let mut blank_run = 0;
    for line in normalized.split('\n') {
        let trimmed_end = line.trim_end();
        if trimmed_end.is_empty() {
            blank_run += 1;
            if blank_run <= 1 {
                lines.push(String::new());
            }
        } else {
            blank_run = 0;
            lines.push(trimmed_end.to_string());
        }
    }
    lines.join("\n").trim().to_string()
}

// MARK: - Opt-in Offline ONNX OCR Model State Machine (per ADR-0006)

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum OnnxModelState {
    NotInstalled,
    Downloading,
    Verifying,
    Installed,
    Failed,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OnnxModelStatus {
    pub state: OnnxModelState,
    pub installed: bool,
    pub model_id: String,
    pub model_dir: String,
    pub version: String,
    pub size_bytes: u64,
    pub expected_sha256: String,
    pub last_error: Option<String>,
}

pub fn default_onnx_model_dir(local_app_data: &Path) -> PathBuf {
    let already_scoped = local_app_data
        .file_name()
        .and_then(|n| n.to_str())
        .map(|n| n.eq_ignore_ascii_case("ScreenMind"))
        .unwrap_or(false);
    if already_scoped {
        local_app_data.join("models").join("ocr")
    } else {
        local_app_data.join("ScreenMind").join("models").join("ocr")
    }
}

pub fn inspect_onnx_model(model_dir: &Path, version: &str) -> OnnxModelStatus {
    let det = model_dir.join("det.onnx");
    let rec = model_dir.join("rec.onnx");
    let dict = model_dir.join("keys.txt");
    let installed = det.is_file() && rec.is_file() && dict.is_file();
    let mut size_bytes = 0u64;
    if installed {
        for p in [&det, &rec, &dict] {
            size_bytes += std::fs::metadata(p).map(|m| m.len()).unwrap_or(0);
        }
    }
    OnnxModelStatus {
        state: if installed {
            OnnxModelState::Installed
        } else {
            OnnxModelState::NotInstalled
        },
        installed,
        model_id: format!("rapidocr-{version}"),
        model_dir: model_dir.to_string_lossy().to_string(),
        version: version.to_string(),
        size_bytes,
        expected_sha256: String::new(),
        last_error: None,
    }
}

pub fn verify_sha256_hex(bytes: &[u8], expected_hex: &str) -> Result<(), OcrError> {
    let mut hasher = Sha256::new();
    hasher.update(bytes);
    let digest = format!("{:x}", hasher.finalize());
    if digest.eq_ignore_ascii_case(expected_hex.trim()) {
        Ok(())
    } else {
        Err(OcrError::ChecksumMismatch {
            expected: expected_hex.to_string(),
            actual: digest,
        })
    }
}

pub fn delete_onnx_model(model_dir: &Path) -> Result<(), OcrError> {
    if model_dir.exists() {
        std::fs::remove_dir_all(model_dir)?;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn merges_cjk_without_extra_space_and_preserves_code_fences() {
        let raw = "这是一段\n中文测试\n```rust\nlet a = 1;\nlet b = 2;\n```\nhello\nworld";
        let merged = merge_paragraph_line_breaks(raw);
        assert!(merged.contains("这是一段中文测试"));
        assert!(merged.contains("let a = 1;\nlet b = 2;"));
        assert!(merged.contains("hello world"));
    }

    #[test]
    fn builds_rfc3986_search_url_for_all_seven_engines() {
        let engines = builtin_selection_search_engines();
        assert_eq!(engines.len(), 7);
        let url = build_search_url(&engines[0].url_template, "rust serde 测试");
        assert!(url.starts_with("https://www.google.com/search?q=rust%20serde%20"));
    }

    #[test]
    fn onnx_model_manager_lifecycle_inspect_verify_delete() {
        let dir = std::env::temp_dir().join(format!("sm-ocr-model-{}", uuid_like()));
        assert_eq!(inspect_onnx_model(&dir, "v1").state, OnnxModelState::NotInstalled);
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("det.onnx"), b"det").unwrap();
        std::fs::write(dir.join("rec.onnx"), b"rec").unwrap();
        std::fs::write(dir.join("keys.txt"), b"a\nb").unwrap();
        let st = inspect_onnx_model(&dir, "v1");
        assert_eq!(st.state, OnnxModelState::Installed);
        assert_eq!(st.size_bytes, 9);

        let mut h = Sha256::new();
        h.update(b"det");
        let hex = format!("{:x}", h.finalize());
        assert!(verify_sha256_hex(b"det", &hex).is_ok());
        assert!(verify_sha256_hex(b"bad", &hex).is_err());

        delete_onnx_model(&dir).unwrap();
        assert_eq!(inspect_onnx_model(&dir, "v1").state, OnnxModelState::NotInstalled);
    }

    fn uuid_like() -> u128 {
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_nanos()
    }
}
