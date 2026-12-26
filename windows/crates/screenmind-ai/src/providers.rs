//! Multi-provider streaming AI client (OpenAI-compatible / OpenAI / Claude / Gemini / Ollama / LM Studio),
//! `/v1/models` discovery, VLM OCR payload builder, and 3-style translation prompt helper.

use base64::engine::general_purpose::STANDARD as B64;
use base64::Engine;
use futures_util::StreamExt;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use thiserror::Error;

#[derive(Debug, Error)]
pub enum AiError {
    #[error("http error: {0}")]
    Http(#[from] reqwest::Error),
    #[error("invalid provider response: {0}")]
    Protocol(String),
    #[error("missing endpoint URL for provider {0}")]
    MissingBaseUrl(String),
    #[error("http status {status}: {body}")]
    HttpStatus { status: u16, body: String },
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChatMessageInput {
    pub role: String,
    pub content: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChatRequestSpec {
    pub provider_id: String,
    pub base_url: String,
    pub api_key: Option<String>,
    pub model: String,
    pub messages: Vec<ChatMessageInput>,
    pub system_prompt: Option<String>,
    pub stream: bool,
    pub temperature: Option<f32>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StreamDelta {
    pub text_delta: String,
    pub reasoning_delta: String,
    pub done: bool,
}

pub struct PreparedHttpRequest {
    pub url: String,
    pub headers: HashMap<String, String>,
    pub body: serde_json::Value,
    pub is_ndjson: bool,
}

fn trim_slash(s: &str) -> &str {
    s.trim().trim_end_matches('/')
}

pub fn prepare_chat_request(spec: &ChatRequestSpec) -> Result<PreparedHttpRequest, AiError> {
    let base = trim_slash(&spec.base_url);
    if base.is_empty() {
        return Err(AiError::MissingBaseUrl(spec.provider_id.clone()));
    }
    let mut headers = HashMap::new();
    headers.insert("content-type".into(), "application/json".into());

    match spec.provider_id.as_str() {
        "claude" => {
            if let Some(k) = spec.api_key.as_ref().filter(|s| !s.trim().is_empty()) {
                headers.insert("x-api-key".into(), k.trim().to_string());
            }
            headers.insert("anthropic-version".into(), "2023-06-01".into());
            let mut body = serde_json::json!({
                "model": spec.model,
                "max_tokens": 4096,
                "stream": spec.stream,
                "messages": spec.messages.iter().map(|m| {
                    serde_json::json!({ "role": m.role, "content": m.content })
                }).collect::<Vec<_>>(),
            });
            if let Some(sys) = spec.system_prompt.as_ref().filter(|s| !s.trim().is_empty()) {
                body["system"] = serde_json::Value::String(sys.clone());
            }
            Ok(PreparedHttpRequest {
                url: format!("{base}/v1/messages"),
                headers,
                body,
                is_ndjson: false,
            })
        }
        "gemini" => {
            let suffix = if spec.stream {
                "streamGenerateContent?alt=sse"
            } else {
                "generateContent"
            };
            let mut url = format!("{base}/v1beta/models/{}:{suffix}", spec.model);
            if let Some(k) = spec.api_key.as_ref().filter(|s| !s.trim().is_empty()) {
                let sep = if url.contains('?') { '&' } else { '?' };
                url.push_str(&format!("{sep}key={}", k.trim()));
            }
            let contents: Vec<serde_json::Value> = spec
                .messages
                .iter()
                .map(|m| {
                    let role = if m.role == "assistant" { "model" } else { "user" };
                    serde_json::json!({ "role": role, "parts": [{ "text": m.content }] })
                })
                .collect();
            let mut body = serde_json::json!({ "contents": contents });
            if let Some(sys) = spec.system_prompt.as_ref().filter(|s| !s.trim().is_empty()) {
                body["systemInstruction"] =
                    serde_json::json!({ "parts": [{ "text": sys }] });
            }
            Ok(PreparedHttpRequest {
                url,
                headers,
                body,
                is_ndjson: false,
            })
        }
        "ollama" => {
            let mut msgs = Vec::new();
            if let Some(sys) = spec.system_prompt.as_ref().filter(|s| !s.trim().is_empty()) {
                msgs.push(serde_json::json!({ "role": "system", "content": sys }));
            }
            for m in &spec.messages {
                msgs.push(serde_json::json!({ "role": m.role, "content": m.content }));
            }
            Ok(PreparedHttpRequest {
                url: format!("{base}/api/chat"),
                headers,
                body: serde_json::json!({
                    "model": spec.model,
                    "messages": msgs,
                    "stream": spec.stream,
                }),
                is_ndjson: true,
            })
        }
        _ => {
            // openAI, openAICompatible, lmStudio
            if let Some(k) = spec.api_key.as_ref().filter(|s| !s.trim().is_empty()) {
                headers.insert("authorization".into(), format!("Bearer {}", k.trim()));
            }
            let mut msgs = Vec::new();
            if let Some(sys) = spec.system_prompt.as_ref().filter(|s| !s.trim().is_empty()) {
                msgs.push(serde_json::json!({ "role": "system", "content": sys }));
            }
            for m in &spec.messages {
                msgs.push(serde_json::json!({ "role": m.role, "content": m.content }));
            }
            let url = if base.ends_with("/v1") {
                format!("{base}/chat/completions")
            } else {
                format!("{base}/v1/chat/completions")
            };
            let mut body = serde_json::json!({
                "model": spec.model,
                "messages": msgs,
                "stream": spec.stream,
            });
            if let Some(t) = spec.temperature {
                body["temperature"] = serde_json::json!(t);
            }
            Ok(PreparedHttpRequest {
                url,
                headers,
                body,
                is_ndjson: false,
            })
        }
    }
}

/// Parses one SSE `data:` payload line for OpenAI / Claude / Gemini formats.
pub fn parse_sse_data(provider_id: &str, data: &str) -> Option<StreamDelta> {
    let trimmed = data.trim();
    if trimmed.is_empty() {
        return None;
    }
    if trimmed == "[DONE]" {
        return Some(StreamDelta {
            text_delta: String::new(),
            reasoning_delta: String::new(),
            done: true,
        });
    }
    let val: serde_json::Value = serde_json::from_str(trimmed).ok()?;
    match provider_id {
        "claude" => {
            let kind = val.get("type").and_then(|v| v.as_str()).unwrap_or("");
            if kind == "message_stop" {
                return Some(StreamDelta {
                    text_delta: String::new(),
                    reasoning_delta: String::new(),
                    done: true,
                });
            }
            let delta = val.get("delta")?;
            let text = delta
                .get("text")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let reasoning = delta
                .get("thinking")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            if text.is_empty() && reasoning.is_empty() {
                None
            } else {
                Some(StreamDelta {
                    text_delta: text,
                    reasoning_delta: reasoning,
                    done: false,
                })
            }
        }
        "gemini" => {
            let parts = val
                .pointer("/candidates/0/content/parts")
                .and_then(|v| v.as_array())?;
            let mut text = String::new();
            for p in parts {
                if let Some(t) = p.get("text").and_then(|v| v.as_str()) {
                    text.push_str(t);
                }
            }
            if text.is_empty() {
                None
            } else {
                Some(StreamDelta {
                    text_delta: text,
                    reasoning_delta: String::new(),
                    done: false,
                })
            }
        }
        _ => {
            let delta = val.pointer("/choices/0/delta")?;
            let text = delta
                .get("content")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let reasoning = delta
                .get("reasoning_content")
                .or_else(|| delta.get("reasoning"))
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let done = val
                .pointer("/choices/0/finish_reason")
                .and_then(|v| v.as_str())
                .is_some();
            if text.is_empty() && reasoning.is_empty() && !done {
                None
            } else {
                Some(StreamDelta {
                    text_delta: text,
                    reasoning_delta: reasoning,
                    done,
                })
            }
        }
    }
}

/// Parses one Ollama NDJSON chat line.
pub fn parse_ollama_ndjson(line: &str) -> Option<StreamDelta> {
    let val: serde_json::Value = serde_json::from_str(line.trim()).ok()?;
    let text = val
        .pointer("/message/content")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    let reasoning = val
        .pointer("/message/thinking")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    let done = val.get("done").and_then(|v| v.as_bool()).unwrap_or(false);
    if text.is_empty() && reasoning.is_empty() && !done {
        None
    } else {
        Some(StreamDelta {
            text_delta: text,
            reasoning_delta: reasoning,
            done,
        })
    }
}

/// Streams a chat completion response from any of the 6 supported providers.
pub async fn stream_chat<F>(spec: &ChatRequestSpec, mut on_delta: F) -> Result<(String, String), AiError>
where
    F: FnMut(&StreamDelta),
{
    let prep = prepare_chat_request(spec)?;
    let client = reqwest::Client::new();
    let mut req = client.post(&prep.url).json(&prep.body);
    for (k, v) in &prep.headers {
        req = req.header(k.as_str(), v.as_str());
    }
    let resp = req.send().await?;
    let status = resp.status();
    if !status.is_success() {
        let body = resp.text().await.unwrap_or_default();
        return Err(AiError::HttpStatus {
            status: status.as_u16(),
            body,
        });
    }

    let mut full_text = String::new();
    let mut full_reasoning = String::new();
    let mut buf = String::new();
    let mut stream = resp.bytes_stream();

    while let Some(chunk) = stream.next().await {
        let bytes = chunk?;
        buf.push_str(&String::from_utf8_lossy(&bytes));
        while let Some(pos) = buf.find('\n') {
            let line = buf[..pos].trim_end_matches('\r').to_string();
            buf.drain(..=pos);
            let parsed = if prep.is_ndjson {
                parse_ollama_ndjson(&line)
            } else if let Some(data) = line.strip_prefix("data:") {
                parse_sse_data(&spec.provider_id, data)
            } else {
                None
            };
            if let Some(delta) = parsed {
                full_text.push_str(&delta.text_delta);
                full_reasoning.push_str(&delta.reasoning_delta);
                on_delta(&delta);
            }
        }
    }
    Ok((full_text, full_reasoning))
}

/// Fetches available model IDs via `/v1/models` (or Ollama `/api/tags`).
pub async fn fetch_models(
    provider_id: &str,
    base_url: &str,
    api_key: Option<&str>,
) -> Result<Vec<String>, AiError> {
    let base = trim_slash(base_url);
    if base.is_empty() {
        return Err(AiError::MissingBaseUrl(provider_id.into()));
    }
    let url = if provider_id == "ollama" {
        format!("{base}/api/tags")
    } else if base.ends_with("/v1") {
        format!("{base}/models")
    } else {
        format!("{base}/v1/models")
    };
    let client = reqwest::Client::new();
    let mut req = client.get(&url);
    if let Some(k) = api_key.filter(|s| !s.trim().is_empty()) {
        req = req.bearer_auth(k.trim());
    }
    let resp = req.send().await?;
    let status = resp.status();
    if !status.is_success() {
        let body = resp.text().await.unwrap_or_default();
        return Err(AiError::HttpStatus {
            status: status.as_u16(),
            body,
        });
    }
    let val: serde_json::Value = resp.json().await?;
    let mut models = Vec::new();
    if provider_id == "ollama" {
        if let Some(arr) = val.get("models").and_then(|v| v.as_array()) {
            for item in arr {
                if let Some(name) = item.get("name").and_then(|v| v.as_str()) {
                    models.push(name.to_string());
                }
            }
        }
    } else if let Some(arr) = val.get("data").and_then(|v| v.as_array()) {
        for item in arr {
            if let Some(id) = item.get("id").and_then(|v| v.as_str()) {
                models.push(id.to_string());
            }
        }
    }
    Ok(models)
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConnectivityTestResult {
    pub ok: bool,
    pub latency_ms: u64,
    pub status_code: u16,
    pub models_count: usize,
    pub message: String,
}

/// Probes an AI provider's models endpoint (`GET /v1/models`, `/api/tags`, or `/v1beta/models`)
/// and reports wall-clock latency, HTTP status, model count, or exact diagnostic error.
pub async fn test_provider_connectivity(
    provider_id: &str,
    base_url: &str,
    api_key: Option<&str>,
) -> ConnectivityTestResult {
    let base = trim_slash(base_url);
    if base.is_empty() {
        return ConnectivityTestResult {
            ok: false,
            latency_ms: 0,
            status_code: 0,
            models_count: 0,
            message: format!("未配置服务商 {provider_id} 的 Base URL"),
        };
    }
    let started = std::time::Instant::now();
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(12))
        .build()
        .unwrap_or_default();

    let (url, req) = match provider_id {
        "ollama" => {
            let u = format!("{base}/api/tags");
            (u.clone(), client.get(&u))
        }
        "claude" => {
            let u = format!("{base}/v1/models");
            let mut r = client.get(&u).header("anthropic-version", "2023-06-01");
            if let Some(k) = api_key.filter(|s| !s.trim().is_empty()) {
                r = r.header("x-api-key", k.trim());
            }
            (u, r)
        }
        "gemini" => {
            let mut u = format!("{base}/v1beta/models");
            if let Some(k) = api_key.filter(|s| !s.trim().is_empty()) {
                u.push_str(&format!("?key={}", k.trim()));
            }
            (u.clone(), client.get(&u))
        }
        _ => {
            let u = if base.ends_with("/v1") {
                format!("{base}/models")
            } else {
                format!("{base}/v1/models")
            };
            let mut r = client.get(&u);
            if let Some(k) = api_key.filter(|s| !s.trim().is_empty()) {
                r = r.bearer_auth(k.trim());
            }
            (u, r)
        }
    };

    match req.send().await {
        Ok(resp) => {
            let latency_ms = started.elapsed().as_millis() as u64;
            let status = resp.status().as_u16();
            let text = resp.text().await.unwrap_or_default();
            if (200..300).contains(&status) {
                let val: serde_json::Value = serde_json::from_str(&text).unwrap_or_default();
                let count = val
                    .get("data")
                    .or_else(|| val.get("models"))
                    .and_then(|v| v.as_array())
                    .map(|a| a.len())
                    .unwrap_or(0);
                ConnectivityTestResult {
                    ok: true,
                    latency_ms,
                    status_code: status,
                    models_count: count,
                    message: format!("连接成功 ({latency_ms} ms · 发现 {count} 个模型)"),
                }
            } else {
                let snippet: String = text.chars().take(160).collect();
                ConnectivityTestResult {
                    ok: false,
                    latency_ms,
                    status_code: status,
                    models_count: 0,
                    message: format!("HTTP {status} ({url}): {snippet}"),
                }
            }
        }
        Err(e) => ConnectivityTestResult {
            ok: false,
            latency_ms: started.elapsed().as_millis() as u64,
            status_code: 0,
            models_count: 0,
            message: format!("网络请求失败: {e}"),
        },
    }
}

/// Builds a multimodal OpenAI-compatible VLM OCR request body with base64 PNG data URL.
pub fn build_vlm_ocr_body(model: &str, png_bytes: &[u8]) -> serde_json::Value {
    let encoded = B64.encode(png_bytes);
    serde_json::json!({
        "model": model,
        "stream": false,
        "messages": [
            {
                "role": "user",
                "content": [
                    { "type": "text", "text": "请准确提取图片中的所有文字，保留原始段落与 Markdown 表格结构，不要添加多余解释。" },
                    { "type": "image_url", "image_url": { "url": format!("data:image/png;base64,{encoded}") } }
                ]
            }
        ]
    })
}

/// Builds system + user prompt for the 3-style Translation comparison pane.
pub fn build_translation_prompt(target_lang: &str, style: &str, source_text: &str) -> (String, String) {
    let style_guide = match style {
        "academic" => "使用学术论文般严谨、精准、正式的术语与句式。",
        "natural" => "使用自然流畅、符合母语者阅读习惯的地道表达。",
        _ => "采用技术文档风格：精准直白、保留代码/API/专有名词原文。",
    };
    let system = format!(
        "你是专业翻译引擎。请将用户输入翻译为「{target_lang}」。{style_guide} 仅输出译文，不要额外寒暄。"
    );
    (system, source_text.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    #[test]
    fn parses_openai_claude_gemini_sse_and_ollama_ndjson() {
        let d1 = parse_sse_data(
            "openAICompatible",
            r#"{"choices":[{"delta":{"reasoning_content":"think ","content":"Hello"}}]}"#,
        )
        .unwrap();
        assert_eq!(d1.reasoning_delta, "think ");
        assert_eq!(d1.text_delta, "Hello");

        let d2 = parse_sse_data(
            "claude",
            r#"{"type":"content_block_delta","delta":{"text":"World"}}"#,
        )
        .unwrap();
        assert_eq!(d2.text_delta, "World");

        let d3 = parse_sse_data(
            "gemini",
            r#"{"candidates":[{"content":{"parts":[{"text":"Hi"}]}}]}"#,
        )
        .unwrap();
        assert_eq!(d3.text_delta, "Hi");

        let d4 = parse_ollama_ndjson(r#"{"message":{"content":"你好"},"done":false}"#).unwrap();
        assert_eq!(d4.text_delta, "你好");
    }

    #[tokio::test]
    async fn streams_sse_from_local_mock_http_server() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move {
            let (mut sock, _) = listener.accept().await.unwrap();
            let mut buf = [0u8; 2048];
            let _ = sock.read(&mut buf).await;
            let body = concat!(
                "data: {\"choices\":[{\"delta\":{\"content\":\"Screen\"}}]}\n\n",
                "data: {\"choices\":[{\"delta\":{\"content\":\"Mind\"}}]}\n\n",
                "data: [DONE]\n\n"
            );
            let resp = format!(
                "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                body.len()
            );
            let _ = sock.write_all(resp.as_bytes()).await;
        });

        let spec = ChatRequestSpec {
            provider_id: "openAICompatible".into(),
            base_url: format!("http://{addr}/v1"),
            api_key: Some("test-key".into()),
            model: "demo-model".into(),
            messages: vec![ChatMessageInput {
                role: "user".into(),
                content: "hi".into(),
            }],
            system_prompt: None,
            stream: true,
            temperature: None,
        };
        let mut chunks = Vec::new();
        let (full, _) = stream_chat(&spec, |d| {
            if !d.text_delta.is_empty() {
                chunks.push(d.text_delta.clone());
            }
        })
        .await
        .unwrap();
        assert_eq!(full, "ScreenMind");
        assert_eq!(chunks, vec!["Screen", "Mind"]);
    }

    #[tokio::test]
    async fn connectivity_test_measures_latency_and_model_count() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move {
            let (mut sock, _) = listener.accept().await.unwrap();
            let mut buf = [0u8; 2048];
            let _ = sock.read(&mut buf).await;
            let body = r#"{"data":[{"id":"m1"},{"id":"m2"}]}"#;
            let resp = format!(
                "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                body.len()
            );
            let _ = sock.write_all(resp.as_bytes()).await;
        });
        let res = test_provider_connectivity("openAICompatible", &format!("http://{addr}/v1"), Some("k")).await;
        assert!(res.ok);
        assert_eq!(res.status_code, 200);
        assert_eq!(res.models_count, 2);
    }
}
