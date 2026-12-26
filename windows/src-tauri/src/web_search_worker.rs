//! Hidden WebView2 9-engine web search orchestrator with Chinese vertical routing,
//! auto-fallback across engines, and `submit_web_search_results` IPC callback.

use screenmind_ai::resolve_web_search_order;
use screenmind_ai::web_search::{build_search_url, extract_script_for_engine, SearchResultItem};
use screenmind_core::AppSettings;
use std::sync::Mutex;
use std::time::Duration;
use tauri::{AppHandle, Manager, WebviewUrl, WebviewWindowBuilder};
use tokio::sync::oneshot;

pub struct WebSearchBroker {
    pending: Mutex<Option<oneshot::Sender<Vec<SearchResultItem>>>>,
}

impl Default for WebSearchBroker {
    fn default() -> Self {
        Self {
            pending: Mutex::new(None),
        }
    }
}

impl WebSearchBroker {
    pub fn submit(&self, items: Vec<SearchResultItem>) {
        if let Some(tx) = self.pending.lock().unwrap().take() {
            let _ = tx.send(items);
        }
    }

    pub async fn execute_order(
        &self,
        app: &AppHandle,
        query: &str,
        settings: &AppSettings,
    ) -> Vec<SearchResultItem> {
        let general: Vec<String> = settings
            .web_search_engines
            .iter()
            .filter(|e| e.is_enabled)
            .map(|e| e.id.clone())
            .collect();
        let vertical: Vec<String> = settings
            .vertical_search_engines
            .iter()
            .filter(|e| e.is_enabled)
            .map(|e| e.id.clone())
            .collect();
        let order = resolve_web_search_order(
            query,
            &general,
            &vertical,
            settings.enable_chinese_vertical_search_routing,
        );

        for engine_id in order {
            let template = settings
                .web_search_engines
                .iter()
                .chain(settings.vertical_search_engines.iter())
                .find(|e| e.id == engine_id)
                .map(|e| e.url_template.as_str())
                .unwrap_or("https://www.bing.com/search?q={query}");
            let target_url = build_search_url(template, query);
            let Ok(parsed_url) = target_url.parse::<url::Url>() else {
                continue;
            };

            let (tx, rx) = oneshot::channel();
            *self.pending.lock().unwrap() = Some(tx);

            let worker = if let Some(w) = app.get_webview_window("web-search-worker") {
                let _ = w.navigate(parsed_url);
                w
            } else {
                match WebviewWindowBuilder::new(
                    app,
                    "web-search-worker",
                    WebviewUrl::External(parsed_url),
                )
                .visible(false)
                .decorations(false)
                .skip_taskbar(true)
                .build()
                {
                    Ok(w) => w,
                    Err(_) => continue,
                }
            };

            // Give the page time to settle, then evaluate the engine's exact DOM extractor.
            tokio::time::sleep(Duration::from_millis(2200)).await;
            let script = extract_script_for_engine(&engine_id);
            let wrapped = format!(
                "try {{ const r = {script}; window.__TAURI_INTERNALS__?.invoke('submit_web_search_results', {{ items: r || [] }}); }} catch {{}}"
            );
            let _ = worker.eval(&wrapped);

            if let Ok(Ok(items)) = tokio::time::timeout(Duration::from_secs(6), rx).await {
                if !items.is_empty() {
                    return items;
                }
            }
        }
        Vec::new()
    }
}
