//! Real WinRT `Windows.Media.Ocr` engine implementation (zero installer bloat).

use crate::{OcrError, OcrResult, OcrTextBlock};
use std::io::Cursor;
use std::time::Instant;

#[cfg(windows)]
struct RoInitGuard {
    should_uninit: bool,
}

#[cfg(windows)]
impl RoInitGuard {
    fn new_multithreaded() -> Self {
        use windows::Win32::System::WinRT::{RoInitialize, RO_INIT_MULTITHREADED};
        let ok = unsafe { RoInitialize(RO_INIT_MULTITHREADED).is_ok() };
        Self { should_uninit: ok }
    }
}

#[cfg(windows)]
impl Drop for RoInitGuard {
    fn drop(&mut self) {
        if self.should_uninit {
            unsafe { windows::Win32::System::WinRT::RoUninitialize() };
        }
    }
}

/// Lists BCP-47 language tags installed for `Windows.Media.Ocr`.
#[cfg(windows)]
pub fn list_installed_ocr_languages() -> Vec<String> {
    use windows::Media::Ocr::OcrEngine;
    let _ro = RoInitGuard::new_multithreaded();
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

#[cfg(windows)]
fn recognize_tile_windows_ocr(
    engine: &windows::Media::Ocr::OcrEngine,
    rgba: &[u8],
    full_w: u32,
    full_h: u32,
    tile_x: u32,
    tile_y: u32,
    tile_w: u32,
    tile_h: u32,
) -> Result<Vec<OcrTextBlock>, OcrError> {
    use windows::Graphics::Imaging::{BitmapPixelFormat, SoftwareBitmap};
    use windows::Storage::Streams::DataWriter;

    let tile_bytes = (tile_w as usize)
        .checked_mul(tile_h as usize)
        .and_then(|n| n.checked_mul(4))
        .ok_or_else(|| OcrError::ImageDecode("tile dimensions overflow".into()))?;
    let mut bgra = Vec::with_capacity(tile_bytes);
    if tile_x == 0 && tile_y == 0 && tile_w == full_w && tile_h == full_h {
        for px in rgba.chunks_exact(4) {
            bgra.extend_from_slice(&[px[2], px[1], px[0], px[3]]);
        }
    } else {
        for row in tile_y..(tile_y + tile_h) {
            let row_start = ((row as usize) * (full_w as usize) + (tile_x as usize)) * 4;
            let row_end = row_start + (tile_w as usize) * 4;
            for px in rgba[row_start..row_end].chunks_exact(4) {
                bgra.extend_from_slice(&[px[2], px[1], px[0], px[3]]);
            }
        }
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
        tile_w as i32,
        tile_h as i32,
    )
    .map_err(|e| OcrError::ImageDecode(e.to_string()))?;

    let result = engine
        .RecognizeAsync(&bitmap)
        .map_err(|e| OcrError::Unavailable(e.to_string()))?
        .get()
        .map_err(|e| OcrError::Unavailable(e.to_string()))?;

    let lines = result
        .Lines()
        .map_err(|e| OcrError::Unavailable(e.to_string()))?;
    let inv_w = 1.0 / full_w as f32;
    let inv_h = 1.0 / full_h as f32;
    let mut blocks = Vec::new();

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
                ((tile_x as f32 + min_x) * inv_w).clamp(0.0, 1.0),
                ((tile_y as f32 + min_y) * inv_h).clamp(0.0, 1.0),
                ((max_x - min_x) * inv_w).clamp(0.0, 1.0),
                ((max_y - min_y) * inv_h).clamp(0.0, 1.0),
            )
        } else {
            (0.0, 0.0, 0.0, 0.0)
        };
        blocks.push(OcrTextBlock {
            text,
            confidence: 0.95,
            x: bx,
            y: by,
            width: bw,
            height: bh,
        });
    }
    Ok(blocks)
}

/// Computes overlapping tile ranges `[start, len)` along one axis so oversized stitched images
/// stay within `Windows.Media.Ocr`'s `MaxImageDimension` without hard failure.
pub(crate) fn compute_ocr_tile_ranges(total: u32, max_dim: u32, overlap: u32) -> Vec<(u32, u32)> {
    let limit = max_dim.max(64);
    if total <= limit {
        return vec![(0, total)];
    }
    let ov = overlap.min(limit / 4);
    let step = (limit - ov).max(1);
    let mut ranges = Vec::new();
    let mut start = 0u32;
    while start < total {
        let len = (total - start).min(limit);
        ranges.push((start, len));
        if start + len >= total {
            break;
        }
        start = start.saturating_add(step);
    }
    ranges
}

/// Runs `Windows.Media.Ocr` on RGBA8 pixels.
/// Oversized stitched images (> `MaxImageDimension`) are automatically tiled and merged.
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
    use windows::Media::Ocr::OcrEngine;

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
    // Keep `_ro` alive until AFTER all WinRT objects drop.
    let _ro = RoInitGuard::new_multithreaded();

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

    let max_dim = OcrEngine::MaxImageDimension().unwrap_or(4096).max(64);
    let x_tiles = compute_ocr_tile_ranges(width, max_dim, 64);
    let y_tiles = compute_ocr_tile_ranges(height, max_dim, 64);
    let is_tiled = x_tiles.len() > 1 || y_tiles.len() > 1;

    let mut blocks: Vec<OcrTextBlock> = Vec::new();
    let mut lines_text: Vec<String> = Vec::new();

    for &(ty, th) in &y_tiles {
        for &(tx, tw) in &x_tiles {
            let tile_blocks =
                recognize_tile_windows_ocr(&engine, rgba, width, height, tx, ty, tw, th)?;
            for blk in tile_blocks {
                if is_tiled {
                    let y_tol = 48.0 / height.max(1) as f32;
                    let x_tol = 48.0 / width.max(1) as f32;
                    let is_dup = blocks.iter().any(|prev| {
                        prev.text == blk.text
                            && (prev.y - blk.y).abs() <= y_tol
                            && (prev.x - blk.x).abs() <= x_tol
                    });
                    if is_dup {
                        continue;
                    }
                }
                lines_text.push(blk.text.clone());
                blocks.push(blk);
            }
        }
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
    let cap = (info.width as usize)
        .checked_mul(info.height as usize)
        .and_then(|n| n.checked_mul(4))
        .ok_or_else(|| OcrError::ImageDecode("PNG image dimensions overflow".into()))?;
    let rgba = match info.color_type {
        png::ColorType::Rgba => raw.to_vec(),
        png::ColorType::Rgb => {
            let mut v = Vec::with_capacity(cap);
            for c in raw.chunks_exact(3) {
                v.extend_from_slice(&[c[0], c[1], c[2], 255]);
            }
            v
        }
        png::ColorType::GrayscaleAlpha => {
            let mut v = Vec::with_capacity(cap);
            for c in raw.chunks_exact(2) {
                v.extend_from_slice(&[c[0], c[0], c[0], c[1]]);
            }
            v
        }
        png::ColorType::Grayscale => {
            let mut v = Vec::with_capacity(cap);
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

    #[test]
    fn tile_ranges_cover_oversized_dimensions_with_overlap() {
        assert_eq!(compute_ocr_tile_ranges(500, 1000, 64), vec![(0, 500)]);
        let tiles = compute_ocr_tile_ranges(2500, 1000, 80);
        assert_eq!(tiles.first().unwrap().0, 0);
        assert_eq!(tiles.last().unwrap().0 + tiles.last().unwrap().1, 2500);
        assert!(tiles.len() >= 3);
        for w in tiles.windows(2) {
            assert!(w[1].0 < w[0].0 + w[0].1, "adjacent tiles must overlap");
            assert!(w[1].0 > w[0].0, "tile start must advance monotonically");
        }
    }

    #[cfg(windows)]
    #[test]
    fn windows_ocr_handles_oversized_tall_image_via_tiling() {
        // 64 x 4200 exceeds typical WinRT OcrEngine::MaxImageDimension and must succeed via tiling
        let white = vec![255u8; 64 * 4200 * 4];
        let res = recognize_rgba_windows_ocr(&white, 64, 4200, None).unwrap();
        assert_eq!(res.engine_used, "windows_media_ocr");
    }
}
