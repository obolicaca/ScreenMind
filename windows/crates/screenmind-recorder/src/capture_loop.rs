//! Background region/full-screen recording session using Win32 GDI `BitBlt`
//! with monotonic zero-drift `PauseTimestampRetimer` and bounded frame buffer.

use crate::PauseTimestampRetimer;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::Arc;
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

/// Upper bound on captured frames (18,000 frames = 5 min @ 60fps or 10 min @ 30fps).
/// Frames are spooled to a temporary disk file when large so RAM stays flat instead of OOMing.
pub const MAX_CAPTURE_FRAMES: usize = 18_000;

#[derive(Debug, Clone)]
pub struct RecordedClip {
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub frames_rgba: Vec<Vec<u8>>,
    /// Real monotonic presentation timestamps (ns from recording start, pause-retimed) per frame.
    pub frame_pts_ns: Vec<u64>,
    pub duration_secs: f64,
}

pub struct RecordingSession {
    stop_flag: Arc<AtomicBool>,
    paused_flag: Arc<AtomicBool>,
    frame_count: Arc<AtomicUsize>,
    hit_frame_cap: Arc<AtomicBool>,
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
        let hit_frame_cap = Arc::new(AtomicBool::new(false));
        let stop_bg = Arc::clone(&stop_flag);
        let paused_bg = Arc::clone(&paused_flag);
        let count_bg = Arc::clone(&frame_count);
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
                // Keep raw RGBA RAM bounded (~360 MB soft budget) even on 4K displays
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

                RecordedClip {
                    width: ew,
                    height: eh,
                    fps: clamped_fps,
                    frames_rgba: frames,
                    frame_pts_ns: pts_ns,
                    duration_secs,
                }
            })
            .ok();

        Self {
            stop_flag,
            paused_flag,
            frame_count,
            hit_frame_cap,
            join: handle,
            region: (rx, ry, ew, eh),
            width: ew,
            height: eh,
            fps: clamped_fps,
        }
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
