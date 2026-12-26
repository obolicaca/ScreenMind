//! Unified 14-engine web search orchestrator:
//! - Reads `settings.unified_search_engines` as the single source of truth (respecting user ordering
//!   and Chinese vertical routing promotion).
//! - Routes Paid APIs (`tavily`, `perplexity`, `brave_api`), Self-Hosted (`searxng`), MCP Search
//!   (`mcp_search`), and 9+ Zero-Key WebView2 engines (`bing`, `google`, `baidu`, `duckduckgo`,
//!   `brave`, `so360`, `wechat`, `zhihu`, `toutiao` + custom URL templates/extract scripts).
//! - Uses `.on_navigation(...)` callback (`https://screenmind.invalid/results#<encoded_json>`)
//!   because external WebView2 origins never receive `window.__TAURI_INTERNALS__`, paired with
//!   active DOM hydration polling (250ms × 14) and zero-key HTTP fallback.

use screenmind_ai::mcp::{execute_mcp_tool_with_job, load_mcp_servers};
use screenmind_ai::resolve_web_search_order;
use screenmind_ai::web_search::{
    build_search_url, extract_script_for_engine, search_brave_api, search_http_fallback,
    search_perplexity, search_searxng, search_tavily, SearchResultItem,
};
use screenmind_core::secrets::{SecretKey, SecretStorage};
use screenmind_core::AppSettings;
use std::collections::HashMap;
use std::path::Path;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tauri::{AppHandle, Manager, WebviewUrl, WebviewWindowBuilder};
use tokio::sync::oneshot;

const RESULT_BRIDGE_PREFIX: &str = "https://screenmind.invalid/results?req=";

pub struct WebSearchBroker {
    pending: Arc<Mutex<Option<(u64, oneshot::Sender<Vec<SearchResultItem>>)>>>,
    next_req_id: AtomicU64,
    webview_lock: tokio::sync::Mutex<()>,
}

impl Default for WebSearchBroker {
    fn default() -> Self {
        Self {
            pending: Arc::new(Mutex::new(None)),
            next_req_id: AtomicU64::new(1),
            webview_lock: tokio::sync::Mutex::new(()),
        }
    }
}

impl WebSearchBroker {
    /// Resolves the ordered list of enabled engines directly from `settings.unified_search_engines`
    /// with Chinese vertical search promotion applied cleanly.
    pub fn resolve_unified_order(query: &str, settings: &AppSettings) -> Vec<String> {
        let mut general = Vec::new();
        let mut vertical = Vec::new();
        let vertical_ids = ["so360", "wechat", "zhihu", "toutiao"];

        if !settings.unified_search_engines.is_empty() {
            for e in &settings.unified_search_engines {
                if !e.enabled {
                    continue;
                }
                if vertical_ids.contains(&e.id.as_str()) {
                    vertical.push(e.id.clone());
                } else {
                    general.push(e.id.clone());
                }
            }
        } else {
            general = settings
                .web_search_engines
                .iter()
                .filter(|e| e.is_enabled)
                .map(|e| e.id.clone())
                .collect();
            vertical = settings
                .vertical_search_engines
                .iter()
                .filter(|e| e.is_enabled)
                .map(|e| e.id.clone())
                .collect();
        }
        resolve_web_search_order(
            query,
            &general,
            &vertical,
            settings.enable_chinese_vertical_search_routing,
        )
    }

    /// Executes a single explicitly requested engine (`tavily`, `perplexity`, `brave_api`,
    /// `searxng`, `mcp_search`, any of the 9 built-in WebView2 engines, or a custom URL engine).
    #[allow(clippy::too_many_arguments)]
    pub async fn execute_single_engine(
        &self,
        app: &AppHandle,
        engine_id: &str,
        query: &str,
        settings: &AppSettings,
        secrets: &dyn SecretStorage,
        app_data: &Path,
        on_stdio_handle: Option<&(dyn Fn(isize) + Send + Sync)>,
    ) -> Result<Vec<SearchResultItem>, String> {
        match engine_id {
            "tavily" => {
                let key = secrets
                    .read(&SecretKey::SearchApiKey("tavily".into()))
                    .ok()
                    .flatten()
                    .filter(|s| !s.trim().is_empty())
                    .ok_or_else(|| "请先保存 Tavily API Key 到 Windows 凭据管理器".to_string())?;
                search_tavily(query, &key).await
            }
            "perplexity" => {
                let key = secrets
                    .read(&SecretKey::SearchApiKey("perplexity".into()))
                    .ok()
                    .flatten()
                    .filter(|s| !s.trim().is_empty())
                    .ok_or_else(|| "请先保存 Perplexity API Key 到 Windows 凭据管理器".to_string())?;
                search_perplexity(query, &key).await
            }
            "brave_api" => {
                let key = secrets
                    .read(&SecretKey::SearchApiKey("brave_api".into()))
                    .ok()
                    .flatten()
                    .filter(|s| !s.trim().is_empty())
                    .ok_or_else(|| "请先保存 Brave Search API Key 到 Windows 凭据管理器".to_string())?;
                search_brave_api(query, &key).await
            }
            "searxng" => {
                let base = settings
                    .unified_search_engines
                    .iter()
                    .find(|e| e.id == "searxng")
                    .map(|e| e.host.as_str())
                    .filter(|s| s.starts_with("http://") || s.starts_with("https://"))
                    .unwrap_or(settings.searxng_base_url.as_str());
                search_searxng(query, base).await
            }
            "mcp_search" => {
                let servers = load_mcp_servers(&app_data.join("mcp_servers.json"));
                for srv in servers.iter().filter(|s| s.enabled) {
                    if let Some(tool) = srv.tools.iter().find(|t| {
                        let lower = t.name.to_lowercase();
                        lower.contains("search") || lower.contains("web") || lower.contains("query")
                    }) {
                        let bearer = secrets.read(&SecretKey::McpToken(srv.name.clone())).ok().flatten();
                        let mut sec_env = HashMap::new();
                        for k in &srv.secret_env_keys {
                            if let Ok(Some(v)) = secrets.read(&SecretKey::McpEnvSecret {
                                server_name: srv.name.clone(),
                                key_name: k.clone(),
                            }) {
                                sec_env.insert(k.clone(), v);
                            }
                        }
                        let mut sec_hdrs = HashMap::new();
                        for k in &srv.secret_header_keys {
                            if let Ok(Some(v)) = secrets.read(&SecretKey::McpHeaderSecret {
                                server_name: srv.name.clone(),
                                header_name: k.clone(),
                            }) {
                                sec_hdrs.insert(k.clone(), v);
                            }
                        }
                        let args = serde_json::json!({ "query": query, "q": query }).to_string();
                        if let Ok(raw) = execute_mcp_tool_with_job(
                            srv,
                            &tool.name,
                            &args,
                            bearer.as_deref(),
                            &sec_env,
                            &sec_hdrs,
                            on_stdio_handle,
                        )
                        .await
                        {
                            if !raw.trim().is_empty() {
                                return Ok(vec![SearchResultItem {
                                    title: format!("MCP {} / {}", srv.name, tool.name),
                                    url: srv.endpoint_or_command.clone(),
                                    snippet: raw.chars().take(600).collect(),
                                    engine_id: "mcp_search".into(),
                                }]);
                            }
                        }
                    }
                }
                Err("未找到已启用且包含搜索工具的 MCP 服务器".into())
            }
            _ => {
                let items = self.run_webview_engine(app, engine_id, query, settings).await;
                if !items.is_empty() {
                    return Ok(items);
                }
                // Automatic lightweight HTTP fallback when WebView2 DOM is blocked or slow
                let fallback = search_http_fallback(engine_id, query).await;
                if !fallback.is_empty() {
                    return Ok(fallback);
                }
                Ok(Vec::new())
            }
        }
    }

    async fn run_webview_engine(
        &self,
        app: &AppHandle,
        engine_id: &str,
        query: &str,
        settings: &AppSettings,
    ) -> Vec<SearchResultItem> {
        let unified_entry = settings
            .unified_search_engines
            .iter()
            .find(|e| e.id == engine_id);
        let template = unified_entry
            .map(|e| e.url_template.as_str())
            .filter(|s| !s.trim().is_empty())
            .or_else(|| {
                settings
                    .web_search_engines
                    .iter()
                    .chain(settings.vertical_search_engines.iter())
                    .find(|e| e.id == engine_id)
                    .map(|e| e.url_template.as_str())
            })
            .unwrap_or(match engine_id {
                "google" => "https://www.google.com/search?q={query}",
                "baidu" => "https://www.baidu.com/s?wd={query}",
                "duckduckgo" => "https://duckduckgo.com/?q={query}",
                "brave" => "https://search.brave.com/search?q={query}",
                "so360" => "https://www.so.com/s?q={query}",
                "wechat" => "https://weixin.sogou.com/weixin?type=2&query={query}",
                "zhihu" => "https://www.zhihu.com/search?type=content&q={query}",
                "toutiao" => "https://so.toutiao.com/search?dvpf=pc&keyword={query}",
                _ => "https://www.bing.com/search?q={query}",
            });

        let target_url = build_search_url(template, query);
        let Ok(parsed_url) = target_url.parse::<url::Url>() else {
            return Vec::new();
        };

        // Serialize access to the shared hidden WebView2 worker so concurrent searches never collide.
        let _worker_guard = self.webview_lock.lock().await;
        let req_id = self.next_req_id.fetch_add(1, Ordering::SeqCst);
        let (tx, mut rx) = oneshot::channel();
        *self.pending.lock().unwrap_or_else(|e| e.into_inner()) = Some((req_id, tx));

        let worker = if let Some(w) = app.get_webview_window("web-search-worker") {
            let _ = w.navigate(parsed_url);
            w
        } else {
            let pending_nav = Arc::clone(&self.pending);
            match WebviewWindowBuilder::new(
                app,
                "web-search-worker",
                WebviewUrl::External(parsed_url),
            )
            .visible(false)
            .decorations(false)
            .skip_taskbar(true)
            .on_navigation(move |nav_url| {
                let s = nav_url.as_str();
                if let Some(rest) = s.strip_prefix(RESULT_BRIDGE_PREFIX) {
                    if let Some((id_part, encoded)) = rest.split_once('#') {
                        if let Ok(nav_req_id) = id_part.parse::<u64>() {
                            if let Ok(decoded) = urlencoding_decode(encoded) {
                                if let Ok(items) = serde_json::from_str::<Vec<SearchResultItem>>(&decoded) {
                                    let mut guard = pending_nav.lock().unwrap_or_else(|e| e.into_inner());
                                    if guard.as_ref().is_some_and(|(cur, _)| *cur == nav_req_id) {
                                        if let Some((_, sender)) = guard.take() {
                                            let _ = sender.send(items);
                                        }
                                    }
                                }
                            }
                        }
                    }
                    return false;
                }
                true
            })
            .build()
            {
                Ok(w) => w,
                Err(_) => {
                    let mut guard = self.pending.lock().unwrap_or_else(|e| e.into_inner());
                    if guard.as_ref().is_some_and(|(cur, _)| *cur == req_id) {
                        *guard = None;
                    }
                    return Vec::new();
                }
            }
        };

        struct WorkerCleanup<'a> {
            pending: &'a Arc<Mutex<Option<(u64, oneshot::Sender<Vec<SearchResultItem>>)>>>,
            req_id: u64,
            worker: &'a tauri::WebviewWindow,
        }
        impl Drop for WorkerCleanup<'_> {
            fn drop(&mut self) {
                let mut guard = self.pending.lock().unwrap_or_else(|e| e.into_inner());
                if guard.as_ref().is_some_and(|(cur, _)| *cur == self.req_id) {
                    *guard = None;
                }
                if let Ok(blank) = "about:blank".parse::<url::Url>() {
                    let _ = self.worker.navigate(blank);
                }
            }
        }
        let _cleanup = WorkerCleanup {
            pending: &self.pending,
            req_id,
            worker: &worker,
        };

        let custom_script = unified_entry
            .map(|e| e.extract_script.as_str())
            .filter(|s| !s.trim().is_empty());
        let script = custom_script.unwrap_or_else(|| extract_script_for_engine(engine_id));
        let wrapped = format!(
            "(() => {{ try {{ const r = {script}; if (Array.isArray(r) && r.length > 0) {{ window.location.href = '{RESULT_BRIDGE_PREFIX}{req_id}#' + encodeURIComponent(JSON.stringify(r.slice(0, 8))); }} }} catch {{}} }})()"
        );

        // Active DOM hydration polling: probe every 250ms up to 3.5s and exit immediately once results arrive!
        for attempt in 0..14 {
            tokio::time::sleep(Duration::from_millis(if attempt == 0 { 650 } else { 250 })).await;
            match rx.try_recv() {
                Ok(items) if !items.is_empty() => return items,
                Err(oneshot::error::TryRecvError::Closed) => break,
                _ => {}
            }
            let _ = worker.eval(&wrapped);
            match tokio::time::timeout(Duration::from_millis(120), &mut rx).await {
                Ok(Ok(items)) if !items.is_empty() => return items,
                Ok(Err(_)) => break,
                _ => {}
            }
        }
        Vec::new()
    }

    pub async fn execute_order(
        &self,
        app: &AppHandle,
        query: &str,
        settings: &AppSettings,
        secrets: &dyn SecretStorage,
        app_data: &Path,
        on_stdio_handle: Option<&(dyn Fn(isize) + Send + Sync)>,
    ) -> Vec<SearchResultItem> {
        let order = Self::resolve_unified_order(query, settings);
        for engine_id in order {
            if let Ok(items) = self
                .execute_single_engine(app, &engine_id, query, settings, secrets, app_data, on_stdio_handle)
                .await
            {
                if !items.is_empty() {
                    return items;
                }
            }
        }
        // Final guaranteed zero-key HTTP fallback if all configured web engines returned empty
        search_http_fallback("bing", query).await
    }
}

fn urlencoding_decode(input: &str) -> Result<String, ()> {
    let mut bytes = Vec::with_capacity(input.len());
    let raw = input.as_bytes();
    let mut i = 0;
    while i < raw.len() {
        if raw[i] == b'%' && i + 2 < raw.len() {
            let hi = (raw[i + 1] as char).to_digit(16).ok_or(())?;
            let lo = (raw[i + 2] as char).to_digit(16).ok_or(())?;
            bytes.push(((hi << 4) | lo) as u8);
            i += 3;
        } else {
            bytes.push(raw[i]);
            i += 1;
        }
    }
    String::from_utf8(bytes).map_err(|_| ())
}
