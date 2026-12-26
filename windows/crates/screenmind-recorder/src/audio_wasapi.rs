//! Driverless WASAPI Loopback system audio capture + stereo PCM16 mixer (48kHz).

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::thread::{self, JoinHandle};

pub const DEFAULT_AUDIO_SAMPLE_RATE: u32 = 48_000;

/// Mixes two interleaved stereo PCM16 tracks with saturation clamping.
pub fn mix_pcm16_stereo(sys: &[i16], mic: &[i16]) -> Vec<i16> {
    let len = sys.len().max(mic.len());
    let mut out = Vec::with_capacity(len);
    for i in 0..len {
        let s = sys.get(i).copied().unwrap_or(0) as i32;
        let m = mic.get(i).copied().unwrap_or(0) as i32;
        out.push((s + m).clamp(i16::MIN as i32, i16::MAX as i32) as i16);
    }
    out
}

/// Generates a stereo 48kHz sine wave buffer for deterministic A/V muxing tests.
pub fn generate_sine_stereo_48k(duration_secs: f32, freq_hz: f32) -> Vec<i16> {
    let frames = (duration_secs.max(0.0) * DEFAULT_AUDIO_SAMPLE_RATE as f32).round() as usize;
    let mut out = Vec::with_capacity(frames * 2);
    for i in 0..frames {
        let t = i as f32 / DEFAULT_AUDIO_SAMPLE_RATE as f32;
        let s = ((2.0 * std::f32::consts::PI * freq_hz * t).sin() * 8000.0) as i16;
        out.push(s);
        out.push(s);
    }
    out
}

pub struct WasapiLoopbackCapture {
    stop_flag: Arc<AtomicBool>,
    join: Option<JoinHandle<Vec<i16>>>,
}

impl WasapiLoopbackCapture {
    pub fn start() -> Self {
        let stop_flag = Arc::new(AtomicBool::new(false));
        let stop_bg = Arc::clone(&stop_flag);
        let handle = thread::Builder::new()
            .name("sm-wasapi-loopback".into())
            .spawn(move || loopback_capture_loop(stop_bg))
            .expect("spawn wasapi loopback thread");
        Self {
            stop_flag,
            join: Some(handle),
        }
    }

    pub fn stop(mut self) -> Vec<i16> {
        self.stop_flag.store(true, Ordering::Relaxed);
        if let Some(h) = self.join.take() {
            if let Ok(samples) = h.join() {
                return samples;
            }
        }
        Vec::new()
    }
}

impl Drop for WasapiLoopbackCapture {
    fn drop(&mut self) {
        self.stop_flag.store(true, Ordering::Relaxed);
        if let Some(h) = self.join.take() {
            let _ = h.join();
        }
    }
}

#[cfg(windows)]
fn loopback_capture_loop(stop_flag: Arc<AtomicBool>) -> Vec<i16> {
    use std::time::Duration;
    use windows::Win32::Media::Audio::{
        eConsole, eRender, IAudioCaptureClient, IAudioClient, IMMDeviceEnumerator,
        MMDeviceEnumerator, AUDCLNT_SHAREMODE_SHARED, AUDCLNT_STREAMFLAGS_LOOPBACK, WAVEFORMATEX,
    };
    use windows::Win32::System::Com::{
        CoCreateInstance, CoInitializeEx, CoTaskMemFree, CoUninitialize, CLSCTX_ALL,
        COINIT_MULTITHREADED,
    };

    unsafe {
        let com_ok = CoInitializeEx(None, COINIT_MULTITHREADED).is_ok();
        let mut out = Vec::<i16>::new();

        let _ = (|| -> Result<(), String> {
            let enumerator: IMMDeviceEnumerator =
                CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL)
                    .map_err(|e| e.to_string())?;
            let device = enumerator
                .GetDefaultAudioEndpoint(eRender, eConsole)
                .map_err(|e| e.to_string())?;
            let client: IAudioClient = device
                .Activate(CLSCTX_ALL, None)
                .map_err(|e| e.to_string())?;
            let mix_ptr: *mut WAVEFORMATEX = client.GetMixFormat().map_err(|e| e.to_string())?;
            if mix_ptr.is_null() {
                return Err("null mix format".into());
            }
            let fmt = *mix_ptr;
            let channels = fmt.nChannels.max(1) as usize;
            let bits = fmt.wBitsPerSample;

            client
                .Initialize(
                    AUDCLNT_SHAREMODE_SHARED,
                    AUDCLNT_STREAMFLAGS_LOOPBACK,
                    10_000_000,
                    0,
                    mix_ptr,
                    None,
                )
                .map_err(|e| {
                    CoTaskMemFree(Some(mix_ptr as *const _));
                    e.to_string()
                })?;
            CoTaskMemFree(Some(mix_ptr as *const _));

            let capture: IAudioCaptureClient = client.GetService().map_err(|e| e.to_string())?;
            client.Start().map_err(|e| e.to_string())?;

            while !stop_flag.load(Ordering::Relaxed) {
                thread::sleep(Duration::from_millis(20));
                while let Ok(pkt_len) = capture.GetNextPacketSize() {
                    if pkt_len == 0 {
                        break;
                    }
                    let mut data_ptr = std::ptr::null_mut();
                    let mut num_frames = 0u32;
                    let mut flags = 0u32;
                    if capture
                        .GetBuffer(&mut data_ptr, &mut num_frames, &mut flags, None, None)
                        .is_err()
                    {
                        break;
                    }
                    if !data_ptr.is_null() && num_frames > 0 {
                        if bits == 32 {
                            let f32s = std::slice::from_raw_parts(
                                data_ptr as *const f32,
                                num_frames as usize * channels,
                            );
                            for frame in f32s.chunks_exact(channels) {
                                let l = (frame[0].clamp(-1.0, 1.0) * i16::MAX as f32) as i16;
                                let r = (frame[1.min(channels - 1)].clamp(-1.0, 1.0) * i16::MAX as f32) as i16;
                                out.push(l);
                                out.push(r);
                            }
                        } else if bits == 16 {
                            let i16s = std::slice::from_raw_parts(
                                data_ptr as *const i16,
                                num_frames as usize * channels,
                            );
                            for frame in i16s.chunks_exact(channels) {
                                out.push(frame[0]);
                                out.push(frame[1.min(channels - 1)]);
                            }
                        }
                    }
                    let _ = capture.ReleaseBuffer(num_frames);
                }
            }
            let _ = client.Stop();
            Ok(())
        })();

        if com_ok {
            CoUninitialize();
        }
        out
    }
}

#[cfg(not(windows))]
fn loopback_capture_loop(_stop_flag: Arc<AtomicBool>) -> Vec<i16> {
    Vec::new()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn stereo_mixer_clamps_saturation_cleanly() {
        let mixed = mix_pcm16_stereo(&[30000, -30000, 1000], &[10000, -10000]);
        assert_eq!(mixed, vec![i16::MAX, i16::MIN, 1000]);
    }
}
