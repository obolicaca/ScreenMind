//! Native MCP client primitives: 2-step `mcp.json` safe import, OAuth 2.1 PKCE generator,
//! Streamable HTTP JSON-RPC helper, and write-confirmation gate enforcement.

use crate::{is_mutating_mcp_tool, partition_mcp_secrets};
use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use base64::Engine;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use uuid::Uuid;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum McpTransportKind {
    Stdio,
    StreamableHttp,
    Sse,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct McpToolInfo {
    pub name: String,
    #[serde(default)]
    pub description: String,
    #[serde(default)]
    pub read_only_hint: Option<bool>,
    #[serde(default)]
    pub destructive_hint: Option<bool>,
    #[serde(default)]
    pub is_mutating: bool,
}

/// Non-secret MCP server record persisted to `mcp_servers.json`.
/// All Bearer tokens, OAuth bundles, and secret Env/Header values MUST live exclusively
/// in Windows Credential Manager / DPAPI (referenced by server name + key name).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct McpServerRecord {
    pub id: String,
    pub name: String,
    pub transport: McpTransportKind,
    #[serde(default)]
    pub endpoint_or_command: String,
    #[serde(default)]
    pub args: Vec<String>,
    #[serde(default)]
    pub public_env: HashMap<String, String>,
    #[serde(default)]
    pub secret_env_keys: Vec<String>,
    #[serde(default)]
    pub public_headers: HashMap<String, String>,
    #[serde(default)]
    pub secret_header_keys: Vec<String>,
    /// `"none"` | `"bearer"` | `"oauth"`
    #[serde(default = "default_auth_none")]
    pub auth_mode: String,
    #[serde(default = "default_mcp_true")]
    pub enabled: bool,
    #[serde(default)]
    pub disabled_tools: Vec<String>,
    /// `"connected"` | `"needs_auth"` | `"disconnected"` | `"error"`
    #[serde(default = "default_disconnected")]
    pub status: String,
    #[serde(default)]
    pub last_error: Option<String>,
    #[serde(default)]
    pub latency_ms: Option<u64>,
    #[serde(default)]
    pub last_verified_at: Option<String>,
    #[serde(default)]
    pub tools: Vec<McpToolInfo>,
}

fn default_mcp_true() -> bool {
    true
}
fn default_disconnected() -> String {
    "disconnected".into()
}
fn default_auth_none() -> String {
    "none".into()
}

pub fn load_mcp_servers(path: &std::path::Path) -> Vec<McpServerRecord> {
    match std::fs::read_to_string(path) {
        Ok(raw) => serde_json::from_str(raw.trim_start_matches('\u{feff}')).unwrap_or_default(),
        Err(_) => Vec::new(),
    }
}

pub fn save_mcp_servers(path: &std::path::Path, servers: &[McpServerRecord]) -> Result<(), String> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let tmp = path.with_extension(format!("json.{}.tmp", Uuid::new_v4().simple()));
    let data = serde_json::to_vec_pretty(servers).map_err(|e| e.to_string())?;
    if let Err(e) = std::fs::write(&tmp, data) {
        let _ = std::fs::remove_file(&tmp);
        return Err(e.to_string());
    }
    if let Err(e) = std::fs::rename(&tmp, path) {
        let _ = std::fs::remove_file(&tmp);
        return Err(e.to_string());
    }
    Ok(())
}

fn parse_tools_array(val: &serde_json::Value) -> Vec<McpToolInfo> {
    val.get("tools")
        .and_then(|v| v.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|item| {
                    let name = item.get("name")?.as_str()?.to_string();
                    let description = item
                        .get("description")
                        .and_then(|v| v.as_str())
                        .unwrap_or("")
                        .to_string();
                    let ann = item.get("annotations");
                    let ro = ann.and_then(|a| a.get("readOnlyHint")).and_then(|v| v.as_bool());
                    let dest = ann.and_then(|a| a.get("destructiveHint")).and_then(|v| v.as_bool());
                    let is_mut = is_mutating_mcp_tool(&name, ro, dest);
                    Some(McpToolInfo {
                        name,
                        description,
                        read_only_hint: ro,
                        destructive_hint: dest,
                        is_mutating: is_mut,
                    })
                })
                .collect()
        })
        .unwrap_or_default()
}

fn parse_sse_or_json_rpc_body(body: &str) -> serde_json::Value {
    let trimmed = body.trim();
    if trimmed.starts_with('{') || trimmed.starts_with('[') {
        if let Ok(v) = serde_json::from_str::<serde_json::Value>(trimmed) {
            return v;
        }
    }
    // Streamable HTTP servers may return `text/event-stream` (`data: {...}\n\n`).
    let mut last_val = serde_json::Value::Null;
    for line in trimmed.lines() {
        let l = line.trim();
        if let Some(rest) = l.strip_prefix("data:") {
            let data = rest.trim();
            if data.is_empty() || data == "[DONE]" {
                continue;
            }
            if let Ok(v) = serde_json::from_str::<serde_json::Value>(data) {
                last_val = v;
            }
        }
    }
    last_val
}

fn resolve_sse_endpoint(base_sse_url: &str, raw_endpoint: &str) -> Result<String, String> {
    let ep = raw_endpoint.trim();
    if ep.starts_with("http://") || ep.starts_with("https://") {
        return Ok(ep.to_string());
    }
    let base = reqwest::Url::parse(base_sse_url).map_err(|e| format!("invalid SSE url: {e}"))?;
    base.join(ep)
        .map(|u| u.to_string())
        .map_err(|e| format!("failed to resolve SSE endpoint {ep}: {e}"))
}

/// Executes a real MCP JSON-RPC sequence (`initialize` -> `notifications/initialized` -> `method`)
/// over Legacy SSE (`GET` event stream + `event: endpoint` POST URL).
async fn run_legacy_sse_rpc(
    sse_url: &str,
    method: &str,
    params: serde_json::Value,
    bearer_token: Option<&str>,
    public_headers: &HashMap<String, String>,
    secret_headers: &HashMap<String, String>,
    timeout_secs: u64,
) -> Result<(u16, serde_json::Value), String> {
    use futures_util::StreamExt;
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(timeout_secs))
        .build()
        .unwrap_or_default();

    let apply_headers = |mut req: reqwest::RequestBuilder| {
        for (k, v) in public_headers {
            req = req.header(k.as_str(), v.as_str());
        }
        for (k, v) in secret_headers {
            req = req.header(k.as_str(), v.as_str());
        }
        if let Some(tok) = bearer_token.filter(|s| !s.trim().is_empty()) {
            req = req.bearer_auth(tok.trim());
        }
        req
    };

    let resp = apply_headers(client.get(sse_url).header("Accept", "text/event-stream"))
        .send()
        .await
        .map_err(|e| format!("MCP SSE 连接失败: {e}"))?;
    let status = resp.status().as_u16();
    if status == 401 || status == 403 {
        return Ok((status, serde_json::Value::Null));
    }
    if !(200..300).contains(&status) {
        let body = resp.text().await.unwrap_or_default();
        return Err(format!("MCP SSE HTTP {status}: {}", body.chars().take(160).collect::<String>()));
    }

    let mut stream = resp.bytes_stream();
    let mut byte_buf: Vec<u8> = Vec::new();
    let mut cur_event = String::new();
    let mut post_url: Option<String> = None;
    let init_id = format!("init-{}", Uuid::new_v4().simple());
    let call_id = format!("call-{}", Uuid::new_v4().simple());
    let mut init_sent = false;
    let mut call_sent = false;

    let deadline = tokio::time::Instant::now() + std::time::Duration::from_secs(timeout_secs);
    loop {
        let now = tokio::time::Instant::now();
        if now >= deadline {
            return Err("MCP SSE 响应超时".into());
        }
        let next = tokio::time::timeout(deadline - now, stream.next())
            .await
            .map_err(|_| "MCP SSE 响应超时".to_string())?;
        let Some(chunk_res) = next else {
            return Err("MCP SSE 流提前关闭".into());
        };
        let bytes = chunk_res.map_err(|e| format!("读取 SSE 流失败: {e}"))?;
        byte_buf.extend_from_slice(&bytes);

        while let Some(nl) = byte_buf.iter().position(|&b| b == b'\n') {
            let mut raw_line = byte_buf[..nl].to_vec();
            byte_buf.drain(..=nl);
            if raw_line.last() == Some(&b'\r') {
                raw_line.pop();
            }
            let line = String::from_utf8_lossy(&raw_line).into_owned();
            if line.is_empty() {
                cur_event.clear();
                continue;
            }
            if let Some(ev) = line.strip_prefix("event:") {
                cur_event = ev.trim().to_string();
                continue;
            }
            if let Some(data_raw) = line.strip_prefix("data:") {
                let data = data_raw.trim();
                if cur_event == "endpoint" || (!init_sent && (data.starts_with('/') || data.starts_with("http"))) {
                    let resolved = resolve_sse_endpoint(sse_url, data)?;
                    post_url = Some(resolved.clone());
                    init_sent = true;
                    let init_payload = serde_json::json!({
                        "jsonrpc": "2.0",
                        "id": init_id,
                        "method": "initialize",
                        "params": {
                            "protocolVersion": "2024-11-05",
                            "capabilities": {},
                            "clientInfo": { "name": "ScreenMind", "version": "0.1.0" }
                        }
                    });
                    let post_resp = apply_headers(client.post(&resolved).json(&init_payload))
                        .send()
                        .await
                        .map_err(|e| format!("MCP SSE initialize POST 失败: {e}"))?;
                    let ps = post_resp.status().as_u16();
                    if ps == 401 || ps == 403 {
                        return Ok((ps, serde_json::Value::Null));
                    }
                    if ps >= 400 {
                        let body = post_resp.text().await.unwrap_or_default();
                        return Err(format!("MCP SSE initialize HTTP {ps}: {}", body.chars().take(160).collect::<String>()));
                    }
                    continue;
                }
                if let Ok(val) = serde_json::from_str::<serde_json::Value>(data) {
                    let resp_id = val.get("id").and_then(|v| v.as_str()).unwrap_or("");
                    if resp_id == init_id && !call_sent {
                        if let Some(ref ep) = post_url {
                            call_sent = true;
                            let _ = apply_headers(client.post(ep).json(&serde_json::json!({
                                "jsonrpc": "2.0",
                                "method": "notifications/initialized"
                            })))
                            .send()
                            .await;
                            let call_payload = serde_json::json!({
                                "jsonrpc": "2.0",
                                "id": call_id,
                                "method": method,
                                "params": params,
                            });
                            let call_resp = apply_headers(client.post(ep).json(&call_payload))
                                .send()
                                .await
                                .map_err(|e| format!("MCP SSE RPC POST 失败: {e}"))?;
                            let cs = call_resp.status().as_u16();
                            if cs == 401 || cs == 403 {
                                return Ok((cs, serde_json::Value::Null));
                            }
                            if cs >= 400 {
                                let body = call_resp.text().await.unwrap_or_default();
                                return Err(format!("MCP SSE RPC HTTP {cs}: {}", body.chars().take(160).collect::<String>()));
                            }
                        }
                    } else if resp_id == call_id || (call_sent && val.get("result").is_some()) {
                        if let Some(err) = val.get("error") {
                            return Err(err.to_string());
                        }
                        return Ok((200, val.get("result").cloned().unwrap_or(val)));
                    }
                }
            }
        }
    }
}

/// Executes a full Streamable HTTP MCP handshake (`initialize` -> `notifications/initialized` -> `method`)
/// with `Mcp-Session-Id` propagation and dual `application/json` / `text/event-stream` response parsing.
async fn run_streamable_http_rpc(
    url: &str,
    method: &str,
    params: serde_json::Value,
    bearer_token: Option<&str>,
    public_headers: &HashMap<String, String>,
    secret_headers: &HashMap<String, String>,
    timeout_secs: u64,
) -> Result<(u16, serde_json::Value), String> {
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(timeout_secs))
        .build()
        .unwrap_or_default();

    let build_req = |session_id: Option<&str>, payload: &serde_json::Value| {
        let mut req = client
            .post(url)
            .header("Accept", "application/json, text/event-stream")
            .json(payload);
        for (k, v) in public_headers {
            req = req.header(k.as_str(), v.as_str());
        }
        for (k, v) in secret_headers {
            req = req.header(k.as_str(), v.as_str());
        }
        if let Some(tok) = bearer_token.filter(|s| !s.trim().is_empty()) {
            req = req.bearer_auth(tok.trim());
        }
        if let Some(sid) = session_id {
            req = req.header("Mcp-Session-Id", sid);
        }
        req
    };

    // Step 1: initialize handshake to obtain optional Mcp-Session-Id
    let init_payload = serde_json::json!({
        "jsonrpc": "2.0",
        "id": Uuid::new_v4().to_string(),
        "method": "initialize",
        "params": {
            "protocolVersion": "2024-11-05",
            "capabilities": {},
            "clientInfo": { "name": "ScreenMind", "version": "0.1.0" }
        }
    });
    let mut session_id: Option<String> = None;
    if let Ok(init_resp) = build_req(None, &init_payload).send().await {
        let st = init_resp.status().as_u16();
        if st == 401 || st == 403 {
            return Ok((st, serde_json::Value::Null));
        }
        session_id = init_resp
            .headers()
            .get("mcp-session-id")
            .and_then(|v| v.to_str().ok())
            .map(str::to_string);
        if (200..300).contains(&st) {
            let notif = serde_json::json!({
                "jsonrpc": "2.0",
                "method": "notifications/initialized"
            });
            let _ = build_req(session_id.as_deref(), &notif).send().await;
        }
    }

    // Step 2: target JSON-RPC method
    let payload = serde_json::json!({
        "jsonrpc": "2.0",
        "id": Uuid::new_v4().to_string(),
        "method": method,
        "params": params,
    });
    let resp = build_req(session_id.as_deref(), &payload)
        .send()
        .await
        .map_err(|e| format!("MCP HTTP 请求失败: {e}"))?;
    let status = resp.status().as_u16();
    if status == 401 || status == 403 {
        return Ok((status, serde_json::Value::Null));
    }
    let body = resp.text().await.unwrap_or_default();
    if !(200..300).contains(&status) {
        return Err(format!("HTTP {status}: {}", body.chars().take(160).collect::<String>()));
    }
    let val = parse_sse_or_json_rpc_body(&body);
    if let Some(err) = val.get("error") {
        return Err(err.to_string());
    }
    Ok((status, val.get("result").cloned().unwrap_or(val)))
}

/// Probes an MCP server (HTTP / SSE / STDIO), detects 401 OAuth requirements,
/// and discovers its real `tools/list` catalog with safety classification.
pub async fn probe_mcp_server(
    server: &McpServerRecord,
    bearer_token: Option<&str>,
    secret_env: &HashMap<String, String>,
    secret_headers: &HashMap<String, String>,
) -> McpServerRecord {
    probe_mcp_server_with_job(server, bearer_token, secret_env, secret_headers, None).await
}

/// Probes an MCP server and invokes `on_stdio_handle` on spawned STDIO children so Windows
/// Job Objects guarantee zero orphaned child processes.
pub async fn probe_mcp_server_with_job(
    server: &McpServerRecord,
    bearer_token: Option<&str>,
    secret_env: &HashMap<String, String>,
    secret_headers: &HashMap<String, String>,
    on_stdio_handle: Option<&(dyn Fn(isize) + Send + Sync)>,
) -> McpServerRecord {
    let mut updated = server.clone();
    let started = std::time::Instant::now();
    match server.transport {
        McpTransportKind::Stdio => {
            if server.endpoint_or_command.trim().is_empty() {
                updated.status = "error".into();
                updated.last_error = Some("缺少 STDIO 启动命令".into());
                return updated;
            }
            let mut env = server.public_env.clone();
            env.extend(secret_env.clone());
            let fut = async {
                let mut client = StdioMcpClient::spawn(&server.endpoint_or_command, &server.args, &env)?;
                if let (Some(cb), Some(h)) = (on_stdio_handle, client.child_raw_handle()) {
                    cb(h);
                }
                let _ = client.initialize().await?;
                let res = client.list_tools().await?;
                Ok::<Vec<McpToolInfo>, String>(parse_tools_array(&res))
            };
            match tokio::time::timeout(std::time::Duration::from_secs(10), fut).await {
                Ok(Ok(tools)) => {
                    updated.status = "connected".into();
                    updated.last_error = None;
                    updated.latency_ms = Some(started.elapsed().as_millis() as u64);
                    updated.tools = tools;
                }
                Ok(Err(e)) => {
                    updated.status = "error".into();
                    updated.last_error = Some(e);
                    updated.latency_ms = Some(started.elapsed().as_millis() as u64);
                }
                Err(_) => {
                    updated.status = "error".into();
                    updated.last_error = Some("STDIO MCP 握手超时 (10s)".into());
                }
            }
        }
        McpTransportKind::StreamableHttp | McpTransportKind::Sse => {
            let url = server.endpoint_or_command.trim();
            if url.is_empty() {
                updated.status = "error".into();
                updated.last_error = Some("缺少 MCP 服务 URL".into());
                return updated;
            }
            let rpc_res = if server.transport == McpTransportKind::Sse {
                run_legacy_sse_rpc(
                    url,
                    "tools/list",
                    serde_json::json!({}),
                    bearer_token,
                    &server.public_headers,
                    secret_headers,
                    12,
                )
                .await
            } else {
                run_streamable_http_rpc(
                    url,
                    "tools/list",
                    serde_json::json!({}),
                    bearer_token,
                    &server.public_headers,
                    secret_headers,
                    12,
                )
                .await
            };
            updated.latency_ms = Some(started.elapsed().as_millis() as u64);
            match rpc_res {
                Ok((status, _)) if status == 401 || status == 403 => {
                    updated.status = "needs_auth".into();
                    updated.last_error = Some(format!("HTTP {status} · 需要 OAuth 2.1 授权或有效 Token"));
                }
                Ok((_, result)) => {
                    updated.tools = parse_tools_array(&result);
                    updated.status = "connected".into();
                    updated.last_error = None;
                }
                Err(e) => {
                    updated.status = "error".into();
                    updated.last_error = Some(e);
                }
            }
        }
    }
    updated
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DiscoveredOAuthMetadata {
    pub authorization_endpoint: String,
    pub token_endpoint: String,
    pub client_id: String,
}

/// Performs RFC 9728 / RFC 8414 OAuth 2.1 metadata discovery against an MCP server origin,
/// falling back cleanly to `{origin}/authorize` and `{origin}/token`.
pub async fn discover_oauth_metadata(server_url: &str, redirect_uri: &str) -> DiscoveredOAuthMetadata {
    let parsed = reqwest::Url::parse(server_url.trim()).ok();
    let origin = parsed
        .as_ref()
        .map(|u| {
            let mut s = format!("{}://{}", u.scheme(), u.host_str().unwrap_or("localhost"));
            if let Some(p) = u.port() {
                s.push_str(&format!(":{p}"));
            }
            s
        })
        .unwrap_or_else(|| server_url.trim().trim_end_matches('/').to_string());

    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(6))
        .build()
        .unwrap_or_default();

    let mut auth_server_origin = origin.clone();
    // 1. RFC 9728 Protected Resource Metadata
    if let Ok(resp) = client
        .get(format!("{origin}/.well-known/oauth-protected-resource"))
        .send()
        .await
    {
        if resp.status().is_success() {
            if let Ok(v) = resp.json::<serde_json::Value>().await {
                if let Some(first_as) = v
                    .get("authorization_servers")
                    .and_then(|a| a.as_array())
                    .and_then(|a| a.first())
                    .and_then(|s| s.as_str())
                {
                    auth_server_origin = first_as.trim_end_matches('/').to_string();
                }
            }
        }
    }

    // 2. RFC 8414 Authorization Server Metadata
    let mut authorization_endpoint = format!("{auth_server_origin}/authorize");
    let mut token_endpoint = format!("{auth_server_origin}/token");
    let mut client_id = "screenmind".to_string();

    if let Ok(resp) = client
        .get(format!("{auth_server_origin}/.well-known/oauth-authorization-server"))
        .send()
        .await
    {
        if resp.status().is_success() {
            if let Ok(v) = resp.json::<serde_json::Value>().await {
                if let Some(ae) = v.get("authorization_endpoint").and_then(|s| s.as_str()) {
                    authorization_endpoint = ae.to_string();
                }
                if let Some(te) = v.get("token_endpoint").and_then(|s| s.as_str()) {
                    token_endpoint = te.to_string();
                }
                // 3. Optional RFC 7591 Dynamic Client Registration
                if let Some(reg_ep) = v.get("registration_endpoint").and_then(|s| s.as_str()) {
                    if let Ok(reg_resp) = client
                        .post(reg_ep)
                        .json(&serde_json::json!({
                            "client_name": "ScreenMind",
                            "redirect_uris": [redirect_uri],
                            "grant_types": ["authorization_code", "refresh_token"],
                            "response_types": ["code"],
                            "token_endpoint_auth_method": "none"
                        }))
                        .send()
                        .await
                    {
                        if reg_resp.status().is_success() {
                            if let Ok(rv) = reg_resp.json::<serde_json::Value>().await {
                                if let Some(cid) = rv.get("client_id").and_then(|s| s.as_str()) {
                                    client_id = cid.to_string();
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    DiscoveredOAuthMetadata {
        authorization_endpoint,
        token_endpoint,
        client_id,
    }
}

/// Exchanges an OAuth 2.1 authorization `code` + PKCE `code_verifier` at `token_endpoint`
/// for a real Bearer `access_token` (and optional `refresh_token`).
pub async fn exchange_oauth_code_for_token(
    token_endpoint: &str,
    client_id: &str,
    code: &str,
    redirect_uri: &str,
    code_verifier: &str,
) -> Result<(String, Option<String>), String> {
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(12))
        .build()
        .unwrap_or_default();
    let resp = client
        .post(token_endpoint)
        .form(&[
            ("grant_type", "authorization_code"),
            ("client_id", client_id),
            ("code", code),
            ("redirect_uri", redirect_uri),
            ("code_verifier", code_verifier),
        ])
        .send()
        .await
        .map_err(|e| format!("OAuth Token 交换请求失败: {e}"))?;
    let status = resp.status();
    let body = resp.text().await.unwrap_or_default();
    if !status.is_success() {
        return Err(format!("OAuth Token 交换 HTTP {}: {}", status.as_u16(), body.chars().take(160).collect::<String>()));
    }
    let val: serde_json::Value = serde_json::from_str(&body).map_err(|e| e.to_string())?;
    let access_token = val
        .get("access_token")
        .and_then(|v| v.as_str())
        .filter(|s| !s.trim().is_empty())
        .ok_or_else(|| "OAuth 响应缺少 access_token".to_string())?
        .to_string();
    let refresh_token = val
        .get("refresh_token")
        .and_then(|v| v.as_str())
        .filter(|s| !s.trim().is_empty())
        .map(str::to_string);
    Ok((access_token, refresh_token))
}

/// Starts a temporary localhost `127.0.0.1:<ephemeral_port>` OAuth 2.1 callback listener
/// and returns `(port, authorization_url, pkce_pair)` while a background task captures the `code`.
pub async fn bind_oauth_loopback_listener() -> Result<(tokio::net::TcpListener, u16), String> {
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0")
        .await
        .map_err(|e| e.to_string())?;
    let port = listener.local_addr().map_err(|e| e.to_string())?.port();
    Ok((listener, port))
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct McpServerPreview {
    pub name: String,
    pub transport: McpTransportKind,
    pub command_or_url: String,
    pub args: Vec<String>,
    pub public_env: HashMap<String, String>,
    pub secret_env_keys: Vec<String>,
    pub public_headers: HashMap<String, String>,
    pub secret_header_keys: Vec<String>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct McpExtractedSecrets {
    pub env: HashMap<String, String>,
    pub headers: HashMap<String, String>,
}

/// Step 1 of safe 2-step `mcp.json` import: parses servers and isolates secret env & header
/// namespaces separately so secrets save into their exact Credential Manager/DPAPI slots.
pub fn preview_mcp_json_import(
    raw_json: &str,
) -> Result<(Vec<McpServerPreview>, HashMap<String, McpExtractedSecrets>), String> {
    let val: serde_json::Value =
        serde_json::from_str(raw_json).map_err(|e| format!("invalid mcp.json: {e}"))?;
    let servers = val
        .get("mcpServers")
        .or_else(|| val.get("servers"))
        .and_then(|v| v.as_object())
        .ok_or_else(|| "missing top-level mcpServers object".to_string())?;

    let mut previews = Vec::new();
    let mut extracted_secrets = HashMap::new();

    for (name, cfg) in servers {
        let mut server_secrets = McpExtractedSecrets::default();
        let (transport, command_or_url, args) = if let Some(cmd) = cfg.get("command").and_then(|v| v.as_str()) {
            let args = cfg
                .get("args")
                .and_then(|v| v.as_array())
                .map(|arr| {
                    arr.iter()
                        .filter_map(|x| x.as_str().map(str::to_string))
                        .collect()
                })
                .unwrap_or_default();
            (McpTransportKind::Stdio, cmd.to_string(), args)
        } else if let Some(url) = cfg.get("url").and_then(|v| v.as_str()) {
            let kind = if cfg
                .get("type")
                .and_then(|v| v.as_str())
                .is_some_and(|t| t.eq_ignore_ascii_case("sse"))
            {
                McpTransportKind::Sse
            } else {
                McpTransportKind::StreamableHttp
            };
            (kind, url.to_string(), Vec::new())
        } else {
            continue;
        };

        let raw_env: HashMap<String, String> = cfg
            .get("env")
            .and_then(|v| v.as_object())
            .map(|o| {
                o.iter()
                    .filter_map(|(k, v)| v.as_str().map(|s| (k.clone(), s.to_string())))
                    .collect()
            })
            .unwrap_or_default();
        let (public_env, sec_env) = partition_mcp_secrets(&raw_env);
        let secret_env_keys: Vec<String> = sec_env.keys().cloned().collect();
        server_secrets.env = sec_env;

        let raw_headers: HashMap<String, String> = cfg
            .get("headers")
            .and_then(|v| v.as_object())
            .map(|o| {
                o.iter()
                    .filter_map(|(k, v)| v.as_str().map(|s| (k.clone(), s.to_string())))
                    .collect()
            })
            .unwrap_or_default();
        let (public_headers, sec_headers) = partition_mcp_secrets(&raw_headers);
        let secret_header_keys: Vec<String> = sec_headers.keys().cloned().collect();
        server_secrets.headers = sec_headers;

        if !server_secrets.env.is_empty() || !server_secrets.headers.is_empty() {
            extracted_secrets.insert(name.clone(), server_secrets);
        }
        previews.push(McpServerPreview {
            name: name.clone(),
            transport,
            command_or_url,
            args,
            public_env,
            secret_env_keys,
            public_headers,
            secret_header_keys,
        });
    }
    Ok((previews, extracted_secrets))
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OAuthPkcePair {
    pub state: String,
    pub code_verifier: String,
    pub code_challenge: String,
}

/// Generates an RFC 7636 S256 PKCE verifier/challenge + CSRF state bundle.
pub fn generate_oauth_pkce() -> OAuthPkcePair {
    let raw = format!("{}{}", Uuid::new_v4().simple(), Uuid::new_v4().simple());
    let verifier = URL_SAFE_NO_PAD.encode(raw.as_bytes());
    let mut hasher = Sha256::new();
    hasher.update(verifier.as_bytes());
    let challenge = URL_SAFE_NO_PAD.encode(hasher.finalize());
    let state = Uuid::new_v4().simple().to_string();
    OAuthPkcePair {
        state,
        code_verifier: verifier,
        code_challenge: challenge,
    }
}

/// Evaluates whether invoking an MCP tool must pause for explicit user confirmation.
pub fn requires_write_confirmation(
    tool_name: &str,
    confirm_setting_enabled: bool,
    read_only_hint: Option<bool>,
    destructive_hint: Option<bool>,
) -> bool {
    confirm_setting_enabled && is_mutating_mcp_tool(tool_name, read_only_hint, destructive_hint)
}

/// Performs a single JSON-RPC 2.0 POST call against a Streamable HTTP MCP server.
pub async fn call_streamable_http_jsonrpc(
    url: &str,
    method: &str,
    params: serde_json::Value,
    bearer_token: Option<&str>,
) -> Result<serde_json::Value, String> {
    let payload = serde_json::json!({
        "jsonrpc": "2.0",
        "id": Uuid::new_v4().to_string(),
        "method": method,
        "params": params,
    });
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(30))
        .build()
        .unwrap_or_default();
    let mut req = client.post(url).json(&payload);
    if let Some(tok) = bearer_token.filter(|s| !s.trim().is_empty()) {
        req = req.bearer_auth(tok.trim());
    }
    let resp = req.send().await.map_err(|e| e.to_string())?;
    let status = resp.status();
    let body = resp.text().await.unwrap_or_default();
    if !status.is_success() {
        return Err(format!(
            "MCP HTTP {}: {}",
            status.as_u16(),
            body.chars().take(160).collect::<String>()
        ));
    }
    let val = parse_sse_or_json_rpc_body(&body);
    if let Some(err) = val.get("error") {
        return Err(err.to_string());
    }
    Ok(val.get("result").cloned().unwrap_or(serde_json::Value::Null))
}

/// Real async STDIO JSON-RPC 2.0 MCP client (piped stdin/stdout, line-delimited JSON).
pub struct StdioMcpClient {
    child: tokio::process::Child,
    stdin: tokio::process::ChildStdin,
    stdout: tokio::io::BufReader<tokio::process::ChildStdout>,
    next_id: u64,
}

impl StdioMcpClient {
    pub fn spawn(
        command: &str,
        args: &[String],
        env: &HashMap<String, String>,
    ) -> Result<Self, String> {
        use std::process::Stdio;
        let mut cmd = tokio::process::Command::new(command);
        cmd.args(args)
            .envs(env)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .kill_on_drop(true);
        #[cfg(windows)]
        {
            const CREATE_NO_WINDOW: u32 = 0x0800_0000;
            cmd.creation_flags(CREATE_NO_WINDOW);
        }
        let mut child = cmd.spawn().map_err(|e| e.to_string())?;
        let stdin = child.stdin.take().ok_or_else(|| "missing child stdin".to_string())?;
        let stdout = tokio::io::BufReader::new(
            child.stdout.take().ok_or_else(|| "missing child stdout".to_string())?,
        );
        Ok(Self {
            child,
            stdin,
            stdout,
            next_id: 1,
        })
    }

    pub fn pid(&self) -> Option<u32> {
        self.child.id()
    }

    #[cfg(windows)]
    pub fn child_raw_handle(&self) -> Option<isize> {
        self.child.raw_handle().map(|h| h as isize)
    }

    #[cfg(not(windows))]
    pub fn child_raw_handle(&self) -> Option<isize> {
        None
    }

    pub async fn request(
        &mut self,
        method: &str,
        params: serde_json::Value,
    ) -> Result<serde_json::Value, String> {
        use tokio::io::{AsyncBufReadExt, AsyncWriteExt};
        let id = self.next_id;
        self.next_id += 1;
        let msg = serde_json::json!({
            "jsonrpc": "2.0",
            "id": id,
            "method": method,
            "params": params,
        });
        let line = format!("{}\n", serde_json::to_string(&msg).map_err(|e| e.to_string())?);
        self.stdin
            .write_all(line.as_bytes())
            .await
            .map_err(|e| e.to_string())?;
        self.stdin.flush().await.map_err(|e| e.to_string())?;

        // Loop skipping blank lines, log noise, and server notifications until matching `id` arrives.
        let mut skipped = 0usize;
        loop {
            let mut resp_line = String::new();
            let n = self
                .stdout
                .read_line(&mut resp_line)
                .await
                .map_err(|e| e.to_string())?;
            if n == 0 {
                return Err("STDIO MCP process closed stdout".into());
            }
            let trimmed = resp_line.trim();
            if trimmed.is_empty() {
                continue;
            }
            let Ok(val) = serde_json::from_str::<serde_json::Value>(trimmed) else {
                skipped += 1;
                if skipped > 64 {
                    return Err(format!("STDIO MCP emitted non-JSON output: {trimmed}"));
                }
                continue;
            };
            let matches_id = val
                .get("id")
                .and_then(|v| v.as_u64().or_else(|| v.as_str().and_then(|s| s.parse().ok())))
                == Some(id);
            if !matches_id {
                // Skip server notification or unrelated id
                skipped += 1;
                if skipped > 128 {
                    return Err("STDIO MCP did not return matching JSON-RPC id".into());
                }
                continue;
            }
            if let Some(err) = val.get("error") {
                return Err(err.to_string());
            }
            return Ok(val.get("result").cloned().unwrap_or(serde_json::Value::Null));
        }
    }

    pub async fn initialize(&mut self) -> Result<serde_json::Value, String> {
        use tokio::io::AsyncWriteExt;
        let res = self
            .request(
                "initialize",
                serde_json::json!({
                    "protocolVersion": "2024-11-05",
                    "capabilities": {},
                    "clientInfo": { "name": "ScreenMind", "version": "0.1.0" }
                }),
            )
            .await?;
        let notif = "{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}\n";
        let _ = self.stdin.write_all(notif.as_bytes()).await;
        let _ = self.stdin.flush().await;
        Ok(res)
    }

    pub async fn list_tools(&mut self) -> Result<serde_json::Value, String> {
        self.request("tools/list", serde_json::json!({})).await
    }

    pub async fn call_tool(
        &mut self,
        name: &str,
        arguments: serde_json::Value,
    ) -> Result<serde_json::Value, String> {
        self.request(
            "tools/call",
            serde_json::json!({ "name": name, "arguments": arguments }),
        )
        .await
    }
}

/// Executes a real MCP tool call against a persisted `McpServerRecord` over STDIO,
/// Streamable HTTP, or Legacy SSE.
pub async fn execute_mcp_tool(
    srv: &McpServerRecord,
    tool_name: &str,
    args_json: &str,
    bearer_token: Option<&str>,
    secret_env: &HashMap<String, String>,
    secret_headers: &HashMap<String, String>,
) -> Result<String, String> {
    execute_mcp_tool_with_job(srv, tool_name, args_json, bearer_token, secret_env, secret_headers, None).await
}

pub async fn execute_mcp_tool_with_job(
    srv: &McpServerRecord,
    tool_name: &str,
    args_json: &str,
    bearer_token: Option<&str>,
    secret_env: &HashMap<String, String>,
    secret_headers: &HashMap<String, String>,
    on_stdio_handle: Option<&(dyn Fn(isize) + Send + Sync)>,
) -> Result<String, String> {
    let args_val: serde_json::Value =
        serde_json::from_str(args_json).unwrap_or_else(|_| serde_json::json!({}));
    match srv.transport {
        McpTransportKind::Stdio => {
            let mut env = srv.public_env.clone();
            env.extend(secret_env.clone());
            let mut client = StdioMcpClient::spawn(&srv.endpoint_or_command, &srv.args, &env)?;
            if let (Some(cb), Some(h)) = (on_stdio_handle, client.child_raw_handle()) {
                cb(h);
            }
            let _ = tokio::time::timeout(
                std::time::Duration::from_secs(12),
                client.initialize(),
            )
            .await
            .map_err(|_| "STDIO MCP 初始化超时".to_string())??;
            let res = tokio::time::timeout(
                std::time::Duration::from_secs(30),
                client.call_tool(tool_name, args_val),
            )
            .await
            .map_err(|_| "STDIO MCP 工具调用超时".to_string())??;
            Ok(serde_json::to_string_pretty(&res).unwrap_or_else(|_| res.to_string()))
        }
        McpTransportKind::Sse => {
            let (status, res) = run_legacy_sse_rpc(
                &srv.endpoint_or_command,
                "tools/call",
                serde_json::json!({ "name": tool_name, "arguments": args_val }),
                bearer_token,
                &srv.public_headers,
                secret_headers,
                30,
            )
            .await?;
            if status == 401 || status == 403 {
                return Err(format!("MCP SSE HTTP {status} · 需要先完成 OAuth 身份验证"));
            }
            Ok(serde_json::to_string_pretty(&res).unwrap_or_else(|_| res.to_string()))
        }
        McpTransportKind::StreamableHttp => {
            let (status, res) = run_streamable_http_rpc(
                &srv.endpoint_or_command,
                "tools/call",
                serde_json::json!({ "name": tool_name, "arguments": args_val }),
                bearer_token,
                &srv.public_headers,
                secret_headers,
                30,
            )
            .await?;
            if status == 401 || status == 403 {
                return Err(format!("MCP HTTP {status} · 需要先完成 OAuth 身份验证"));
            }
            Ok(serde_json::to_string_pretty(&res).unwrap_or_else(|_| res.to_string()))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mcp_json_import_strips_secrets_for_credential_manager() {
        let raw = r#"{
            "mcpServers": {
                "local-fs": {
                    "command": "npx",
                    "args": ["-y", "demo-fs"],
                    "env": { "LOG_LEVEL": "debug", "API_TOKEN": "demo-tok" }
                },
                "remote-sse": {
                    "type": "sse",
                    "url": "https://example.com/sse",
                    "headers": { "Authorization": "Bearer abc" }
                }
            }
        }"#;
        let (previews, secrets) = preview_mcp_json_import(raw).unwrap();
        assert_eq!(previews.len(), 2);
        let fs_sec = secrets.get("local-fs").unwrap();
        assert!(fs_sec.env.contains_key("API_TOKEN"));
        let sse_sec = secrets.get("remote-sse").unwrap();
        assert!(sse_sec.headers.contains_key("Authorization"));
        assert!(!sse_sec.env.contains_key("Authorization"));
        assert!(requires_write_confirmation("delete_file", true, None, None));
        assert!(!requires_write_confirmation("delete_file", false, None, None));
    }

    #[test]
    fn oauth_pkce_generates_valid_s256_challenge() {
        let p = generate_oauth_pkce();
        let mut h = Sha256::new();
        h.update(p.code_verifier.as_bytes());
        assert_eq!(p.code_challenge, URL_SAFE_NO_PAD.encode(h.finalize()));
        assert!(!p.state.is_empty());
    }
}
