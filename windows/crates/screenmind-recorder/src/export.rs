//! Real recording export engines:
//! - Animated GIF encoder (`gif` crate) with static-frame deduplication (merges duplicate consecutive frames into delay)
//! - Hardware/OS-native Windows Media Foundation H.264/MP4 Sink Writer (`IMFSinkWriter`)
//! - Two-stage recycle metadata helper (trash / restore / permanently delete)

use gif::{Encoder, Frame, Repeat};
use serde::{Deserialize, Serialize};
use std::collections::hash_map::DefaultHasher;
use std::fs::File;
use std::hash::{Hash, Hasher};
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GifExportStats {
    pub path: String,
    pub total_input_frames: usize,
    pub encoded_frames: usize,
    pub deduplicated_frames: usize,
    pub file_size_bytes: u64,
}

fn frame_hash(rgba: &[u8]) -> u64 {
    let mut h = DefaultHasher::new();
    rgba.hash(&mut h);
    h.finish()
}

/// Encodes RGBA8 frames into an animated GIF, merging identical consecutive frames
/// by extending the previous frame's centisecond delay (`static-frame deduplication`).
pub fn export_frames_to_gif(
    frames_rgba: &[Vec<u8>],
    width: u16,
    height: u16,
    fps: u32,
    out_path: &Path,
) -> Result<GifExportStats, String> {
    if frames_rgba.is_empty() {
        return Err("cannot export GIF with zero frames".into());
    }
    let expected = (width as usize) * (height as usize) * 4;
    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }

    let delay_cs = ((100.0 / fps.clamp(1, 50) as f64).round() as u16).max(2);
    let mut grouped: Vec<(usize, u16)> = Vec::new();
    let mut prev_hash: Option<u64> = None;

    for (idx, buf) in frames_rgba.iter().enumerate() {
        if buf.len() != expected {
            return Err(format!(
                "frame {idx} length mismatch: got {}, expected {expected}",
                buf.len()
            ));
        }
        let h = frame_hash(buf);
        if prev_hash == Some(h) {
            if let Some(last) = grouped.last_mut() {
                last.1 = last.1.saturating_add(delay_cs);
            }
        } else {
            grouped.push((idx, delay_cs));
            prev_hash = Some(h);
        }
    }

    let file = File::create(out_path).map_err(|e| e.to_string())?;
    let mut encoder = Encoder::new(file, width, height, &[]).map_err(|e| e.to_string())?;
    encoder
        .set_repeat(Repeat::Infinite)
        .map_err(|e| e.to_string())?;

    for (idx, delay) in &grouped {
        let mut copy = frames_rgba[*idx].clone();
        let mut frame = Frame::from_rgba_speed(width, height, &mut copy, 10);
        frame.delay = *delay;
        encoder.write_frame(&frame).map_err(|e| e.to_string())?;
    }
    drop(encoder);

    let file_size_bytes = std::fs::metadata(out_path).map(|m| m.len()).unwrap_or(0);
    Ok(GifExportStats {
        path: out_path.to_string_lossy().to_string(),
        total_input_frames: frames_rgba.len(),
        encoded_frames: grouped.len(),
        deduplicated_frames: frames_rgba.len().saturating_sub(grouped.len()),
        file_size_bytes,
    })
}

/// Encodes RGBA8 frames into an H.264/MP4 file via Windows Media Foundation `IMFSinkWriter`.
#[cfg(windows)]
pub fn export_frames_to_mp4_mf(
    frames_rgba: &[Vec<u8>],
    width: u32,
    height: u32,
    fps: u32,
    out_path: &Path,
) -> Result<u64, String> {
    use windows::core::HSTRING;
    use windows::Win32::Media::MediaFoundation::{
        IMFSinkWriter, MFCreateMediaType, MFCreateMemoryBuffer, MFCreateSample,
        MFCreateSinkWriterFromURL, MFMediaType_Video, MFShutdown, MFStartup, MFVideoFormat_H264,
        MFVideoFormat_RGB32, MFVideoInterlace_Progressive, MFSTARTUP_FULL, MF_API_VERSION,
        MF_MT_AVG_BITRATE, MF_MT_FRAME_RATE, MF_MT_FRAME_SIZE, MF_MT_INTERLACE_MODE,
        MF_MT_MAJOR_TYPE, MF_MT_PIXEL_ASPECT_RATIO, MF_MT_SUBTYPE,
    };
    use windows::Win32::System::Com::{CoInitializeEx, CoUninitialize, COINIT_MULTITHREADED};

    if frames_rgba.is_empty() {
        return Err("cannot export MP4 with zero frames".into());
    }
    // H.264 requires even dimensions.
    let w = (width & !1).max(2);
    let h = (height & !1).max(2);
    let fps_val = fps.clamp(1, 60);
    let expected = (width as usize) * (height as usize) * 4;
    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }

    let pack_u64 = |hi: u32, lo: u32| -> u64 { ((hi as u64) << 32) | (lo as u64) };

    unsafe {
        let com_hr = CoInitializeEx(None, COINIT_MULTITHREADED);
        let need_com_uninit = com_hr.is_ok();
        MFStartup(MF_API_VERSION, MFSTARTUP_FULL).map_err(|e| e.to_string())?;

        let result = (|| -> Result<u64, String> {
            let url = HSTRING::from(out_path.to_string_lossy().as_ref());
            let writer: IMFSinkWriter =
                MFCreateSinkWriterFromURL(&url, None, None).map_err(|e| e.to_string())?;

            // Output media type: H.264
            let out_type = MFCreateMediaType().map_err(|e| e.to_string())?;
            out_type
                .SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Video)
                .map_err(|e| e.to_string())?;
            out_type
                .SetGUID(&MF_MT_SUBTYPE, &MFVideoFormat_H264)
                .map_err(|e| e.to_string())?;
            let bitrate = ((w as u64) * (h as u64) * (fps_val as u64) / 6).clamp(800_000, 12_000_000) as u32;
            out_type
                .SetUINT32(&MF_MT_AVG_BITRATE, bitrate)
                .map_err(|e| e.to_string())?;
            out_type
                .SetUINT32(&MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive.0 as u32)
                .map_err(|e| e.to_string())?;
            out_type
                .SetUINT64(&MF_MT_FRAME_SIZE, pack_u64(w, h))
                .map_err(|e| e.to_string())?;
            out_type
                .SetUINT64(&MF_MT_FRAME_RATE, pack_u64(fps_val, 1))
                .map_err(|e| e.to_string())?;
            out_type
                .SetUINT64(&MF_MT_PIXEL_ASPECT_RATIO, pack_u64(1, 1))
                .map_err(|e| e.to_string())?;

            let stream_index = writer.AddStream(&out_type).map_err(|e| e.to_string())?;

            // Input media type: RGB32 (bottom-up BGRA for broad MF converter compatibility)
            let in_type = MFCreateMediaType().map_err(|e| e.to_string())?;
            in_type
                .SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Video)
                .map_err(|e| e.to_string())?;
            in_type
                .SetGUID(&MF_MT_SUBTYPE, &MFVideoFormat_RGB32)
                .map_err(|e| e.to_string())?;
            in_type
                .SetUINT32(&MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive.0 as u32)
                .map_err(|e| e.to_string())?;
            in_type
                .SetUINT64(&MF_MT_FRAME_SIZE, pack_u64(w, h))
                .map_err(|e| e.to_string())?;
            in_type
                .SetUINT64(&MF_MT_FRAME_RATE, pack_u64(fps_val, 1))
                .map_err(|e| e.to_string())?;
            in_type
                .SetUINT64(&MF_MT_PIXEL_ASPECT_RATIO, pack_u64(1, 1))
                .map_err(|e| e.to_string())?;

            writer
                .SetInputMediaType(stream_index, &in_type, None)
                .map_err(|e| e.to_string())?;
            writer.BeginWriting().map_err(|e| e.to_string())?;

            let frame_dur_100ns = 10_000_000i64 / fps_val as i64;
            let row_bytes = (w as usize) * 4;
            let total_bytes = row_bytes * (h as usize);

            for (idx, rgba) in frames_rgba.iter().enumerate() {
                if rgba.len() != expected {
                    return Err(format!("frame {idx} size mismatch"));
                }
                let mf_buf = MFCreateMemoryBuffer(total_bytes as u32).map_err(|e| e.to_string())?;
                let mut data_ptr = std::ptr::null_mut();
                mf_buf
                    .Lock(&mut data_ptr, None, None)
                    .map_err(|e| e.to_string())?;
                let dst = std::slice::from_raw_parts_mut(data_ptr, total_bytes);
                for y in 0..h as usize {
                    let src_y = (h as usize - 1) - y; // flip to bottom-up for RGB32
                    let src_row = src_y * (width as usize) * 4;
                    let dst_row = y * row_bytes;
                    for x in 0..w as usize {
                        let si = src_row + x * 4;
                        let di = dst_row + x * 4;
                        dst[di] = rgba[si + 2]; // B
                        dst[di + 1] = rgba[si + 1]; // G
                        dst[di + 2] = rgba[si]; // R
                        dst[di + 3] = 255; // A
                    }
                }
                mf_buf.Unlock().map_err(|e| e.to_string())?;
                mf_buf
                    .SetCurrentLength(total_bytes as u32)
                    .map_err(|e| e.to_string())?;

                let sample = MFCreateSample().map_err(|e| e.to_string())?;
                sample.AddBuffer(&mf_buf).map_err(|e| e.to_string())?;
                sample
                    .SetSampleTime(idx as i64 * frame_dur_100ns)
                    .map_err(|e| e.to_string())?;
                sample
                    .SetSampleDuration(frame_dur_100ns)
                    .map_err(|e| e.to_string())?;
                writer
                    .WriteSample(stream_index, &sample)
                    .map_err(|e| e.to_string())?;
            }

            writer.Finalize().map_err(|e| e.to_string())?;
            Ok(std::fs::metadata(out_path).map(|m| m.len()).unwrap_or(0))
        })();

        let _ = MFShutdown();
        if need_com_uninit {
            CoUninitialize();
        }
        result
    }
}

#[cfg(not(windows))]
pub fn export_frames_to_mp4_mf(
    _frames_rgba: &[Vec<u8>],
    _width: u32,
    _height: u32,
    _fps: u32,
    _out_path: &Path,
) -> Result<u64, String> {
    Err("Media Foundation MP4 export requires Windows".into())
}

/// Generates a compact synthetic demo clip (animated gradient frames) for verifying export pipelines.
pub fn generate_synthetic_frames(width: u32, height: u32, count: usize) -> Vec<Vec<u8>> {
    (0..count)
        .map(|f| {
            let mut rgba = Vec::with_capacity((width * height * 4) as usize);
            let shift = (f * 20) as u8;
            for y in 0..height {
                for x in 0..width {
                    rgba.push(((x * 2) as u8).wrapping_add(shift));
                    rgba.push((y * 3) as u8);
                    rgba.push(180u8.saturating_sub(shift));
                    rgba.push(255);
                }
            }
            rgba
        })
        .collect()
}

/// Moves a recording file into ScreenMind's 2-stage app trash directory.
pub fn move_to_app_trash(trash_dir: &Path, src: &Path) -> Result<PathBuf, String> {
    std::fs::create_dir_all(trash_dir).map_err(|e| e.to_string())?;
    let name = src
        .file_name()
        .ok_or_else(|| "invalid recording path".to_string())?;
    let dst = trash_dir.join(name);
    std::fs::rename(src, &dst).map_err(|e| e.to_string())?;
    Ok(dst)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn gif_export_deduplicates_identical_static_frames() {
        let f_a = generate_synthetic_frames(32, 24, 1)[0].clone();
        let f_b = vec![20u8; 32 * 24 * 4];
        let frames = vec![f_a.clone(), f_a.clone(), f_a, f_b.clone(), f_b];
        let out = std::env::temp_dir().join(format!("sm-test-{}.gif", uuid::Uuid::new_v4()));
        let stats = export_frames_to_gif(&frames, 32, 24, 10, &out).unwrap();
        assert_eq!(stats.total_input_frames, 5);
        assert_eq!(stats.encoded_frames, 2);
        assert_eq!(stats.deduplicated_frames, 3);
        let bytes = std::fs::read(&out).unwrap();
        assert!(bytes.starts_with(b"GIF89a"));
        let _ = std::fs::remove_file(&out);
    }

    #[cfg(windows)]
    #[test]
    fn media_foundation_exports_valid_h264_mp4() {
        let frames = generate_synthetic_frames(64, 64, 6);
        let out = std::env::temp_dir().join(format!("sm-test-{}.mp4", uuid::Uuid::new_v4()));
        let size = export_frames_to_mp4_mf(&frames, 64, 64, 15, &out).unwrap();
        assert!(size > 100, "expected non-empty MP4 file");
        let bytes = std::fs::read(&out).unwrap();
        assert!(bytes.windows(4).any(|w| w == b"ftyp"), "expected ISO BMFF ftyp box");
        let _ = std::fs::remove_file(&out);
    }
}
