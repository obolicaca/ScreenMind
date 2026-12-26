//! Opt-in offline ONNX OCR model downloader with atomic `.part` swap,
//! cancellation support, progress callback, and mandatory SHA-256 verification.

use crate::{verify_sha256_hex, OcrError};
use futures_util::StreamExt;
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};

pub async fn download_and_verify_onnx_file<F>(
    url: &str,
    dest_path: &Path,
    expected_sha256: &str,
    cancel_flag: &AtomicBool,
    mut on_progress: F,
) -> Result<u64, OcrError>
where
    F: FnMut(u64, Option<u64>),
{
    if let Some(parent) = dest_path.parent() {
        std::fs::create_dir_all(parent)?;
    }
    let part_path = dest_path.with_extension("onnx.part");
    let client = reqwest::Client::new();
    let resp = client
        .get(url)
        .send()
        .await
        .map_err(|e| OcrError::Unavailable(e.to_string()))?;
    if !resp.status().is_success() {
        return Err(OcrError::Unavailable(format!(
            "HTTP {} while downloading model",
            resp.status()
        )));
    }
    let total = resp.content_length();
    let mut downloaded = Vec::new();
    let mut stream = resp.bytes_stream();
    while let Some(chunk) = stream.next().await {
        if cancel_flag.load(Ordering::Relaxed) {
            let _ = std::fs::remove_file(&part_path);
            return Err(OcrError::Unavailable("download cancelled".into()));
        }
        let bytes = chunk.map_err(|e| OcrError::Unavailable(e.to_string()))?;
        downloaded.extend_from_slice(&bytes);
        on_progress(downloaded.len() as u64, total);
    }

    verify_sha256_hex(&downloaded, expected_sha256)?;
    std::fs::write(&part_path, &downloaded)?;
    std::fs::rename(&part_path, dest_path)?;
    Ok(downloaded.len() as u64)
}

#[cfg(test)]
mod tests {
    use super::*;
    use sha2::{Digest, Sha256};
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    #[tokio::test]
    async fn downloads_verifies_sha256_and_renames_atomically() {
        let payload = b"mock-onnx-model-weights-v1".to_vec();
        let mut h = Sha256::new();
        h.update(&payload);
        let expected = format!("{:x}", h.finalize());

        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let p_clone = payload.clone();
        tokio::spawn(async move {
            let (mut sock, _) = listener.accept().await.unwrap();
            let mut buf = [0u8; 1024];
            let _ = sock.read(&mut buf).await;
            let header = format!(
                "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                p_clone.len()
            );
            let _ = sock.write_all(header.as_bytes()).await;
            let _ = sock.write_all(&p_clone).await;
        });

        let dest = std::env::temp_dir().join(format!(
            "sm-onnx-dl-{}.onnx",
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let cancel = AtomicBool::new(false);
        let mut max_seen = 0u64;
        let size = download_and_verify_onnx_file(
            &format!("http://{addr}/det.onnx"),
            &dest,
            &expected,
            &cancel,
            |cur, _| max_seen = max_seen.max(cur),
        )
        .await
        .unwrap();
        assert_eq!(size, payload.len() as u64);
        assert_eq!(max_seen, size);
        assert_eq!(std::fs::read(&dest).unwrap(), payload);
        let _ = std::fs::remove_file(&dest);
    }
}
