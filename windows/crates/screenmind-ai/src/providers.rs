//! Multi-provider streaming AI client (OpenAI-compatible / OpenAI / Claude / Gemini / Ollama / LM Studio),
//! `/v1/models` discovery, VLM OCR payload builder, and 3-style translation prompt helper.

use base64::engine::general_purpose::STANDARD as B64;
use base64::Engine;
use futures_util::StreamExt;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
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
    #[error("cancelled by user")]
    Cancelled,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ImageAttachment {
    pub mime_type: String,
    pub base64: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ChatMessageInput {
    pub role: String,
    pub content: String,
    #[serde(default)]
    pub images: Vec<ImageAttachment>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StreamUsage {
    pub prompt_tokens: u64,
    pub completion_tokens: u64,
    pub cached_tokens: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StreamDelta {
    pub text_delta: String,
    pub reasoning_delta: String,
    pub done: bool,
    #[serde(default)]
    pub usage: Option<StreamUsage>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StreamCompletionResult {
    pub text: String,
    pub reasoning: String,
    pub reasoning_secs: f64,
    pub usage: StreamUsage,
    pub cancelled: bool,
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
                    if m.images.is_empty() {
                        serde_json::json!({ "role": m.role, "content": m.content })
                    } else {
                        let mut blocks: Vec<serde_json::Value> = m.images.iter().map(|img| {
                            serde_json::json!({
                                "type": "image",
                                "source": {
                                    "type": "base64",
                                    "media_type": img.mime_type,
                                    "data": img.base64
                                }
                            })
                        }).collect();
                        blocks.push(serde_json::json!({ "type": "text", "text": m.content }));
                        serde_json::json!({ "role": m.role, "content": blocks })
                    }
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
                    let mut parts: Vec<serde_json::Value> = m
                        .images
                        .iter()
                        .map(|img| {
                            serde_json::json!({
                                "inlineData": {
                                    "mimeType": img.mime_type,
                                    "data": img.base64
                                }
                            })
                        })
                        .collect();
                    parts.push(serde_json::json!({ "text": m.content }));
                    serde_json::json!({ "role": role, "parts": parts })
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
                if m.images.is_empty() {
                    msgs.push(serde_json::json!({ "role": m.role, "content": m.content }));
                } else {
                    let imgs: Vec<&str> = m.images.iter().map(|i| i.base64.as_str()).collect();
                    msgs.push(serde_json::json!({
                        "role": m.role,
                        "content": m.content,
                        "images": imgs
                    }));
                }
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
                if m.images.is_empty() {
                    msgs.push(serde_json::json!({ "role": m.role, "content": m.content }));
                } else {
                    let mut parts = vec![serde_json::json!({ "type": "text", "text": m.content })];
                    for img in &m.images {
                        parts.push(serde_json::json!({
                            "type": "image_url",
                            "image_url": {
                                "url": format!("data:{};base64,{}", img.mime_type, img.base64)
                            }
                        }));
                    }
                    msgs.push(serde_json::json!({ "role": m.role, "content": parts }));
                }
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
            if spec.stream {
                body["stream_options"] = serde_json::json!({ "include_usage": true });
            }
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
            usage: None,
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
                    usage: None,
                });
            }
            if kind == "message_start" || kind == "message_delta" {
                let u = val.pointer("/message/usage").or_else(|| val.get("usage"));
                if let Some(u) = u {
                    return Some(StreamDelta {
                        text_delta: String::new(),
                        reasoning_delta: String::new(),
                        done: false,
                        usage: Some(StreamUsage {
                            prompt_tokens: u.get("input_tokens").and_then(|v| v.as_u64()).unwrap_or(0),
                            completion_tokens: u.get("output_tokens").and_then(|v| v.as_u64()).unwrap_or(0),
                            cached_tokens: u.get("cache_read_input_tokens").and_then(|v| v.as_u64()).unwrap_or(0),
                        }),
                    });
                }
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
                    usage: None,
                })
            }
        }
        "gemini" => {
            let usage = val.get("usageMetadata").map(|u| StreamUsage {
                prompt_tokens: u.get("promptTokenCount").and_then(|v| v.as_u64()).unwrap_or(0),
                completion_tokens: u.get("candidatesTokenCount").and_then(|v| v.as_u64()).unwrap_or(0),
                cached_tokens: u.get("cachedContentTokenCount").and_then(|v| v.as_u64()).unwrap_or(0),
            });
            let mut text = String::new();
            if let Some(parts) = val
                .pointer("/candidates/0/content/parts")
                .and_then(|v| v.as_array())
            {
                for p in parts {
                    if let Some(t) = p.get("text").and_then(|v| v.as_str()) {
                        text.push_str(t);
                    }
                }
            }
            if text.is_empty() && usage.is_none() {
                None
            } else {
                Some(StreamDelta {
                    text_delta: text,
                    reasoning_delta: String::new(),
                    done: false,
                    usage,
                })
            }
        }
        _ => {
            let usage = val.get("usage").map(|u| StreamUsage {
                prompt_tokens: u.get("prompt_tokens").and_then(|v| v.as_u64()).unwrap_or(0),
                completion_tokens: u.get("completion_tokens").and_then(|v| v.as_u64()).unwrap_or(0),
                cached_tokens: u
                    .pointer("/prompt_tokens_details/cached_tokens")
                    .and_then(|v| v.as_u64())
                    .unwrap_or(0),
            });
            let delta = val.pointer("/choices/0/delta");
            let text = delta
                .and_then(|d| d.get("content"))
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let reasoning = delta
                .and_then(|d| d.get("reasoning_content").or_else(|| d.get("reasoning")))
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let done = val
                .pointer("/choices/0/finish_reason")
                .and_then(|v| v.as_str())
                .is_some();
            if text.is_empty() && reasoning.is_empty() && !done && usage.is_none() {
                None
            } else {
                Some(StreamDelta {
                    text_delta: text,
                    reasoning_delta: reasoning,
                    done,
                    usage,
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
    let usage = if done {
        Some(StreamUsage {
            prompt_tokens: val.get("prompt_eval_count").and_then(|v| v.as_u64()).unwrap_or(0),
            completion_tokens: val.get("eval_count").and_then(|v| v.as_u64()).unwrap_or(0),
            cached_tokens: 0,
        })
    } else {
        None
    };
    if text.is_empty() && reasoning.is_empty() && !done {
        None
    } else {
        Some(StreamDelta {
            text_delta: text,
            reasoning_delta: reasoning,
            done,
            usage,
        })
    }
}

/// Streams a chat completion response from any of the 6 supported providers.
pub async fn stream_chat<F>(spec: &ChatRequestSpec, on_delta: F) -> Result<(String, String), AiError>
where
    F: FnMut(&StreamDelta),
{
    let cancel = Arc::new(AtomicBool::new(false));
    let res = stream_chat_cancellable(spec, cancel, on_delta).await?;
    Ok((res.text, res.reasoning))
}

/// Cancellable streaming (or non-streaming when `spec.stream == false`) chat completion
/// returning text, reasoning, real reasoning duration, and token usage.
pub async fn stream_chat_cancellable<F>(
    spec: &ChatRequestSpec,
    cancel: Arc<AtomicBool>,
    on_delta: F,
) -> Result<StreamCompletionResult, AiError>
where
    F: FnMut(&StreamDelta),
{
    stream_chat_with_notify(spec, cancel, None, on_delta).await
}

/// Immediate-abort streaming chat completion supporting `tokio::sync::Notify` wakeup.
pub async fn stream_chat_with_notify<F>(
    spec: &ChatRequestSpec,
    cancel: Arc<AtomicBool>,
    cancel_notify: Option<Arc<tokio::sync::Notify>>,
    mut on_delta: F,
) -> Result<StreamCompletionResult, AiError>
where
    F: FnMut(&StreamDelta),
{
    let prep = prepare_chat_request(spec)?;
    let client = reqwest::Client::new();
    let mut req = client.post(&prep.url).json(&prep.body);
    for (k, v) in &prep.headers {
        req = req.header(k.as_str(), v.as_str());
    }

    let send_fut = req.send();
    let resp = if let Some(ref notify) = cancel_notify {
        tokio::select! {
            r = send_fut => r?,
            _ = notify.notified() => {
                return Ok(StreamCompletionResult { cancelled: true, ..Default::default() });
            }
        }
    } else {
        send_fut.await?
    };

    let status = resp.status();
    if !status.is_success() {
        let body = resp.text().await.unwrap_or_default();
        return Err(AiError::HttpStatus {
            status: status.as_u16(),
            body,
        });
    }

    // Handle non-streaming response cleanly when user disables SSE streaming in Settings
    if !spec.stream {
        let txt = resp.text().await?;
        let val: serde_json::Value = serde_json::from_str(&txt).unwrap_or_default();
        let (text, reasoning, usage) = match spec.provider_id.as_str() {
            "claude" => {
                let mut t = String::new();
                let mut r = String::new();
                if let Some(arr) = val.get("content").and_then(|v| v.as_array()) {
                    for b in arr {
                        if let Some(s) = b.get("text").and_then(|v| v.as_str()) { t.push_str(s); }
                        if let Some(s) = b.get("thinking").and_then(|v| v.as_str()) { r.push_str(s); }
                    }
                }
                let u = val.get("usage").map(|u| StreamUsage {
                    prompt_tokens: u.get("input_tokens").and_then(|v| v.as_u64()).unwrap_or(0),
                    completion_tokens: u.get("output_tokens").and_then(|v| v.as_u64()).unwrap_or(0),
                    cached_tokens: u.get("cache_read_input_tokens").and_then(|v| v.as_u64()).unwrap_or(0),
                }).unwrap_or_default();
                (t, r, u)
            }
            "gemini" => {
                let mut t = String::new();
                if let Some(parts) = val.pointer("/candidates/0/content/parts").and_then(|v| v.as_array()) {
                    for p in parts {
                        if let Some(s) = p.get("text").and_then(|v| v.as_str()) { t.push_str(s); }
                    }
                }
                let u = val.get("usageMetadata").map(|u| StreamUsage {
                    prompt_tokens: u.get("promptTokenCount").and_then(|v| v.as_u64()).unwrap_or(0),
                    completion_tokens: u.get("candidatesTokenCount").and_then(|v| v.as_u64()).unwrap_or(0),
                    cached_tokens: u.get("cachedContentTokenCount").and_then(|v| v.as_u64()).unwrap_or(0),
                }).unwrap_or_default();
                (t, String::new(), u)
            }
            "ollama" => {
                let t = val.pointer("/message/content").and_then(|v| v.as_str()).unwrap_or("").to_string();
                let r = val.pointer("/message/thinking").and_then(|v| v.as_str()).unwrap_or("").to_string();
                let u = StreamUsage {
                    prompt_tokens: val.get("prompt_eval_count").and_then(|v| v.as_u64()).unwrap_or(0),
                    completion_tokens: val.get("eval_count").and_then(|v| v.as_u64()).unwrap_or(0),
                    cached_tokens: 0,
                };
                (t, r, u)
            }
            _ => {
                let msg = val.pointer("/choices/0/message");
                let t = msg.and_then(|m| m.get("content")).and_then(|v| v.as_str()).unwrap_or("").to_string();
                let r = msg.and_then(|m| m.get("reasoning_content").or_else(|| m.get("reasoning"))).and_then(|v| v.as_str()).unwrap_or("").to_string();
                let u = val.get("usage").map(|u| StreamUsage {
                    prompt_tokens: u.get("prompt_tokens").and_then(|v| v.as_u64()).unwrap_or(0),
                    completion_tokens: u.get("completion_tokens").and_then(|v| v.as_u64()).unwrap_or(0),
                    cached_tokens: u.pointer("/prompt_tokens_details/cached_tokens").and_then(|v| v.as_u64()).unwrap_or(0),
                }).unwrap_or_default();
                (t, r, u)
            }
        };
        if !text.is_empty() || !reasoning.is_empty() {
            on_delta(&StreamDelta {
                text_delta: text.clone(),
                reasoning_delta: reasoning.clone(),
                done: true,
                usage: Some(usage.clone()),
            });
        }
        return Ok(StreamCompletionResult {
            text,
            reasoning,
            reasoning_secs: 0.0,
            usage,
            cancelled: false,
        });
    }

    let mut full_text = String::new();
    let mut full_reasoning = String::new();
    let mut reasoning_start: Option<std::time::Instant> = None;
    let mut reasoning_end: Option<std::time::Instant> = None;
    let mut total_usage = StreamUsage::default();
    let mut buf = String::new();
    let mut stream = resp.bytes_stream();

    loop {
        if cancel.load(Ordering::Relaxed) {
            let r_secs = match (reasoning_start, reasoning_end) {
                (Some(s), Some(e)) => e.saturating_duration_since(s).as_secs_f64(),
                (Some(s), None) => s.elapsed().as_secs_f64(),
                _ => 0.0,
            };
            return Ok(StreamCompletionResult {
                text: full_text,
                reasoning: full_reasoning,
                reasoning_secs: r_secs,
                usage: total_usage,
                cancelled: true,
            });
        }
        let next_chunk = if let Some(ref notify) = cancel_notify {
            tokio::select! {
                c = stream.next() => c,
                _ = notify.notified() => {
                    let r_secs = match (reasoning_start, reasoning_end) {
                        (Some(s), Some(e)) => e.saturating_duration_since(s).as_secs_f64(),
                        (Some(s), None) => s.elapsed().as_secs_f64(),
                        _ => 0.0,
                    };
                    return Ok(StreamCompletionResult {
                        text: full_text,
                        reasoning: full_reasoning,
                        reasoning_secs: r_secs,
                        usage: total_usage,
                        cancelled: true,
                    });
                }
            }
        } else {
            stream.next().await
        };
        let Some(chunk) = next_chunk else {
            break;
        };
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
                if !delta.reasoning_delta.is_empty() {
                    if reasoning_start.is_none() {
                        reasoning_start = Some(std::time::Instant::now());
                    }
                    reasoning_end = Some(std::time::Instant::now());
                } else if !delta.text_delta.is_empty() && reasoning_start.is_some() && reasoning_end.is_none() {
                    reasoning_end = Some(std::time::Instant::now());
                }
                full_text.push_str(&delta.text_delta);
                full_reasoning.push_str(&delta.reasoning_delta);
                if let Some(ref u) = delta.usage {
                    if u.prompt_tokens > 0 {
                        total_usage.prompt_tokens = u.prompt_tokens;
                    }
                    if u.completion_tokens > 0 {
                        total_usage.completion_tokens = u.completion_tokens;
                    }
                    if u.cached_tokens > 0 {
                        total_usage.cached_tokens = u.cached_tokens;
                    }
                }
                on_delta(&delta);
            }
        }
    }
    let reasoning_secs = match (reasoning_start, reasoning_end) {
        (Some(s), Some(e)) => e.saturating_duration_since(s).as_secs_f64().max(0.1),
        (Some(s), None) => s.elapsed().as_secs_f64().max(0.1),
        _ => 0.0,
    };
    Ok(StreamCompletionResult {
        text: full_text,
        reasoning: full_reasoning,
        reasoning_secs,
        usage: total_usage,
        cancelled: false,
    })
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
    build_translation_prompt_with_source(None, target_lang, style, source_text)
}

pub fn build_translation_prompt_with_source(
    source_lang: Option<&str>,
    target_lang: &str,
    style: &str,
    source_text: &str,
) -> (String, String) {
    let style_guide = match style {
        "academic" => "使用学术论文般严谨、精准、正式的术语与句式。",
        "natural" => "使用自然流畅、符合母语者阅读习惯的地道表达。",
        _ => "采用技术文档风格：精准直白、保留代码/API/专有名词原文。",
    };
    let src_clause = match source_lang.map(str::trim).filter(|s| !s.is_empty() && *s != "自动检测" && !s.eq_ignore_ascii_case("auto")) {
        Some(src) => format!("将「{src}」原文"),
        None => "将用户输入".to_string(),
    };
    let system = format!(
        "你是专业翻译引擎。请{src_clause}翻译为「{target_lang}」。{style_guide} 仅输出译文，不要额外寒暄。"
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
                images: Vec::new(),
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

    #[test]
    fn prepares_multimodal_image_payloads_for_all_four_protocols() {
        let msg = ChatMessageInput {
            role: "user".into(),
            content: "describe this".into(),
            images: vec![ImageAttachment {
                mime_type: "image/png".into(),
                base64: "iVBORw0KGgo=".into(),
            }],
        };
        for (pid, expected_key) in [
            ("openAI", "image_url"),
            ("claude", "base64"),
            ("gemini", "inlineData"),
            ("ollama", "images"),
        ] {
            let req = prepare_chat_request(&ChatRequestSpec {
                provider_id: pid.into(),
                base_url: "https://example.com".into(),
                api_key: Some("k".into()),
                model: "m".into(),
                messages: vec![msg.clone()],
                system_prompt: None,
                stream: true,
                temperature: None,
            })
            .unwrap();
            let s = req.body.to_string();
            assert!(s.contains(expected_key), "provider {pid} missing {expected_key} in {s}");
            assert!(s.contains("iVBORw0KGgo="), "provider {pid} missing image base64");
        }
    }
}
