//! Background region/full-screen recording session using Win32 GDI `BitBlt`
//! with monotonic zero-drift `PauseTimestampRetimer` and live-to-disk hardware H.264 streaming.

use crate::export::extract_fast_poster_png;
use crate::PauseTimestampRetimer;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use std::sync::Arc;
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

/// Upper bound on captured frames (108,000 frames = 30 min @ 60fps or 60 min @ 30fps).
/// Live-to-disk streaming keeps RAM flat (~40-60 MB) regardless of recording length or 4K size.
pub const MAX_CAPTURE_FRAMES: usize = 108_000;

#[derive(Debug, Clone)]
pub struct RecordedClip {
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub frames_rgba: Vec<Vec<u8>>,
    /// Real monotonic presentation timestamps (ns from recording start, pause-retimed) per frame.
    pub frame_pts_ns: Vec<u64>,
    pub duration_secs: f64,
    /// Path to live-encoded H.264 MP4 on disk when started with `start_region_streaming`.
    pub raw_mp4_path: Option<PathBuf>,
    /// Fast Frame 0 poster PNG written on start of recording.
    pub poster_path: Option<PathBuf>,
    /// Total frames captured/encoded during this recording.
    pub frame_count: usize,
}

pub struct RecordingSession {
    stop_flag: Arc<AtomicBool>,
    paused_flag: Arc<AtomicBool>,
    frame_count: Arc<AtomicUsize>,
    elapsed_ms: Arc<AtomicU64>,
    hit_frame_cap: Arc<AtomicBool>,
    raw_mp4_path: Option<PathBuf>,
    join: Option<JoinHandle<RecordedClip>>,
    region: (i32, i32, u32, u32),
    width: u32,
    height: u32,
    fps: u32,
}

impl RecordingSession {
    /// Starts recording a screen region `(x, y, width, height)` in physical pixels.
    /// If `width` or `height` is 0, captures the virtual screen bounds.
    pub fn start_region(x: i32, y: i32, width: u32, height: u32, fps: u32) -> Self {
        let clamped_fps = fps.clamp(1, 60);
        let (rx, ry, rw, rh) = resolve_region(x, y, width, height);
        // Ensure even dimensions for H.264 compatibility.
        let ew = (rw & !1).max(2);
        let eh = (rh & !1).max(2);

        let stop_flag = Arc::new(AtomicBool::new(false));
        let paused_flag = Arc::new(AtomicBool::new(false));
        let frame_count = Arc::new(AtomicUsize::new(0));
        let elapsed_ms = Arc::new(AtomicU64::new(0));
        let hit_frame_cap = Arc::new(AtomicBool::new(false));
        let stop_bg = Arc::clone(&stop_flag);
        let paused_bg = Arc::clone(&paused_flag);
        let count_bg = Arc::clone(&frame_count);
        let elapsed_bg = Arc::clone(&elapsed_ms);
        let cap_bg = Arc::clone(&hit_frame_cap);

        let handle = thread::Builder::new()
            .name("sm-recorder-loop".into())
            .spawn(move || {
                let mut frames = Vec::new();
                let mut pts_ns = Vec::new();
                let mut retimer = PauseTimestampRetimer::default();
                let origin = Instant::now();
                let frame_interval = Duration::from_secs_f64(1.0 / clamped_fps as f64);
                let mut was_paused = false;
                let mut last_pts_ns = 0u64;
                // Keep raw in-memory RGBA test buffer bounded (~360 MB)
                let frame_bytes = (ew as usize)
                    .saturating_mul(eh as usize)
                    .saturating_mul(4)
                    .max(1);
                let max_ram_frames = (360usize * 1024 * 1024 / frame_bytes).clamp(24, MAX_CAPTURE_FRAMES);

                while !stop_bg.load(Ordering::Relaxed) {
                    if frames.len() >= max_ram_frames {
                        cap_bg.store(true, Ordering::Relaxed);
                        break;
                    }
                    let tick_start = Instant::now();
                    let now_ns = origin.elapsed().as_nanos() as u64;
                    let is_paused = paused_bg.load(Ordering::Relaxed);
                    if is_paused {
                        if !was_paused {
                            retimer.pause(now_ns);
                            was_paused = true;
                        }
                        thread::sleep(Duration::from_millis(20));
                        continue;
                    } else if was_paused {
                        retimer.resume(now_ns);
                        was_paused = false;
                    }

                    if let Ok(rgba) = capture_gdi_rgba(rx, ry, ew as i32, eh as i32) {
                        let pts = retimer.retime(now_ns);
                        frames.push(rgba);
                        pts_ns.push(pts);
                        count_bg.store(frames.len(), Ordering::Relaxed);
                        elapsed_bg.store(pts / 1_000_000, Ordering::Relaxed);
                        last_pts_ns = pts;
                    }

                    let elapsed = tick_start.elapsed();
                    if elapsed < frame_interval {
                        thread::sleep(frame_interval - elapsed);
                    }
                }

                let duration_secs = if frames.is_empty() {
                    0.0
                } else {
                    let pts_secs = last_pts_ns as f64 / 1_000_000_000.0;
                    if pts_secs > 0.05 {
                        pts_secs + (1.0 / clamped_fps as f64)
                    } else {
                        frames.len() as f64 / clamped_fps as f64
                    }
                };
                let fc = frames.len();
                RecordedClip {
                    width: ew,
                    height: eh,
                    fps: clamped_fps,
                    frames_rgba: frames,
                    frame_pts_ns: pts_ns,
                    duration_secs,
                    raw_mp4_path: None,
                    poster_path: None,
                    frame_count: fc,
                }
            })
            .ok();

        Self {
            stop_flag,
            paused_flag,
            frame_count,
            elapsed_ms,
            hit_frame_cap,
            raw_mp4_path: None,
            join: handle,
            region: (rx, ry, ew, eh),
            width: ew,
            height: eh,
            fps: clamped_fps,
        }
    }

    /// Starts long-running screen recording streaming directly to `raw_mp4_path` via hardware-accelerated
    /// Media Foundation H.264 on a dedicated encoder thread. RAM stays flat (~40-60 MB) for 30+ minutes
    /// even on 4K displays, and `stop()` finalizes in ~30-70ms with the playable MP4 already on disk.
    pub fn start_region_streaming(
        x: i32,
        y: i32,
        width: u32,
        height: u32,
        fps: u32,
        raw_mp4_path: PathBuf,
        poster_png_path: PathBuf,
    ) -> Self {
        let clamped_fps = fps.clamp(1, 60);
        let (rx, ry, rw, rh) = resolve_region(x, y, width, height);
        let ew = (rw & !1).max(2);
        let eh = (rh & !1).max(2);

        let stop_flag = Arc::new(AtomicBool::new(false));
        let paused_flag = Arc::new(AtomicBool::new(false));
        let frame_count = Arc::new(AtomicUsize::new(0));
        let elapsed_ms = Arc::new(AtomicU64::new(0));
        let hit_frame_cap = Arc::new(AtomicBool::new(false));

        let stop_bg = Arc::clone(&stop_flag);
        let paused_bg = Arc::clone(&paused_flag);
        let count_bg = Arc::clone(&frame_count);
        let elapsed_bg = Arc::clone(&elapsed_ms);
        let cap_bg = Arc::clone(&hit_frame_cap);
        let mp4_for_thread = raw_mp4_path.clone();
        let poster_for_thread = poster_png_path.clone();

        let handle = thread::Builder::new()
            .name("sm-recorder-stream".into())
            .spawn(move || {
                #[cfg(windows)]
                {
                    let (tx, rx_enc) = std::sync::mpsc::sync_channel::<(Vec<u8>, u64)>(4);
                    let enc_mp4 = mp4_for_thread.clone();
                    let enc_handle = thread::Builder::new()
                        .name("sm-recorder-encoder".into())
                        .spawn(move || encode_streaming_bgra_loop(rx_enc, ew, eh, clamped_fps, &enc_mp4))
                        .ok();

                    let mut retimer = PauseTimestampRetimer::default();
                    let origin = Instant::now();
                    let frame_interval = Duration::from_secs_f64(1.0 / clamped_fps as f64);
                    let mut was_paused = false;
                    let mut last_pts_ns = 0u64;
                    let mut captured = 0usize;
                    let mut poster_saved: Option<PathBuf> = None;

                    while !stop_bg.load(Ordering::Relaxed) {
                        if captured >= MAX_CAPTURE_FRAMES {
                            cap_bg.store(true, Ordering::Relaxed);
                            break;
                        }
                        let tick_start = Instant::now();
                        let now_ns = origin.elapsed().as_nanos() as u64;
                        let is_paused = paused_bg.load(Ordering::Relaxed);
                        if is_paused {
                            if !was_paused {
                                retimer.pause(now_ns);
                                was_paused = true;
                            }
                            thread::sleep(Duration::from_millis(20));
                            continue;
                        } else if was_paused {
                            retimer.resume(now_ns);
                            was_paused = false;
                        }

                        if let Ok(bgra_bottom_up) = capture_gdi_bgra_bottom_up(rx, ry, ew as i32, eh as i32) {
                            let pts = retimer.retime(now_ns);
                            if captured == 0 {
                                let rgba0 = bgra_bottom_up_to_rgba_top_down(&bgra_bottom_up, ew, eh);
                                if extract_fast_poster_png(&rgba0, ew, eh, 960, &poster_for_thread).is_ok() {
                                    poster_saved = Some(poster_for_thread.clone());
                                }
                            }
                            // Bounded 4-frame channel guarantees flat RAM; if encoder momentarily lags on 4K,
                            // drop this single frame cleanly instead of accumulating gigabytes of raw RGBA.
                            match tx.try_send((bgra_bottom_up, pts)) {
                                Ok(()) => {
                                    captured += 1;
                                    count_bg.store(captured, Ordering::Relaxed);
                                    elapsed_bg.store(pts / 1_000_000, Ordering::Relaxed);
                                    last_pts_ns = pts;
                                }
                                Err(std::sync::mpsc::TrySendError::Full(_)) => {
                                    // Keep monotonic timer advancing even if encoder skipped 1 frame
                                    elapsed_bg.store(pts / 1_000_000, Ordering::Relaxed);
                                    last_pts_ns = pts;
                                }
                                Err(std::sync::mpsc::TrySendError::Disconnected(_)) => {
                                    break;
                                }
                            }
                        }

                        let elapsed = tick_start.elapsed();
                        if elapsed < frame_interval {
                            thread::sleep(frame_interval - elapsed);
                        }
                    }

                    // Signal encoder to drain remaining 0-3 frames and call IMFSinkWriter::Finalize().
                    drop(tx);
                    let enc_ok = enc_handle
                        .and_then(|h| h.join().ok())
                        .and_then(|r| r.ok())
                        .unwrap_or(0);

                    let duration_secs = if captured == 0 {
                        0.0
                    } else {
                        let pts_secs = last_pts_ns as f64 / 1_000_000_000.0;
                        if pts_secs > 0.05 {
                            pts_secs + (1.0 / clamped_fps as f64)
                        } else {
                            captured as f64 / clamped_fps as f64
                        }
                    };
                    let achieved_fps = if duration_secs > 0.05 {
                        ((captured as f64 / duration_secs).round() as u32).clamp(1, clamped_fps)
                    } else {
                        clamped_fps
                    };
                    RecordedClip {
                        width: ew,
                        height: eh,
                        fps: achieved_fps,
                        frames_rgba: Vec::new(),
                        frame_pts_ns: Vec::new(),
                        duration_secs,
                        raw_mp4_path: if enc_ok > 0 && mp4_for_thread.exists() {
                            Some(mp4_for_thread)
                        } else {
                            None
                        },
                        poster_path: poster_saved,
                        frame_count: captured,
                    }
                }
                #[cfg(not(windows))]
                {
                    let _ = (mp4_for_thread, poster_for_thread, stop_bg, paused_bg, count_bg, elapsed_bg, cap_bg);
                    RecordedClip {
                        width: ew,
                        height: eh,
                        fps: clamped_fps,
                        frames_rgba: Vec::new(),
                        frame_pts_ns: Vec::new(),
                        duration_secs: 0.0,
                        raw_mp4_path: None,
                        poster_path: None,
                        frame_count: 0,
                    }
                }
            })
            .ok();

        Self {
            stop_flag,
            paused_flag,
            frame_count,
            elapsed_ms,
            hit_frame_cap,
            raw_mp4_path: Some(raw_mp4_path),
            join: handle,
            region: (rx, ry, ew, eh),
            width: ew,
            height: eh,
            fps: clamped_fps,
        }
    }

    /// Monotonic pause-excluded elapsed recording time in seconds (ticks smoothly for 30+ minutes).
    pub fn elapsed_secs(&self) -> f64 {
        self.elapsed_ms.load(Ordering::Relaxed) as f64 / 1000.0
    }

    /// Current compressed file size on disk when streaming live to MP4.
    pub fn live_file_bytes(&self) -> u64 {
        self.raw_mp4_path
            .as_ref()
            .and_then(|p| std::fs::metadata(p).ok())
            .map(|m| m.len())
            .unwrap_or(0)
    }

    pub fn hit_frame_cap(&self) -> bool {
        self.hit_frame_cap.load(Ordering::Relaxed)
    }

    pub fn pause(&self) {
        self.paused_flag.store(true, Ordering::Relaxed);
    }

    pub fn resume(&self) {
        self.paused_flag.store(false, Ordering::Relaxed);
    }

    pub fn is_paused(&self) -> bool {
        self.paused_flag.load(Ordering::Relaxed)
    }

    pub fn captured_frame_count(&self) -> usize {
        self.frame_count.load(Ordering::Relaxed)
    }

    pub fn region(&self) -> (i32, i32, u32, u32) {
        self.region
    }

    pub fn dimensions(&self) -> (u32, u32, u32) {
        (self.width, self.height, self.fps)
    }

    /// Signals the background capture loop to exit immediately without blocking yet,
    /// allowing callers to stop video and audio capture threads in parallel.
    pub fn request_stop(&self) {
        self.stop_flag.store(true, Ordering::Relaxed);
    }

    pub fn stop(mut self) -> RecordedClip {
        self.stop_flag.store(true, Ordering::Relaxed);
        if let Some(handle) = self.join.take() {
            if let Ok(clip) = handle.join() {
                return clip;
            }
        }
        RecordedClip {
            width: self.width,
            height: self.height,
            fps: self.fps,
            frames_rgba: Vec::new(),
            frame_pts_ns: Vec::new(),
            duration_secs: 0.0,
            raw_mp4_path: None,
            poster_path: None,
            frame_count: 0,
        }
    }
}

impl Drop for RecordingSession {
    fn drop(&mut self) {
        self.stop_flag.store(true, Ordering::Relaxed);
        if let Some(handle) = self.join.take() {
            let _ = handle.join();
        }
    }
}

#[cfg(windows)]
fn resolve_region(x: i32, y: i32, w: u32, h: u32) -> (i32, i32, u32, u32) {
    use windows::Win32::UI::WindowsAndMessaging::{
        GetSystemMetrics, SM_CXSCREEN, SM_CXVIRTUALSCREEN, SM_CYSCREEN, SM_CYVIRTUALSCREEN,
        SM_XVIRTUALSCREEN, SM_YVIRTUALSCREEN,
    };
    if w > 0 && h > 0 {
        return (x, y, w, h);
    }
    unsafe {
        let vx = GetSystemMetrics(SM_XVIRTUALSCREEN);
        let vy = GetSystemMetrics(SM_YVIRTUALSCREEN);
        let vw = GetSystemMetrics(SM_CXVIRTUALSCREEN);
        let vh = GetSystemMetrics(SM_CYVIRTUALSCREEN);
        if vw > 0 && vh > 0 {
            (vx, vy, vw.max(64) as u32, vh.max(64) as u32)
        } else {
            let sw = GetSystemMetrics(SM_CXSCREEN).max(64) as u32;
            let sh = GetSystemMetrics(SM_CYSCREEN).max(64) as u32;
            (0, 0, sw, sh)
        }
    }
}

#[cfg(not(windows))]
fn resolve_region(x: i32, y: i32, w: u32, h: u32) -> (i32, i32, u32, u32) {
    (x, y, w.max(64), h.max(64))
}

/// Captures region directly into bottom-up BGRA (`biHeight = +h`), which matches
/// Windows Media Foundation `MFVideoFormat_RGB32` natively with ZERO CPU pixel swizzle or flip!
#[cfg(windows)]
fn capture_gdi_bgra_bottom_up(x: i32, y: i32, w: i32, h: i32) -> Result<Vec<u8>, String> {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::Graphics::Gdi::{
        BitBlt, CreateCompatibleBitmap, CreateCompatibleDC, DeleteDC, DeleteObject, GetDC,
        GetDIBits, ReleaseDC, SelectObject, BITMAPINFO, BITMAPINFOHEADER, BI_RGB, CAPTUREBLT,
        DIB_RGB_COLORS, HBITMAP, HDC, SRCCOPY,
    };

    struct ScreenDcGuard(HDC);
    impl Drop for ScreenDcGuard {
        fn drop(&mut self) {
            if !self.0.0.is_null() {
                unsafe { ReleaseDC(HWND::default(), self.0) };
            }
        }
    }
    struct MemDcGuard(HDC);
    impl Drop for MemDcGuard {
        fn drop(&mut self) {
            if !self.0.0.is_null() {
                unsafe {
                    let _ = DeleteDC(self.0);
                }
            }
        }
    }
    struct HbitmapGuard(HBITMAP);
    impl Drop for HbitmapGuard {
        fn drop(&mut self) {
            if !self.0.0.is_null() {
                unsafe {
                    let _ = DeleteObject(self.0);
                }
            }
        }
    }

    let byte_len = (w.max(1) as usize)
        .checked_mul(h.max(1) as usize)
        .and_then(|n| n.checked_mul(4))
        .ok_or_else(|| "capture dimensions overflow".to_string())?;
    unsafe {
        let screen_dc = GetDC(HWND::default());
        if screen_dc.0.is_null() {
            return Err("GetDC returned null".into());
        }
        let _screen_guard = ScreenDcGuard(screen_dc);

        let mem_dc = CreateCompatibleDC(screen_dc);
        if mem_dc.0.is_null() {
            return Err("CreateCompatibleDC failed".into());
        }
        let _mem_guard = MemDcGuard(mem_dc);

        let hbmp = CreateCompatibleBitmap(screen_dc, w, h);
        if hbmp.0.is_null() {
            return Err("CreateCompatibleBitmap failed".into());
        }
        let _bmp_guard = HbitmapGuard(hbmp);

        let old = SelectObject(mem_dc, hbmp);
        let blt = BitBlt(mem_dc, 0, 0, w, h, screen_dc, x, y, SRCCOPY | CAPTUREBLT);
        SelectObject(mem_dc, old);
        if blt.is_err() {
            return Err("BitBlt failed".into());
        }
        let mut bi = BITMAPINFO::default();
        bi.bmiHeader = BITMAPINFOHEADER {
            biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
            biWidth: w,
            biHeight: h, // Positive height = bottom-up BGRA (native MF RGB32!)
            biPlanes: 1,
            biBitCount: 32,
            biCompression: BI_RGB.0,
            ..Default::default()
        };
        let mut bgra = vec![0u8; byte_len];
        let lines = GetDIBits(
            mem_dc,
            hbmp,
            0,
            h as u32,
            Some(bgra.as_mut_ptr() as *mut _),
            &mut bi,
            DIB_RGB_COLORS,
        );
        if lines == 0 {
            return Err("GetDIBits failed".into());
        }
        Ok(bgra)
    }
}

#[cfg(windows)]
fn bgra_bottom_up_to_rgba_top_down(bgra: &[u8], w: u32, h: u32) -> Vec<u8> {
    let row_bytes = (w as usize) * 4;
    let mut rgba = vec![0u8; row_bytes * (h as usize)];
    for y in 0..h as usize {
        let src_y = (h as usize - 1) - y;
        let s_row = &bgra[src_y * row_bytes..(src_y + 1) * row_bytes];
        let d_row = &mut rgba[y * row_bytes..(y + 1) * row_bytes];
        for (sp, dp) in s_row.chunks_exact(4).zip(d_row.chunks_exact_mut(4)) {
            dp[0] = sp[2];
            dp[1] = sp[1];
            dp[2] = sp[0];
            dp[3] = 255;
        }
    }
    rgba
}

/// Dedicated background Media Foundation H.264 encoder thread consuming live bottom-up BGRA frames
/// with real monotonic `pts_ns` timestamps so playback speed matches wall-clock 1:1 at any achieved FPS.
#[cfg(windows)]
fn encode_streaming_bgra_loop(
    rx: std::sync::mpsc::Receiver<(Vec<u8>, u64)>,
    width: u32,
    height: u32,
    target_fps: u32,
    out_path: &std::path::Path,
) -> Result<usize, String> {
    use crate::export::{create_fast_sink_writer, ComGuard, MfGuard};
    use windows::core::HSTRING;
    use windows::Win32::Media::MediaFoundation::{
        MFCreateMediaType, MFCreateMemoryBuffer, MFCreateSample, MFMediaType_Video,
        MFVideoFormat_H264, MFVideoFormat_RGB32, MFVideoInterlace_Progressive, MF_MT_AVG_BITRATE,
        MF_MT_FRAME_RATE, MF_MT_FRAME_SIZE, MF_MT_INTERLACE_MODE, MF_MT_MAJOR_TYPE,
        MF_MT_PIXEL_ASPECT_RATIO, MF_MT_SUBTYPE,
    };

    if let Some(parent) = out_path.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let w = (width & !1).max(2);
    let h = (height & !1).max(2);
    let fps_val = target_fps.clamp(1, 60);
    let expected = (w as usize) * (h as usize) * 4;
    let default_dur_100ns = (10_000_000i64 / fps_val as i64).max(166_667);
    let bitrate = (((w as f64) * (h as f64) * (fps_val.min(30) as f64) / 6.0))
        .clamp(1_200_000.0, 16_000_000.0) as u32;
    let pack_u64 = |hi: u32, lo: u32| -> u64 { ((hi as u64) << 32) | (lo as u64) };

    unsafe {
        let _com = ComGuard::init_mta();
        let _mf = MfGuard::startup()?;
        let url = HSTRING::from(out_path.to_string_lossy().as_ref());
        let writer = create_fast_sink_writer(&url)?;

        let out_v = MFCreateMediaType().map_err(|e| e.to_string())?;
        out_v.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Video).map_err(|e| e.to_string())?;
        out_v.SetGUID(&MF_MT_SUBTYPE, &MFVideoFormat_H264).map_err(|e| e.to_string())?;
        out_v.SetUINT32(&MF_MT_AVG_BITRATE, bitrate).map_err(|e| e.to_string())?;
        out_v.SetUINT32(&MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive.0 as u32).map_err(|e| e.to_string())?;
        out_v.SetUINT64(&MF_MT_FRAME_SIZE, pack_u64(w, h)).map_err(|e| e.to_string())?;
        out_v.SetUINT64(&MF_MT_FRAME_RATE, pack_u64(fps_val, 1)).map_err(|e| e.to_string())?;
        out_v.SetUINT64(&MF_MT_PIXEL_ASPECT_RATIO, pack_u64(1, 1)).map_err(|e| e.to_string())?;
        let v_stream = writer.AddStream(&out_v).map_err(|e| e.to_string())?;

        let in_v = MFCreateMediaType().map_err(|e| e.to_string())?;
        in_v.SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Video).map_err(|e| e.to_string())?;
        in_v.SetGUID(&MF_MT_SUBTYPE, &MFVideoFormat_RGB32).map_err(|e| e.to_string())?;
        in_v.SetUINT32(&MF_MT_INTERLACE_MODE, MFVideoInterlace_Progressive.0 as u32).map_err(|e| e.to_string())?;
        in_v.SetUINT64(&MF_MT_FRAME_SIZE, pack_u64(w, h)).map_err(|e| e.to_string())?;
        in_v.SetUINT64(&MF_MT_FRAME_RATE, pack_u64(fps_val, 1)).map_err(|e| e.to_string())?;
        in_v.SetUINT64(&MF_MT_PIXEL_ASPECT_RATIO, pack_u64(1, 1)).map_err(|e| e.to_string())?;
        writer.SetInputMediaType(v_stream, &in_v, None).map_err(|e| e.to_string())?;
        writer.BeginWriting().map_err(|e| e.to_string())?;

        let write_one = |bgra: &[u8], pts_100ns: i64, dur_100ns: i64| -> Result<(), String> {
            if bgra.len() < expected {
                return Ok(());
            }
            let mf_buf = MFCreateMemoryBuffer(expected as u32).map_err(|e| e.to_string())?;
            let mut ptr = std::ptr::null_mut();
            mf_buf.Lock(&mut ptr, None, None).map_err(|e| e.to_string())?;
            std::ptr::copy_nonoverlapping(bgra.as_ptr(), ptr, expected);
            mf_buf.Unlock().map_err(|e| e.to_string())?;
            mf_buf.SetCurrentLength(expected as u32).map_err(|e| e.to_string())?;
            let sample = MFCreateSample().map_err(|e| e.to_string())?;
            sample.AddBuffer(&mf_buf).map_err(|e| e.to_string())?;
            sample.SetSampleTime(pts_100ns).map_err(|e| e.to_string())?;
            sample.SetSampleDuration(dur_100ns.max(10_000)).map_err(|e| e.to_string())?;
            writer.WriteSample(v_stream, &sample).map_err(|e| e.to_string())
        };

        let mut pending: Option<(Vec<u8>, i64)> = None;
        let mut last_sent_pts: i64 = -1;
        let mut written = 0usize;

        while let Ok((bgra, pts_ns)) = rx.recv() {
            let mut pts_100ns = (pts_ns / 100) as i64;
            if pts_100ns <= last_sent_pts {
                pts_100ns = last_sent_pts + 10_000;
            }
            if let Some((prev_bgra, prev_pts)) = pending.replace((bgra, pts_100ns)) {
                let dur = (pts_100ns - prev_pts).clamp(10_000, 10_000_000);
                write_one(&prev_bgra, prev_pts, dur)?;
                last_sent_pts = prev_pts;
                written += 1;
            }
        }
        if let Some((last_bgra, last_pts)) = pending.take() {
            write_one(&last_bgra, last_pts, default_dur_100ns)?;
            written += 1;
        }
        if written > 0 {
            writer.Finalize().map_err(|e| e.to_string())?;
        }
        Ok(written)
    }
}

#[cfg(windows)]
fn capture_gdi_rgba(x: i32, y: i32, w: i32, h: i32) -> Result<Vec<u8>, String> {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::Graphics::Gdi::{
        BitBlt, CreateCompatibleBitmap, CreateCompatibleDC, DeleteDC, DeleteObject, GetDC,
        GetDIBits, ReleaseDC, SelectObject, BITMAPINFO, BITMAPINFOHEADER, BI_RGB, CAPTUREBLT,
        DIB_RGB_COLORS, HBITMAP, HDC, SRCCOPY,
    };

    struct ScreenDcGuard(HDC);
    impl Drop for ScreenDcGuard {
        fn drop(&mut self) {
            if !self.0.0.is_null() {
                unsafe { ReleaseDC(HWND::default(), self.0) };
            }
        }
    }
    struct MemDcGuard(HDC);
    impl Drop for MemDcGuard {
        fn drop(&mut self) {
            if !self.0.0.is_null() {
                unsafe {
                    let _ = DeleteDC(self.0);
                }
            }
        }
    }
    struct HbitmapGuard(HBITMAP);
    impl Drop for HbitmapGuard {
        fn drop(&mut self) {
            if !self.0.0.is_null() {
                unsafe {
                    let _ = DeleteObject(self.0);
                }
            }
        }
    }

    let byte_len = (w.max(1) as usize)
        .checked_mul(h.max(1) as usize)
        .and_then(|n| n.checked_mul(4))
        .ok_or_else(|| "capture dimensions overflow".to_string())?;
    unsafe {
        let screen_dc = GetDC(HWND::default());
        if screen_dc.0.is_null() {
            return Err("GetDC returned null".into());
        }
        let _screen_guard = ScreenDcGuard(screen_dc);

        let mem_dc = CreateCompatibleDC(screen_dc);
        if mem_dc.0.is_null() {
            return Err("CreateCompatibleDC failed".into());
        }
        let _mem_guard = MemDcGuard(mem_dc);

        let hbmp = CreateCompatibleBitmap(screen_dc, w, h);
        if hbmp.0.is_null() {
            return Err("CreateCompatibleBitmap failed".into());
        }
        let _bmp_guard = HbitmapGuard(hbmp);

        let old = SelectObject(mem_dc, hbmp);
        let blt = BitBlt(mem_dc, 0, 0, w, h, screen_dc, x, y, SRCCOPY | CAPTUREBLT);
        // Win32 GDI contract: deselect hbmp BEFORE calling GetDIBits!
        SelectObject(mem_dc, old);
        if blt.is_err() {
            return Err("BitBlt failed".into());
        }
        let mut bi = BITMAPINFO::default();
        bi.bmiHeader = BITMAPINFOHEADER {
            biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
            biWidth: w,
            biHeight: -h,
            biPlanes: 1,
            biBitCount: 32,
            biCompression: BI_RGB.0,
            ..Default::default()
        };
        let mut bgra = vec![0u8; byte_len];
        let lines = GetDIBits(
            mem_dc,
            hbmp,
            0,
            h as u32,
            Some(bgra.as_mut_ptr() as *mut _),
            &mut bi,
            DIB_RGB_COLORS,
        );

        if lines == 0 {
            return Err("GetDIBits failed".into());
        }
        for px in bgra.chunks_exact_mut(4) {
            px.swap(0, 2);
            px[3] = 255;
        }
        Ok(bgra)
    }
}

#[cfg(not(windows))]
fn capture_gdi_rgba(_x: i32, _y: i32, w: i32, h: i32) -> Result<Vec<u8>, String> {
    Ok(vec![128u8; (w as usize) * (h as usize) * 4])
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(windows)]
    #[test]
    fn streaming_session_records_continuously_to_mp4_without_1s_ram_cap() {
        let mp4 = std::env::temp_dir().join(format!("sm-stream-rec-{}.mp4", uuid::Uuid::new_v4()));
        let poster = std::env::temp_dir().join(format!("sm-stream-poster-{}.png", uuid::Uuid::new_v4()));
        let sess = RecordingSession::start_region_streaming(0, 0, 640, 360, 30, mp4.clone(), poster.clone());
        thread::sleep(Duration::from_millis(1200));
        assert!(sess.elapsed_secs() >= 0.8, "elapsed clock must keep ticking smoothly");
        assert!(!sess.hit_frame_cap(), "streaming recording must never hit frame cap at 1.2s");
        let clip = sess.stop();
        assert!(clip.raw_mp4_path.is_some());
        assert!(clip.frame_count >= 10);
        assert!(clip.duration_secs >= 0.8);
        let bytes = std::fs::read(&mp4).unwrap();
        assert_eq!(&bytes[4..8], b"ftyp");
        let _ = std::fs::remove_file(&mp4);
        let _ = std::fs::remove_file(&poster);
    }

    #[test]
    fn recording_session_captures_and_pauses_cleanly() {
        let sess = RecordingSession::start_region(0, 0, 64, 64, 15);
        thread::sleep(Duration::from_millis(120));
        sess.pause();
        assert!(sess.is_paused());
        thread::sleep(Duration::from_millis(60));
        sess.resume();
        assert!(!sess.is_paused());
        thread::sleep(Duration::from_millis(90));
        let clip = sess.stop();
        assert_eq!(clip.width, 64);
        assert_eq!(clip.height, 64);
        assert!(!clip.frames_rgba.is_empty(), "expected at least one captured frame");
    }
}
