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
}

impl ScrollStitcher {
    pub fn new(direction: ScrollDirection, first_frame: &RgbaImage) -> Self {
        Self {
            direction,
            width: first_frame.width,
            height: first_frame.height,
            pixels: first_frame.data.clone(),
        }
    }

    pub fn current_image(&self) -> RgbaImage {
        RgbaImage {
            width: self.width,
            height: self.height,
            data: self.pixels.clone(),
        }
    }

    /// Appends a newly scrolled frame by matching a strip from the previous tail
    /// inside the new frame using mean absolute luma difference.
    /// Returns the number of newly appended pixels along the scroll axis.
    pub fn append_frame(&mut self, next: &RgbaImage) -> Result<u32, String> {
        match self.direction {
            ScrollDirection::Vertical => self.append_vertical(next),
            ScrollDirection::Horizontal => self.append_horizontal(next),
        }
    }

    fn append_vertical(&mut self, next: &RgbaImage) -> Result<u32, String> {
        if next.width != self.width {
            return Err("frame width mismatch during vertical stitch".into());
        }
        // Exclude sticky bottom chrome (~8%) when sampling overlap strip if frame is tall enough.
        let footer_guard = if next.height >= 240 { next.height / 14 } else { 0 };
        let header_guard = if next.height >= 240 { next.height / 14 } else { 0 };
        let usable_h = next.height.saturating_sub(footer_guard);
        let strip_h = (usable_h / 6)
            .clamp(16, 48)
            .min(self.height.saturating_sub(footer_guard))
            .min(usable_h);
        if strip_h < 8 {
            return Ok(0);
        }
        let tail_y = self.height.saturating_sub(footer_guard).saturating_sub(strip_h);
        let max_search = usable_h.saturating_sub(strip_h);
        if max_search <= header_guard {
            return Ok(0);
        }

        let mut best_y = header_guard;
        let mut best_sad = u64::MAX;
        for cand_y in header_guard..=max_search {
            let sad = luma_sad_vertical(
                &self.pixels,
                self.width,
                tail_y,
                &next.data,
                next.width,
                cand_y,
                strip_h,
            );
            if sad < best_sad {
                best_sad = sad;
                best_y = cand_y;
            }
        }
        let usable_w = self.width.saturating_sub(if self.width > 120 { 24 } else { 0 });
        let avg_err = best_sad as f64 / ((usable_w as usize / 2).max(1) as f64 * strip_h as f64);
        let append_start = if avg_err < 18.0 {
            best_y + strip_h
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
                self.height,
                strip_w,
            );
            if sad < best_sad {
                best_sad = sad;
                best_x = cand_x;
            }
        }
        let avg_err = best_sad as f64 / ((self.height as usize / 2).max(1) as f64 * strip_w as f64);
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

fn luma_sad_vertical(
    a: &[u8],
    aw: u32,
    ay: u32,
    b: &[u8],
    bw: u32,
    by: u32,
    strip_h: u32,
) -> u64 {
    let mut sad = 0u64;
    let raw_w = aw.min(bw) as usize;
    // Exclude rightmost 24px scrollbar strip on wide captures so moving thumb never breaks match.
    let w = if raw_w > 120 { raw_w - 24 } else { raw_w };
    for dy in 0..strip_h as usize {
        let ra = ((ay as usize + dy) * aw as usize) * 4;
        let rb = ((by as usize + dy) * bw as usize) * 4;
        let mut x = 0usize;
        while x < w {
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
        let delta = (-120 * clicks) as u32;
        let flag = match direction {
            ScrollDirection::Vertical => MOUSEEVENTF_WHEEL,
            ScrollDirection::Horizontal => MOUSEEVENTF_HWHEEL,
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
}
