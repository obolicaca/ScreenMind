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
        let strip_h = (next.height / 6).clamp(16, 48).min(self.height).min(next.height);
        let tail_y = self.height - strip_h;
        let max_search = next.height.saturating_sub(strip_h);
        if max_search == 0 {
            return Ok(0);
        }

        let mut best_y = 0u32;
        let mut best_sad = u64::MAX;
        for cand_y in 0..=max_search {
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
        let avg_err = best_sad as f64 / ((self.width as usize / 2).max(1) as f64 * strip_h as f64);
        let append_start = if avg_err < 18.0 {
            best_y + strip_h
        } else {
            // No reliable overlap found; skip duplicate-ish frame safely.
            return Ok(0);
        };
        if append_start >= next.height {
            return Ok(0);
        }
        let added_h = next.height - append_start;
        let byte_start = (append_start as usize) * (next.width as usize) * 4;
        self.pixels.extend_from_slice(&next.data[byte_start..]);
        self.height += added_h;
        Ok(added_h)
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
    let w = aw.min(bw) as usize;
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
