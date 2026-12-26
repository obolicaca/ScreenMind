//! Offscreen framing beautification: 4 backdrops (`None`, `SoftGray`, `Obsidian`, `WarmApricot`),
//! even-aligned `0..=48px` padding, rounded corners, and soft drop shadow.

use crate::{FrameBeautifyBackdrop, FrameBeautifyOptions};

fn backdrop_gradient_rgb(backdrop: FrameBeautifyBackdrop, t: f32) -> [u8; 3] {
    let lerp = |a: u8, b: u8| -> u8 { (a as f32 + (b as f32 - a as f32) * t).round() as u8 };
    match backdrop {
        FrameBeautifyBackdrop::None => [0, 0, 0],
        FrameBeautifyBackdrop::SoftGray => [lerp(241, 224), lerp(244, 229), lerp(248, 236)],
        FrameBeautifyBackdrop::Obsidian => [lerp(24, 12), lerp(30, 15), lerp(42, 22)],
        FrameBeautifyBackdrop::WarmApricot => [lerp(255, 251), lerp(242, 219), lerp(230, 198)],
    }
}

fn inside_rounded_rect(x: f32, y: f32, left: f32, top: f32, w: f32, h: f32, r: f32) -> bool {
    if x < left || x >= left + w || y < top || y >= top + h {
        return false;
    }
    let rad = r.min(w * 0.5).min(h * 0.5);
    if rad <= 0.5 {
        return true;
    }
    let dx = (left + rad - x).max(0.0).max(x - (left + w - rad));
    let dy = (top + rad - y).max(0.0).max(y - (top + h - rad));
    dx * dx + dy * dy <= rad * rad
}

/// Applies backdrop framing, even-aligned padding, rounded corners, and soft drop shadow.
pub fn apply_frame_beautification(
    rgba: &[u8],
    width: u32,
    height: u32,
    opts: &FrameBeautifyOptions,
) -> (Vec<u8>, u32, u32) {
    let expected = (width as usize)
        .saturating_mul(height as usize)
        .saturating_mul(4);
    if width == 0
        || height == 0
        || rgba.len() < expected
        || opts.backdrop == FrameBeautifyBackdrop::None
        || opts.padding_px == 0
    {
        return (rgba.to_vec(), width, height);
    }
    let pad = (opts.padding_px.min(48) & !1).max(2);
    let out_w = ((width + pad * 2) & !1).max(2);
    let out_h = ((height + pad * 2) & !1).max(2);
    let mut out = vec![0u8; (out_w as usize) * (out_h as usize) * 4];

    let left = pad as f32;
    let top = pad as f32;
    let fw = width as f32;
    let fh = height as f32;
    let radius = opts.corner_radius_px as f32;

    for y in 0..out_h {
        let grad_t = y as f32 / (out_h.max(1) as f32);
        let bg = backdrop_gradient_rgb(opts.backdrop, grad_t);
        for x in 0..out_w {
            let di = ((y as usize) * (out_w as usize) + (x as usize)) * 4;
            let xf = x as f32 + 0.5;
            let yf = y as f32 + 0.5;

            if inside_rounded_rect(xf, yf, left, top, fw, fh, radius) {
                let sx = x.saturating_sub(pad).min(width - 1);
                let sy = y.saturating_sub(pad).min(height - 1);
                let si = ((sy as usize) * (width as usize) + (sx as usize)) * 4;
                out[di..di + 4].copy_from_slice(&rgba[si..si + 4]);
            } else {
                let mut r = bg[0] as f32;
                let mut g = bg[1] as f32;
                let mut b = bg[2] as f32;
                if opts.shadow_enabled {
                    // Soft offset drop shadow underneath rounded frame.
                    let dx = (left - xf).max(0.0).max(xf - (left + fw));
                    let dy = ((top + 4.0) - yf).max(0.0).max(yf - (top + 4.0 + fh));
                    let dist = (dx * dx + dy * dy).sqrt();
                    if dist < 14.0 {
                        let alpha = ((1.0 - dist / 14.0) * 0.28).clamp(0.0, 0.28);
                        r *= 1.0 - alpha;
                        g *= 1.0 - alpha;
                        b *= 1.0 - alpha;
                    }
                }
                out[di] = r.round() as u8;
                out[di + 1] = g.round() as u8;
                out[di + 2] = b.round() as u8;
                out[di + 3] = 255;
            }
        }
    }
    (out, out_w, out_h)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn beautify_pads_even_aligned_and_applies_backdrop_color() {
        let src = vec![200u8; 32 * 24 * 4];
        let opts = FrameBeautifyOptions {
            backdrop: FrameBeautifyBackdrop::WarmApricot,
            padding_px: 12,
            corner_radius_px: 8,
            shadow_enabled: true,
        };
        let (out, ow, oh) = apply_frame_beautification(&src, 32, 24, &opts);
        assert_eq!(ow, 56);
        assert_eq!(oh, 48);
        assert_eq!(out.len(), (ow * oh * 4) as usize);
        // Corner pixel should be backdrop warm apricot, not inner gray 200.
        assert!(out[0] > out[2]);
    }

    #[test]
    fn beautify_guards_zero_and_short_buffers() {
        let opts = FrameBeautifyOptions {
            backdrop: FrameBeautifyBackdrop::Obsidian,
            padding_px: 16,
            corner_radius_px: 10,
            shadow_enabled: true,
        };
        let (out0, w0, h0) = apply_frame_beautification(&[], 0, 24, &opts);
        assert_eq!((out0.len(), w0, h0), (0, 0, 24));
        let (out_short, ws, hs) = apply_frame_beautification(&[1, 2, 3], 10, 10, &opts);
        assert_eq!((out_short.len(), ws, hs), (3, 10, 10));
    }
}
