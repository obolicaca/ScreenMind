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
