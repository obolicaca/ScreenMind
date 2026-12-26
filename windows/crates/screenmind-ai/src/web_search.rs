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
            "(() => Array.from(document.querySelectorAll('.result')).slice(0,8).map(el => ({title: el.querySelector('.result__title a')?.innerText||'', url: el.querySelector('.result__title a')?.href||'', snippet: el.querySelector('.result__snippet')?.innerText||'', engineId:'duckduckgo'})).filter(r=>r.title&&r.url))()"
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
