pub mod win32_clipboard;

use sha2::{Digest, Sha256};

/// Standard Windows sensitive clipboard format names that password managers emit.
pub const SENSITIVE_WINDOWS_FORMATS: &[&str] = &[
    "ExcludeClipboardContentFromMonitorProcessing",
    "CanIncludeInClipboardHistory",
    "Clipboard Viewer Ignore",
    "org.nspasteboard.ConcealedType",
    "org.nspasteboard.TransientType",
];

pub fn should_ignore_formats(format_names: &[String]) -> bool {
    format_names.iter().any(|name| {
        SENSITIVE_WINDOWS_FORMATS
            .iter()
            .any(|s| s.eq_ignore_ascii_case(name.trim()))
    })
}

pub fn should_ignore_process(exe_name: &str, blacklist: &[String]) -> bool {
    let base = exe_name
        .rsplit(['\\', '/'])
        .next()
        .unwrap_or(exe_name)
        .trim();
    blacklist
        .iter()
        .any(|item| item.trim().eq_ignore_ascii_case(base))
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(bytes);
    format!("{:x}", hasher.finalize())
}

pub fn classify_text_content(text: &str) -> &'static str {
    let t = text.trim();
    if (t.starts_with("http://") || t.starts_with("https://")) && !t.contains('\n') && !t.contains(' ') {
        return "link";
    }
    let code_signals = [
        "fn ", "pub fn ", "import ", "export ", "const ", "let ", "class ", "struct ",
        "SELECT ", "INSERT ", "def ", "func ", "{", "};", "=>", "->",
    ];
    let hits = code_signals.iter().filter(|s| t.contains(**s)).count();
    if (t.contains('\n') && hits >= 2) || (t.starts_with('{') && t.ends_with('}')) {
        return "code";
    }
    "text"
}

/// Builds structured multimodal context when user sends 1..N clipboard items to AI chat.
pub fn build_ai_context_from_clipboard(items: &[(String, String, Option<String>)]) -> String {
    if items.is_empty() {
        return String::new();
    }
    let mut out = String::new();
    for (idx, (content_type, body, ocr)) in items.iter().enumerate() {
        out.push_str(&format!("### 剪贴板条目 #{} ({content_type})\n", idx + 1));
        if !body.trim().is_empty() {
            out.push_str(body.trim());
            out.push('\n');
        }
        if let Some(o) = ocr.as_ref().map(|s| s.trim()).filter(|s| !s.is_empty()) {
            out.push_str("\n[图内 OCR]\n");
            out.push_str(o);
            out.push('\n');
        }
        out.push('\n');
    }
    out.trim().to_string()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn blocks_sensitive_windows_formats_and_password_managers() {
        assert!(should_ignore_formats(&["CF_UNICODETEXT".into(), "ExcludeClipboardContentFromMonitorProcessing".into()]));
        assert!(should_ignore_formats(&["Clipboard Viewer Ignore".into()]));
        assert!(!should_ignore_formats(&["CF_UNICODETEXT".into()]));
        let bl = vec!["1Password.exe".into(), "Bitwarden.exe".into()];
        assert!(should_ignore_process(r"C:\Program Files\1Password\1Password.exe", &bl));
        assert!(!should_ignore_process(r"C:\Windows\notepad.exe", &bl));
    }

    #[test]
    fn classifies_links_code_and_plain_text() {
        assert_eq!(classify_text_content("https://github.com/obolicaca/ScreenMind"), "link");
        assert_eq!(classify_text_content("pub fn demo() -> i32 {\n    let x = 1;\n    x\n}"), "code");
        assert_eq!(classify_text_content("今天天气不错，适合写代码。"), "text");
    }

    #[test]
    fn builds_numbered_ai_context_including_image_ocr() {
        let ctx = build_ai_context_from_clipboard(&[
            ("image".into(), "screenshot.png".into(), Some("Error 500".into())),
            ("text".into(), "hello".into(), None),
        ]);
        assert!(ctx.contains("#1 (image)"));
        assert!(ctx.contains("Error 500"));
        assert!(ctx.contains("#2 (text)"));
    }
}
