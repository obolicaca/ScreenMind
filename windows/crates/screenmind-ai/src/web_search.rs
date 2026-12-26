//! Built-in 9-engine web search URL builder & DOM extraction scripts
//! plus 16kHz mono PCM16 WAV encoder for Voice Input (Whisper upload).

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SearchResultItem {
    pub title: String,
    pub url: String,
    pub snippet: String,
    pub engine_id: String,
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
    template.replace("{query}", &rfc3986_encode(query.trim()))
}

/// Returns the DOM extraction script executed inside the hidden WebView2 search worker
/// for each of the 9 built-in zero-key search engines.
pub fn extract_script_for_engine(engine_id: &str) -> &'static str {
    match engine_id {
        "bing" => {
            "(() => Array.from(document.querySelectorAll('li.b_algo')).slice(0,8).map(el => ({title: el.querySelector('h2')?.innerText||'', url: el.querySelector('h2 a')?.href||'', snippet: el.querySelector('.b_caption p')?.innerText||'', engineId:'bing'})).filter(r=>r.title&&r.url))()"
        }
        "google" => {
            "(() => Array.from(document.querySelectorAll('div.g')).slice(0,8).map(el => ({title: el.querySelector('h3')?.innerText||'', url: el.querySelector('a')?.href||'', snippet: el.innerText?.slice(0,220)||'', engineId:'google'})).filter(r=>r.title&&r.url))()"
        }
        "baidu" => {
            "(() => Array.from(document.querySelectorAll('#content_left .result, #content_left .c-container')).slice(0,8).map(el => ({title: el.querySelector('h3')?.innerText||'', url: el.querySelector('h3 a')?.href||'', snippet: el.innerText?.slice(0,220)||'', engineId:'baidu'})).filter(r=>r.title&&r.url))()"
        }
        "duckduckgo" => {
            "(() => Array.from(document.querySelectorAll('.result, article[data-testid=\"result\"]')).slice(0,8).map(el => ({title: el.querySelector('.result__title a, h2 a')?.innerText||'', url: el.querySelector('.result__title a, h2 a')?.href||'', snippet: el.querySelector('.result__snippet, [data-result=\"snippet\"]')?.innerText||'', engineId:'duckduckgo'})).filter(r=>r.title&&r.url))()"
        }
        "brave" => {
            "(() => Array.from(document.querySelectorAll('#results .snippet')).slice(0,8).map(el => ({title: el.querySelector('.title')?.innerText||'', url: el.querySelector('a')?.href||'', snippet: el.querySelector('.snippet-description')?.innerText||'', engineId:'brave'})).filter(r=>r.title&&r.url))()"
        }
        "so360" => {
            "(() => Array.from(document.querySelectorAll('li.res-list')).slice(0,8).map(el => ({title: el.querySelector('h3')?.innerText||'', url: el.querySelector('h3 a')?.href||'', snippet: el.querySelector('.res-desc')?.innerText||'', engineId:'so360'})).filter(r=>r.title&&r.url))()"
        }
        "wechat" => {
            "(() => Array.from(document.querySelectorAll('.news-list li')).slice(0,8).map(el => ({title: el.querySelector('h3 a')?.innerText||'', url: el.querySelector('h3 a')?.href||'', snippet: el.querySelector('.txt-info')?.innerText||'', engineId:'wechat'})).filter(r=>r.title&&r.url))()"
        }
        "zhihu" => {
            "(() => Array.from(document.querySelectorAll('.SearchResult-Card')).slice(0,8).map(el => ({title: el.querySelector('h2 a')?.innerText||'', url: el.querySelector('h2 a')?.href||'', snippet: el.querySelector('.RichContent-inner')?.innerText||'', engineId:'zhihu'})).filter(r=>r.title&&r.url))()"
        }
        "toutiao" => {
            "(() => Array.from(document.querySelectorAll('.result-content')).slice(0,8).map(el => ({title: el.querySelector('a')?.innerText||'', url: el.querySelector('a')?.href||'', snippet: el.innerText?.slice(0,220)||'', engineId:'toutiao'})).filter(r=>r.title&&r.url))()"
        }
        _ => {
            "(() => Array.from(document.querySelectorAll('a[href^=\"http\"]')).slice(0,8).map(a => ({title: a.innerText?.trim()||'', url: a.href, snippet: '', engineId:'custom'})).filter(r=>r.title))()"
        }
    }
}

/// Real Tavily Search API (`POST https://api.tavily.com/search`).
pub async fn search_tavily(query: &str, api_key: &str) -> Result<Vec<SearchResultItem>, String> {
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(12))
        .build()
        .unwrap_or_default();
    let resp = client
        .post("https://api.tavily.com/search")
        .json(&serde_json::json!({
            "api_key": api_key.trim(),
            "query": query,
            "max_results": 6,
            "search_depth": "basic"
        }))
        .send()
        .await
        .map_err(|e| format!("Tavily 请求失败: {e}"))?;
    let status = resp.status();
    if !status.is_success() {
        let body = resp.text().await.unwrap_or_default();
        return Err(format!("Tavily HTTP {}: {}", status.as_u16(), body.chars().take(140).collect::<String>()));
    }
    let val: serde_json::Value = resp.json().await.map_err(|e| e.to_string())?;
    Ok(val
        .get("results")
        .and_then(|v| v.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|it| {
                    let title = it.get("title")?.as_str()?.trim().to_string();
                    let url = it.get("url")?.as_str()?.trim().to_string();
                    let snippet = it.get("content").and_then(|v| v.as_str()).unwrap_or("").trim().to_string();
                    Some(SearchResultItem { title, url, snippet, engine_id: "tavily".into() })
                })
                .collect()
        })
        .unwrap_or_default())
}

/// Real Perplexity Sonar API (`POST https://api.perplexity.ai/chat/completions`).
pub async fn search_perplexity(query: &str, api_key: &str) -> Result<Vec<SearchResultItem>, String> {
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(18))
        .build()
        .unwrap_or_default();
    let resp = client
        .post("https://api.perplexity.ai/chat/completions")
        .bearer_auth(api_key.trim())
        .json(&serde_json::json!({
            "model": "sonar",
            "messages": [{ "role": "user", "content": query }]
        }))
        .send()
        .await
        .map_err(|e| format!("Perplexity 请求失败: {e}"))?;
    let status = resp.status();
    if !status.is_success() {
        let body = resp.text().await.unwrap_or_default();
        return Err(format!("Perplexity HTTP {}: {}", status.as_u16(), body.chars().take(140).collect::<String>()));
    }
    let val: serde_json::Value = resp.json().await.map_err(|e| e.to_string())?;
    let answer = val
        .pointer("/choices/0/message/content")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    let mut items = Vec::new();
    if let Some(cites) = val.get("citations").and_then(|v| v.as_array()) {
        for (i, c) in cites.iter().take(6).enumerate() {
            if let Some(url) = c.as_str() {
                items.push(SearchResultItem {
                    title: format!("Perplexity Source #{}", i + 1),
                    url: url.to_string(),
                    snippet: if i == 0 { answer.chars().take(360).collect() } else { String::new() },
                    engine_id: "perplexity".into(),
                });
            }
        }
    }
    if items.is_empty() && !answer.is_empty() {
        items.push(SearchResultItem {
            title: "Perplexity Sonar Summary".into(),
            url: "https://www.perplexity.ai".into(),
            snippet: answer.chars().take(500).collect(),
            engine_id: "perplexity".into(),
        });
    }
    Ok(items)
}

/// Real Brave Search API (`GET https://api.search.brave.com/res/v1/web/search`).
pub async fn search_brave_api(query: &str, api_key: &str) -> Result<Vec<SearchResultItem>, String> {
    let url = format!(
        "https://api.search.brave.com/res/v1/web/search?q={}&count=6",
        rfc3986_encode(query.trim())
    );
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(12))
        .build()
        .unwrap_or_default();
    let resp = client
        .get(&url)
        .header("X-Subscription-Token", api_key.trim())
        .header("Accept", "application/json")
        .send()
        .await
        .map_err(|e| format!("Brave Search API 请求失败: {e}"))?;
    let status = resp.status();
    if !status.is_success() {
        let body = resp.text().await.unwrap_or_default();
        return Err(format!("Brave API HTTP {}: {}", status.as_u16(), body.chars().take(140).collect::<String>()));
    }
    let val: serde_json::Value = resp.json().await.map_err(|e| e.to_string())?;
    Ok(val
        .pointer("/web/results")
        .and_then(|v| v.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|it| {
                    let title = it.get("title")?.as_str()?.trim().to_string();
                    let url = it.get("url")?.as_str()?.trim().to_string();
                    let snippet = it.get("description").and_then(|v| v.as_str()).unwrap_or("").trim().to_string();
                    Some(SearchResultItem { title, url, snippet, engine_id: "brave_api".into() })
                })
                .collect()
        })
        .unwrap_or_default())
}

/// Real SearXNG JSON search (`GET {base_url}/search?q={query}&format=json`).
pub async fn search_searxng(query: &str, base_url: &str) -> Result<Vec<SearchResultItem>, String> {
    let base = base_url.trim().trim_end_matches('/');
    if base.is_empty() {
        return Err("未配置 SearXNG 地址".into());
    }
    let url = format!("{base}/search?q={}&format=json", rfc3986_encode(query.trim()));
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(10))
        .build()
        .unwrap_or_default();
    let resp = client
        .get(&url)
        .send()
        .await
        .map_err(|e| format!("SearXNG 不可达: {e}"))?;
    let status = resp.status();
    if !status.is_success() {
        return Err(format!("SearXNG HTTP {}", status.as_u16()));
    }
    let val: serde_json::Value = resp.json().await.map_err(|e| e.to_string())?;
    Ok(val
        .get("results")
        .and_then(|v| v.as_array())
        .map(|arr| {
            arr.iter()
                .take(8)
                .filter_map(|it| {
                    let title = it.get("title")?.as_str()?.trim().to_string();
                    let url = it.get("url")?.as_str()?.trim().to_string();
                    let snippet = it.get("content").and_then(|v| v.as_str()).unwrap_or("").trim().to_string();
                    Some(SearchResultItem { title, url, snippet, engine_id: "searxng".into() })
                })
                .collect()
        })
        .unwrap_or_default())
}

/// Fast zero-key HTTP fallback search (DuckDuckGo HTML / Wikipedia OpenSearch) when hidden WebView2
/// is blocked or returns empty results.
pub async fn search_http_fallback(engine_id: &str, query: &str) -> Vec<SearchResultItem> {
    let client = reqwest::Client::builder()
        .timeout(std::time::Duration::from_secs(8))
        .user_agent("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36")
        .build()
        .unwrap_or_default();
    let encoded = rfc3986_encode(query.trim());

    // Try DuckDuckGo HTML endpoint first (lightweight, JS-free)
    if matches!(engine_id, "duckduckgo" | "bing" | "google" | "brave") {
        let ddg_url = format!("https://html.duckduckgo.com/html/?q={encoded}");
        if let Ok(resp) = client.get(&ddg_url).send().await {
            if resp.status().is_success() {
                if let Ok(html) = resp.text().await {
                    let parsed = parse_ddg_html_results(&html, engine_id);
                    if !parsed.is_empty() {
                        return parsed;
                    }
                }
            }
        }
    }

    // Secondary zero-key fallback: Wikipedia OpenSearch JSON API (works reliably for zh & en)
    let wiki_host = if query.chars().any(|c| matches!(c as u32, 0x4E00..=0x9FFF)) {
        "zh.wikipedia.org"
    } else {
        "en.wikipedia.org"
    };
    let wiki_url = format!(
        "https://{wiki_host}/w/api.php?action=opensearch&search={encoded}&limit=5&namespace=0&format=json"
    );
    if let Ok(resp) = client.get(&wiki_url).send().await {
        if resp.status().is_success() {
            if let Ok(val) = resp.json::<serde_json::Value>().await {
                let titles = val.get(1).and_then(|v| v.as_array());
                let descs = val.get(2).and_then(|v| v.as_array());
                let urls = val.get(3).and_then(|v| v.as_array());
                if let (Some(ts), Some(us)) = (titles, urls) {
                    let mut out = Vec::new();
                    for i in 0..ts.len().min(us.len()) {
                        let title = ts[i].as_str().unwrap_or("").trim().to_string();
                        let url = us[i].as_str().unwrap_or("").trim().to_string();
                        let snippet = descs
                            .and_then(|d| d.get(i))
                            .and_then(|v| v.as_str())
                            .unwrap_or("")
                            .trim()
                            .to_string();
                        if !title.is_empty() && !url.is_empty() {
                            out.push(SearchResultItem {
                                title,
                                url,
                                snippet,
                                engine_id: engine_id.to_string(),
                            });
                        }
                    }
                    if !out.is_empty() {
                        return out;
                    }
                }
            }
        }
    }
    Vec::new()
}

fn strip_html_tags(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut in_tag = false;
    for ch in s.chars() {
        match ch {
            '<' => in_tag = true,
            '>' => in_tag = false,
            _ if !in_tag => out.push(ch),
            _ => {}
        }
    }
    out.replace("&amp;", "&")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

fn parse_ddg_html_results(html: &str, engine_id: &str) -> Vec<SearchResultItem> {
    let mut out = Vec::new();
    for chunk in html.split("class=\"result__a\"").skip(1).take(6) {
        let href = chunk
            .split("href=\"")
            .nth(1)
            .and_then(|s| s.split('"').next())
            .unwrap_or("")
            .trim();
        let title_raw = chunk
            .split('>')
            .nth(1)
            .and_then(|s| s.split("</a>").next())
            .unwrap_or("");
        let snippet_raw = chunk
            .split("class=\"result__snippet\"")
            .nth(1)
            .and_then(|s| s.split('>').nth(1))
            .and_then(|s| s.split("</").next())
            .unwrap_or("");
        let title = strip_html_tags(title_raw);
        let snippet = strip_html_tags(snippet_raw);
        if !title.is_empty() && href.starts_with("http") {
            out.push(SearchResultItem {
                title,
                url: href.to_string(),
                snippet,
                engine_id: engine_id.to_string(),
            });
        }
    }
    out
}

/// Encodes mono 16-bit signed PCM samples into a valid RIFF WAVE byte buffer.
pub fn encode_pcm16_wav(samples: &[i16], sample_rate_hz: u32) -> Vec<u8> {
    let data_bytes = (samples.len() * 2) as u32;
    let riff_size = 36 + data_bytes;
    let byte_rate = sample_rate_hz * 2;
    let mut out = Vec::with_capacity(44 + data_bytes as usize);
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&riff_size.to_le_bytes());
    out.extend_from_slice(b"WAVE");
    out.extend_from_slice(b"fmt ");
    out.extend_from_slice(&16u32.to_le_bytes()); // PCM chunk size
    out.extend_from_slice(&1u16.to_le_bytes()); // PCM format
    out.extend_from_slice(&1u16.to_le_bytes()); // mono
    out.extend_from_slice(&sample_rate_hz.to_le_bytes());
    out.extend_from_slice(&byte_rate.to_le_bytes());
    out.extend_from_slice(&2u16.to_le_bytes()); // block align
    out.extend_from_slice(&16u16.to_le_bytes()); // bits per sample
    out.extend_from_slice(b"data");
    out.extend_from_slice(&data_bytes.to_le_bytes());
    for s in samples {
        out.extend_from_slice(&s.to_le_bytes());
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn all_nine_search_engines_expose_non_empty_extract_scripts() {
        for id in [
            "bing", "google", "baidu", "duckduckgo", "brave", "so360", "wechat", "zhihu", "toutiao",
        ] {
            let js = extract_script_for_engine(id);
            assert!(js.contains(id));
        }
    }

    #[test]
    fn encodes_valid_16khz_pcm16_wav_header() {
        let wav = encode_pcm16_wav(&[0, 1200, -1200, 0], 16_000);
        assert_eq!(&wav[0..4], b"RIFF");
        assert_eq!(&wav[8..12], b"WAVE");
        assert_eq!(wav.len(), 44 + 8);
    }
}
