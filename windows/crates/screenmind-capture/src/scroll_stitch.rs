//! Vertical & horizontal scrolling screenshot stitcher (luma strip matching)
//! plus lightweight multi-page `%PDF-1.4` writer for Long Image Studio split export.

use crate::capture_win32::{encode_rgba_to_png, RgbaImage};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ScrollDirection {
    Vertical,
    Horizontal,
}

#[derive(Debug, Clone)]
pub struct ScrollStitcher {
    pub direction: ScrollDirection,
    width: u32,
    height: u32,
    pixels: Vec<u8>,
    last_frame: Vec<u8>,
    last_frame_w: u32,
    last_frame_h: u32,
}

impl ScrollStitcher {
    pub fn new(direction: ScrollDirection, first_frame: &RgbaImage) -> Self {
        Self {
            direction,
            width: first_frame.width,
            height: first_frame.height,
            pixels: first_frame.data.clone(),
            last_frame: first_frame.data.clone(),
            last_frame_w: first_frame.width,
            last_frame_h: first_frame.height,
        }
    }

    pub fn dimensions(&self) -> (u32, u32) {
        (self.width, self.height)
    }

    pub fn current_image(&self) -> RgbaImage {
        RgbaImage {
            width: self.width,
            height: self.height,
            data: self.pixels.clone(),
        }
    }

    /// Appends a newly scrolled frame by matching a strip from the previous tail
    /// inside the new frame using mean absolute luma difference, with dynamic sticky
    /// header/footer detection, cross-axis stationary sidebar exclusion, and jump recovery.
    pub fn append_frame(&mut self, next: &RgbaImage) -> Result<u32, String> {
        let res = match self.direction {
            ScrollDirection::Vertical => self.append_vertical(next),
            ScrollDirection::Horizontal => self.append_horizontal(next),
        };
        if res.is_ok() {
            self.last_frame = next.data.clone();
            self.last_frame_w = next.width;
            self.last_frame_h = next.height;
        }
        res
    }

    fn detect_vertical_sticky_bounds(&self, next: &RgbaImage) -> (u32, u32) {
        if self.last_frame_w != next.width || self.last_frame_h != next.height || next.height < 120 {
            return (0, 0);
        }
        let max_guard = (next.height * 32) / 100;
        let w = next.width as usize;
        let row_mad = |y: u32| -> f64 {
            let off = (y as usize) * w * 4;
            let mut sum = 0u64;
            let mut cnt = 0u64;
            let mut x = 0usize;
            while x < w {
                let la = luma(&self.last_frame[off + x * 4..off + x * 4 + 3]);
                let lb = luma(&next.data[off + x * 4..off + x * 4 + 3]);
                sum += (la - lb).unsigned_abs() as u64;
                cnt += 1;
                x += 4;
            }
            sum as f64 / cnt.max(1) as f64
        };
        let mut header = 0u32;
        while header < max_guard && row_mad(header) < 2.2 {
            header += 1;
        }
        let mut footer = 0u32;
        while footer < max_guard && row_mad(next.height - 1 - footer) < 2.2 {
            footer += 1;
        }
        // Only treat as sticky chrome if at least 8px (avoids tiny static margins triggering trim)
        if header < 8 {
            header = 0;
        }
        if footer < 8 {
            footer = 0;
        }
        (header, footer)
    }

    fn compute_moving_columns_mask(&self, next: &RgbaImage, y0: u32, y1: u32) -> (usize, usize) {
        let raw_w = next.width as usize;
        let right_trim = if raw_w > 120 { raw_w - 24 } else { raw_w };
        if self.last_frame_w != next.width || self.last_frame_h != next.height || right_trim < 160 || y1 <= y0 + 20 {
            return (0, right_trim);
        }
        let cols = 16usize;
        let col_w = right_trim / cols;
        if col_w < 8 {
            return (0, right_trim);
        }
        let mut moving = [false; 16];
        for c in 0..cols {
            let x_start = c * col_w;
            let mut diff_sum = 0u64;
            let mut samples = 0u64;
            let mut y = y0 as usize;
            while y < y1 as usize {
                let off = y * raw_w * 4;
                let mut x = x_start;
                while x < x_start + col_w {
                    let la = luma(&self.last_frame[off + x * 4..off + x * 4 + 3]);
                    let lb = luma(&next.data[off + x * 4..off + x * 4 + 3]);
                    diff_sum += (la - lb).unsigned_abs() as u64;
                    samples += 1;
                    x += 4;
                }
                y += 4;
            }
            moving[c] = (diff_sum as f64 / samples.max(1) as f64) >= 3.0;
        }
        let first_m = moving.iter().position(|&m| m);
        let last_m = moving.iter().rposition(|&m| m);
        if let (Some(a), Some(b)) = (first_m, last_m) {
            if b >= a {
                return (a * col_w, ((b + 1) * col_w).min(right_trim));
            }
        }
        (0, right_trim)
    }

    fn append_vertical(&mut self, next: &RgbaImage) -> Result<u32, String> {
        if next.width != self.width {
            return Err("frame width mismatch during vertical stitch".into());
        }
        let (dyn_header, dyn_footer) = self.detect_vertical_sticky_bounds(next);
        let header_guard = dyn_header;
        let footer_guard = dyn_footer;
        let usable_h = next.height.saturating_sub(footer_guard);
        let strip_h = (usable_h.saturating_sub(header_guard) / 5)
            .clamp(16, 48)
            .min(self.height.saturating_sub(footer_guard))
            .min(usable_h.saturating_sub(header_guard));
        if strip_h < 8 {
            return Ok(0);
        }
        let tail_y = self.height.saturating_sub(footer_guard).saturating_sub(strip_h);
        let max_search = usable_h.saturating_sub(strip_h);
        if max_search <= header_guard {
            return Ok(0);
        }

        let (x_lo, x_hi) = self.compute_moving_columns_mask(next, header_guard, usable_h);
        let sampled_cols = ((x_hi.saturating_sub(x_lo)) / 2).max(1);

        let mut best_y = header_guard;
        let mut best_sad = u64::MAX;
        for cand_y in header_guard..=max_search {
            let sad = luma_sad_vertical_range(
                &self.pixels,
                self.width,
                tail_y,
                &next.data,
                next.width,
                cand_y,
                strip_h,
                x_lo,
                x_hi,
            );
            if sad < best_sad {
                best_sad = sad;
                best_y = cand_y;
            }
        }
        let avg_err = best_sad as f64 / (sampled_cols as f64 * strip_h as f64);

        // Check if the frame actually changed at all vs previous frame
        let body_diff = if self.last_frame_w == next.width && self.last_frame_h == next.height {
            luma_sad_vertical_range(
                &self.last_frame,
                next.width,
                header_guard,
                &next.data,
                next.width,
                header_guard,
                usable_h.saturating_sub(header_guard).min(80),
                x_lo,
                x_hi,
            ) as f64
                / (sampled_cols as f64 * usable_h.saturating_sub(header_guard).min(80).max(1) as f64)
        } else {
            10.0
        };
        if body_diff < 1.5 {
            return Ok(0);
        }

        let append_start = if avg_err < 18.0 {
            best_y + strip_h
        } else if body_diff >= 8.0 {
            // Large-jump recovery (fast PageDown / wheel burst): append new body below sticky header
            header_guard
        } else {
            return Ok(0);
        };
        if append_start >= usable_h {
            return Ok(0);
        }
        let added_h = next.height - append_start;
        // Trim previously kept sticky footer rows before extending if footer_guard > 0
        if footer_guard > 0 && self.height > footer_guard {
            let keep_rows = (self.height - footer_guard) as usize;
            self.pixels.truncate(keep_rows * self.width as usize * 4);
            self.height = keep_rows as u32;
        }
        let byte_start = (append_start as usize) * (next.width as usize) * 4;
        self.pixels.extend_from_slice(&next.data[byte_start..]);
        self.height += added_h;
        Ok(added_h.saturating_sub(footer_guard))
    }

    fn append_horizontal(&mut self, next: &RgbaImage) -> Result<u32, String> {
        if next.height != self.height {
            return Err("frame height mismatch during horizontal stitch".into());
        }
        // Exclude bottom 24px horizontal scrollbar when matching wide horizontal captures
        let match_h = if self.height > 120 { self.height - 24 } else { self.height };
        let strip_w = (next.width / 6).clamp(16, 48).min(self.width).min(next.width);
        let tail_x = self.width - strip_w;
        let max_search = next.width.saturating_sub(strip_w);
        if max_search == 0 {
            return Ok(0);
        }

        let mut best_x = 0u32;
        let mut best_sad = u64::MAX;
        for cand_x in 0..=max_search {
            let sad = luma_sad_horizontal(
                &self.pixels,
                self.width,
                tail_x,
                &next.data,
                next.width,
                cand_x,
                match_h,
                strip_w,
            );
            if sad < best_sad {
                best_sad = sad;
                best_x = cand_x;
            }
        }
        let avg_err = best_sad as f64 / ((match_h as usize / 2).max(1) as f64 * strip_w as f64);
        let append_start = if avg_err < 18.0 {
            best_x + strip_w
        } else {
            return Ok(0);
        };
        if append_start >= next.width {
            return Ok(0);
        }
        let added_w = next.width - append_start;
        let new_w = self.width + added_w;
        let mut out = vec![0u8; (new_w as usize) * (self.height as usize) * 4];
        for y in 0..self.height as usize {
            let dst_row = y * new_w as usize * 4;
            let src_a = y * self.width as usize * 4;
            let a_len = self.width as usize * 4;
            out[dst_row..dst_row + a_len].copy_from_slice(&self.pixels[src_a..src_a + a_len]);
            let src_b = (y * next.width as usize + append_start as usize) * 4;
            let b_len = added_w as usize * 4;
            out[dst_row + a_len..dst_row + a_len + b_len]
                .copy_from_slice(&next.data[src_b..src_b + b_len]);
        }
        self.pixels = out;
        self.width = new_w;
        Ok(added_w)
    }

    pub fn to_png(&self) -> Result<Vec<u8>, String> {
        encode_rgba_to_png(&self.pixels, self.width, self.height)
    }
}

fn luma(px: &[u8]) -> i32 {
    (px[0] as i32 * 299 + px[1] as i32 * 587 + px[2] as i32 * 114) / 1000
}

#[allow(clippy::too_many_arguments)]
fn luma_sad_vertical_range(
    a: &[u8],
    aw: u32,
    ay: u32,
    b: &[u8],
    bw: u32,
    by: u32,
    strip_h: u32,
    x_lo: usize,
    x_hi: usize,
) -> u64 {
    let mut sad = 0u64;
    let max_w = aw.min(bw) as usize;
    let hi = x_hi.min(max_w);
    for dy in 0..strip_h as usize {
        let ra = ((ay as usize + dy) * aw as usize) * 4;
        let rb = ((by as usize + dy) * bw as usize) * 4;
        let mut x = x_lo;
        while x < hi {
            let la = luma(&a[ra + x * 4..ra + x * 4 + 3]);
            let lb = luma(&b[rb + x * 4..rb + x * 4 + 3]);
            sad += (la - lb).unsigned_abs() as u64;
            x += 2;
        }
    }
    sad
}

#[allow(clippy::too_many_arguments)]
fn luma_sad_horizontal(
    a: &[u8],
    aw: u32,
    ax: u32,
    b: &[u8],
    bw: u32,
    bx: u32,
    h: u32,
    strip_w: u32,
) -> u64 {
    let mut sad = 0u64;
    let mut y = 0usize;
    while y < h as usize {
        let ra = (y * aw as usize + ax as usize) * 4;
        let rb = (y * bw as usize + bx as usize) * 4;
        for dx in 0..strip_w as usize {
            let la = luma(&a[ra + dx * 4..ra + dx * 4 + 3]);
            let lb = luma(&b[rb + dx * 4..rb + dx * 4 + 3]);
            sad += (la - lb).unsigned_abs() as u64;
        }
        y += 2;
    }
    sad
}

/// Builds a valid multi-page `%PDF-1.4` document embedding each slice as an uncompressed RGB image XObject.
/// Zero external PDF dependencies required.
pub fn build_multipage_pdf(pages: &[RgbaImage]) -> Result<Vec<u8>, String> {
    if pages.is_empty() {
        return Err("cannot build PDF with zero pages".into());
    }
    // Object layout:
    // 1: Catalog
    // 2: Pages
    // For each page i in 0..N:
    //   3 + i*3: Page object
    //   4 + i*3: Content stream
    //   5 + i*3: Image XObject (DeviceRGB, raw bytes)
    let mut pdf = Vec::<u8>::new();
    let mut offsets = Vec::<usize>::new();

    pdf.extend_from_slice(b"%PDF-1.4\n%\xE2\xE3\xCF\xD3\n");
    let push_obj = |buf: &mut Vec<u8>, offs: &mut Vec<usize>, id: usize, body: &[u8]| {
        offs.push(buf.len());
        buf.extend_from_slice(format!("{id} 0 obj\n").as_bytes());
        buf.extend_from_slice(body);
        buf.extend_from_slice(b"\nendobj\n");
    };

    push_obj(&mut pdf, &mut offsets, 1, b"<< /Type /Catalog /Pages 2 0 R >>");

    let kids: Vec<String> = (0..pages.len())
        .map(|i| format!("{} 0 R", 3 + i * 3))
        .collect();
    let pages_body = format!(
        "<< /Type /Pages /Kids [{}] /Count {} >>",
        kids.join(" "),
        pages.len()
    );
    push_obj(&mut pdf, &mut offsets, 2, pages_body.as_bytes());

    for (i, img) in pages.iter().enumerate() {
        let page_id = 3 + i * 3;
        let content_id = 4 + i * 3;
        let img_id = 5 + i * 3;
        let w = img.width.max(1);
        let h = img.height.max(1);
        let pt_w = w as f64;
        let pt_h = h as f64;

        let page_dict = format!(
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {pt_w:.2} {pt_h:.2}] \
             /Resources << /XObject << /Im0 {img_id} 0 R >> >> /Contents {content_id} 0 R >>"
        );
        push_obj(&mut pdf, &mut offsets, page_id, page_dict.as_bytes());

        let cmd = format!("q {pt_w:.2} 0 0 {pt_h:.2} 0 0 cm /Im0 Do Q");
        let content_obj = format!(
            "<< /Length {} >>\nstream\n{cmd}\nendstream",
            cmd.len()
        );
        push_obj(&mut pdf, &mut offsets, content_id, content_obj.as_bytes());

        let mut rgb = Vec::with_capacity((w * h * 3) as usize);
        for px in img.data.chunks_exact(4) {
            rgb.push(px[0]);
            rgb.push(px[1]);
            rgb.push(px[2]);
        }
        let mut img_obj = format!(
            "<< /Type /XObject /Subtype /Image /Width {w} /Height {h} \
             /ColorSpace /DeviceRGB /BitsPerComponent 8 /Length {} >>\nstream\n",
            rgb.len()
        )
        .into_bytes();
        img_obj.extend_from_slice(&rgb);
        img_obj.extend_from_slice(b"\nendstream");
        push_obj(&mut pdf, &mut offsets, img_id, &img_obj);
    }

    let xref_pos = pdf.len();
    let total_objs = offsets.len() + 1;
    pdf.extend_from_slice(format!("xref\n0 {total_objs}\n").as_bytes());
    pdf.extend_from_slice(b"0000000000 65535 f \n");
    for off in offsets {
        pdf.extend_from_slice(format!("{off:010} 00000 n \n").as_bytes());
    }
    pdf.extend_from_slice(
        format!(
            "trailer\n<< /Size {total_objs} /Root 1 0 R >>\nstartxref\n{xref_pos}\n%%EOF\n"
        )
        .as_bytes(),
    );
    Ok(pdf)
}

/// Computes low-entropy blank-margin cut lines (Smart Seam) so text rows/columns are never sliced.
pub fn compute_smart_seam_cuts(img: &RgbaImage, direction: ScrollDirection, pieces: u32) -> Vec<u32> {
    let n = pieces.clamp(1, 32);
    if n <= 1 || img.width < 4 || img.height < 4 {
        return Vec::new();
    }
    let total = match direction {
        ScrollDirection::Vertical => img.height,
        ScrollDirection::Horizontal => img.width,
    };

    // Precompute per-row or per-column edge energy (sum of adjacent luma diffs + cross-line diff)
    let energy: Vec<u64> = match direction {
        ScrollDirection::Vertical => (0..img.height as usize)
            .map(|y| {
                let row = y * img.width as usize * 4;
                let mut e = 0u64;
                let mut prev = luma(&img.data[row..row + 3]);
                let mut x = 2usize;
                while x < img.width as usize {
                    let cur = luma(&img.data[row + x * 4..row + x * 4 + 3]);
                    e += (cur - prev).unsigned_abs() as u64;
                    prev = cur;
                    x += 2;
                }
                e
            })
            .collect(),
        ScrollDirection::Horizontal => (0..img.width as usize)
            .map(|x| {
                let mut e = 0u64;
                let mut prev = luma(&img.data[x * 4..x * 4 + 3]);
                let mut y = 2usize;
                while y < img.height as usize {
                    let idx = (y * img.width as usize + x) * 4;
                    let cur = luma(&img.data[idx..idx + 3]);
                    e += (cur - prev).unsigned_abs() as u64;
                    prev = cur;
                    y += 2;
                }
                e
            })
            .collect(),
    };

    let band = ((total as f64 / n as f64) * 0.22).round().max(6.0) as u32;
    let mut cuts = Vec::with_capacity((n - 1) as usize);
    for i in 1..n {
        let nominal = ((total as u64 * i as u64) / n as u64) as u32;
        let lo = nominal.saturating_sub(band).max(4);
        let hi = (nominal + band).min(total.saturating_sub(4));
        let mut best_pos = nominal;
        let mut best_score = u64::MAX;
        for pos in lo..=hi {
            // 3-pixel smoothed window energy + tiny distance tie-breaker toward nominal center
            let p = pos as usize;
            let e_win = energy.get(p.saturating_sub(1)).copied().unwrap_or(0)
                + energy.get(p).copied().unwrap_or(0) * 2
                + energy.get(p + 1).copied().unwrap_or(0);
            let dist = pos.abs_diff(nominal) as u64;
            let score = e_win * 16 + dist;
            if score < best_score {
                best_score = score;
                best_pos = pos;
            }
        }
        cuts.push(best_pos);
    }
    cuts.sort_unstable();
    cuts.dedup();
    cuts
}

/// Computes exact cut lines from pixel step or percentage step.
pub fn compute_exact_split_cuts(total_px: u32, unit: &str, step_value: u32) -> Vec<u32> {
    if total_px < 16 {
        return Vec::new();
    }
    let step_px = if unit == "percent" {
        let pct = step_value.clamp(5, 95) as f64;
        ((total_px as f64) * pct / 100.0).round().max(16.0) as u32
    } else {
        step_value.max(32)
    };
    let mut cuts = Vec::new();
    let mut cur = step_px;
    while cur + 16 < total_px && cuts.len() < 31 {
        cuts.push(cur);
        cur = cur.saturating_add(step_px);
    }
    cuts
}

/// Crops `img` into RGBA tiles defined by `y_cuts`, `x_cuts`, and optional `overlap_px`.
pub fn slice_image_tiles(
    img: &RgbaImage,
    y_cuts: &[u32],
    x_cuts: &[u32],
    overlap_px: u32,
) -> Vec<RgbaImage> {
    let mut ys = vec![0u32];
    for &c in y_cuts {
        if c > 0 && c < img.height {
            ys.push(c);
        }
    }
    ys.push(img.height);
    ys.sort_unstable();
    ys.dedup();

    let mut xs = vec![0u32];
    for &c in x_cuts {
        if c > 0 && c < img.width {
            xs.push(c);
        }
    }
    xs.push(img.width);
    xs.sort_unstable();
    xs.dedup();

    let half_ov = overlap_px / 2;
    let mut tiles = Vec::new();
    for wy in ys.windows(2) {
        let y0 = if wy[0] == 0 { 0 } else { wy[0].saturating_sub(half_ov) };
        let y1 = if wy[1] == img.height {
            img.height
        } else {
            (wy[1] + half_ov).min(img.height)
        };
        let th = y1.saturating_sub(y0);
        if th == 0 {
            continue;
        }
        for wx in xs.windows(2) {
            let x0 = if wx[0] == 0 { 0 } else { wx[0].saturating_sub(half_ov) };
            let x1 = if wx[1] == img.width {
                img.width
            } else {
                (wx[1] + half_ov).min(img.width)
            };
            let tw = x1.saturating_sub(x0);
            if tw == 0 {
                continue;
            }
            let mut data = Vec::with_capacity((tw * th * 4) as usize);
            for row in y0..y1 {
                let start = ((row as usize) * (img.width as usize) + (x0 as usize)) * 4;
                let end = start + (tw as usize) * 4;
                data.extend_from_slice(&img.data[start..end]);
            }
            tiles.push(RgbaImage {
                width: tw,
                height: th,
                data,
            });
        }
    }
    tiles
}

/// Sends a real Win32 mouse wheel scroll event at physical screen coordinate `(cx, cy)`.
#[cfg(windows)]
pub fn send_scroll_wheel_at(cx: i32, cy: i32, direction: ScrollDirection, clicks: i32) {
    use windows::Win32::UI::Input::KeyboardAndMouse::{
        SendInput, INPUT, INPUT_0, INPUT_MOUSE, MOUSEEVENTF_HWHEEL, MOUSEEVENTF_WHEEL, MOUSEINPUT,
    };
    use windows::Win32::UI::WindowsAndMessaging::SetCursorPos;

    unsafe {
        let _ = SetCursorPos(cx, cy);
        // On Win32: negative MOUSEEVENTF_WHEEL scrolls down; POSITIVE MOUSEEVENTF_HWHEEL scrolls right!
        let (flag, delta) = match direction {
            ScrollDirection::Vertical => (MOUSEEVENTF_WHEEL, (-120 * clicks) as u32),
            ScrollDirection::Horizontal => (MOUSEEVENTF_HWHEEL, (120 * clicks) as u32),
        };
        let input = INPUT {
            r#type: INPUT_MOUSE,
            Anonymous: INPUT_0 {
                mi: MOUSEINPUT {
                    dx: 0,
                    dy: 0,
                    mouseData: delta,
                    dwFlags: flag,
                    time: 0,
                    dwExtraInfo: 0,
                },
            },
        };
        let _ = SendInput(&[input], std::mem::size_of::<INPUT>() as i32);
    }
}

#[cfg(not(windows))]
pub fn send_scroll_wheel_at(_cx: i32, _cy: i32, _direction: ScrollDirection, _clicks: i32) {}

#[cfg(test)]
mod tests {
    use super::*;

    fn synthetic_striped_image(w: u32, start_row: u32, h: u32) -> RgbaImage {
        let mut data = Vec::with_capacity((w * h * 4) as usize);
        for y in 0..h {
            let gy = start_row + y;
            for x in 0..w {
                let r = ((gy * 17 + x * 3) % 256) as u8;
                let g = ((gy * 31 + x * 5) % 256) as u8;
                let b = ((gy * 43 + x * 7) % 256) as u8;
                data.extend_from_slice(&[r, g, b, 255]);
            }
        }
        RgbaImage { width: w, height: h, data }
    }

    #[test]
    fn vertical_stitcher_merges_overlapping_frames() {
        let f1 = synthetic_striped_image(64, 0, 120);
        let f2 = synthetic_striped_image(64, 60, 120); // 60px overlap, 60px new
        let mut stitcher = ScrollStitcher::new(ScrollDirection::Vertical, &f1);
        let added = stitcher.append_frame(&f2).unwrap();
        assert_eq!(added, 60);
        assert_eq!(stitcher.current_image().height, 180);
    }

    #[test]
    fn smart_seam_avoids_text_bands_and_cuts_blank_margins() {
        // 80x200 image: noisy dark text bands everywhere EXCEPT rows 90..110 (pure white gutter)
        let w = 80u32;
        let h = 200u32;
        let mut data = vec![255u8; (w * h * 4) as usize];
        for y in 0..h {
            if (90..=110).contains(&y) {
                continue;
            }
            for x in 0..w {
                let v = if (x + y) % 2 == 0 { 20 } else { 230 };
                let idx = ((y * w + x) * 4) as usize;
                data[idx] = v;
                data[idx + 1] = v;
                data[idx + 2] = v;
            }
        }
        let img = RgbaImage { width: w, height: h, data };
        let cuts = compute_smart_seam_cuts(&img, ScrollDirection::Vertical, 2);
        assert_eq!(cuts.len(), 1);
        assert!(
            (90..=110).contains(&cuts[0]),
            "expected smart seam inside white gutter 90..110, got {}",
            cuts[0]
        );
    }

    #[test]
    fn grid_and_exact_slicer_produces_expected_tile_dimensions_with_overlap() {
        let img = synthetic_striped_image(100, 0, 120);
        let y_cuts = compute_exact_split_cuts(120, "percent", 50);
        assert_eq!(y_cuts, vec![60]);
        let tiles = slice_image_tiles(&img, &y_cuts, &[50], 10);
        assert_eq!(tiles.len(), 4);
        assert_eq!(tiles[0].width, 55);
        assert_eq!(tiles[0].height, 65);
        assert_eq!(tiles[3].width, 55);
        assert_eq!(tiles[3].height, 65);
    }

    #[test]
    fn multipage_pdf_contains_valid_header_and_page_count() {
        let p1 = synthetic_striped_image(16, 0, 16);
        let p2 = synthetic_striped_image(16, 20, 24);
        let pdf = build_multipage_pdf(&[p1, p2]).unwrap();
        let text = String::from_utf8_lossy(&pdf);
        assert!(text.starts_with("%PDF-1.4"));
        assert!(text.contains("/Count 2"));
        assert!(text.contains("%%EOF"));
    }

    #[test]
    fn stitcher_ignores_tall_sticky_header_and_slicer_handles_unsorted_x_cuts() {
        let w = 64u32;
        let h = 140u32;
        let sticky_h = 30u32; // >21% sticky top navigation bar
        let make_frame = |scroll_off: u32| -> RgbaImage {
            let mut data = Vec::with_capacity((w * h * 4) as usize);
            for y in 0..h {
                for x in 0..w {
                    if y < sticky_h {
                        data.extend_from_slice(&[240, 240, 244, 255]);
                    } else {
                        let gy = (y - sticky_h) + scroll_off;
                        let r = ((gy * 19 + x * 5) % 256) as u8;
                        let g = ((gy * 37 + x * 3) % 256) as u8;
                        let b = ((gy * 53 + x * 7) % 256) as u8;
                        data.extend_from_slice(&[r, g, b, 255]);
                    }
                }
            }
            RgbaImage { width: w, height: h, data }
        };
        let f1 = make_frame(0);
        let f2 = make_frame(50);
        let mut st = ScrollStitcher::new(ScrollDirection::Vertical, &f1);
        let added = st.append_frame(&f2).unwrap();
        assert_eq!(added, 50);
        assert_eq!(st.dimensions(), (w, h + 50));
        assert_eq!(st.current_image().height, h + 50);

        // Unsorted x_cuts must still slice cleanly without panicking
        let tiles = slice_image_tiles(&f1, &[70], &[48, 20], 0);
        assert_eq!(tiles.len(), 6);
        assert_eq!(tiles[0].width, 20);
        assert_eq!(tiles[1].width, 28);
        assert_eq!(tiles[2].width, 16);
    }
}
