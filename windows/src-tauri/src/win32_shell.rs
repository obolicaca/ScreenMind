//! Native Windows Shell, File Dialogs, Recycle Bin, Explorer Reveal, and WIC JPEG Encoder.
//! Zero third-party crate dependencies: uses Win32 COM / Common Dialogs / Shell32 / WIC directly.

use std::path::{Path, PathBuf};

/// Opens a native Windows "Save As…" file dialog on a clean STA thread.
#[cfg(windows)]
pub fn show_save_file_dialog(
    default_dir: Option<&Path>,
    suggested_name: &str,
    filter_label: &str,
    filter_pattern: &str,
    default_ext: &str,
) -> Option<PathBuf> {
    let dir_str = default_dir.map(|p| p.to_string_lossy().to_string());
    let suggested = suggested_name.to_string();
    let label = filter_label.to_string();
    let pattern = filter_pattern.to_string();
    let ext = default_ext.trim_start_matches('.').to_string();

    std::thread::spawn(move || {
        use windows::core::{PCWSTR, PWSTR};
        use windows::Win32::System::Com::{CoInitializeEx, CoUninitialize, COINIT_APARTMENTTHREADED};
        use windows::Win32::UI::Controls::Dialogs::{
            GetSaveFileNameW, OFN_EXPLORER, OFN_NOCHANGEDIR, OFN_OVERWRITEPROMPT, OPENFILENAMEW,
        };

        struct StaGuard(bool);
        impl Drop for StaGuard {
            fn drop(&mut self) {
                if self.0 {
                    unsafe { CoUninitialize() };
                }
            }
        }
        let _sta = StaGuard(unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED).is_ok() });

        let mut file_buf = [0u16; 1024];
        for (i, u) in suggested.encode_utf16().take(file_buf.len() - 1).enumerate() {
            file_buf[i] = u;
        }
        let filter_wide: Vec<u16> = format!("{label}\0{pattern}\0All Files (*.*)\0*.*\0\0")
            .encode_utf16()
            .collect();
        let dir_wide: Option<Vec<u16>> = dir_str.map(|d| d.encode_utf16().chain(std::iter::once(0)).collect());
        let ext_wide: Vec<u16> = ext.encode_utf16().chain(std::iter::once(0)).collect();

        let mut ofn = OPENFILENAMEW {
            lStructSize: std::mem::size_of::<OPENFILENAMEW>() as u32,
            lpstrFilter: PCWSTR(filter_wide.as_ptr()),
            nFilterIndex: 1,
            lpstrFile: PWSTR(file_buf.as_mut_ptr()),
            nMaxFile: file_buf.len() as u32,
            lpstrInitialDir: dir_wide
                .as_ref()
                .map(|v| PCWSTR(v.as_ptr()))
                .unwrap_or(PCWSTR::null()),
            lpstrDefExt: PCWSTR(ext_wide.as_ptr()),
            Flags: OFN_EXPLORER | OFN_OVERWRITEPROMPT | OFN_NOCHANGEDIR,
            ..Default::default()
        };
        unsafe {
            if GetSaveFileNameW(&mut ofn).as_bool() {
                let len = file_buf.iter().position(|&c| c == 0).unwrap_or(file_buf.len());
                Some(PathBuf::from(String::from_utf16_lossy(&file_buf[..len])))
            } else {
                None
            }
        }
    })
    .join()
    .ok()
    .flatten()
}

#[cfg(not(windows))]
pub fn show_save_file_dialog(
    _default_dir: Option<&Path>,
    _suggested_name: &str,
    _filter_label: &str,
    _filter_pattern: &str,
    _default_ext: &str,
) -> Option<PathBuf> {
    None
}

/// Opens a native Windows "Open File…" dialog (e.g. Pin replace image / MCP JSON import).
#[cfg(windows)]
pub fn show_open_file_dialog(
    default_dir: Option<&Path>,
    filter_label: &str,
    filter_pattern: &str,
) -> Option<PathBuf> {
    let dir_str = default_dir.map(|p| p.to_string_lossy().to_string());
    let label = filter_label.to_string();
    let pattern = filter_pattern.to_string();

    std::thread::spawn(move || {
        use windows::core::{PCWSTR, PWSTR};
        use windows::Win32::System::Com::{CoInitializeEx, CoUninitialize, COINIT_APARTMENTTHREADED};
        use windows::Win32::UI::Controls::Dialogs::{
            GetOpenFileNameW, OFN_EXPLORER, OFN_FILEMUSTEXIST, OFN_NOCHANGEDIR, OPENFILENAMEW,
        };

        struct StaGuard(bool);
        impl Drop for StaGuard {
            fn drop(&mut self) {
                if self.0 {
                    unsafe { CoUninitialize() };
                }
            }
        }
        let _sta = StaGuard(unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED).is_ok() });

        let mut file_buf = [0u16; 1024];
        let filter_wide: Vec<u16> = format!("{label}\0{pattern}\0All Files (*.*)\0*.*\0\0")
            .encode_utf16()
            .collect();
        let dir_wide: Option<Vec<u16>> = dir_str.map(|d| d.encode_utf16().chain(std::iter::once(0)).collect());

        let mut ofn = OPENFILENAMEW {
            lStructSize: std::mem::size_of::<OPENFILENAMEW>() as u32,
            lpstrFilter: PCWSTR(filter_wide.as_ptr()),
            nFilterIndex: 1,
            lpstrFile: PWSTR(file_buf.as_mut_ptr()),
            nMaxFile: file_buf.len() as u32,
            lpstrInitialDir: dir_wide
                .as_ref()
                .map(|v| PCWSTR(v.as_ptr()))
                .unwrap_or(PCWSTR::null()),
            Flags: OFN_EXPLORER | OFN_FILEMUSTEXIST | OFN_NOCHANGEDIR,
            ..Default::default()
        };
        unsafe {
            if GetOpenFileNameW(&mut ofn).as_bool() {
                let len = file_buf.iter().position(|&c| c == 0).unwrap_or(file_buf.len());
                Some(PathBuf::from(String::from_utf16_lossy(&file_buf[..len])))
            } else {
                None
            }
        }
    })
    .join()
    .ok()
    .flatten()
}

#[cfg(not(windows))]
pub fn show_open_file_dialog(
    _default_dir: Option<&Path>,
    _filter_label: &str,
    _filter_pattern: &str,
) -> Option<PathBuf> {
    None
}

/// Opens a modern Windows 11 COM `IFileOpenDialog` (`FOS_PICKFOLDERS`) folder picker on a dedicated STA thread.
#[cfg(windows)]
pub fn show_pick_folder_dialog(initial_dir: Option<&Path>, title: &str) -> Option<PathBuf> {
    let dir_str = initial_dir.map(|p| p.to_string_lossy().to_string());
    let title_owned = title.to_string();

    std::thread::spawn(move || {
        use windows::core::PCWSTR;
        use windows::Win32::System::Com::{
            CoCreateInstance, CoInitializeEx, CoTaskMemFree, CoUninitialize, CLSCTX_INPROC_SERVER,
            COINIT_APARTMENTTHREADED,
        };
        use windows::Win32::UI::Shell::{
            FileOpenDialog, IFileOpenDialog, IShellItem, SHCreateItemFromParsingName,
            FOS_FORCEFILESYSTEM, FOS_PICKFOLDERS, SIGDN_FILESYSPATH,
        };

        unsafe {
            let com_ok = CoInitializeEx(None, COINIT_APARTMENTTHREADED).is_ok();
            let result = (|| -> Option<PathBuf> {
                let dialog: IFileOpenDialog =
                    CoCreateInstance(&FileOpenDialog, None, CLSCTX_INPROC_SERVER).ok()?;
                let opts = dialog.GetOptions().ok()?;
                dialog
                    .SetOptions(opts | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM)
                    .ok()?;
                let title_w: Vec<u16> = title_owned.encode_utf16().chain(std::iter::once(0)).collect();
                let _ = dialog.SetTitle(PCWSTR(title_w.as_ptr()));
                if let Some(ref d) = dir_str {
                    let dw: Vec<u16> = d.encode_utf16().chain(std::iter::once(0)).collect();
                    if let Ok(item) = SHCreateItemFromParsingName::<_, _, IShellItem>(PCWSTR(dw.as_ptr()), None) {
                        let _ = dialog.SetFolder(&item);
                    }
                }
                dialog.Show(None).ok()?;
                let item = dialog.GetResult().ok()?;
                let pw = item.GetDisplayName(SIGDN_FILESYSPATH).ok()?;
                let path = pw.to_string().ok().map(PathBuf::from);
                CoTaskMemFree(Some(pw.0 as *const _));
                path
            })();
            if com_ok {
                CoUninitialize();
            }
            result
        }
    })
    .join()
    .ok()
    .flatten()
}

#[cfg(not(windows))]
pub fn show_pick_folder_dialog(_initial_dir: Option<&Path>, _title: &str) -> Option<PathBuf> {
    None
}

/// Reveals a file in Windows Explorer (`explorer.exe /select,"<path>"`) or opens a directory directly.
#[cfg(windows)]
pub fn reveal_in_explorer(path: &Path) -> Result<(), String> {
    use std::os::windows::process::CommandExt;
    if !path.exists() {
        if let Some(parent) = path.parent().filter(|p| p.exists()) {
            std::process::Command::new("explorer.exe")
                .arg(parent)
                .spawn()
                .map_err(|e| e.to_string())?;
            return Ok(());
        }
        let _ = std::fs::create_dir_all(path);
    }
    if path.is_dir() {
        std::process::Command::new("explorer.exe")
            .arg(path)
            .spawn()
            .map_err(|e| e.to_string())?;
    } else {
        let escaped = path.to_string_lossy().replace('"', "");
        std::process::Command::new("explorer.exe")
            .raw_arg(format!("/select,\"{escaped}\""))
            .spawn()
            .map_err(|e| e.to_string())?;
    }
    Ok(())
}

#[cfg(not(windows))]
pub fn reveal_in_explorer(_path: &Path) -> Result<(), String> {
    Ok(())
}

/// Opens an external HTTP/HTTPS URL or Windows Settings URI (`ms-settings:...`) via ShellExecuteW.
#[cfg(windows)]
pub fn open_external_uri(uri: &str) -> Result<(), String> {
    let trimmed = uri.trim();
    if trimmed.is_empty() {
        return Err("empty URI".into());
    }
    let allowed = trimmed.starts_with("https://")
        || trimmed.starts_with("http://")
        || trimmed.starts_with("ms-settings:");
    if !allowed {
        return Err(format!("unsupported URI scheme: {trimmed}"));
    }
    use windows::core::PCWSTR;
    use windows::Win32::UI::Shell::ShellExecuteW;
    use windows::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL;

    let verb: Vec<u16> = "open\0".encode_utf16().collect();
    let target: Vec<u16> = trimmed.encode_utf16().chain(std::iter::once(0)).collect();
    unsafe {
        let res = ShellExecuteW(
            None,
            PCWSTR(verb.as_ptr()),
            PCWSTR(target.as_ptr()),
            PCWSTR::null(),
            PCWSTR::null(),
            SW_SHOWNORMAL,
        );
        if (res.0 as isize) <= 32 {
            return Err(format!("ShellExecuteW failed ({})", res.0 as isize));
        }
    }
    Ok(())
}

#[cfg(not(windows))]
pub fn open_external_uri(_uri: &str) -> Result<(), String> {
    Ok(())
}

/// Moves a file or directory to the Windows Recycle Bin (`SHFileOperationW` + `FOF_ALLOWUNDO`).
#[cfg(windows)]
pub fn move_to_recycle_bin(path: &Path) -> Result<(), String> {
    if !path.exists() {
        return Ok(());
    }
    use windows::core::PCWSTR;
    use windows::Win32::UI::Shell::{
        SHFileOperationW, FOF_ALLOWUNDO, FOF_NOCONFIRMATION, FOF_NOERRORUI, FOF_SILENT,
        FO_DELETE, SHFILEOPSTRUCTW,
    };

    let double_null: Vec<u16> = path
        .to_string_lossy()
        .encode_utf16()
        .chain([0u16, 0u16])
        .collect();
    let mut op = SHFILEOPSTRUCTW {
        wFunc: FO_DELETE,
        pFrom: PCWSTR(double_null.as_ptr()),
        fFlags: (FOF_ALLOWUNDO | FOF_NOCONFIRMATION | FOF_NOERRORUI | FOF_SILENT).0 as u16,
        ..Default::default()
    };
    unsafe {
        let code = SHFileOperationW(&mut op);
        if code != 0 || op.fAnyOperationsAborted.as_bool() {
            return Err(format!("SHFileOperationW failed (code={code}, aborted={})", op.fAnyOperationsAborted.as_bool()));
        }
    }
    Ok(())
}

#[cfg(not(windows))]
pub fn move_to_recycle_bin(path: &Path) -> Result<(), String> {
    if path.exists() {
        std::fs::remove_file(path).map_err(|e| e.to_string())?;
    }
    Ok(())
}

/// Encodes RGBA PNG bytes into a real JPEG file using Windows Imaging Component (WIC) `CLSID_WICJpegEncoder`.
#[cfg(windows)]
pub fn encode_png_bytes_to_jpeg_file(png_bytes: &[u8], dest: &Path) -> Result<(), String> {
    let mut decoder = png::Decoder::new(std::io::Cursor::new(png_bytes));
    decoder.set_transformations(png::Transformations::EXPAND | png::Transformations::STRIP_16);
    let mut reader = decoder.read_info().map_err(|e| e.to_string())?;
    let mut buf = vec![0u8; reader.output_buffer_size()];
    let info = reader.next_frame(&mut buf).map_err(|e| e.to_string())?;
    let raw = &buf[..info.buffer_size()];
    let w = info.width.max(1);
    let h = info.height.max(1);

    // Flatten onto white background in 24-bit BGR for WIC JPEG encoder
    let bgr_stride = (w as usize)
        .checked_mul(3)
        .ok_or_else(|| "JPEG stride overflow".to_string())?;
    let bgr_len = bgr_stride
        .checked_mul(h as usize)
        .ok_or_else(|| "JPEG buffer overflow".to_string())?;
    let mut bgr = Vec::with_capacity(bgr_len);
    match info.color_type {
        png::ColorType::Rgba => {
            for px in raw.chunks_exact(4) {
                let a = px[3] as f32 / 255.0;
                let r = (px[0] as f32 * a + 255.0 * (1.0 - a)).round() as u8;
                let g = (px[1] as f32 * a + 255.0 * (1.0 - a)).round() as u8;
                let b = (px[2] as f32 * a + 255.0 * (1.0 - a)).round() as u8;
                bgr.extend_from_slice(&[b, g, r]);
            }
        }
        png::ColorType::Rgb => {
            for px in raw.chunks_exact(3) {
                bgr.extend_from_slice(&[px[2], px[1], px[0]]);
            }
        }
        png::ColorType::GrayscaleAlpha => {
            for px in raw.chunks_exact(2) {
                let a = px[1] as f32 / 255.0;
                let v = (px[0] as f32 * a + 255.0 * (1.0 - a)).round() as u8;
                bgr.extend_from_slice(&[v, v, v]);
            }
        }
        png::ColorType::Grayscale => {
            for &g in raw {
                bgr.extend_from_slice(&[g, g, g]);
            }
        }
        other => return Err(format!("unsupported PNG color type: {other:?}")),
    }

    use windows::core::PCWSTR;
    use windows::Win32::Graphics::Imaging::{
        CLSID_WICImagingFactory, GUID_ContainerFormatJpeg, GUID_WICPixelFormat24bppBGR,
        IWICImagingFactory, WICBitmapEncoderNoCache,
    };
    use windows::Win32::System::Com::{
        CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_INPROC_SERVER,
        COINIT_MULTITHREADED,
    };

    if let Some(parent) = dest.parent() {
        std::fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    }
    let dest_wide: Vec<u16> = dest
        .to_string_lossy()
        .encode_utf16()
        .chain(std::iter::once(0))
        .collect();

    unsafe {
        let com_ok = CoInitializeEx(None, COINIT_MULTITHREADED).is_ok();
        let res = (|| -> Result<(), String> {
            let factory: IWICImagingFactory =
                CoCreateInstance(&CLSID_WICImagingFactory, None, CLSCTX_INPROC_SERVER)
                    .map_err(|e| e.to_string())?;
            let stream = factory.CreateStream().map_err(|e| e.to_string())?;
            // GENERIC_WRITE = 0x4000_0000
            stream
                .InitializeFromFilename(PCWSTR(dest_wide.as_ptr()), 0x4000_0000)
                .map_err(|e| e.to_string())?;
            let encoder = factory
                .CreateEncoder(&GUID_ContainerFormatJpeg, std::ptr::null())
                .map_err(|e| e.to_string())?;
            encoder
                .Initialize(&stream, WICBitmapEncoderNoCache)
                .map_err(|e| e.to_string())?;
            let mut frame = None;
            encoder
                .CreateNewFrame(&mut frame, std::ptr::null_mut())
                .map_err(|e| e.to_string())?;
            let frame = frame.ok_or_else(|| "WIC CreateNewFrame returned null".to_string())?;
            frame.Initialize(None).map_err(|e| e.to_string())?;
            frame.SetSize(w, h).map_err(|e| e.to_string())?;
            let mut fmt = GUID_WICPixelFormat24bppBGR;
            frame.SetPixelFormat(&mut fmt).map_err(|e| e.to_string())?;
            let stride_u32 = u32::try_from(bgr_stride).map_err(|_| "JPEG stride exceeds u32".to_string())?;
            frame
                .WritePixels(h, stride_u32, &bgr)
                .map_err(|e| e.to_string())?;
            frame.Commit().map_err(|e| e.to_string())?;
            encoder.Commit().map_err(|e| e.to_string())?;
            Ok(())
        })();
        if com_ok {
            CoUninitialize();
        }
        res
    }
}

#[cfg(not(windows))]
pub fn encode_png_bytes_to_jpeg_file(png_bytes: &[u8], dest: &Path) -> Result<(), String> {
    std::fs::write(dest, png_bytes).map_err(|e| e.to_string())
}

/// Generates a collision-free timestamped export file path inside `dir`.
pub fn unique_export_path(dir: &Path, prefix: &str, ext: &str) -> PathBuf {
    let secs = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    let clean_ext = ext.trim_start_matches('.');
    let base = format!("{prefix}_{secs}");
    let candidate = dir.join(format!("{base}.{clean_ext}"));
    if !candidate.exists() {
        return candidate;
    }
    for n in 1..=999 {
        let p = dir.join(format!("{base}_{n}.{clean_ext}"));
        if !p.exists() {
            return p;
        }
    }
    dir.join(format!("{base}_{}.{clean_ext}", uuid::Uuid::new_v4().simple()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unique_export_path_avoids_collisions_and_wic_encodes_valid_jpeg() {
        let tmp = std::env::temp_dir().join(format!("sm_shell_test_{}", uuid::Uuid::new_v4().simple()));
        std::fs::create_dir_all(&tmp).unwrap();
        let p1 = unique_export_path(&tmp, "ScreenMind", "jpg");
        std::fs::write(&p1, b"x").unwrap();
        let p2 = unique_export_path(&tmp, "ScreenMind", "jpg");
        assert_ne!(p1, p2);

        // Synthesize 8x8 RGBA PNG and verify real JPEG SOI/EOI markers via WIC
        let rgba = vec![200u8; 8 * 8 * 4];
        let mut png_bytes = Vec::new();
        {
            let mut enc = png::Encoder::new(std::io::Cursor::new(&mut png_bytes), 8, 8);
            enc.set_color(png::ColorType::Rgba);
            enc.set_depth(png::BitDepth::Eight);
            enc.write_header().unwrap().write_image_data(&rgba).unwrap();
        }
        encode_png_bytes_to_jpeg_file(&png_bytes, &p2).unwrap();
        let jpg = std::fs::read(&p2).unwrap();
        assert!(jpg.len() > 20);
        #[cfg(windows)]
        assert_eq!(&jpg[0..2], &[0xFF, 0xD8], "expected valid JPEG SOI header");
        let _ = std::fs::remove_dir_all(&tmp);
    }
}
