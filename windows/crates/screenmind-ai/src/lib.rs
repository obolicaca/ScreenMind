pub mod agent_loop;
pub mod mcp;
pub mod providers;
pub mod voice_win32;
pub mod web_search;

use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashMap};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ParsedToolCall {
    pub name: String,
    pub arguments_json: String,
}

/// Parses inline `<tool_call>...</tool_call>` blocks emitted in plain text by
/// Qwen3 XML (`<function=NAME><parameter=K>V</parameter></function>`)
/// or Hermes / Qwen2.5 JSON (`{"name":"...","arguments":{...}}`) models.
pub fn extract_inline_tool_calls(input: &str) -> (String, Vec<ParsedToolCall>) {
    let mut cleaned = String::new();
    let mut calls = Vec::new();
    let mut rest = input;

    while let Some(start) = rest.find("<tool_call>") {
        cleaned.push_str(&rest[..start]);
        let after_open = &rest[start + "<tool_call>".len()..];
        let Some(end) = after_open.find("</tool_call>") else {
            cleaned.push_str(&rest[start..]);
            return (cleaned.trim().to_string(), calls);
        };
        let block = after_open[..end].trim();
        if let Some(call) = parse_xml_tool_call(block).or_else(|| parse_json_tool_call(block)) {
            calls.push(call);
        } else {
            cleaned.push_str(&rest[start..start + "<tool_call>".len() + end + "</tool_call>".len()]);
        }
        rest = &after_open[end + "</tool_call>".len()..];
    }
    cleaned.push_str(rest);
    (cleaned.trim().to_string(), calls)
}

fn parse_xml_tool_call(block: &str) -> Option<ParsedToolCall> {
    let fn_start = block.find("<function=")?;
    let after_fn = &block[fn_start + "<function=".len()..];
    let gt = after_fn.find('>')?;
    let name = after_fn[..gt].trim().to_string();
    let body = &after_fn[gt + 1..];
    let end_fn = body.find("</function>").unwrap_or(body.len());
    let mut params = BTreeMap::<String, serde_json::Value>::new();
    let mut cur = &body[..end_fn];
    while let Some(p_start) = cur.find("<parameter=") {
        let after_p = &cur[p_start + "<parameter=".len()..];
        let Some(p_gt) = after_p.find('>') else { break };
        let key = after_p[..p_gt].trim().to_string();
        let p_body = &after_p[p_gt + 1..];
        let Some(p_end) = p_body.find("</parameter>") else { break };
        let raw_val = p_body[..p_end].trim();
        let val = serde_json::from_str::<serde_json::Value>(raw_val)
            .unwrap_or_else(|_| serde_json::Value::String(raw_val.to_string()));
        params.insert(key, val);
        cur = &p_body[p_end + "</parameter>".len()..];
    }
    Some(ParsedToolCall {
        name,
        arguments_json: serde_json::to_string(&params).unwrap_or_else(|_| "{}".into()),
    })
}

fn parse_json_tool_call(block: &str) -> Option<ParsedToolCall> {
    let val: serde_json::Value = serde_json::from_str(block).ok()?;
    let name = val.get("name")?.as_str()?.to_string();
    let args = val.get("arguments").cloned().unwrap_or(serde_json::json!({}));
    let arguments_json = if args.is_string() {
        args.as_str().unwrap_or("{}").to_string()
    } else {
        serde_json::to_string(&args).unwrap_or_else(|_| "{}".into())
    };
    Some(ParsedToolCall {
        name,
        arguments_json,
    })
}

/// Chinese vertical intent router matching macOS `BuiltInSearchRouter.resolveAttemptOrder`.
pub fn resolve_web_search_order(
    query: &str,
    enabled_general: &[String],
    enabled_vertical: &[String],
    enable_chinese_routing: bool,
) -> Vec<String> {
    let mut order = enabled_general.to_vec();
    if !enable_chinese_routing {
        return order;
    }
    let q_lower = query.to_lowercase();
    let has_cjk = query
        .chars()
        .any(|c| matches!(c as u32, 0x4E00..=0x9FFF | 0x3400..=0x4DBF));

    let promote = |list: &mut Vec<String>, id: &str| {
        if enabled_vertical.iter().any(|v| v == id) {
            list.retain(|x| x != id);
            list.insert(0, id.to_string());
        }
    };

    if has_cjk && enabled_vertical.iter().any(|v| v == "so360") {
        if let Some(pos) = order.iter().position(|x| x == "baidu" || x == "bing") {
            if !order.iter().any(|x| x == "so360") {
                order.insert(pos + 1, "so360".into());
            }
        }
    }
    if q_lower.contains("微信") || q_lower.contains("公众号") || q_lower.contains("mp.weixin.qq.com") {
        promote(&mut order, "wechat");
    }
    if q_lower.contains("知乎") || q_lower.contains("zhihu.com") {
        promote(&mut order, "zhihu");
    }
    if q_lower.contains("今日头条") || q_lower.contains("toutiao.com") {
        promote(&mut order, "toutiao");
    }
    order
}

/// Exact MCP write-safety classifier matching macOS `MCPToolSafetyClassifier`.
pub fn is_mutating_mcp_tool(
    name: &str,
    read_only_hint: Option<bool>,
    destructive_hint: Option<bool>,
) -> bool {
    if destructive_hint == Some(true) {
        return true;
    }
    if read_only_hint == Some(true) {
        return false;
    }
    let lower = name.to_lowercase();
    let tokens: Vec<&str> = lower
        .split(|c: char| !c.is_alphanumeric())
        .filter(|s| !s.is_empty())
        .collect();
    let mutating_verbs = [
        "create", "write", "update", "delete", "remove", "drop", "insert", "modify",
        "edit", "send", "publish", "deploy", "execute", "exec", "upload", "patch", "put",
    ];
    let read_prefixes = ["get", "list", "read", "fetch", "search", "query", "find", "describe", "check"];
    if tokens.first().is_some_and(|first| read_prefixes.contains(first))
        && !tokens.iter().any(|t| matches!(*t, "delete" | "drop" | "write" | "remove" | "execute"))
    {
        return false;
    }
    tokens.iter().any(|t| mutating_verbs.contains(t))
}

/// Detects secret env/header keys that must be stripped from `mcp.json` into Credential Manager/DPAPI.
pub fn is_secret_mcp_key(key: &str) -> bool {
    let upper = key.to_uppercase();
    ["KEY", "TOKEN", "SECRET", "PASSWORD", "PASS", "AUTH", "CREDENTIAL", "COOKIE"]
        .iter()
        .any(|marker| upper.contains(marker))
}

/// Strips secrets from an env/header map, returning `(non_secret, extracted_secrets)`.
pub fn partition_mcp_secrets(
    map: &HashMap<String, String>,
) -> (HashMap<String, String>, HashMap<String, String>) {
    let mut non_secret = HashMap::new();
    let mut secrets = HashMap::new();
    for (k, v) in map {
        if is_secret_mcp_key(k) {
            secrets.insert(k.clone(), v.clone());
        } else {
            non_secret.insert(k.clone(), v.clone());
        }
    }
    (non_secret, secrets)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_qwen3_xml_and_hermes_json_inline_tool_calls() {
        let xml = "Let me check.\n<tool_call>\n<function=web_search>\n<parameter=query>rust tauri</parameter>\n</function>\n</tool_call>";
        let (clean, calls) = extract_inline_tool_calls(xml);
        assert_eq!(clean, "Let me check.");
        assert_eq!(calls.len(), 1);
        assert_eq!(calls[0].name, "web_search");
        assert!(calls[0].arguments_json.contains("rust tauri"));

        let json = r#"<tool_call>{"name":"read_file","arguments":{"path":"README.md"}}</tool_call>"#;
        let (clean2, calls2) = extract_inline_tool_calls(json);
        assert!(clean2.is_empty());
        assert_eq!(calls2[0].name, "read_file");
    }

    #[test]
    fn chinese_vertical_routing_promotes_zhihu_and_inserts_so360() {
        let general = vec!["bing".into(), "google".into()];
        let vertical = vec!["so360".into(), "zhihu".into(), "wechat".into()];
        let order = resolve_web_search_order("知乎 怎么学 Rust", &general, &vertical, true);
        assert_eq!(order[0], "zhihu");
        assert!(order.contains(&"so360".to_string()));
    }

    #[test]
    fn mcp_safety_classifier_and_secret_partitioning() {
        assert!(!is_mutating_mcp_tool("get_issue", None, None));
        assert!(is_mutating_mcp_tool("delete_issue", None, None));
        assert!(!is_mutating_mcp_tool("delete_cache", Some(true), None));
        assert!(is_mutating_mcp_tool("get_token", None, Some(true)));

        let mut env = HashMap::new();
        env.insert("LOG_LEVEL".into(), "info".into());
        env.insert("GITHUB_TOKEN".into(), "placeholder-secret".into());
        let (pub_env, sec_env) = partition_mcp_secrets(&env);
        assert!(pub_env.contains_key("LOG_LEVEL"));
        assert!(sec_env.contains_key("GITHUB_TOKEN"));
        assert!(!pub_env.contains_key("GITHUB_TOKEN"));
    }
}
