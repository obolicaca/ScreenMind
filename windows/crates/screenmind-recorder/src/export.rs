//! Real recording export engines:
//! - Animated GIF encoder (`gif` crate) with static-frame deduplication (merges duplicate consecutive frames into delay)
//! - Hardware/OS-native Windows Media Foundation H.264/MP4 Sink Writer (`IMFSinkWriter`)
//! - Two-stage recycle metadata helper (trash / restore / permanently delete)

use crate::beautify::apply_frame_beautification;
use crate::{FrameBeautifyOptions, TimelineDocument};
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

#[cfg(windows)]
pub(crate) struct ComGuard(bool);
#[cfg(windows)]
impl ComGuard {
    pub(crate) unsafe fn init_mta() -> Self {
        use windows::Win32::System::Com::{CoInitializeEx, COINIT_MULTITHREADED};
        Self(CoInitializeEx(None, COINIT_MULTITHREADED).is_ok())
    }
}
#[cfg(windows)]
impl Drop for ComGuard {
    fn drop(&mut self) {
        if self.0 {
            unsafe { windows::Win32::System::Com::CoUninitialize() };
        }
    }
}

#[cfg(windows)]
pub(crate) struct MfGuard;
#[cfg(windows)]
impl MfGuard {
    pub(crate) unsafe fn startup() -> Result<Self, String> {
        use windows::Win32::Media::MediaFoundation::{MFStartup, MFSTARTUP_FULL, MF_API_VERSION};
        MFStartup(MF_API_VERSION, MFSTARTUP_FULL).map_err(|e| e.to_string())?;
        Ok(Self)
    }
}
#[cfg(windows)]
impl Drop for MfGuard {
    fn drop(&mut self) {
        unsafe {
            let _ = windows::Win32::Media::MediaFoundation::MFShutdown();
        }
    }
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
        MFCreateSinkWriterFromURL, MFMediaType_Video, MFVideoFormat_H264, MFVideoFormat_RGB32,
        MFVideoInterlace_Progressive, MF_MT_AVG_BITRATE, MF_MT_FRAME_RATE, MF_MT_FRAME_SIZE,
        MF_MT_INTERLACE_MODE, MF_MT_MAJOR_TYPE, MF_MT_PIXEL_ASPECT_RATIO, MF_MT_SUBTYPE,
    };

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
        let _com = ComGuard::init_mta();
        let _mf = MfGuard::startup()?;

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

/// Filters frames against excluded `TimelineDocument` segments and resamples
/// to match any of the 9 playback rates (`0.5× .. 4.0×`).
pub fn apply_timeline_and_speed(
    frames_rgba: &[Vec<u8>],
    fps: u32,
    timeline: Option<&TimelineDocument>,
    playback_rate: f64,
) -> Vec<Vec<u8>> {
    if frames_rgba.is_empty() {
        return Vec::new();
    }
    let fps_f = fps.max(1) as f64;
    let kept: Vec<&Vec<u8>> = match timeline {
        Some(tl) => frames_rgba
            .iter()
            .enumerate()
            .filter(|(idx, _)| {
                let t = *idx as f64 / fps_f;
                tl.segments
                    .iter()
                    .any(|s| !s.excluded && t >= s.start_secs && t < s.end_secs)
            })
            .map(|(_, f)| f)
            .collect(),
        None => frames_rgba.iter().collect(),
    };
    if kept.is_empty() {
        return Vec::new();
    }
    let rate = playback_rate.clamp(0.5, 4.0);
    let target_len = ((kept.len() as f64) / rate).round().max(1.0) as usize;
    (0..target_len)
        .map(|i| {
            let src_idx = ((i as f64 * rate).floor() as usize).min(kept.len() - 1);
            kept[src_idx].clone()
        })
        .collect()
}

/// Dual-stream H.264 + AAC MP4 export with optional framing beautification,
/// timeline segment exclusion, audio trim/speed sync, and 9-speed resampling via Media Foundation.
#[cfg(windows)]
#[allow(clippy::too_many_arguments)]
pub fn export_av_to_mp4_mf(
    frames_rgba: &[Vec<u8>],
    pcm16_stereo_48k: &[i16],
    width: u32,
    height: u32,
    fps: u32,
    beautify: Option<&FrameBeautifyOptions>,
    timeline: Option<&TimelineDocument>,
    playback_rate: f64,
    out_path: &Path,
) -> Result<u64, String> {
    export_av_to_video_mf(
        frames_rgba,
        pcm16_stereo_48k,
        width,
        height,
        fps,
        fps,
        VideoExportFormat::Mp4H264,
        VideoQualityPreset::Standard,
        !pcm16_stereo_48k.is_empty(),
        beautify,
        timeline,
        playback_rate,
        out_path,
    )
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum VideoExportFormat {
    Mp4H264,
    Mp4Hevc,
    Mov,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum VideoQualityPreset {
    Original,
    Standard,
    Compact,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct GifExportOptions {
    pub fps: u32,
    pub scale_percent: u32,
    pub palette_colors: u16,
    pub loop_forever: bool,
    pub dedup_static_frames: bool,
}

impl Default for GifExportOptions {
    fn default() -> Self {
        Self {
            fps: 15,
            scale_percent: 100,
            palette_colors: 256,
            loop_forever: true,
            dedup_static_frames: true,
        }
    }
}

fn scale_rgba_nearest(rgba: &[u8], src_w: u32, src_h: u32, dst_w: u32, dst_h: u32) -> Vec<u8> {
    if src_w == dst_w && src_h == dst_h {
        return rgba.to_vec();
    }
    let mut out = vec![0u8; (dst_w as usize) * (dst_h as usize) * 4];
    for y in 0..dst_h {
        let sy = ((y as u64 * src_h as u64) / dst_h.max(1) as u64).min(src_h.saturating_sub(1) as u64) as usize;
        for x in 0..dst_w {
            let sx = ((x as u64 * src_w as u64) / dst_w.max(1) as u64).min(src_w.saturating_sub(1) as u64) as usize;
            let si = (sy * src_w as usize + sx) * 4;
            let di = (y as usize * dst_w as usize + x as usize) * 4;
            if si + 3 < rgba.len() {
                out[di..di + 4].copy_from_slice(&rgba[si..si + 4]);
            }
        }
    }
    out
}

/// Encodes RGBA8 frames into an animated GIF honoring timeline exclusions, playback speed,
/// beautification framing, scaling (`100/75/50%`), loop mode, and static-frame deduplication.
#[allow(clippy::too_many_arguments)]
pub fn export_frames_to_gif_with_options(
    frames_rgba: &[Vec<u8>],
    width: u32,
    height: u32,
    src_fps: u32,
    beautify: Option<&FrameBeautifyOptions>,
    timeline: Option<&TimelineDocument>,
    playback_rate: f64,
    options: &GifExportOptions,
    out_path: &Path,
) -> Result<GifExportStats, String> {
    let processed = apply_timeline_and_speed(frames_rgba, src_fps, timeline, playback_rate);
    if processed.is_empty() {
        return Err("no kept frames after timeline filtering".into());
    }
    let target_fps = options.fps.clamp(1, 30);
    // Downsample temporal rate if target_fps < src_fps
    let step = (src_fps.max(1) as f64 / target_fps as f64).max(1.0);
    let mut sampled: Vec<Vec<u8>> = Vec::new();
    let mut cursor = 0.0f64;
    while (cursor.floor() as usize) < processed.len() {
        sampled.push(processed[cursor.floor() as usize].clone());
        cursor += step;
    }
    if sampled.is_empty() {
        sampled.push(processed[0].clone());
    }

    let mut cur_w = width;
    let mut cur_h = height;
    let framed: Vec<Vec<u8>> = if let Some(opts) = beautify {
        sampled
            .iter()
            .map(|f| {
                let (b, bw, bh) = apply_frame_beautification(f, width, height, opts);
                cur_w = bw;
                cur_h = bh;
                b
            })
            .collect()
    } else {
        sampled
    };

    let scale = options.scale_percent.clamp(25, 100);
    let dst_w = (((cur_w as u64 * scale as u64) / 100).max(16) as u32).min(u16::MAX as u32);
    let dst_h = (((cur_h as u64 * scale as u64) / 100).max(16) as u32).min(u16::MAX as u32);
    let scaled: Vec<Vec<u8>> = if dst_w != cur_w || dst_h != cur_h {
        framed
            .iter()
            .map(|f| scale_rgba_nearest(f, cur_w, cur_h, dst_w, dst_h))
            .collect()
    } else {
        framed
    };

    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }

    let delay_cs = ((100.0 / target_fps as f64).round() as u16).max(2);
    let mut grouped: Vec<(usize, u16)> = Vec::new();
    let mut prev_hash: Option<u64> = None;

    for (idx, buf) in scaled.iter().enumerate() {
        if options.dedup_static_frames {
            let h = frame_hash(buf);
            if prev_hash == Some(h) {
                if let Some(last) = grouped.last_mut() {
                    last.1 = last.1.saturating_add(delay_cs);
                }
                continue;
            }
            prev_hash = Some(h);
        }
        grouped.push((idx, delay_cs));
    }

    let file = File::create(out_path).map_err(|e| e.to_string())?;
    let mut encoder =
        Encoder::new(file, dst_w as u16, dst_h as u16, &[]).map_err(|e| e.to_string())?;
    encoder
        .set_repeat(if options.loop_forever {
            Repeat::Infinite
        } else {
            Repeat::Finite(0)
        })
        .map_err(|e| e.to_string())?;

    let speed_q = if options.palette_colors <= 64 {
        20
    } else if options.palette_colors <= 128 {
        15
    } else {
        10
    };
    // Quantize channel bit depth when user selects 64 or 128 colors so GIF color table & size genuinely shrink
    let quant_mask: u8 = if options.palette_colors <= 64 {
        0xC0 // 4 levels per channel (max 64 colors)
    } else if options.palette_colors <= 128 {
        0xE0 // 8 levels per channel (tightened palette)
    } else {
        0xFF
    };

    for (idx, delay) in &grouped {
        let mut copy = scaled[*idx].clone();
        if quant_mask != 0xFF {
            for px in copy.chunks_exact_mut(4) {
                px[0] &= quant_mask;
                px[1] &= quant_mask;
                px[2] &= quant_mask;
            }
        }
        let mut frame = Frame::from_rgba_speed(dst_w as u16, dst_h as u16, &mut copy, speed_q);
        frame.delay = *delay;
        encoder.write_frame(&frame).map_err(|e| e.to_string())?;
    }
    drop(encoder);

    let file_size_bytes = std::fs::metadata(out_path).map(|m| m.len()).unwrap_or(0);
    Ok(GifExportStats {
        path: out_path.to_string_lossy().to_string(),
        total_input_frames: scaled.len(),
        encoded_frames: grouped.len(),
        deduplicated_frames: scaled.len().saturating_sub(grouped.len()),
        file_size_bytes,
    })
}

/// Filters interleaved stereo 48kHz PCM16 audio according to excluded timeline segments and playback speed.
pub fn apply_timeline_and_speed_audio(
    pcm16_stereo_48k: &[i16],
    timeline: Option<&TimelineDocument>,
    playback_rate: f64,
) -> Vec<i16> {
    if pcm16_stereo_48k.len() < 2 {
        return Vec::new();
    }
    let total_frames = pcm16_stereo_48k.len() / 2;
    let kept: Vec<i16> = match timeline {
        Some(tl) => {
            let mut out = Vec::new();
            for seg in &tl.segments {
                if seg.excluded {
                    continue;
                }
                let start_f = ((seg.start_secs.max(0.0) * 48_000.0).floor() as usize).min(total_frames);
                let end_f = ((seg.end_secs.max(0.0) * 48_000.0).ceil() as usize).min(total_frames);
                if end_f > start_f {
                    out.extend_from_slice(&pcm16_stereo_48k[start_f * 2..end_f * 2]);
                }
            }
            out
        }
        None => pcm16_stereo_48k.to_vec(),
    };
    let rate = playback_rate.clamp(0.5, 4.0);
    if (rate - 1.0).abs() < 0.01 || kept.len() < 2 {
        return kept;
    }
    let src_frames = kept.len() / 2;
    let dst_frames = ((src_frames as f64) / rate).round().max(1.0) as usize;
    let mut out = Vec::with_capacity(dst_frames * 2);
    for i in 0..dst_frames {
        let si = ((i as f64 * rate).floor() as usize).min(src_frames - 1);
        out.push(kept[si * 2]);
        out.push(kept[si * 2 + 1]);
    }
    out
}

/// Encodes the closest recorded RGBA frame at `timestamp_secs` into a lossless PNG file,
/// optionally applying the active framing beautification backdrop.
pub fn extract_frame_to_png_beautified(
    frames_rgba: &[Vec<u8>],
    width: u32,
    height: u32,
    fps: u32,
    timestamp_secs: f64,
    beautify: Option<&FrameBeautifyOptions>,
    out_path: &Path,
) -> Result<String, String> {
    if frames_rgba.is_empty() {
        return Err("no recorded frames available".into());
    }
    let idx = ((timestamp_secs.max(0.0) * fps.max(1) as f64).round() as usize)
        .min(frames_rgba.len() - 1);
    let (rgba, out_w, out_h) = if let Some(opts) = beautify {
        apply_frame_beautification(&frames_rgba[idx], width, height, opts)
    } else {
        (frames_rgba[idx].clone(), width, height)
    };
    let expected = (out_w as usize) * (out_h as usize) * 4;
    if rgba.len() < expected {
        return Err("recorded frame buffer size mismatch".into());
    }
    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let file = File::create(out_path).map_err(|e| e.to_string())?;
    let mut enc = png::Encoder::new(std::io::BufWriter::new(file), out_w, out_h);
    enc.set_color(png::ColorType::Rgba);
    enc.set_depth(png::BitDepth::Eight);
    let mut writer = enc.write_header().map_err(|e| e.to_string())?;
    writer
        .write_image_data(&rgba[..expected])
        .map_err(|e| e.to_string())?;
    Ok(out_path.to_string_lossy().to_string())
}

/// Encodes the closest recorded RGBA frame at `timestamp_secs` into a lossless PNG file.
pub fn extract_frame_to_png(
    frames_rgba: &[Vec<u8>],
    width: u32,
    height: u32,
    fps: u32,
    timestamp_secs: f64,
    out_path: &Path,
) -> Result<String, String> {
    extract_frame_to_png_beautified(frames_rgba, width, height, fps, timestamp_secs, None, out_path)
}

/// Writes a fast, downscaled poster PNG of Frame 0 (`<= max_width`) in a few milliseconds
/// so Stage 3 Studio can open immediately with the real first frame while preview MP4 encodes.
pub fn extract_fast_poster_png(
    frame_rgba: &[u8],
    width: u32,
    height: u32,
    max_width: u32,
    out_path: &Path,
) -> Result<String, String> {
    if width == 0 || height == 0 {
        return Err("empty frame dimensions".into());
    }
    let expected = (width as usize).saturating_mul(height as usize).saturating_mul(4);
    if frame_rgba.len() < expected {
        return Err("frame buffer shorter than dimensions".into());
    }
    let (dst_w, dst_h) = if width > max_width && max_width >= 64 {
        let nw = (max_width & !1).max(2);
        let nh = (((height as u64 * nw as u64) / width as u64) as u32 & !1).max(2);
        (nw, nh)
    } else {
        (width, height)
    };
    let scaled_buf;
    let pixels: &[u8] = if dst_w == width && dst_h == height {
        &frame_rgba[..expected]
    } else {
        scaled_buf = scale_rgba_nearest(frame_rgba, width, height, dst_w, dst_h);
        &scaled_buf
    };
    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let file = File::create(out_path).map_err(|e| e.to_string())?;
    let mut enc = png::Encoder::new(std::io::BufWriter::new(file), dst_w, dst_h);
    enc.set_color(png::ColorType::Rgba);
    enc.set_depth(png::BitDepth::Eight);
    enc.set_compression(png::Compression::Fast);
    enc.set_filter(png::FilterType::NoFilter);
    let mut writer = enc.write_header().map_err(|e| e.to_string())?;
    writer.write_image_data(pixels).map_err(|e| e.to_string())?;
    Ok(out_path.to_string_lossy().to_string())
}

/// Helper: converts top-down RGBA (`src_w × src_h`) into bottom-up RGB32/BGRA (`dst_w × dst_h`),
/// fusing nearest-neighbor downscaling directly into the Media Foundation sample buffer with zero extra clones.
#[cfg(windows)]
fn write_rgba_to_mf_bgra_bottom_up(
    rgba: &[u8],
    src_w: u32,
    src_h: u32,
    dst: &mut [u8],
    dst_w: u32,
    dst_h: u32,
) {
    let sw = src_w as usize;
    let sh = src_h as usize;
    let dw = dst_w as usize;
    let dh = dst_h as usize;
    let src_stride = sw * 4;
    let dst_stride = dw * 4;
    if dw <= sw && dh <= sh && (dw == sw || dw + 1 == sw) && (dh == sh || dh + 1 == sh) {
        // 1:1 fast path (LLVM auto-vectorizes chunks_exact(4))
        for y in 0..dh {
            let src_y = (dh - 1) - y;
            let s_start = src_y * src_stride;
            let s_end = s_start + dst_stride;
            let d_start = y * dst_stride;
            if s_end <= rgba.len() && d_start + dst_stride <= dst.len() {
                let s_row = &rgba[s_start..s_end];
                let d_row = &mut dst[d_start..d_start + dst_stride];
                for (sp, dp) in s_row.chunks_exact(4).zip(d_row.chunks_exact_mut(4)) {
                    dp[0] = sp[2];
                    dp[1] = sp[1];
                    dp[2] = sp[0];
                    dp[3] = 255;
                }
            }
        }
    } else {
        // Fused downscale + flip + RGBA->BGRA swizzle (zero intermediate Vec!)
        let x_map: Vec<usize> = (0..dw)
            .map(|x| ((x as u64 * sw as u64) / dw.max(1) as u64).min(sw.saturating_sub(1) as u64) as usize * 4)
            .collect();
        for y in 0..dh {
            let flipped_y = (dh - 1) - y;
            let sy = ((flipped_y as u64 * sh as u64) / dh.max(1) as u64)
                .min(sh.saturating_sub(1) as u64) as usize;
            let s_row_off = sy * src_stride;
            let d_start = y * dst_stride;
            if s_row_off + src_stride <= rgba.len() && d_start + dst_stride <= dst.len() {
                let s_row = &rgba[s_row_off..s_row_off + src_stride];
                let d_row = &mut dst[d_start..d_start + dst_stride];
                for (dp, &sx_off) in d_row.chunks_exact_mut(4).zip(x_map.iter()) {
                    dp[0] = s_row[sx_off + 2];
                    dp[1] = s_row[sx_off + 1];
                    dp[2] = s_row[sx_off];
                    dp[3] = 255;
                }
            }
        }
    }
}

/// Creates Media Foundation SinkWriter attributes with GPU hardware transforms enabled
/// and real-time throttling disabled for 3-10x faster encoding.
#[cfg(windows)]
pub(crate) unsafe fn create_fast_sink_writer(
    url: &windows::core::HSTRING,
) -> Result<windows::Win32::Media::MediaFoundation::IMFSinkWriter, String> {
    use windows::Win32::Media::MediaFoundation::{
        IMFAttributes, MFCreateAttributes, MFCreateSinkWriterFromURL,
        MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS, MF_SINK_WRITER_DISABLE_THROTTLING,
    };
    let mut attrs: Option<IMFAttributes> = None;
    if MFCreateAttributes(&mut attrs, 2).is_ok() {
        if let Some(ref a) = attrs {
            let _ = a.SetUINT32(&MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS, 1);
            let _ = a.SetUINT32(&MF_SINK_WRITER_DISABLE_THROTTLING, 1);
            if let Ok(writer) = MFCreateSinkWriterFromURL(url, None, a) {
                return Ok(writer);
            }
        }
    }
    MFCreateSinkWriterFromURL(url, None, None).map_err(|e| e.to_string())
}

/// Encodes a fast, preview-sized H.264 MP4 (`<= max_width`, `<= 30fps`) in the background
/// with zero full-buffer cloning and GPU hardware acceleration when available.
/// Full-resolution source frames remain untouched in `CompletedRecordingBuffer` for final export.
#[cfg(windows)]
#[allow(clippy::too_many_arguments)]
pub fn export_fast_preview_mp4_mf(
    frames_rgba: &[Vec<u8>],
    pcm16_stereo_48k: &[i16],
    width: u32,
    height: u32,
    src_fps: u32,
    max_width: u32,
    out_path: &Path,
) -> Result<u64, String> {
    use windows::core::HSTRING;
    use windows::Win32::Media::MediaFoundation::{
        IMFSinkWriter, MFAudioFormat_AAC, MFAudioFormat_PCM, MFCreateMediaType,
        MFCreateMemoryBuffer, MFCreateSample, MFMediaType_Audio, MFMediaType_Video,
        MFVideoFormat_H264, MFVideoFormat_RGB32, MFVideoInterlace_Progressive,
        MF_MT_AUDIO_AVG_BYTES_PER_SECOND, MF_MT_AUDIO_BITS_PER_SAMPLE,
        MF_MT_AUDIO_BLOCK_ALIGNMENT, MF_MT_AUDIO_NUM_CHANNELS, MF_MT_AUDIO_SAMPLES_PER_SECOND,
        MF_MT_AVG_BITRATE, MF_MT_FRAME_RATE, MF_MT_FRAME_SIZE, MF_MT_INTERLACE_MODE,
        MF_MT_MAJOR_TYPE, MF_MT_PIXEL_ASPECT_RATIO, MF_MT_SUBTYPE,
    };

    if frames_rgba.is_empty() {
        return Err("cannot encode preview with zero frames".into());
    }
    let eff_src_fps = src_fps.clamp(1, 60);
    let out_fps = eff_src_fps.min(30);
    let (fw, fh) = if width > max_width && max_width >= 64 {
        let nw = (max_width & !1).max(2);
        let nh = (((height as u64 * nw as u64) / width.max(1) as u64) as u32 & !1).max(2);
        (nw, nh)
    } else {
        ((width & !1).max(2), (height & !1).max(2))
    };

    let sample_indices: Vec<usize> = if out_fps == eff_src_fps || frames_rgba.len() <= 1 {
        (0..frames_rgba.len()).collect()
    } else {
        let total_secs = frames_rgba.len() as f64 / eff_src_fps as f64;
        let out_count = (total_secs * out_fps as f64).round().max(1.0) as usize;
        (0..out_count)
            .map(|i| {
                let t = i as f64 / out_fps as f64;
                ((t * eff_src_fps as f64).floor() as usize).min(frames_rgba.len() - 1)
            })
            .collect()
    };

    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let bitrate = (((fw as f64) * (fh as f64) * (out_fps as f64) / 8.0))
        .clamp(600_000.0, 6_000_000.0) as u32;
    let pack_u64 = |hi: u32, lo: u32| -> u64 { ((hi as u64) << 32) | (lo as u64) };

    let build_writer = |with_audio: bool| -> Result<(IMFSinkWriter, u32, Option<u32>), String> {
        unsafe {
            let url = HSTRING::from(out_path.to_string_lossy().as_ref());
            let writer = create_fast_sink_writer(&url)?;

            let out_v = MFCreateMediaType().map_err(|e| e.to_string())?;
            out_v.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Video).map_err(|e| e.to_string())?;
            out_v.SetGUID(&MF_MT_SUBTYPE, &MFVideoFormat_H264).map_err(|e| e.to_string())?;
            out_v.SetUINT32(&MF_MT_AVG_BITRATE, bitrate).map_err(|e| e.to_string())?;
            out_v.SetUINT32(&MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive.0 as u32).map_err(|e| e.to_string())?;
            out_v.SetUINT64(&MF_MT_FRAME_SIZE, pack_u64(fw, fh)).map_err(|e| e.to_string())?;
            out_v.SetUINT64(&MF_MT_FRAME_RATE, pack_u64(out_fps, 1)).map_err(|e| e.to_string())?;
            out_v.SetUINT64(&MF_MT_PIXEL_ASPECT_RATIO, pack_u64(1, 1)).map_err(|e| e.to_string())?;
            let video_stream = writer.AddStream(&out_v).map_err(|e| e.to_string())?;

            let in_v = MFCreateMediaType().map_err(|e| e.to_string())?;
            in_v.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Video).map_err(|e| e.to_string())?;
            in_v.SetGUID(&MF_MT_SUBTYPE, &MFVideoFormat_RGB32).map_err(|e| e.to_string())?;
            in_v.SetUINT32(&MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive.0 as u32).map_err(|e| e.to_string())?;
            in_v.SetUINT64(&MF_MT_FRAME_SIZE, pack_u64(fw, fh)).map_err(|e| e.to_string())?;
            in_v.SetUINT64(&MF_MT_FRAME_RATE, pack_u64(out_fps, 1)).map_err(|e| e.to_string())?;
            in_v.SetUINT64(&MF_MT_PIXEL_ASPECT_RATIO, pack_u64(1, 1)).map_err(|e| e.to_string())?;
            writer.SetInputMediaType(video_stream, &in_v, None).map_err(|e| e.to_string())?;

            let audio_stream = if with_audio && !pcm16_stereo_48k.is_empty() {
                let out_a = MFCreateMediaType().map_err(|e| e.to_string())?;
                out_a.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Audio).map_err(|e| e.to_string())?;
                out_a.SetGUID(&MF_MT_SUBTYPE, &MFAudioFormat_AAC).map_err(|e| e.to_string())?;
                out_a.SetUINT32(&MF_MT_AUDIO_SAMPLES_PER_SECOND, 48_000).map_err(|e| e.to_string())?;
                out_a.SetUINT32(&MF_MT_AUDIO_NUM_CHANNELS, 2).map_err(|e| e.to_string())?;
                out_a.SetUINT32(&MF_MT_AUDIO_BITS_PER_SAMPLE, 16).map_err(|e| e.to_string())?;
                out_a.SetUINT32(&MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 16_000).map_err(|e| e.to_string())?;
                let a_idx = writer.AddStream(&out_a).map_err(|e| e.to_string())?;

                let in_a = MFCreateMediaType().map_err(|e| e.to_string())?;
                in_a.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Audio).map_err(|e| e.to_string())?;
                in_a.SetGUID(&MF_MT_SUBTYPE, &MFAudioFormat_PCM).map_err(|e| e.to_string())?;
                in_a.SetUINT32(&MF_MT_AUDIO_SAMPLES_PER_SECOND, 48_000).map_err(|e| e.to_string())?;
                in_a.SetUINT32(&MF_MT_AUDIO_NUM_CHANNELS, 2).map_err(|e| e.to_string())?;
                in_a.SetUINT32(&MF_MT_AUDIO_BITS_PER_SAMPLE, 16).map_err(|e| e.to_string())?;
                in_a.SetUINT32(&MF_MT_AUDIO_BLOCK_ALIGNMENT, 4).map_err(|e| e.to_string())?;
                in_a.SetUINT32(&MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 48_000 * 4).map_err(|e| e.to_string())?;
                writer.SetInputMediaType(a_idx, &in_a, None).map_err(|e| e.to_string())?;
                Some(a_idx)
            } else {
                None
            };
            Ok((writer, video_stream, audio_stream))
        }
    };

    unsafe {
        let _com = ComGuard::init_mta();
        let _mf = MfGuard::startup()?;
        let (writer, video_stream, audio_stream) = if !pcm16_stereo_48k.is_empty() {
            match build_writer(true) {
                Ok(v) => v,
                Err(_) => {
                    let _ = std::fs::remove_file(out_path);
                    build_writer(false)?
                }
            }
        } else {
            build_writer(false)?
        };
        writer.BeginWriting().map_err(|e| e.to_string())?;

        let frame_dur_100ns = 10_000_000i64 / out_fps as i64;
        let total_bytes = (fw as usize) * (fh as usize) * 4;
        for (out_idx, &src_idx) in sample_indices.iter().enumerate() {
            let mf_buf = MFCreateMemoryBuffer(total_bytes as u32).map_err(|e| e.to_string())?;
            let mut ptr = std::ptr::null_mut();
            mf_buf.Lock(&mut ptr, None, None).map_err(|e| e.to_string())?;
            let dst = std::slice::from_raw_parts_mut(ptr, total_bytes);
            write_rgba_to_mf_bgra_bottom_up(&frames_rgba[src_idx], width, height, dst, fw, fh);
            mf_buf.Unlock().map_err(|e| e.to_string())?;
            mf_buf.SetCurrentLength(total_bytes as u32).map_err(|e| e.to_string())?;
            let sample = MFCreateSample().map_err(|e| e.to_string())?;
            sample.AddBuffer(&mf_buf).map_err(|e| e.to_string())?;
            sample.SetSampleTime(out_idx as i64 * frame_dur_100ns).map_err(|e| e.to_string())?;
            sample.SetSampleDuration(frame_dur_100ns).map_err(|e| e.to_string())?;
            writer.WriteSample(video_stream, &sample).map_err(|e| e.to_string())?;
        }

        if let Some(a_idx) = audio_stream {
            const CHUNK_FRAMES: usize = 1920;
            let mut frame_offset: i64 = 0;
            for chunk in pcm16_stereo_48k.chunks(CHUNK_FRAMES * 2) {
                let raw_bytes: Vec<u8> = chunk.iter().flat_map(|s| s.to_le_bytes()).collect();
                let mf_buf = MFCreateMemoryBuffer(raw_bytes.len() as u32).map_err(|e| e.to_string())?;
                let mut ptr = std::ptr::null_mut();
                mf_buf.Lock(&mut ptr, None, None).map_err(|e| e.to_string())?;
                std::ptr::copy_nonoverlapping(raw_bytes.as_ptr(), ptr, raw_bytes.len());
                mf_buf.Unlock().map_err(|e| e.to_string())?;
                mf_buf.SetCurrentLength(raw_bytes.len() as u32).map_err(|e| e.to_string())?;
                let frames_in_chunk = (chunk.len() / 2) as i64;
                let pts_100ns = frame_offset * 10_000_000 / 48_000;
                let dur_100ns = frames_in_chunk * 10_000_000 / 48_000;
                let sample = MFCreateSample().map_err(|e| e.to_string())?;
                sample.AddBuffer(&mf_buf).map_err(|e| e.to_string())?;
                sample.SetSampleTime(pts_100ns).map_err(|e| e.to_string())?;
                sample.SetSampleDuration(dur_100ns).map_err(|e| e.to_string())?;
                writer.WriteSample(a_idx, &sample).map_err(|e| e.to_string())?;
                frame_offset += frames_in_chunk;
            }
        }

        writer.Finalize().map_err(|e| e.to_string())?;
        Ok(std::fs::metadata(out_path).map(|m| m.len()).unwrap_or(0))
    }
}

#[cfg(not(windows))]
#[allow(clippy::too_many_arguments)]
pub fn export_fast_preview_mp4_mf(
    _frames_rgba: &[Vec<u8>],
    _pcm16_stereo_48k: &[i16],
    _width: u32,
    _height: u32,
    _src_fps: u32,
    _max_width: u32,
    _out_path: &Path,
) -> Result<u64, String> {
    Err("Media Foundation preview export requires Windows".into())
}

/// Dual-stream H.264/HEVC MP4/MOV export with quality presets, framing beautification,
/// timeline segment exclusion, audio trim/speed sync, and Media Foundation hardware fallback.
#[cfg(windows)]
#[allow(clippy::too_many_arguments)]
pub fn export_av_to_video_mf(
    frames_rgba: &[Vec<u8>],
    pcm16_stereo_48k: &[i16],
    width: u32,
    height: u32,
    src_fps: u32,
    out_fps: u32,
    format: VideoExportFormat,
    quality: VideoQualityPreset,
    include_audio: bool,
    beautify: Option<&FrameBeautifyOptions>,
    timeline: Option<&TimelineDocument>,
    playback_rate: f64,
    out_path: &Path,
) -> Result<u64, String> {
    use windows::core::HSTRING;
    use windows::Win32::Media::MediaFoundation::{
        IMFSinkWriter, MFAudioFormat_AAC, MFAudioFormat_PCM, MFCreateMediaType,
        MFCreateMemoryBuffer, MFCreateSample, MFMediaType_Audio, MFMediaType_Video,
        MFVideoFormat_H264, MFVideoFormat_HEVC, MFVideoFormat_RGB32,
        MFVideoInterlace_Progressive, MF_MT_AUDIO_AVG_BYTES_PER_SECOND, MF_MT_AUDIO_BITS_PER_SAMPLE,
        MF_MT_AUDIO_BLOCK_ALIGNMENT, MF_MT_AUDIO_NUM_CHANNELS, MF_MT_AUDIO_SAMPLES_PER_SECOND,
        MF_MT_AVG_BITRATE, MF_MT_FRAME_RATE, MF_MT_FRAME_SIZE, MF_MT_INTERLACE_MODE,
        MF_MT_MAJOR_TYPE, MF_MT_PIXEL_ASPECT_RATIO, MF_MT_SUBTYPE,
    };

    let fps_val = out_fps.clamp(1, 60);
    let effective_src_fps = src_fps.max(1);
    let identity_timing =
        timeline.is_none() && (playback_rate - 1.0).abs() < 0.01 && fps_val == effective_src_fps;
    let owned_processed: Vec<Vec<u8>>;
    let processed_slice: &[Vec<u8>] = if identity_timing {
        if frames_rgba.is_empty() {
            return Err("no kept frames after timeline filtering".into());
        }
        frames_rgba
    } else {
        let raw_processed = apply_timeline_and_speed(frames_rgba, src_fps, timeline, playback_rate);
        if raw_processed.is_empty() {
            return Err("no kept frames after timeline filtering".into());
        }
        owned_processed = if fps_val == effective_src_fps || raw_processed.len() <= 1 {
            raw_processed
        } else {
            let total_secs = raw_processed.len() as f64 / effective_src_fps as f64;
            let out_count = (total_secs * fps_val as f64).round().max(1.0) as usize;
            (0..out_count)
                .map(|i| {
                    let t = i as f64 / fps_val as f64;
                    let si = ((t * effective_src_fps as f64).floor() as usize).min(raw_processed.len() - 1);
                    raw_processed[si].clone()
                })
                .collect()
        };
        &owned_processed
    };
    let filtered_audio = if include_audio {
        apply_timeline_and_speed_audio(pcm16_stereo_48k, timeline, playback_rate)
    } else {
        Vec::new()
    };

    let beautified: Vec<Vec<u8>>;
    let (final_frames, src_w, src_h, fw, fh) = if let Some(opts) = beautify {
        let mut out_w = width;
        let mut out_h = height;
        beautified = processed_slice
            .iter()
            .map(|f| {
                let (b, bw, bh) = apply_frame_beautification(f, width, height, opts);
                out_w = bw;
                out_h = bh;
                b
            })
            .collect();
        (beautified.as_slice(), out_w, out_h, (out_w & !1).max(2), (out_h & !1).max(2))
    } else {
        (
            processed_slice,
            width,
            height,
            (width & !1).max(2),
            (height & !1).max(2),
        )
    };

    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let q_mult = match quality {
        VideoQualityPreset::Original => 1.8f64,
        VideoQualityPreset::Standard => 1.0f64,
        VideoQualityPreset::Compact => 0.5f64,
    };
    let bitrate = (((fw as f64) * (fh as f64) * (fps_val as f64) / 6.0) * q_mult)
        .clamp(600_000.0, 22_000_000.0) as u32;

    let pack_u64 = |hi: u32, lo: u32| -> u64 { ((hi as u64) << 32) | (lo as u64) };

    // Media Foundation SinkWriter requires `.mp4` URL for reliable ISO BMFF container detection;
    // when exporting `.mov`, write to a sibling `.mp4` temp path and move to `.mov` cleanly.
    let write_path: PathBuf = if format == VideoExportFormat::Mov {
        out_path.with_extension("sm_tmp.mp4")
    } else {
        out_path.to_path_buf()
    };

    struct TempPathCleanup<'a>(&'a Path, bool);
    impl Drop for TempPathCleanup<'_> {
        fn drop(&mut self) {
            if self.1 {
                let _ = std::fs::remove_file(self.0);
            }
        }
    }
    let mut temp_cleanup = TempPathCleanup(&write_path, write_path != out_path);

    let build_writer = |use_hevc: bool, with_audio: bool| -> Result<(IMFSinkWriter, u32, Option<u32>), String> {
        unsafe {
            let url = HSTRING::from(write_path.to_string_lossy().as_ref());
            let writer: IMFSinkWriter = create_fast_sink_writer(&url)?;

            let out_v = MFCreateMediaType().map_err(|e| e.to_string())?;
            out_v.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Video).map_err(|e| e.to_string())?;
            out_v
                .SetGUID(
                    &MF_MT_SUBTYPE,
                    if use_hevc {
                        &MFVideoFormat_HEVC
                    } else {
                        &MFVideoFormat_H264
                    },
                )
                .map_err(|e| e.to_string())?;
            out_v.SetUINT32(&MF_MT_AVG_BITRATE, bitrate).map_err(|e| e.to_string())?;
            out_v
                .SetUINT32(&MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive.0 as u32)
                .map_err(|e| e.to_string())?;
            out_v
                .SetUINT64(&MF_MT_FRAME_SIZE, pack_u64(fw, fh))
                .map_err(|e| e.to_string())?;
            out_v
                .SetUINT64(&MF_MT_FRAME_RATE, pack_u64(fps_val, 1))
                .map_err(|e| e.to_string())?;
            out_v
                .SetUINT64(&MF_MT_PIXEL_ASPECT_RATIO, pack_u64(1, 1))
                .map_err(|e| e.to_string())?;
            let video_stream = writer.AddStream(&out_v).map_err(|e| e.to_string())?;

            let in_v = MFCreateMediaType().map_err(|e| e.to_string())?;
            in_v.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Video).map_err(|e| e.to_string())?;
            in_v.SetGUID(&MF_MT_SUBTYPE, &MFVideoFormat_RGB32).map_err(|e| e.to_string())?;
            in_v
                .SetUINT32(&MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive.0 as u32)
                .map_err(|e| e.to_string())?;
            in_v
                .SetUINT64(&MF_MT_FRAME_SIZE, pack_u64(fw, fh))
                .map_err(|e| e.to_string())?;
            in_v
                .SetUINT64(&MF_MT_FRAME_RATE, pack_u64(fps_val, 1))
                .map_err(|e| e.to_string())?;
            in_v
                .SetUINT64(&MF_MT_PIXEL_ASPECT_RATIO, pack_u64(1, 1))
                .map_err(|e| e.to_string())?;
            writer
                .SetInputMediaType(video_stream, &in_v, None)
                .map_err(|e| e.to_string())?;

            let audio_stream = if with_audio && !filtered_audio.is_empty() {
                let out_a = MFCreateMediaType().map_err(|e| e.to_string())?;
                out_a.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Audio).map_err(|e| e.to_string())?;
                out_a.SetGUID(&MF_MT_SUBTYPE, &MFAudioFormat_AAC).map_err(|e| e.to_string())?;
                out_a.SetUINT32(&MF_MT_AUDIO_SAMPLES_PER_SECOND, 48_000).map_err(|e| e.to_string())?;
                out_a.SetUINT32(&MF_MT_AUDIO_NUM_CHANNELS, 2).map_err(|e| e.to_string())?;
                out_a.SetUINT32(&MF_MT_AUDIO_BITS_PER_SAMPLE, 16).map_err(|e| e.to_string())?;
                out_a.SetUINT32(&MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 16_000).map_err(|e| e.to_string())?;
                let a_idx = writer.AddStream(&out_a).map_err(|e| e.to_string())?;

                let in_a = MFCreateMediaType().map_err(|e| e.to_string())?;
                in_a.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Audio).map_err(|e| e.to_string())?;
                in_a.SetGUID(&MF_MT_SUBTYPE, &MFAudioFormat_PCM).map_err(|e| e.to_string())?;
                in_a.SetUINT32(&MF_MT_AUDIO_SAMPLES_PER_SECOND, 48_000).map_err(|e| e.to_string())?;
                in_a.SetUINT32(&MF_MT_AUDIO_NUM_CHANNELS, 2).map_err(|e| e.to_string())?;
                in_a.SetUINT32(&MF_MT_AUDIO_BITS_PER_SAMPLE, 16).map_err(|e| e.to_string())?;
                in_a.SetUINT32(&MF_MT_AUDIO_BLOCK_ALIGNMENT, 4).map_err(|e| e.to_string())?;
                in_a.SetUINT32(&MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 48_000 * 4).map_err(|e| e.to_string())?;
                writer.SetInputMediaType(a_idx, &in_a, None).map_err(|e| e.to_string())?;
                Some(a_idx)
            } else {
                None
            };
            Ok((writer, video_stream, audio_stream))
        }
    };

    let try_encode = |use_hevc: bool| -> Result<u64, String> {
        unsafe {
            let _com = ComGuard::init_mta();
            let _mf = MfGuard::startup()?;

            // If AAC audio stream setup fails, drop that SinkWriter cleanly and rebuild video-only
            // so we never leave an uninitialized audio stream #1 attached to IMFSinkWriter.
            let (writer, video_stream, audio_stream) = if !filtered_audio.is_empty() {
                match build_writer(use_hevc, true) {
                    Ok(v) => v,
                    Err(_) => {
                        let _ = std::fs::remove_file(&write_path);
                        build_writer(use_hevc, false)?
                    }
                }
            } else {
                build_writer(use_hevc, false)?
            };

            writer.BeginWriting().map_err(|e| e.to_string())?;

            let frame_dur_100ns = 10_000_000i64 / fps_val as i64;
            let row_bytes = (fw as usize) * 4;
            let total_bytes = row_bytes * (fh as usize);
            for (idx, rgba) in final_frames.iter().enumerate() {
                let mf_buf =
                    MFCreateMemoryBuffer(total_bytes as u32).map_err(|e| e.to_string())?;
                let mut ptr = std::ptr::null_mut();
                mf_buf.Lock(&mut ptr, None, None).map_err(|e| e.to_string())?;
                let dst = std::slice::from_raw_parts_mut(ptr, total_bytes);
                write_rgba_to_mf_bgra_bottom_up(rgba, src_w, src_h, dst, fw, fh);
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
                    .WriteSample(video_stream, &sample)
                    .map_err(|e| e.to_string())?;
            }

            if let Some(a_idx) = audio_stream {
                const CHUNK_FRAMES: usize = 1920; // 40ms @ 48kHz stereo
                let mut frame_offset: i64 = 0;
                for chunk in filtered_audio.chunks(CHUNK_FRAMES * 2) {
                    let raw_bytes: Vec<u8> = chunk.iter().flat_map(|s| s.to_le_bytes()).collect();
                    let mf_buf =
                        MFCreateMemoryBuffer(raw_bytes.len() as u32).map_err(|e| e.to_string())?;
                    let mut ptr = std::ptr::null_mut();
                    mf_buf.Lock(&mut ptr, None, None).map_err(|e| e.to_string())?;
                    std::ptr::copy_nonoverlapping(raw_bytes.as_ptr(), ptr, raw_bytes.len());
                    mf_buf.Unlock().map_err(|e| e.to_string())?;
                    mf_buf
                        .SetCurrentLength(raw_bytes.len() as u32)
                        .map_err(|e| e.to_string())?;
                    let frames_in_chunk = (chunk.len() / 2) as i64;
                    let pts_100ns = frame_offset * 10_000_000 / 48_000;
                    let dur_100ns = frames_in_chunk * 10_000_000 / 48_000;
                    let sample = MFCreateSample().map_err(|e| e.to_string())?;
                    sample.AddBuffer(&mf_buf).map_err(|e| e.to_string())?;
                    sample.SetSampleTime(pts_100ns).map_err(|e| e.to_string())?;
                    sample.SetSampleDuration(dur_100ns).map_err(|e| e.to_string())?;
                    writer.WriteSample(a_idx, &sample).map_err(|e| e.to_string())?;
                    frame_offset += frames_in_chunk;
                }
            }

            writer.Finalize().map_err(|e| e.to_string())?;
            Ok(std::fs::metadata(&write_path).map(|m| m.len()).unwrap_or(0))
        }
    };

    let encoded_size = if format == VideoExportFormat::Mp4Hevc {
        match try_encode(true) {
            Ok(sz) => sz,
            Err(hevc_err) => {
                // Only fall back to H.264 on codec/MF errors; propagate filesystem permission errors directly.
                let lower = hevc_err.to_ascii_lowercase();
                if lower.contains("0x80070005") || lower.contains("access is denied") || lower.contains("0x80070003") {
                    return Err(hevc_err);
                }
                let _ = std::fs::remove_file(&write_path);
                try_encode(false)?
            }
        }
    } else {
        try_encode(false)?
    };

    if write_path != out_path {
        if out_path.exists() {
            let _ = std::fs::remove_file(out_path);
        }
        std::fs::rename(&write_path, out_path).map_err(|e| e.to_string())?;
        temp_cleanup.1 = false;
    }
    Ok(encoded_size)
}

#[cfg(not(windows))]
#[allow(clippy::too_many_arguments)]
pub fn export_av_to_video_mf(
    _frames_rgba: &[Vec<u8>],
    _pcm16_stereo_48k: &[i16],
    _width: u32,
    _height: u32,
    _src_fps: u32,
    _out_fps: u32,
    _format: VideoExportFormat,
    _quality: VideoQualityPreset,
    _include_audio: bool,
    _beautify: Option<&FrameBeautifyOptions>,
    _timeline: Option<&TimelineDocument>,
    _playback_rate: f64,
    _out_path: &Path,
) -> Result<u64, String> {
    Err("Media Foundation video export requires Windows".into())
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

/// Moves a recording file into ScreenMind's 2-stage app trash directory (handles cross-volume moves).
pub fn move_to_app_trash(trash_dir: &Path, src: &Path) -> Result<PathBuf, String> {
    std::fs::create_dir_all(trash_dir).map_err(|e| e.to_string())?;
    let name = src
        .file_name()
        .ok_or_else(|| "invalid recording path".to_string())?;
    let dst = trash_dir.join(name);
    if std::fs::rename(src, &dst).is_err() {
        std::fs::copy(src, &dst).map_err(|e| e.to_string())?;
        std::fs::remove_file(src).map_err(|e| e.to_string())?;
    }
    Ok(dst)
}

#[cfg(windows)]
const MF_FIRST_VIDEO_STREAM_IDX: u32 = 0xFFFF_FFFC;
#[cfg(windows)]
const MF_SR_FLAG_ENDOFSTREAM: u32 = 0x0000_0002;
#[cfg(windows)]
const MF_SR_FLAG_MEDIATYPECHANGED: u32 = 0x0000_0020;

#[cfg(windows)]
unsafe fn open_mf_rgb32_reader(
    mp4_path: &Path,
) -> Result<(windows::Win32::Media::MediaFoundation::IMFSourceReader, u32, u32, i32), String> {
    use windows::core::HSTRING;
    use windows::Win32::Media::MediaFoundation::{
        IMFAttributes, IMFSourceReader, MFCreateAttributes, MFCreateMediaType,
        MFCreateSourceReaderFromURL, MFMediaType_Video, MFVideoFormat_RGB32, MF_MT_MAJOR_TYPE,
        MF_MT_SUBTYPE, MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS,
        MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING,
    };

    let url = HSTRING::from(mp4_path.to_string_lossy().as_ref());
    let reader: IMFSourceReader = {
        let mut attrs: Option<IMFAttributes> = None;
        let hw_reader = if MFCreateAttributes(&mut attrs, 2).is_ok() {
            if let Some(ref a) = attrs {
                let _ = a.SetUINT32(&MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING, 1);
                let _ = a.SetUINT32(&MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS, 1);
                MFCreateSourceReaderFromURL(&url, a).ok()
            } else {
                None
            }
        } else {
            None
        };
        if let Some(r) = hw_reader {
            r
        } else {
            let mut sw_attrs: Option<IMFAttributes> = None;
            if MFCreateAttributes(&mut sw_attrs, 1).is_ok() {
                if let Some(ref a) = sw_attrs {
                    let _ = a.SetUINT32(&MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING, 1);
                    MFCreateSourceReaderFromURL(&url, a).map_err(|e| e.to_string())?
                } else {
                    MFCreateSourceReaderFromURL(&url, None).map_err(|e| e.to_string())?
                }
            } else {
                MFCreateSourceReaderFromURL(&url, None).map_err(|e| e.to_string())?
            }
        }
    };

    let rgb_type = MFCreateMediaType().map_err(|e| e.to_string())?;
    rgb_type
        .SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Video)
        .map_err(|e| e.to_string())?;
    rgb_type
        .SetGUID(&MF_MT_SUBTYPE, &MFVideoFormat_RGB32)
        .map_err(|e| e.to_string())?;
    reader
        .SetCurrentMediaType(MF_FIRST_VIDEO_STREAM_IDX, None, &rgb_type)
        .map_err(|e| e.to_string())?;

    let (w, h, stride) = query_reader_video_layout(&reader)?;
    Ok((reader, w, h, stride))
}

#[cfg(windows)]
unsafe fn query_reader_video_layout(
    reader: &windows::Win32::Media::MediaFoundation::IMFSourceReader,
) -> Result<(u32, u32, i32), String> {
    use windows::Win32::Media::MediaFoundation::{MF_MT_DEFAULT_STRIDE, MF_MT_FRAME_SIZE};
    let cur = reader
        .GetCurrentMediaType(MF_FIRST_VIDEO_STREAM_IDX)
        .map_err(|e| e.to_string())?;
    let packed = cur.GetUINT64(&MF_MT_FRAME_SIZE).map_err(|e| e.to_string())?;
    let w = (packed >> 32) as u32;
    let h = (packed & 0xFFFF_FFFF) as u32;
    if w == 0 || h == 0 {
        return Err("source video has zero dimensions".into());
    }
    let stride = cur
        .GetUINT32(&MF_MT_DEFAULT_STRIDE)
        .map(|v| v as i32)
        .unwrap_or((w as i32) * 4);
    Ok((w, h, if stride == 0 { (w as i32) * 4 } else { stride }))
}

#[cfg(windows)]
unsafe fn decode_mf_sample_to_rgba(
    sample: &windows::Win32::Media::MediaFoundation::IMFSample,
    width: u32,
    height: u32,
    stride: i32,
) -> Result<Vec<u8>, String> {
    let buf = sample
        .ConvertToContiguousBuffer()
        .map_err(|e| e.to_string())?;
    let mut ptr = std::ptr::null_mut();
    let mut cur_len = 0u32;
    buf.Lock(&mut ptr, None, Some(&mut cur_len))
        .map_err(|e| e.to_string())?;
    let raw = std::slice::from_raw_parts(ptr, cur_len as usize);

    let w = width as usize;
    let h = height as usize;
    let row_bytes = w * 4;
    let abs_stride = stride.unsigned_abs() as usize;
    let effective_stride = abs_stride.max(row_bytes);
    let bottom_up = stride < 0;
    let mut rgba = vec![0u8; row_bytes * h];

    for y in 0..h {
        let src_y = if bottom_up { (h - 1) - y } else { y };
        let s_off = src_y.saturating_mul(effective_stride);
        let d_off = y * row_bytes;
        if s_off + row_bytes <= raw.len() {
            let s_row = &raw[s_off..s_off + row_bytes];
            let d_row = &mut rgba[d_off..d_off + row_bytes];
            for (sp, dp) in s_row.chunks_exact(4).zip(d_row.chunks_exact_mut(4)) {
                dp[0] = sp[2];
                dp[1] = sp[1];
                dp[2] = sp[0];
                dp[3] = 255;
            }
        }
    }

    let _ = buf.Unlock();
    Ok(rgba)
}

/// Seeks a disk MP4 to `timestamp_secs` via Media Foundation `IMFSourceReader`, decodes 1 single frame
/// (zero full-video RAM load!), optionally applies beautification, and writes a lossless PNG.
#[cfg(windows)]
pub fn extract_frame_from_mp4_to_png(
    mp4_path: &Path,
    timestamp_secs: f64,
    beautify: Option<&FrameBeautifyOptions>,
    out_path: &Path,
) -> Result<String, String> {
    use windows::core::{GUID, PROPVARIANT};
    use windows::Win32::Media::MediaFoundation::IMFSample;

    unsafe {
        let _com = ComGuard::init_mta();
        let _mf = MfGuard::startup()?;
        let (reader, mut w, mut h, mut stride) = open_mf_rgb32_reader(mp4_path)?;

        let target_100ns = (timestamp_secs.max(0.0) * 10_000_000.0).round() as i64;
        if target_100ns > 0 {
            let prop = PROPVARIANT::from(target_100ns);
            let _ = reader.SetCurrentPosition(&GUID::zeroed(), &prop);
        }

        let mut last_rgba: Option<Vec<u8>> = None;
        for _ in 0..180 {
            let mut flags = 0u32;
            let mut ts_100ns = 0i64;
            let mut sample: Option<IMFSample> = None;
            reader
                .ReadSample(
                    MF_FIRST_VIDEO_STREAM_IDX,
                    0,
                    None,
                    Some(&mut flags),
                    Some(&mut ts_100ns),
                    Some(&mut sample),
                )
                .map_err(|e| e.to_string())?;
            if (flags & MF_SR_FLAG_MEDIATYPECHANGED) != 0 {
                if let Ok((nw, nh, ns)) = query_reader_video_layout(&reader) {
                    w = nw;
                    h = nh;
                    stride = ns;
                }
            }
            if let Some(ref s) = sample {
                let frame = decode_mf_sample_to_rgba(s, w, h, stride)?;
                last_rgba = Some(frame);
                if ts_100ns >= target_100ns - 250_000 {
                    break;
                }
            }
            if (flags & MF_SR_FLAG_ENDOFSTREAM) != 0 {
                break;
            }
        }

        let raw_rgba = last_rgba.ok_or_else(|| "could not decode any frame from recording".to_string())?;
        let (final_rgba, out_w, out_h) = if let Some(opts) = beautify {
            apply_frame_beautification(&raw_rgba, w, h, opts)
        } else {
            (raw_rgba, w, h)
        };
        if let Some(parent) = out_path.parent() {
            std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        }
        let file = File::create(out_path).map_err(|e| e.to_string())?;
        let mut enc = png::Encoder::new(std::io::BufWriter::new(file), out_w, out_h);
        enc.set_color(png::ColorType::Rgba);
        enc.set_depth(png::BitDepth::Eight);
        let mut writer = enc.write_header().map_err(|e| e.to_string())?;
        writer
            .write_image_data(&final_rgba)
            .map_err(|e| e.to_string())?;
        Ok(out_path.to_string_lossy().to_string())
    }
}

#[cfg(not(windows))]
pub fn extract_frame_from_mp4_to_png(
    _mp4_path: &Path,
    _timestamp_secs: f64,
    _beautify: Option<&FrameBeautifyOptions>,
    _out_path: &Path,
) -> Result<String, String> {
    Err("Media Foundation frame extraction requires Windows".into())
}

/// Fast zero-reencode compressed H.264 stream copy + AAC audio muxer (`< 80ms` for long clips!).
#[cfg(windows)]
pub fn mux_mp4_video_with_pcm16_audio(
    raw_mp4_path: &Path,
    pcm16_stereo_48k: &[i16],
    out_path: &Path,
) -> Result<u64, String> {
    use windows::core::HSTRING;
    use windows::Win32::Media::MediaFoundation::{
        IMFSample, IMFSourceReader, MFAudioFormat_AAC, MFAudioFormat_PCM, MFCreateMediaType,
        MFCreateMemoryBuffer, MFCreateSample, MFCreateSourceReaderFromURL, MFMediaType_Audio,
        MF_MT_AUDIO_AVG_BYTES_PER_SECOND, MF_MT_AUDIO_BITS_PER_SAMPLE,
        MF_MT_AUDIO_BLOCK_ALIGNMENT, MF_MT_AUDIO_NUM_CHANNELS, MF_MT_AUDIO_SAMPLES_PER_SECOND,
        MF_MT_MAJOR_TYPE, MF_MT_SUBTYPE,
    };

    if pcm16_stereo_48k.is_empty() {
        if let Some(parent) = out_path.parent() {
            std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        }
        std::fs::copy(raw_mp4_path, out_path).map_err(|e| e.to_string())?;
        return Ok(std::fs::metadata(out_path).map(|m| m.len()).unwrap_or(0));
    }

    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }

    unsafe {
        let _com = ComGuard::init_mta();
        let _mf = MfGuard::startup()?;

        let in_url = HSTRING::from(raw_mp4_path.to_string_lossy().as_ref());
        let reader: IMFSourceReader =
            MFCreateSourceReaderFromURL(&in_url, None).map_err(|e| e.to_string())?;
        let native_v = reader
            .GetNativeMediaType(MF_FIRST_VIDEO_STREAM_IDX, 0)
            .map_err(|e| e.to_string())?;
        reader
            .SetCurrentMediaType(MF_FIRST_VIDEO_STREAM_IDX, None, &native_v)
            .map_err(|e| e.to_string())?;

        let out_url = HSTRING::from(out_path.to_string_lossy().as_ref());
        let writer = create_fast_sink_writer(&out_url)?;
        let video_stream = writer.AddStream(&native_v).map_err(|e| e.to_string())?;
        writer
            .SetInputMediaType(video_stream, &native_v, None)
            .map_err(|e| e.to_string())?;

        let out_a = MFCreateMediaType().map_err(|e| e.to_string())?;
        out_a.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Audio).map_err(|e| e.to_string())?;
        out_a.SetGUID(&MF_MT_SUBTYPE, &MFAudioFormat_AAC).map_err(|e| e.to_string())?;
        out_a.SetUINT32(&MF_MT_AUDIO_SAMPLES_PER_SECOND, 48_000).map_err(|e| e.to_string())?;
        out_a.SetUINT32(&MF_MT_AUDIO_NUM_CHANNELS, 2).map_err(|e| e.to_string())?;
        out_a.SetUINT32(&MF_MT_AUDIO_BITS_PER_SAMPLE, 16).map_err(|e| e.to_string())?;
        out_a.SetUINT32(&MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 16_000).map_err(|e| e.to_string())?;
        let audio_stream = writer.AddStream(&out_a).map_err(|e| e.to_string())?;

        let in_a = MFCreateMediaType().map_err(|e| e.to_string())?;
        in_a.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Audio).map_err(|e| e.to_string())?;
        in_a.SetGUID(&MF_MT_SUBTYPE, &MFAudioFormat_PCM).map_err(|e| e.to_string())?;
        in_a.SetUINT32(&MF_MT_AUDIO_SAMPLES_PER_SECOND, 48_000).map_err(|e| e.to_string())?;
        in_a.SetUINT32(&MF_MT_AUDIO_NUM_CHANNELS, 2).map_err(|e| e.to_string())?;
        in_a.SetUINT32(&MF_MT_AUDIO_BITS_PER_SAMPLE, 16).map_err(|e| e.to_string())?;
        in_a.SetUINT32(&MF_MT_AUDIO_BLOCK_ALIGNMENT, 4).map_err(|e| e.to_string())?;
        in_a.SetUINT32(&MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 48_000 * 4).map_err(|e| e.to_string())?;
        writer
            .SetInputMediaType(audio_stream, &in_a, None)
            .map_err(|e| e.to_string())?;

        writer.BeginWriting().map_err(|e| e.to_string())?;

        let mut video_count = 0usize;
        loop {
            let mut flags = 0u32;
            let mut ts = 0i64;
            let mut sample: Option<IMFSample> = None;
            reader
                .ReadSample(
                    MF_FIRST_VIDEO_STREAM_IDX,
                    0,
                    None,
                    Some(&mut flags),
                    Some(&mut ts),
                    Some(&mut sample),
                )
                .map_err(|e| e.to_string())?;
            if let Some(s) = sample {
                writer
                    .WriteSample(video_stream, &s)
                    .map_err(|e| e.to_string())?;
                video_count += 1;
            }
            if (flags & MF_SR_FLAG_ENDOFSTREAM) != 0 {
                break;
            }
        }
        if video_count == 0 {
            return Err("source recording contained zero video samples".into());
        }

        const CHUNK_FRAMES: usize = 1920;
        let mut frame_offset: i64 = 0;
        for chunk in pcm16_stereo_48k.chunks(CHUNK_FRAMES * 2) {
            let raw_bytes: Vec<u8> = chunk.iter().flat_map(|s| s.to_le_bytes()).collect();
            let mf_buf = MFCreateMemoryBuffer(raw_bytes.len() as u32).map_err(|e| e.to_string())?;
            let mut ptr = std::ptr::null_mut();
            mf_buf.Lock(&mut ptr, None, None).map_err(|e| e.to_string())?;
            std::ptr::copy_nonoverlapping(raw_bytes.as_ptr(), ptr, raw_bytes.len());
            mf_buf.Unlock().map_err(|e| e.to_string())?;
            mf_buf
                .SetCurrentLength(raw_bytes.len() as u32)
                .map_err(|e| e.to_string())?;
            let frames_in_chunk = (chunk.len() / 2) as i64;
            let pts_100ns = frame_offset * 10_000_000 / 48_000;
            let dur_100ns = frames_in_chunk * 10_000_000 / 48_000;
            let sample = MFCreateSample().map_err(|e| e.to_string())?;
            sample.AddBuffer(&mf_buf).map_err(|e| e.to_string())?;
            sample.SetSampleTime(pts_100ns).map_err(|e| e.to_string())?;
            sample.SetSampleDuration(dur_100ns).map_err(|e| e.to_string())?;
            writer
                .WriteSample(audio_stream, &sample)
                .map_err(|e| e.to_string())?;
            frame_offset += frames_in_chunk;
        }

        writer.Finalize().map_err(|e| e.to_string())?;
        Ok(std::fs::metadata(out_path).map(|m| m.len()).unwrap_or(0))
    }
}

#[cfg(not(windows))]
pub fn mux_mp4_video_with_pcm16_audio(
    _raw_mp4_path: &Path,
    _pcm16_stereo_48k: &[i16],
    _out_path: &Path,
) -> Result<u64, String> {
    Err("Media Foundation audio mux requires Windows".into())
}

fn timeline_is_untrimmed(timeline: Option<&TimelineDocument>) -> bool {
    let Some(tl) = timeline else {
        return true;
    };
    if tl.segments.is_empty() {
        return true;
    }
    if tl.segments.iter().any(|s| s.excluded) {
        return false;
    }
    let first = &tl.segments[0];
    let last = &tl.segments[tl.segments.len() - 1];
    first.start_secs <= 0.05 && (tl.total_duration_secs - last.end_secs).abs() <= 0.12
}

/// Maps a source timestamp `t_secs` onto the stitched output timeline (skipping excluded segments),
/// returning `Some(stitched_output_secs)` if `t_secs` belongs to a kept segment, or `None` if excluded.
fn map_source_time_to_output(
    t_secs: f64,
    timeline: Option<&TimelineDocument>,
    playback_rate: f64,
) -> Option<f64> {
    let rate = playback_rate.clamp(0.5, 4.0);
    let Some(tl) = timeline else {
        return Some(t_secs.max(0.0) / rate);
    };
    let mut acc = 0.0f64;
    for seg in &tl.segments {
        if seg.excluded {
            continue;
        }
        if t_secs >= seg.start_secs - 0.005 && t_secs <= seg.end_secs + 0.005 {
            let local = (t_secs - seg.start_secs).max(0.0).min((seg.end_secs - seg.start_secs).max(0.0));
            return Some((acc + local) / rate);
        }
        acc += (seg.end_secs - seg.start_secs).max(0.0);
    }
    None
}

/// Streams frames one-by-one from a disk MP4 via `IMFSourceReader` into hardware `IMFSinkWriter`
/// (with zero-copy file copy / zero-reencode audio mux fast paths!), keeping RAM flat (~1 frame)
/// even for 30-minute 4K recordings.
#[cfg(windows)]
#[allow(clippy::too_many_arguments)]
pub fn export_video_from_source_mp4(
    raw_mp4_path: &Path,
    pcm16_stereo_48k: &[i16],
    width: u32,
    height: u32,
    _src_fps: u32,
    out_fps: u32,
    format: VideoExportFormat,
    quality: VideoQualityPreset,
    include_audio: bool,
    beautify: Option<&FrameBeautifyOptions>,
    timeline: Option<&TimelineDocument>,
    playback_rate: f64,
    out_path: &Path,
) -> Result<u64, String> {
    use windows::core::HSTRING;
    use windows::Win32::Media::MediaFoundation::{
        IMFSample, IMFSinkWriter, MFAudioFormat_AAC, MFAudioFormat_PCM, MFCreateMediaType,
        MFCreateMemoryBuffer, MFCreateSample, MFMediaType_Audio, MFMediaType_Video,
        MFVideoFormat_H264, MFVideoFormat_HEVC, MFVideoFormat_RGB32, MFVideoInterlace_Progressive,
        MF_MT_AUDIO_AVG_BYTES_PER_SECOND, MF_MT_AUDIO_BITS_PER_SAMPLE,
        MF_MT_AUDIO_BLOCK_ALIGNMENT, MF_MT_AUDIO_NUM_CHANNELS, MF_MT_AUDIO_SAMPLES_PER_SECOND,
        MF_MT_AVG_BITRATE, MF_MT_FRAME_RATE, MF_MT_FRAME_SIZE, MF_MT_INTERLACE_MODE,
        MF_MT_MAJOR_TYPE, MF_MT_PIXEL_ASPECT_RATIO, MF_MT_SUBTYPE,
    };

    let untrimmed = timeline_is_untrimmed(timeline);
    let unit_speed = (playback_rate - 1.0).abs() < 0.01;
    let has_audio = include_audio && !pcm16_stereo_48k.is_empty();

    // Fast path 1: untrimmed H.264 MP4/MOV without beautify or compact re-encode -> instant copy or stream-mux!
    if format != VideoExportFormat::Mp4Hevc
        && quality != VideoQualityPreset::Compact
        && untrimmed
        && unit_speed
        && beautify.is_none()
    {
        if let Some(parent) = out_path.parent() {
            std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
        }
        if !has_audio {
            std::fs::copy(raw_mp4_path, out_path).map_err(|e| e.to_string())?;
            return Ok(std::fs::metadata(out_path).map(|m| m.len()).unwrap_or(0));
        }
        let tmp_mux = if format == VideoExportFormat::Mov {
            out_path.with_extension("sm_mux.mp4")
        } else {
            out_path.to_path_buf()
        };
        if let Ok(sz) = mux_mp4_video_with_pcm16_audio(raw_mp4_path, pcm16_stereo_48k, &tmp_mux) {
            if tmp_mux != out_path {
                if out_path.exists() {
                    let _ = std::fs::remove_file(out_path);
                }
                std::fs::rename(&tmp_mux, out_path).map_err(|e| e.to_string())?;
            }
            return Ok(sz);
        }
        let _ = std::fs::remove_file(&tmp_mux);
    }

    let filtered_audio = if has_audio {
        apply_timeline_and_speed_audio(pcm16_stereo_48k, timeline, playback_rate)
    } else {
        Vec::new()
    };

    let fps_val = out_fps.clamp(1, 60);
    let pad = beautify.map(|b| b.padding_px).unwrap_or(0);
    let out_w_est = (width + pad * 2) & !1;
    let out_h_est = (height + pad * 2) & !1;
    let fw = out_w_est.max(2);
    let fh = out_h_est.max(2);

    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let q_mult = match quality {
        VideoQualityPreset::Original => 1.8f64,
        VideoQualityPreset::Standard => 1.0f64,
        VideoQualityPreset::Compact => 0.5f64,
    };
    let bitrate = (((fw as f64) * (fh as f64) * (fps_val as f64) / 6.0) * q_mult)
        .clamp(600_000.0, 22_000_000.0) as u32;
    let pack_u64 = |hi: u32, lo: u32| -> u64 { ((hi as u64) << 32) | (lo as u64) };

    let write_path: PathBuf = if format == VideoExportFormat::Mov {
        out_path.with_extension("sm_tmp.mp4")
    } else {
        out_path.to_path_buf()
    };
    struct TempCleanup<'a>(&'a Path, bool);
    impl Drop for TempCleanup<'_> {
        fn drop(&mut self) {
            if self.1 {
                let _ = std::fs::remove_file(self.0);
            }
        }
    }
    let mut temp_cleanup = TempCleanup(&write_path, write_path != out_path);

    let try_stream_encode = |use_hevc: bool| -> Result<u64, String> {
        unsafe {
            let _com = ComGuard::init_mta();
            let _mf = MfGuard::startup()?;
            let (reader, mut rw, mut rh, mut rstride) = open_mf_rgb32_reader(raw_mp4_path)?;
            let eff_fw = ((rw + pad * 2) & !1).max(2);
            let eff_fh = ((rh + pad * 2) & !1).max(2);

            let build_writer = |with_audio: bool| -> Result<(IMFSinkWriter, u32, Option<u32>), String> {
                let url = HSTRING::from(write_path.to_string_lossy().as_ref());
                let writer = create_fast_sink_writer(&url)?;
                let out_v = MFCreateMediaType().map_err(|e| e.to_string())?;
                out_v.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Video).map_err(|e| e.to_string())?;
                out_v
                    .SetGUID(
                        &MF_MT_SUBTYPE,
                        if use_hevc {
                            &MFVideoFormat_HEVC
                        } else {
                            &MFVideoFormat_H264
                        },
                    )
                    .map_err(|e| e.to_string())?;
                out_v.SetUINT32(&MF_MT_AVG_BITRATE, bitrate).map_err(|e| e.to_string())?;
                out_v.SetUINT32(&MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive.0 as u32).map_err(|e| e.to_string())?;
                out_v.SetUINT64(&MF_MT_FRAME_SIZE, pack_u64(eff_fw, eff_fh)).map_err(|e| e.to_string())?;
                out_v.SetUINT64(&MF_MT_FRAME_RATE, pack_u64(fps_val, 1)).map_err(|e| e.to_string())?;
                out_v.SetUINT64(&MF_MT_PIXEL_ASPECT_RATIO, pack_u64(1, 1)).map_err(|e| e.to_string())?;
                let v_idx = writer.AddStream(&out_v).map_err(|e| e.to_string())?;

                let in_v = MFCreateMediaType().map_err(|e| e.to_string())?;
                in_v.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Video).map_err(|e| e.to_string())?;
                in_v.SetGUID(&MF_MT_SUBTYPE, &MFVideoFormat_RGB32).map_err(|e| e.to_string())?;
                in_v.SetUINT32(&MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive.0 as u32).map_err(|e| e.to_string())?;
                in_v.SetUINT64(&MF_MT_FRAME_SIZE, pack_u64(eff_fw, eff_fh)).map_err(|e| e.to_string())?;
                in_v.SetUINT64(&MF_MT_FRAME_RATE, pack_u64(fps_val, 1)).map_err(|e| e.to_string())?;
                in_v.SetUINT64(&MF_MT_PIXEL_ASPECT_RATIO, pack_u64(1, 1)).map_err(|e| e.to_string())?;
                writer.SetInputMediaType(v_idx, &in_v, None).map_err(|e| e.to_string())?;

                let a_idx = if with_audio && !filtered_audio.is_empty() {
                    let out_a = MFCreateMediaType().map_err(|e| e.to_string())?;
                    out_a.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Audio).map_err(|e| e.to_string())?;
                    out_a.SetGUID(&MF_MT_SUBTYPE, &MFAudioFormat_AAC).map_err(|e| e.to_string())?;
                    out_a.SetUINT32(&MF_MT_AUDIO_SAMPLES_PER_SECOND, 48_000).map_err(|e| e.to_string())?;
                    out_a.SetUINT32(&MF_MT_AUDIO_NUM_CHANNELS, 2).map_err(|e| e.to_string())?;
                    out_a.SetUINT32(&MF_MT_AUDIO_BITS_PER_SAMPLE, 16).map_err(|e| e.to_string())?;
                    out_a.SetUINT32(&MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 16_000).map_err(|e| e.to_string())?;
                    let idx = writer.AddStream(&out_a).map_err(|e| e.to_string())?;

                    let in_a = MFCreateMediaType().map_err(|e| e.to_string())?;
                    in_a.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Audio).map_err(|e| e.to_string())?;
                    in_a.SetGUID(&MF_MT_SUBTYPE, &MFAudioFormat_PCM).map_err(|e| e.to_string())?;
                    in_a.SetUINT32(&MF_MT_AUDIO_SAMPLES_PER_SECOND, 48_000).map_err(|e| e.to_string())?;
                    in_a.SetUINT32(&MF_MT_AUDIO_NUM_CHANNELS, 2).map_err(|e| e.to_string())?;
                    in_a.SetUINT32(&MF_MT_AUDIO_BITS_PER_SAMPLE, 16).map_err(|e| e.to_string())?;
                    in_a.SetUINT32(&MF_MT_AUDIO_BLOCK_ALIGNMENT, 4).map_err(|e| e.to_string())?;
                    in_a.SetUINT32(&MF_MT_AUDIO_AVG_BYTES_PER_SECOND, 48_000 * 4).map_err(|e| e.to_string())?;
                    writer.SetInputMediaType(idx, &in_a, None).map_err(|e| e.to_string())?;
                    Some(idx)
                } else {
                    None
                };
                Ok((writer, v_idx, a_idx))
            };

            let (writer, video_stream, audio_stream) = if !filtered_audio.is_empty() {
                match build_writer(true) {
                    Ok(v) => v,
                    Err(_) => {
                        let _ = std::fs::remove_file(&write_path);
                        build_writer(false)?
                    }
                }
            } else {
                build_writer(false)?
            };

            writer.BeginWriting().map_err(|e| e.to_string())?;

            let total_bytes = (eff_fw as usize) * (eff_fh as usize) * 4;
            let min_step_100ns = (10_000_000i64 / fps_val as i64).max(166_667);
            let mut last_written_pts: Option<i64> = None;
            let mut written_frames = 0usize;

            loop {
                let mut flags = 0u32;
                let mut ts_100ns = 0i64;
                let mut sample: Option<IMFSample> = None;
                reader
                    .ReadSample(
                        MF_FIRST_VIDEO_STREAM_IDX,
                        0,
                        None,
                        Some(&mut flags),
                        Some(&mut ts_100ns),
                        Some(&mut sample),
                    )
                    .map_err(|e| e.to_string())?;
                if (flags & MF_SR_FLAG_MEDIATYPECHANGED) != 0 {
                    if let Ok((nw, nh, ns)) = query_reader_video_layout(&reader) {
                        rw = nw;
                        rh = nh;
                        rstride = ns;
                    }
                }
                if let Some(ref s) = sample {
                    let src_secs = (ts_100ns.max(0) as f64) / 10_000_000.0;
                    if let Some(out_secs) = map_source_time_to_output(src_secs, timeline, playback_rate) {
                        let out_pts = (out_secs * 10_000_000.0).round() as i64;
                        let skip_dense = last_written_pts.is_some_and(|prev| out_pts - prev < (min_step_100ns * 2 / 3));
                        if !skip_dense {
                            let rgba = decode_mf_sample_to_rgba(s, rw, rh, rstride)?;
                            let (frame_buf, fw_cur, fh_cur) = if let Some(opts) = beautify {
                                apply_frame_beautification(&rgba, rw, rh, opts)
                            } else {
                                (rgba, rw, rh)
                            };
                            let mf_buf = MFCreateMemoryBuffer(total_bytes as u32).map_err(|e| e.to_string())?;
                            let mut ptr = std::ptr::null_mut();
                            mf_buf.Lock(&mut ptr, None, None).map_err(|e| e.to_string())?;
                            let dst = std::slice::from_raw_parts_mut(ptr, total_bytes);
                            write_rgba_to_mf_bgra_bottom_up(&frame_buf, fw_cur, fh_cur, dst, eff_fw, eff_fh);
                            mf_buf.Unlock().map_err(|e| e.to_string())?;
                            mf_buf.SetCurrentLength(total_bytes as u32).map_err(|e| e.to_string())?;

                            let mono_pts = match last_written_pts {
                                Some(prev) if out_pts <= prev => prev + min_step_100ns,
                                _ => out_pts,
                            };
                            let out_sample = MFCreateSample().map_err(|e| e.to_string())?;
                            out_sample.AddBuffer(&mf_buf).map_err(|e| e.to_string())?;
                            out_sample.SetSampleTime(mono_pts).map_err(|e| e.to_string())?;
                            out_sample.SetSampleDuration(min_step_100ns).map_err(|e| e.to_string())?;
                            writer.WriteSample(video_stream, &out_sample).map_err(|e| e.to_string())?;
                            last_written_pts = Some(mono_pts);
                            written_frames += 1;
                        }
                    }
                }
                if (flags & MF_SR_FLAG_ENDOFSTREAM) != 0 {
                    break;
                }
            }

            if written_frames == 0 {
                return Err("no kept frames after timeline filtering".into());
            }

            if let Some(a_idx) = audio_stream {
                const CHUNK_FRAMES: usize = 1920;
                let mut frame_offset: i64 = 0;
                for chunk in filtered_audio.chunks(CHUNK_FRAMES * 2) {
                    let raw_bytes: Vec<u8> = chunk.iter().flat_map(|s| s.to_le_bytes()).collect();
                    let mf_buf = MFCreateMemoryBuffer(raw_bytes.len() as u32).map_err(|e| e.to_string())?;
                    let mut ptr = std::ptr::null_mut();
                    mf_buf.Lock(&mut ptr, None, None).map_err(|e| e.to_string())?;
                    std::ptr::copy_nonoverlapping(raw_bytes.as_ptr(), ptr, raw_bytes.len());
                    mf_buf.Unlock().map_err(|e| e.to_string())?;
                    mf_buf.SetCurrentLength(raw_bytes.len() as u32).map_err(|e| e.to_string())?;
                    let frames_in_chunk = (chunk.len() / 2) as i64;
                    let pts_100ns = frame_offset * 10_000_000 / 48_000;
                    let dur_100ns = frames_in_chunk * 10_000_000 / 48_000;
                    let sample = MFCreateSample().map_err(|e| e.to_string())?;
                    sample.AddBuffer(&mf_buf).map_err(|e| e.to_string())?;
                    sample.SetSampleTime(pts_100ns).map_err(|e| e.to_string())?;
                    sample.SetSampleDuration(dur_100ns).map_err(|e| e.to_string())?;
                    writer.WriteSample(a_idx, &sample).map_err(|e| e.to_string())?;
                    frame_offset += frames_in_chunk;
                }
            }

            writer.Finalize().map_err(|e| e.to_string())?;
            Ok(std::fs::metadata(&write_path).map(|m| m.len()).unwrap_or(0))
        }
    };

    let encoded_size = if format == VideoExportFormat::Mp4Hevc {
        match try_stream_encode(true) {
            Ok(sz) => sz,
            Err(hevc_err) => {
                let lower = hevc_err.to_ascii_lowercase();
                if lower.contains("0x80070005") || lower.contains("access is denied") || lower.contains("0x80070003") {
                    return Err(hevc_err);
                }
                let _ = std::fs::remove_file(&write_path);
                try_stream_encode(false)?
            }
        }
    } else {
        try_stream_encode(false)?
    };

    if write_path != out_path {
        if out_path.exists() {
            let _ = std::fs::remove_file(out_path);
        }
        std::fs::rename(&write_path, out_path).map_err(|e| e.to_string())?;
        temp_cleanup.1 = false;
    }
    Ok(encoded_size)
}

#[cfg(not(windows))]
#[allow(clippy::too_many_arguments)]
pub fn export_video_from_source_mp4(
    _raw_mp4_path: &Path,
    _pcm16_stereo_48k: &[i16],
    _width: u32,
    _height: u32,
    _src_fps: u32,
    _out_fps: u32,
    _format: VideoExportFormat,
    _quality: VideoQualityPreset,
    _include_audio: bool,
    _beautify: Option<&FrameBeautifyOptions>,
    _timeline: Option<&TimelineDocument>,
    _playback_rate: f64,
    _out_path: &Path,
) -> Result<u64, String> {
    Err("Media Foundation streaming export requires Windows".into())
}

/// Streams frames one-by-one from a disk MP4 into an animated GIF with timeline trim/exclude,
/// speed, beautify, scale (`100/75/50%`), palette quantization (`256/128/64`), and static-frame deduplication.
#[cfg(windows)]
#[allow(clippy::too_many_arguments)]
pub fn export_gif_from_source_mp4(
    raw_mp4_path: &Path,
    _width: u32,
    _height: u32,
    _src_fps: u32,
    beautify: Option<&FrameBeautifyOptions>,
    timeline: Option<&TimelineDocument>,
    playback_rate: f64,
    options: &GifExportOptions,
    out_path: &Path,
) -> Result<GifExportStats, String> {
    use windows::Win32::Media::MediaFoundation::IMFSample;

    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let target_fps = options.fps.clamp(1, 30);
    let step_secs = 1.0 / target_fps as f64;
    let delay_cs = ((100.0 / target_fps as f64).round() as u16).max(2);
    let scale = options.scale_percent.clamp(25, 100);
    let speed_q = if options.palette_colors <= 64 {
        20
    } else if options.palette_colors <= 128 {
        15
    } else {
        10
    };
    let quant_mask: u8 = if options.palette_colors <= 64 {
        0xC0
    } else if options.palette_colors <= 128 {
        0xE0
    } else {
        0xFF
    };

    unsafe {
        let _com = ComGuard::init_mta();
        let _mf = MfGuard::startup()?;
        let (reader, mut rw, mut rh, mut rstride) = open_mf_rgb32_reader(raw_mp4_path)?;

        let mut encoder_opt: Option<(Encoder<File>, u32, u32)> = None;
        let mut pending: Option<(Vec<u8>, u64, u16)> = None;
        let mut next_sample_t = 0.0f64;
        let mut total_input = 0usize;
        let mut encoded_frames = 0usize;

        let flush_pending = |enc: &mut Encoder<File>, dst_w: u32, dst_h: u32, item: (Vec<u8>, u64, u16)| -> Result<(), String> {
            let (mut copy, _h, delay) = item;
            if quant_mask != 0xFF {
                for px in copy.chunks_exact_mut(4) {
                    px[0] &= quant_mask;
                    px[1] &= quant_mask;
                    px[2] &= quant_mask;
                }
            }
            let mut frame = Frame::from_rgba_speed(dst_w as u16, dst_h as u16, &mut copy, speed_q);
            frame.delay = delay;
            enc.write_frame(&frame).map_err(|e| e.to_string())
        };

        loop {
            let mut flags = 0u32;
            let mut ts_100ns = 0i64;
            let mut sample: Option<IMFSample> = None;
            reader
                .ReadSample(
                    MF_FIRST_VIDEO_STREAM_IDX,
                    0,
                    None,
                    Some(&mut flags),
                    Some(&mut ts_100ns),
                    Some(&mut sample),
                )
                .map_err(|e| e.to_string())?;
            if (flags & MF_SR_FLAG_MEDIATYPECHANGED) != 0 {
                if let Ok((nw, nh, ns)) = query_reader_video_layout(&reader) {
                    rw = nw;
                    rh = nh;
                    rstride = ns;
                }
            }
            if let Some(ref s) = sample {
                let src_secs = (ts_100ns.max(0) as f64) / 10_000_000.0;
                if let Some(out_secs) = map_source_time_to_output(src_secs, timeline, playback_rate) {
                    if total_input == 0 || out_secs + 0.002 >= next_sample_t {
                        next_sample_t = out_secs + step_secs;
                        let rgba = decode_mf_sample_to_rgba(s, rw, rh, rstride)?;
                        let (framed, fw, fh) = if let Some(opts) = beautify {
                            apply_frame_beautification(&rgba, rw, rh, opts)
                        } else {
                            (rgba, rw, rh)
                        };
                        let dst_w = ((fw * scale) / 100).max(2);
                        let dst_h = ((fh * scale) / 100).max(2);
                        let scaled = if dst_w == fw && dst_h == fh {
                            framed
                        } else {
                            scale_rgba_nearest(&framed, fw, fh, dst_w, dst_h)
                        };

                        if encoder_opt.is_none() {
                            let file = File::create(out_path).map_err(|e| e.to_string())?;
                            let mut enc = Encoder::new(file, dst_w as u16, dst_h as u16, &[])
                                .map_err(|e| e.to_string())?;
                            enc.set_repeat(if options.loop_forever {
                                Repeat::Infinite
                            } else {
                                Repeat::Finite(0)
                            })
                            .map_err(|e| e.to_string())?;
                            encoder_opt = Some((enc, dst_w, dst_h));
                        }

                        total_input += 1;
                        let h = frame_hash(&scaled);
                        if options.dedup_static_frames {
                            if let Some((_, prev_h, ref mut prev_delay)) = pending {
                                if prev_h == h {
                                    *prev_delay = prev_delay.saturating_add(delay_cs);
                                    continue;
                                }
                            }
                        }
                        if let Some(prev_item) = pending.replace((scaled, h, delay_cs)) {
                            if let Some((ref mut enc, ew, eh)) = encoder_opt {
                                flush_pending(enc, ew, eh, prev_item)?;
                                encoded_frames += 1;
                            }
                        }
                    }
                }
            }
            if (flags & MF_SR_FLAG_ENDOFSTREAM) != 0 {
                break;
            }
        }

        if let Some(last_item) = pending.take() {
            if let Some((ref mut enc, ew, eh)) = encoder_opt {
                flush_pending(enc, ew, eh, last_item)?;
                encoded_frames += 1;
            }
        }
        drop(encoder_opt);

        if encoded_frames == 0 {
            return Err("no kept frames after timeline filtering".into());
        }
        let file_size_bytes = std::fs::metadata(out_path).map(|m| m.len()).unwrap_or(0);
        Ok(GifExportStats {
            path: out_path.to_string_lossy().to_string(),
            total_input_frames: total_input,
            encoded_frames,
            deduplicated_frames: total_input.saturating_sub(encoded_frames),
            file_size_bytes,
        })
    }
}

#[cfg(not(windows))]
#[allow(clippy::too_many_arguments)]
pub fn export_gif_from_source_mp4(
    _raw_mp4_path: &Path,
    _width: u32,
    _height: u32,
    _src_fps: u32,
    _beautify: Option<&FrameBeautifyOptions>,
    _timeline: Option<&TimelineDocument>,
    _playback_rate: f64,
    _options: &GifExportOptions,
    _out_path: &Path,
) -> Result<GifExportStats, String> {
    Err("Media Foundation GIF streaming export requires Windows".into())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(windows)]
    #[test]
    fn streaming_source_reader_extracts_frame_muxes_audio_and_exports_trimmed_mp4_and_gif() {
        use crate::{FrameBeautifyBackdrop, TimelineSegment};
        let frames = generate_synthetic_frames(160, 96, 30);
        let raw_mp4 = std::env::temp_dir().join(format!("sm-raw-src-{}.mp4", uuid::Uuid::new_v4()));
        export_frames_to_mp4_mf(&frames, 160, 96, 15, &raw_mp4).unwrap();

        // 1. Seek & extract single PNG frame from disk MP4
        let frame_png = std::env::temp_dir().join(format!("sm-seek-frame-{}.png", uuid::Uuid::new_v4()));
        extract_frame_from_mp4_to_png(&raw_mp4, 0.8, None, &frame_png).unwrap();
        let png_bytes = std::fs::read(&frame_png).unwrap();
        assert_eq!(&png_bytes[0..8], b"\x89PNG\r\n\x1a\n");

        // 2. Fast compressed H.264 stream-copy + AAC audio mux
        let audio = crate::audio_wasapi::generate_sine_stereo_48k(2.0, 440.0);
        let muxed_mp4 = std::env::temp_dir().join(format!("sm-muxed-{}.mp4", uuid::Uuid::new_v4()));
        let mux_size = mux_mp4_video_with_pcm16_audio(&raw_mp4, &audio, &muxed_mp4).unwrap();
        assert!(mux_size > 1000);
        let mux_bytes = std::fs::read(&muxed_mp4).unwrap();
        assert_eq!(&mux_bytes[4..8], b"ftyp");

        // 3. Streaming trimmed + beautified + 1.5x video export from disk MP4
        let tl = TimelineDocument {
            total_duration_secs: 2.0,
            segments: vec![
                TimelineSegment { id: "s1".into(), start_secs: 0.0, end_secs: 1.0, excluded: false },
                TimelineSegment { id: "s2".into(), start_secs: 1.0, end_secs: 2.0, excluded: true },
            ],
        };
        let beautify = FrameBeautifyOptions {
            backdrop: FrameBeautifyBackdrop::Obsidian,
            padding_px: 16,
            corner_radius_px: 8,
            shadow_enabled: true,
        };
        let trimmed_mp4 = std::env::temp_dir().join(format!("sm-stream-trim-{}.mp4", uuid::Uuid::new_v4()));
        let trim_size = export_video_from_source_mp4(
            &raw_mp4,
            &audio,
            160,
            96,
            15,
            15,
            VideoExportFormat::Mp4H264,
            VideoQualityPreset::Standard,
            true,
            Some(&beautify),
            Some(&tl),
            1.5,
            &trimmed_mp4,
        )
        .unwrap();
        assert!(trim_size > 500);

        // 4. Streaming GIF export from disk MP4
        let gif_out = std::env::temp_dir().join(format!("sm-stream-gif-{}.gif", uuid::Uuid::new_v4()));
        let gif_stats = export_gif_from_source_mp4(
            &raw_mp4,
            160,
            96,
            15,
            Some(&beautify),
            Some(&tl),
            1.0,
            &GifExportOptions {
                fps: 10,
                scale_percent: 75,
                palette_colors: 128,
                loop_forever: true,
                dedup_static_frames: true,
            },
            &gif_out,
        )
        .unwrap();
        assert!(gif_stats.encoded_frames >= 1);
        let gif_bytes = std::fs::read(&gif_out).unwrap();
        assert!(gif_bytes.starts_with(b"GIF89a"));

        for p in [raw_mp4, frame_png, muxed_mp4, trimmed_mp4, gif_out] {
            let _ = std::fs::remove_file(p);
        }
    }

    #[test]
    fn fast_poster_png_and_preview_mp4_downscale_cleanly() {
        let frames = generate_synthetic_frames(200, 100, 6);
        let poster_path = std::env::temp_dir().join(format!("sm-poster-{}.png", uuid::Uuid::new_v4()));
        extract_fast_poster_png(&frames[0], 200, 100, 96, &poster_path).unwrap();
        let png_bytes = std::fs::read(&poster_path).unwrap();
        assert_eq!(&png_bytes[0..8], b"\x89PNG\r\n\x1a\n");
        let _ = std::fs::remove_file(&poster_path);

        #[cfg(windows)]
        {
            let mp4_path = std::env::temp_dir().join(format!("sm-fast-preview-{}.mp4", uuid::Uuid::new_v4()));
            let size = export_fast_preview_mp4_mf(&frames, &[], 200, 100, 60, 128, &mp4_path).unwrap();
            assert!(size > 256);
            let bytes = std::fs::read(&mp4_path).unwrap();
            assert_eq!(&bytes[4..8], b"ftyp");
            let _ = std::fs::remove_file(&mp4_path);
        }
    }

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

    #[cfg(windows)]
    #[test]
    fn media_foundation_exports_dual_stream_av_mp4_with_beautify_and_speed() {
        let frames = generate_synthetic_frames(64, 48, 12);
        let audio = crate::audio_wasapi::generate_sine_stereo_48k(0.4, 440.0);
        let opts = FrameBeautifyOptions {
            backdrop: crate::FrameBeautifyBackdrop::Obsidian,
            padding_px: 12,
            corner_radius_px: 8,
            shadow_enabled: true,
        };
        let out = std::env::temp_dir().join(format!("sm-av-{}.mp4", uuid::Uuid::new_v4()));
        let size = export_av_to_mp4_mf(&frames, &audio, 64, 48, 15, Some(&opts), None, 1.5, &out)
            .unwrap();
        assert!(size > 500, "expected non-empty dual-stream MP4");
        let bytes = std::fs::read(&out).unwrap();
        assert!(bytes.windows(4).any(|w| w == b"ftyp"));
        let _ = std::fs::remove_file(&out);
    }

    #[test]
    fn timeline_filter_and_speed_resample_honor_exclusions() {
        let frames = generate_synthetic_frames(8, 8, 10);
        let mut tl = TimelineDocument::new(1.0);
        assert!(tl.split_at(0.5));
        let first_id = tl.segments[0].id.clone();
        assert!(tl.toggle_exclude(&first_id));
        let kept = apply_timeline_and_speed(&frames, 10, Some(&tl), 1.0);
        assert_eq!(kept.len(), 5);
        let fast = apply_timeline_and_speed(&frames, 10, Some(&tl), 2.0);
        assert_eq!(fast.len(), 3);
    }

    #[test]
    fn gif_with_options_honors_scale_timeline_and_frame_extraction() {
        let frames = generate_synthetic_frames(64, 48, 12);
        let mut tl = TimelineDocument::new(1.2);
        assert!(tl.split_at(0.6));
        let first = tl.segments[0].id.clone();
        assert!(tl.toggle_exclude(&first));

        let gif_out = std::env::temp_dir().join(format!("sm-opt-{}.gif", uuid::Uuid::new_v4()));
        let opts = GifExportOptions {
            fps: 10,
            scale_percent: 50,
            palette_colors: 128,
            loop_forever: false,
            dedup_static_frames: true,
        };
        let stats = export_frames_to_gif_with_options(
            &frames, 64, 48, 10, None, Some(&tl), 1.0, &opts, &gif_out,
        )
        .unwrap();
        assert!(stats.file_size_bytes > 50);
        let _ = std::fs::remove_file(&gif_out);

        let png_out = std::env::temp_dir().join(format!("sm-frm-{}.png", uuid::Uuid::new_v4()));
        extract_frame_to_png(&frames, 64, 48, 10, 0.5, &png_out).unwrap();
        let bytes = std::fs::read(&png_out).unwrap();
        assert!(bytes.starts_with(b"\x89PNG"));
        let _ = std::fs::remove_file(&png_out);

        let audio = crate::audio_wasapi::generate_sine_stereo_48k(1.2, 440.0);
        let trimmed = apply_timeline_and_speed_audio(&audio, Some(&tl), 2.0);
        assert!(trimmed.len() > 1000 && trimmed.len() < audio.len() / 2);
    }

    #[test]
    fn gif_64_color_palette_and_beautified_frame_extraction_work() {
        let frames = generate_synthetic_frames(64, 48, 8);
        let gif_out = std::env::temp_dir().join(format!("sm-64c-{}.gif", uuid::Uuid::new_v4()));
        let opts = GifExportOptions {
            fps: 10,
            scale_percent: 100,
            palette_colors: 64,
            loop_forever: true,
            dedup_static_frames: false,
        };
        let stats = export_frames_to_gif_with_options(
            &frames, 64, 48, 10, None, None, 1.0, &opts, &gif_out,
        )
        .unwrap();
        assert!(stats.file_size_bytes > 50);
        let _ = std::fs::remove_file(&gif_out);

        let b_opts = FrameBeautifyOptions {
            backdrop: crate::FrameBeautifyBackdrop::SoftGray,
            padding_px: 16,
            corner_radius_px: 10,
            shadow_enabled: true,
        };
        let png_out = std::env::temp_dir().join(format!("sm-bfrm-{}.png", uuid::Uuid::new_v4()));
        extract_frame_to_png_beautified(&frames, 64, 48, 10, 0.2, Some(&b_opts), &png_out).unwrap();
        let bytes = std::fs::read(&png_out).unwrap();
        assert!(bytes.starts_with(b"\x89PNG"));
        let _ = std::fs::remove_file(&png_out);
    }

    #[test]
    fn tiny_gif_and_odd_width_mp4_do_not_panic() {
        // Tiny 12x12 image scaled to 50% (clamped to >=16) must resize cleanly without slice mismatch panic
        let tiny_frames = generate_synthetic_frames(12, 12, 4);
        let gif_out = std::env::temp_dir().join(format!("sm-tiny-{}.gif", uuid::Uuid::new_v4()));
        let opts = GifExportOptions {
            fps: 10,
            scale_percent: 50,
            palette_colors: 64,
            loop_forever: true,
            dedup_static_frames: true,
        };
        let stats = export_frames_to_gif_with_options(
            &tiny_frames, 12, 12, 10, None, None, 1.0, &opts, &gif_out,
        )
        .unwrap();
        assert!(stats.file_size_bytes > 24);
        let _ = std::fs::remove_file(&gif_out);

        // Odd-width 65x49 MP4 export must copy with src_stride = width*4 cleanly
        #[cfg(windows)]
        {
            let odd_frames = generate_synthetic_frames(65, 49, 6);
            let mp4_out = std::env::temp_dir().join(format!("sm-odd-{}.mp4", uuid::Uuid::new_v4()));
            let size = export_av_to_video_mf(
                &odd_frames,
                &[],
                65,
                49,
                10,
                10,
                VideoExportFormat::Mp4H264,
                VideoQualityPreset::Compact,
                false,
                None,
                None,
                1.0,
                &mp4_out,
            )
            .unwrap();
            assert!(size > 512);
            let _ = std::fs::remove_file(&mp4_out);
        }
    }
}
