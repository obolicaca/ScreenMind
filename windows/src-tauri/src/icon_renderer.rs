//! Programmatic vector Flame icon rasterizer matching macOS `BrandIcons.swift`
//! for live tray and taskbar `HICON` synchronization across all 6 themes x 2 logos.

use screenmind_core::{AppLogoStyle, AppTheme};
use std::collections::HashMap;
use std::sync::{Arc, Mutex, OnceLock};

fn theme_key(theme: AppTheme) -> u8 {
    match theme {
        AppTheme::AppleMonochrome => 0,
        AppTheme::CitrusFrost => 1,
        AppTheme::LiquidCrystal => 2,
        AppTheme::MistFrosted => 3,
        AppTheme::ObsidianSmoked => 4,
        AppTheme::SakuraMist => 5,
    }
}

fn logo_key(style: AppLogoStyle) -> u8 {
    match style {
        AppLogoStyle::SFlowFlame => 0,
        AppLogoStyle::CaptureFlame => 1,
    }
}

fn cached_icon_rgba(theme: AppTheme, style: AppLogoStyle, size: u32, taskbar_bleed_guard: bool) -> Vec<u8> {
    static CACHE: OnceLock<Mutex<HashMap<(u8, u8, u32, bool), Arc<Vec<u8>>>>> = OnceLock::new();
    let cache = CACHE.get_or_init(|| Mutex::new(HashMap::new()));
    let key = (theme_key(theme), logo_key(style), size, taskbar_bleed_guard);
    if let Some(hit) = cache.lock().unwrap_or_else(|e| e.into_inner()).get(&key) {
        return (**hit).clone();
    }
    let rendered = render_icon_rgba_inner(theme, style, size, taskbar_bleed_guard);
    let arc = Arc::new(rendered.clone());
    cache.lock().unwrap_or_else(|e| e.into_inner()).insert(key, arc);
    rendered
}

struct ThemeIconPalette {
    is_dark: bool,
    bg_top: (f32, f32, f32),
    bg_bottom: (f32, f32, f32),
    outer_top: (f32, f32, f32),
    outer_bottom: (f32, f32, f32),
    inner_top: (f32, f32, f32),
    inner_bottom: (f32, f32, f32),
    rim_rgb: (f32, f32, f32),
    rim_alpha: f32,
}

fn hex_rgb(hex: u32) -> (f32, f32, f32) {
    (
        ((hex >> 16) & 0xFF) as f32,
        ((hex >> 8) & 0xFF) as f32,
        (hex & 0xFF) as f32,
    )
}

fn icon_palette(theme: AppTheme) -> ThemeIconPalette {
    match theme {
        AppTheme::AppleMonochrome => ThemeIconPalette {
            is_dark: false,
            bg_top: hex_rgb(0xFFFFFF),
            bg_bottom: hex_rgb(0xF1F2F6),
            outer_top: hex_rgb(0x3A3B42),
            outer_bottom: hex_rgb(0x0E0F12),
            inner_top: hex_rgb(0xB8BCC6),
            inner_bottom: hex_rgb(0x7A7F8C),
            rim_rgb: hex_rgb(0x1D1D1F),
            rim_alpha: 0.14,
        },
        AppTheme::CitrusFrost => ThemeIconPalette {
            is_dark: false,
            bg_top: hex_rgb(0xFFFFFF),
            bg_bottom: hex_rgb(0xFFF5EE),
            outer_top: hex_rgb(0xFF7B29),
            outer_bottom: hex_rgb(0xE02805),
            inner_top: hex_rgb(0xFFBE7B),
            inner_bottom: hex_rgb(0xFF8E47),
            rim_rgb: hex_rgb(0xEA580C),
            rim_alpha: 0.16,
        },
        AppTheme::LiquidCrystal => ThemeIconPalette {
            is_dark: true,
            bg_top: hex_rgb(0x6B8D87),
            bg_bottom: hex_rgb(0x192B32),
            outer_top: hex_rgb(0x67E8F9),
            outer_bottom: hex_rgb(0x0369A1),
            inner_top: hex_rgb(0xBAE6FD),
            inner_bottom: hex_rgb(0x38BDF8),
            rim_rgb: hex_rgb(0xFFFFFF),
            rim_alpha: 0.0,
        },
        AppTheme::MistFrosted => ThemeIconPalette {
            is_dark: false,
            bg_top: hex_rgb(0xFFFFFF),
            bg_bottom: hex_rgb(0xE6F2FF),
            outer_top: hex_rgb(0x47AEFF),
            outer_bottom: hex_rgb(0x0056CC),
            inner_top: hex_rgb(0xC2E6FF),
            inner_bottom: hex_rgb(0x73C2FF),
            rim_rgb: hex_rgb(0x0A84FF),
            rim_alpha: 0.18,
        },
        AppTheme::ObsidianSmoked => ThemeIconPalette {
            is_dark: true,
            bg_top: hex_rgb(0x222F44),
            bg_bottom: hex_rgb(0x090D15),
            outer_top: hex_rgb(0x60D5FA),
            outer_bottom: hex_rgb(0x0369A1),
            inner_top: hex_rgb(0xBAE6FD),
            inner_bottom: hex_rgb(0x38BDF8),
            rim_rgb: hex_rgb(0x7DD3FC),
            rim_alpha: 0.30,
        },
        AppTheme::SakuraMist => ThemeIconPalette {
            is_dark: false,
            bg_top: hex_rgb(0xFFFFFF),
            bg_bottom: hex_rgb(0xFFE6F0),
            outer_top: hex_rgb(0xFB98BE),
            outer_bottom: hex_rgb(0xC42E68),
            inner_top: hex_rgb(0xFFE0EC),
            inner_bottom: hex_rgb(0xFBA8C8),
            rim_rgb: hex_rgb(0xE86A98),
            rim_alpha: 0.22,
        },
    }
}

fn cubic(p0: (f32, f32), p1: (f32, f32), p2: (f32, f32), p3: (f32, f32), out: &mut Vec<(f32, f32)>) {
    let steps = 16;
    for i in 1..=steps {
        let t = i as f32 / steps as f32;
        let mt = 1.0 - t;
        let x = mt * mt * mt * p0.0
            + 3.0 * mt * mt * t * p1.0
            + 3.0 * mt * t * t * p2.0
            + t * t * t * p3.0;
        let y = mt * mt * mt * p0.1
            + 3.0 * mt * mt * t * p1.1
            + 3.0 * mt * t * t * p2.1
            + t * t * t * p3.1;
        out.push((x, y));
    }
}

fn outer_flame_poly() -> Vec<(f32, f32)> {
    let mut pts = vec![(33.4, 9.5)];
    cubic((33.4, 9.5), (33.4, 9.5), (48.2, 21.8), (49.4, 35.6), &mut pts);
    cubic((49.4, 35.6), (50.3, 46.2), (42.6, 54.6), (32.0, 54.6), &mut pts);
    cubic((32.0, 54.6), (21.4, 54.6), (14.2, 46.8), (14.2, 37.0), &mut pts);
    cubic((14.2, 37.0), (14.2, 30.8), (16.9, 25.0), (20.5, 21.1), &mut pts);
    cubic((20.5, 21.1), (21.0, 24.4), (22.3, 26.8), (24.1, 28.0), &mut pts);
    cubic((24.1, 28.0), (23.6, 20.2), (27.6, 13.8), (33.4, 9.5), &mut pts);
    pts
}

fn inner_flame_poly() -> Vec<(f32, f32)> {
    let mut pts = vec![(32.6, 25.2)];
    cubic((32.6, 25.2), (32.6, 25.2), (42.4, 33.4), (42.8, 41.6), &mut pts);
    cubic((42.8, 41.6), (43.1, 47.9), (38.4, 52.2), (32.1, 52.2), &mut pts);
    cubic((32.1, 52.2), (25.8, 52.2), (21.6, 48.0), (21.6, 42.0), &mut pts);
    cubic((21.6, 42.0), (21.6, 35.8), (26.8, 29.8), (32.6, 25.2), &mut pts);
    pts
}

fn s_wisp_poly() -> Vec<(f32, f32)> {
    let mut pts = vec![(36.6, 23.4)];
    cubic((36.6, 23.4), (30.8, 25.6), (28.2, 29.2), (30.8, 32.8), &mut pts);
    cubic((30.8, 32.8), (33.4, 36.2), (40.2, 37.2), (39.8, 43.2), &mut pts);
    cubic((39.8, 43.2), (39.4, 47.8), (33.8, 50.8), (26.8, 49.4), &mut pts);
    cubic((26.8, 49.4), (31.2, 47.8), (33.8, 45.4), (33.6, 42.4), &mut pts);
    cubic((33.6, 42.4), (33.4, 39.2), (26.6, 37.8), (24.8, 33.6), &mut pts);
    cubic((24.8, 33.6), (23.0, 29.2), (28.2, 23.6), (36.6, 23.4), &mut pts);
    pts
}

fn in_poly(x: f32, y: f32, poly: &[(f32, f32)]) -> bool {
    let mut inside = false;
    let mut j = poly.len() - 1;
    for i in 0..poly.len() {
        let (xi, yi) = poly[i];
        let (xj, yj) = poly[j];
        if ((yi > y) != (yj > y)) && (x < (xj - xi) * (y - yi) / ((yj - yi) + 1e-6) + xi) {
            inside = !inside;
        }
        j = i;
    }
    inside
}

fn squircle_sdf(x: f32, y: f32) -> f32 {
    let dx = (x - 32.0).abs() - 17.0;
    let dy = (y - 32.0).abs() - 17.0;
    let outside = (dx.max(0.0) * dx.max(0.0) + dy.max(0.0) * dy.max(0.0)).sqrt();
    outside + dx.max(dy).min(0.0) - 15.0
}

fn lerp_rgb(c0: (f32, f32, f32), c1: (f32, f32, f32), t: f32) -> (f32, f32, f32) {
    let t = t.clamp(0.0, 1.0);
    (
        c0.0 + (c1.0 - c0.0) * t,
        c0.1 + (c1.1 - c0.1) * t,
        c0.2 + (c1.2 - c0.2) * t,
    )
}

fn blend(dst: (f32, f32, f32), src: (f32, f32, f32), a: f32) -> (f32, f32, f32) {
    (
        dst.0 * (1.0 - a) + src.0 * a,
        dst.1 * (1.0 - a) + src.1 * a,
        dst.2 * (1.0 - a) + src.2 * a,
    )
}

/// Renders an RGBA8 square bitmap for the active theme and logo style (memoized).
pub fn render_theme_icon_rgba(theme: AppTheme, style: AppLogoStyle, size: u32) -> Vec<u8> {
    cached_icon_rgba(theme, style, size, false)
}

/// Renders an RGBA8 square bitmap with Windows-standard full-bleed squircle sizing (~98.5% fill)
/// so the running taskbar icon matches adjacent Windows 11 taskbar icons in visual size and weight (memoized).
pub fn render_taskbar_icon_rgba(theme: AppTheme, style: AppLogoStyle, size: u32) -> Vec<u8> {
    cached_icon_rgba(theme, style, size, true)
}

fn render_icon_rgba_inner(
    theme: AppTheme,
    style: AppLogoStyle,
    size: u32,
    taskbar_bleed_guard: bool,
) -> Vec<u8> {
    let pal = icon_palette(theme);
    let outer = outer_flame_poly();
    let inner = inner_flame_poly();
    let swisp = s_wisp_poly();
    let mut buf = vec![0u8; (size * size * 4) as usize];
    let ss = if size <= 64 { 3u32 } else { 1u32 };
    let inv = 1.0 / (ss * ss) as f32;

    for py in 0..size {
        for px in 0..size {
            let (mut r_acc, mut g_acc, mut b_acc, mut a_acc) = (0.0f32, 0.0f32, 0.0f32, 0.0f32);
            for sy in 0..ss {
                for sx in 0..ss {
                    let (gx, gy) = if taskbar_bleed_guard {
                        // Windows 11 taskbar icons fill ~98% of the canvas (unlike macOS Dock's 80% HIG inset);
                        // keep only a subtle 0.5-unit anti-aliasing edge guard so the icon matches neighbor apps.
                        let cx = (px as f32 + (sx as f32 + 0.5) / ss as f32) * (65.0 / size as f32);
                        let cy = (py as f32 + (sy as f32 + 0.5) / ss as f32) * (65.0 / size as f32);
                        (cx - 0.5, cy - 0.5)
                    } else {
                        (
                            (px as f32 + (sx as f32 + 0.5) / ss as f32) * (64.0 / size as f32),
                            (py as f32 + (sy as f32 + 0.5) / ss as f32) * (64.0 / size as f32),
                        )
                    };
                    if !(0.0..=64.0).contains(&gx) || !(0.0..=64.0).contains(&gy) {
                        continue;
                    }
                    let sd = squircle_sdf(gx, gy);
                    if sd > 0.5 {
                        continue;
                    }
                    let cov = if sd < -0.5 { 1.0 } else { 0.5 - sd };
                    let mut col = lerp_rgb(pal.bg_top, pal.bg_bottom, (gy - 4.0) / 56.0);

                    // Scale flame slightly for CaptureFlame to leave room for brackets.
                    let (fx, fy) = match style {
                        AppLogoStyle::SFlowFlame => (gx, gy),
                        AppLogoStyle::CaptureFlame => (32.0 + (gx - 32.0) / 0.84, 32.0 + (gy - 32.0) / 0.84),
                    };

                    if in_poly(fx, fy, &outer) {
                        let fcol = lerp_rgb(pal.outer_top, pal.outer_bottom, (fy - 9.0) / 46.0);
                        col = fcol;
                        if in_poly(fx, fy, &inner) {
                            let icol = lerp_rgb(pal.inner_top, pal.inner_bottom, (fy - 24.0) / 29.0);
                            let alpha = if style == AppLogoStyle::SFlowFlame { 0.68 } else { 1.0 };
                            col = blend(col, icol, alpha);
                        }
                        if style == AppLogoStyle::SFlowFlame && in_poly(fx, fy, &swisp) {
                            col = blend(col, (255.0, 255.0, 255.0), 0.96);
                        }
                    }

                    // Diagonal viewfinder corner brackets for CaptureFlame
                    if style == AppLogoStyle::CaptureFlame {
                        let in_tl = (gx - 10.5).abs() < 1.8 && (10.5..=23.5).contains(&gy)
                            || (gy - 10.5).abs() < 1.8 && (10.5..=23.5).contains(&gx);
                        let in_br = (gx - 53.5).abs() < 1.8 && (40.5..=53.5).contains(&gy)
                            || (gy - 53.5).abs() < 1.8 && (40.5..=53.5).contains(&gx);
                        if in_tl || in_br {
                            let b_alpha = if pal.is_dark { 0.72 } else { 0.42 };
                            col = blend(col, pal.outer_top, b_alpha);
                        }
                    }

                    if pal.rim_alpha > 0.0 && (-1.8..=-0.2).contains(&sd) {
                        col = blend(col, pal.rim_rgb, pal.rim_alpha);
                    }

                    r_acc += col.0 * cov;
                    g_acc += col.1 * cov;
                    b_acc += col.2 * cov;
                    a_acc += cov;
                }
            }
            let a = a_acc * inv;
            if a > 0.001 {
                let idx = ((py * size + px) * 4) as usize;
                buf[idx] = (r_acc * inv / a).round().clamp(0.0, 255.0) as u8;
                buf[idx + 1] = (g_acc * inv / a).round().clamp(0.0, 255.0) as u8;
                buf[idx + 2] = (b_acc * inv / a).round().clamp(0.0, 255.0) as u8;
                buf[idx + 3] = (a * 255.0).round().clamp(0.0, 255.0) as u8;
            }
        }
    }
    buf
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn renders_all_twelve_theme_logo_variants_with_valid_alpha() {
        for theme in AppTheme::ALL {
            for style in AppLogoStyle::ALL {
                let rgba = render_theme_icon_rgba(theme, style, 32);
                assert_eq!(rgba.len(), 32 * 32 * 4);
                let center_idx = ((16 * 32 + 16) * 4) as usize;
                assert_eq!(rgba[center_idx + 3], 255);
                assert_eq!(rgba[3], 0); // transparent rounded corner

                let taskbar = render_taskbar_icon_rgba(theme, style, 64);
                assert_eq!(taskbar.len(), 64 * 64 * 4);
                let tb_center = ((32 * 64 + 32) * 4) as usize;
                assert_eq!(taskbar[tb_center + 3], 255);
                assert_eq!(taskbar[3], 0); // HIG outer padding transparent
            }
        }
    }
}
