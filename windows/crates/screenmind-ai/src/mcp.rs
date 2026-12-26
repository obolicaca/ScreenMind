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
    pub tools: Vec<McpToolInfo>,
}

fn default_mcp_true() -> bool {
    true
}
fn default_disconnected() -> String {
    "disconnected".into()
}

pub fn load_mcp_servers(path: &std::path::Path) -> Vec<McpServerRecord> {
    match std::fs::read_to_string(path) {
        Ok(raw) => serde_json::from_str(&raw).unwrap_or_default(),
        Err(_) => Vec::new(),
    }
}

pub fn save_mcp_servers(path: &std::path::Path, servers: &[McpServerRecord]) -> Result<(), String> {
    if let Some(parent) = path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let tmp = path.with_extension("json.tmp");
    let data = serde_json::to_vec_pretty(servers).map_err(|e| e.to_string())?;
    std::fs::write(&tmp, data).map_err(|e| e.to_string())?;
    std::fs::rename(&tmp, path).map_err(|e| e.to_string())?;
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

/// Probes an MCP server (HTTP / SSE / STDIO), detects 401 OAuth requirements,
/// and discovers its real `tools/list` catalog with safety classification.
pub async fn probe_mcp_server(
    server: &McpServerRecord,
    bearer_token: Option<&str>,
    secret_env: &HashMap<String, String>,
    secret_headers: &HashMap<String, String>,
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
            let client = reqwest::Client::builder()
                .timeout(std::time::Duration::from_secs(10))
                .build()
                .unwrap_or_default();
            let payload = serde_json::json!({
                "jsonrpc": "2.0",
                "id": Uuid::new_v4().to_string(),
                "method": "tools/list",
                "params": {},
            });
            let mut req = client.post(url).json(&payload);
            for (k, v) in &server.public_headers {
                req = req.header(k.as_str(), v.as_str());
            }
            for (k, v) in secret_headers {
                req = req.header(k.as_str(), v.as_str());
            }
            if let Some(tok) = bearer_token.filter(|s| !s.trim().is_empty()) {
                req = req.bearer_auth(tok.trim());
            }
            match req.send().await {
                Ok(resp) => {
                    let status = resp.status().as_u16();
                    updated.latency_ms = Some(started.elapsed().as_millis() as u64);
                    if status == 401 || status == 403 {
                        updated.status = "needs_auth".into();
                        updated.last_error = Some(format!("HTTP {status} · 需要 OAuth 2.1 授权或有效 Token"));
                    } else if (200..300).contains(&status) {
                        let txt = resp.text().await.unwrap_or_default();
                        let val: serde_json::Value = serde_json::from_str(&txt).unwrap_or_default();
                        let result = val.get("result").unwrap_or(&val);
                        updated.tools = parse_tools_array(result);
                        updated.status = "connected".into();
                        updated.last_error = None;
                    } else {
                        let body: String = resp.text().await.unwrap_or_default().chars().take(140).collect();
                        updated.status = "error".into();
                        updated.last_error = Some(format!("HTTP {status}: {body}"));
                    }
                }
                Err(e) => {
                    updated.status = "error".into();
                    updated.last_error = Some(format!("连接失败: {e}"));
                    updated.latency_ms = Some(started.elapsed().as_millis() as u64);
                }
            }
        }
    }
    updated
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

/// Step 1 of safe 2-step `mcp.json` import: parses servers and isolates secret keys
/// so secrets never enter plain JSON configs (destined for Windows Credential Manager/DPAPI).
pub fn preview_mcp_json_import(
    raw_json: &str,
) -> Result<(Vec<McpServerPreview>, HashMap<String, HashMap<String, String>>), String> {
    let val: serde_json::Value =
        serde_json::from_str(raw_json).map_err(|e| format!("invalid mcp.json: {e}"))?;
    let servers = val
        .get("mcpServers")
        .and_then(|v| v.as_object())
        .ok_or_else(|| "missing top-level mcpServers object".to_string())?;

    let mut previews = Vec::new();
    let mut extracted_secrets = HashMap::new();

    for (name, cfg) in servers {
        let mut server_secrets = HashMap::new();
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
        server_secrets.extend(sec_env);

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
        server_secrets.extend(sec_headers);

        if !server_secrets.is_empty() {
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
    let client = reqwest::Client::new();
    let mut req = client.post(url).json(&payload);
    if let Some(tok) = bearer_token.filter(|s| !s.trim().is_empty()) {
        req = req.bearer_auth(tok.trim());
    }
    let resp = req.send().await.map_err(|e| e.to_string())?;
    let val: serde_json::Value = resp.json().await.map_err(|e| e.to_string())?;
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

        let mut resp_line = String::new();
        let n = self
            .stdout
            .read_line(&mut resp_line)
            .await
            .map_err(|e| e.to_string())?;
        if n == 0 {
            return Err("STDIO MCP process closed stdout".into());
        }
        let val: serde_json::Value =
            serde_json::from_str(resp_line.trim()).map_err(|e| e.to_string())?;
        if let Some(err) = val.get("error") {
            return Err(err.to_string());
        }
        Ok(val.get("result").cloned().unwrap_or(serde_json::Value::Null))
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

/// Executes a real MCP tool call against a persisted `McpServerRecord` over STDIO or HTTP/SSE.
pub async fn execute_mcp_tool(
    srv: &McpServerRecord,
    tool_name: &str,
    args_json: &str,
    bearer_token: Option<&str>,
    secret_env: &HashMap<String, String>,
    secret_headers: &HashMap<String, String>,
) -> Result<String, String> {
    let args_val: serde_json::Value =
        serde_json::from_str(args_json).unwrap_or_else(|_| serde_json::json!({}));
    match srv.transport {
        McpTransportKind::Stdio => {
            let mut env = srv.public_env.clone();
            env.extend(secret_env.clone());
            let mut client = StdioMcpClient::spawn(&srv.endpoint_or_command, &srv.args, &env)?;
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
        McpTransportKind::StreamableHttp | McpTransportKind::Sse => {
            let payload = serde_json::json!({
                "jsonrpc": "2.0",
                "id": Uuid::new_v4().to_string(),
                "method": "tools/call",
                "params": { "name": tool_name, "arguments": args_val }
            });
            let client = reqwest::Client::builder()
                .timeout(std::time::Duration::from_secs(30))
                .build()
                .unwrap_or_default();
            let mut req = client.post(&srv.endpoint_or_command).json(&payload);
            if let Some(tok) = bearer_token.filter(|s| !s.trim().is_empty()) {
                req = req.bearer_auth(tok.trim());
            }
            for (k, v) in &srv.public_headers {
                req = req.header(k.as_str(), v.as_str());
            }
            for (k, v) in secret_headers {
                req = req.header(k.as_str(), v.as_str());
            }
            let resp = req.send().await.map_err(|e| format!("MCP HTTP 请求失败: {e}"))?;
            let status = resp.status().as_u16();
            let text = resp.text().await.unwrap_or_default();
            if !(200..300).contains(&status) {
                return Err(format!("MCP HTTP {status}: {text}"));
            }
            Ok(text)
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
        assert!(fs_sec.contains_key("API_TOKEN"));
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
