//! Real WinRT `Windows.Media.Ocr` engine implementation (zero installer bloat).

use crate::{OcrError, OcrResult, OcrTextBlock};
use std::io::Cursor;
use std::time::Instant;

/// Lists BCP-47 language tags installed for `Windows.Media.Ocr`.
#[cfg(windows)]
pub fn list_installed_ocr_languages() -> Vec<String> {
    use windows::Media::Ocr::OcrEngine;
    use windows::Win32::System::WinRT::{RoInitialize, RO_INIT_MULTITHREADED};
    unsafe {
        let _ = RoInitialize(RO_INIT_MULTITHREADED);
    }
    let Ok(langs) = OcrEngine::AvailableRecognizerLanguages() else {
        return Vec::new();
    };
    let count = langs.Size().unwrap_or(0);
    let mut out = Vec::with_capacity(count as usize);
    for i in 0..count {
        if let Ok(lang) = langs.GetAt(i) {
            if let Ok(tag) = lang.LanguageTag() {
                out.push(tag.to_string_lossy());
            }
        }
    }
    out
}

#[cfg(not(windows))]
pub fn list_installed_ocr_languages() -> Vec<String> {
    Vec::new()
}

/// Runs `Windows.Media.Ocr` on RGBA8 pixels.
/// If `preferred_lang_tag` is empty or unavailable, falls back to user profile languages.
#[cfg(windows)]
pub fn recognize_rgba_windows_ocr(
    rgba: &[u8],
    width: u32,
    height: u32,
    preferred_lang_tag: Option<&str>,
) -> Result<OcrResult, OcrError> {
    use windows::core::HSTRING;
    use windows::Globalization::Language;
    use windows::Graphics::Imaging::{BitmapPixelFormat, SoftwareBitmap};
    use windows::Media::Ocr::OcrEngine;
    use windows::Storage::Streams::DataWriter;
    use windows::Win32::System::WinRT::{RoInitialize, RO_INIT_MULTITHREADED};

    let expected = (width as usize)
        .checked_mul(height as usize)
        .and_then(|n| n.checked_mul(4))
        .ok_or_else(|| OcrError::ImageDecode("image dimensions overflow".into()))?;
    if rgba.len() != expected || width == 0 || height == 0 {
        return Err(OcrError::ImageDecode(format!(
            "invalid RGBA buffer: len={}, size={width}x{height}",
            rgba.len()
        )));
    }

    let start = Instant::now();
    unsafe {
        let _ = RoInitialize(RO_INIT_MULTITHREADED);
    }

    let engine = if let Some(tag) = preferred_lang_tag.map(str::trim).filter(|s| !s.is_empty()) {
        let lang = Language::CreateLanguage(&HSTRING::from(tag)).ok();
        if let Some(l) = lang {
            OcrEngine::TryCreateFromLanguage(&l)
                .ok()
                .or_else(|| OcrEngine::TryCreateFromUserProfileLanguages().ok())
        } else {
            OcrEngine::TryCreateFromUserProfileLanguages().ok()
        }
    } else {
        OcrEngine::TryCreateFromUserProfileLanguages().ok()
    }
    .ok_or_else(|| {
        OcrError::Unavailable("Windows.Media.Ocr has no usable language pack installed".into())
    })?;

    let max_dim = OcrEngine::MaxImageDimension().unwrap_or(4096);
    if width > max_dim || height > max_dim {
        return Err(OcrError::ImageDecode(format!(
            "image {width}x{height} exceeds Windows.Media.Ocr limit ({max_dim})"
        )));
    }

    // Convert RGBA8 -> BGRA8 for Windows.Media.Ocr compatibility.
    let mut bgra = Vec::with_capacity(rgba.len());
    for px in rgba.chunks_exact(4) {
        bgra.extend_from_slice(&[px[2], px[1], px[0], px[3]]);
    }

    let writer = DataWriter::new().map_err(|e| OcrError::Unavailable(e.to_string()))?;
    writer
        .WriteBytes(&bgra)
        .map_err(|e| OcrError::Unavailable(e.to_string()))?;
    let buffer = writer
        .DetachBuffer()
        .map_err(|e| OcrError::Unavailable(e.to_string()))?;
    let bitmap = SoftwareBitmap::CreateCopyFromBuffer(
        &buffer,
        BitmapPixelFormat::Bgra8,
        width as i32,
        height as i32,
    )
    .map_err(|e| OcrError::ImageDecode(e.to_string()))?;

    let result = engine
        .RecognizeAsync(&bitmap)
        .map_err(|e| OcrError::Unavailable(e.to_string()))?
        .get()
        .map_err(|e| OcrError::Unavailable(e.to_string()))?;

    let mut blocks = Vec::new();
    let mut lines_text = Vec::new();
    let lines = result
        .Lines()
        .map_err(|e| OcrError::Unavailable(e.to_string()))?;
    let inv_w = 1.0 / width as f32;
    let inv_h = 1.0 / height as f32;

    for i in 0..lines.Size().unwrap_or(0) {
        let Ok(line) = lines.GetAt(i) else { continue };
        let text = line.Text().map(|s| s.to_string_lossy()).unwrap_or_default();
        if text.is_empty() {
            continue;
        }
        let mut min_x = f32::MAX;
        let mut min_y = f32::MAX;
        let mut max_x = 0.0f32;
        let mut max_y = 0.0f32;
        if let Ok(words) = line.Words() {
            for j in 0..words.Size().unwrap_or(0) {
                if let Ok(w) = words.GetAt(j) {
                    if let Ok(r) = w.BoundingRect() {
                        min_x = min_x.min(r.X);
                        min_y = min_y.min(r.Y);
                        max_x = max_x.max(r.X + r.Width);
                        max_y = max_y.max(r.Y + r.Height);
                    }
                }
            }
        }
        let (bx, by, bw, bh) = if min_x < f32::MAX {
            (
                (min_x * inv_w).clamp(0.0, 1.0),
                (min_y * inv_h).clamp(0.0, 1.0),
                ((max_x - min_x) * inv_w).clamp(0.0, 1.0),
                ((max_y - min_y) * inv_h).clamp(0.0, 1.0),
            )
        } else {
            (0.0, 0.0, 0.0, 0.0)
        };
        lines_text.push(text.clone());
        blocks.push(OcrTextBlock {
            text,
            confidence: 0.95,
            x: bx,
            y: by,
            width: bw,
            height: bh,
        });
    }

    let lang_used = engine
        .RecognizerLanguage()
        .and_then(|l| l.LanguageTag())
        .map(|s| vec![s.to_string_lossy()])
        .unwrap_or_default();

    Ok(OcrResult {
        text: lines_text.join("\n"),
        blocks,
        detected_languages: lang_used,
        engine_used: "windows_media_ocr".into(),
        duration_ms: start.elapsed().as_millis() as u64,
    })
}

#[cfg(not(windows))]
pub fn recognize_rgba_windows_ocr(
    _rgba: &[u8],
    _width: u32,
    _height: u32,
    _preferred_lang_tag: Option<&str>,
) -> Result<OcrResult, OcrError> {
    Err(OcrError::Unavailable(
        "Windows.Media.Ocr is only available on Windows".into(),
    ))
}

/// Decodes PNG bytes and runs `Windows.Media.Ocr`.
pub fn recognize_png_bytes(
    png_bytes: &[u8],
    preferred_lang_tag: Option<&str>,
) -> Result<OcrResult, OcrError> {
    let mut decoder = png::Decoder::new(Cursor::new(png_bytes));
    decoder.set_transformations(png::Transformations::EXPAND | png::Transformations::STRIP_16);
    let mut reader = decoder
        .read_info()
        .map_err(|e| OcrError::ImageDecode(e.to_string()))?;
    let mut buf = vec![0u8; reader.output_buffer_size()];
    let info = reader
        .next_frame(&mut buf)
        .map_err(|e| OcrError::ImageDecode(e.to_string()))?;
    let raw = &buf[..info.buffer_size()];
    let rgba = match info.color_type {
        png::ColorType::Rgba => raw.to_vec(),
        png::ColorType::Rgb => {
            let mut v = Vec::with_capacity((info.width * info.height * 4) as usize);
            for c in raw.chunks_exact(3) {
                v.extend_from_slice(&[c[0], c[1], c[2], 255]);
            }
            v
        }
        png::ColorType::GrayscaleAlpha => {
            let mut v = Vec::with_capacity((info.width * info.height * 4) as usize);
            for c in raw.chunks_exact(2) {
                v.extend_from_slice(&[c[0], c[0], c[0], c[1]]);
            }
            v
        }
        png::ColorType::Grayscale => {
            let mut v = Vec::with_capacity((info.width * info.height * 4) as usize);
            for &g in raw {
                v.extend_from_slice(&[g, g, g, 255]);
            }
            v
        }
        other => return Err(OcrError::ImageDecode(format!("unsupported color type: {other:?}"))),
    };
    recognize_rgba_windows_ocr(&rgba, info.width, info.height, preferred_lang_tag)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(windows)]
    #[test]
    fn windows_ocr_lists_languages_and_handles_blank_image() {
        let langs = list_installed_ocr_languages();
        assert!(!langs.is_empty(), "expected at least one installed Windows OCR language");
        let white = vec![255u8; 64 * 32 * 4];
        let res = recognize_rgba_windows_ocr(&white, 64, 32, None).unwrap();
        assert_eq!(res.engine_used, "windows_media_ocr");
    }
}
