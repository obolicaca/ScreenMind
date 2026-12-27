//! Driverless WASAPI Loopback system audio capture + WASAPI microphone stereo capture
//! + stereo PCM16 mixer (48kHz) with pause gating and live RMS metering.

use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::Arc;
use std::thread::{self, JoinHandle};

pub const DEFAULT_AUDIO_SAMPLE_RATE: u32 = 48_000;
/// Cap raw audio capture buffer (~30 min @ 48kHz stereo) so long recordings never cut off prematurely.
const MAX_AUDIO_SAMPLES: usize = DEFAULT_AUDIO_SAMPLE_RATE as usize * 2 * 1800;

#[cfg(windows)]
unsafe fn mix_format_is_ieee_float(mix_ptr: *const windows::Win32::Media::Audio::WAVEFORMATEX) -> bool {
    const WAVE_FORMAT_IEEE_FLOAT: u16 = 3;
    const WAVE_FORMAT_EXTENSIBLE: u16 = 0xFFFE;
    // KSDATAFORMAT_SUBTYPE_IEEE_FLOAT = {00000003-0000-0010-8000-00aa00389b71}
    const IEEE_FLOAT_SUBFORMAT: [u8; 16] = [
        0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00,
        0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71,
    ];
    let fmt = *mix_ptr;
    if fmt.wFormatTag == WAVE_FORMAT_IEEE_FLOAT {
        return true;
    }
    if fmt.wFormatTag == WAVE_FORMAT_EXTENSIBLE && fmt.cbSize >= 22 {
        let raw = std::slice::from_raw_parts(mix_ptr as *const u8, 40);
        return raw[24..40] == IEEE_FLOAT_SUBFORMAT;
    }
    false
}

#[cfg(windows)]
unsafe fn append_wasapi_packet_stereo_i16(
    data_ptr: *const u8,
    num_frames: usize,
    channels: usize,
    bits: u16,
    is_float: bool,
    out: &mut Vec<i16>,
) {
    if data_ptr.is_null() || num_frames == 0 || channels == 0 {
        return;
    }
    let ch_r = 1.min(channels - 1);
    if bits == 32 && is_float {
        let f32s = std::slice::from_raw_parts(data_ptr as *const f32, num_frames * channels);
        for frame in f32s.chunks_exact(channels) {
            let l = (frame[0].clamp(-1.0, 1.0) * i16::MAX as f32) as i16;
            let r = (frame[ch_r].clamp(-1.0, 1.0) * i16::MAX as f32) as i16;
            out.push(l);
            out.push(r);
        }
    } else if bits == 32 {
        let i32s = std::slice::from_raw_parts(data_ptr as *const i32, num_frames * channels);
        for frame in i32s.chunks_exact(channels) {
            out.push((frame[0] >> 16) as i16);
            out.push((frame[ch_r] >> 16) as i16);
        }
    } else if bits == 24 {
        let bytes = std::slice::from_raw_parts(data_ptr, num_frames * channels * 3);
        for frame in bytes.chunks_exact(channels * 3) {
            let sample_at = |c: usize| -> i16 {
                let b = &frame[c * 3..c * 3 + 3];
                // Top 16 bits of little-endian signed 24-bit sample
                i16::from_le_bytes([b[1], b[2]])
            };
            out.push(sample_at(0));
            out.push(sample_at(ch_r));
        }
    } else if bits == 16 {
        let i16s = std::slice::from_raw_parts(data_ptr as *const i16, num_frames * channels);
        for frame in i16s.chunks_exact(channels) {
            out.push(frame[0]);
            out.push(frame[ch_r]);
        }
    }
}

/// Computes normalized RMS amplitude `[0.0, 1.0]` for stereo PCM16 samples.
pub fn compute_pcm16_rms(samples: &[i16]) -> f32 {
    if samples.is_empty() {
        return 0.0;
    }
    let sum_sq: f64 = samples
        .iter()
        .map(|&s| {
            let n = s as f64 / i16::MAX as f64;
            n * n
        })
        .sum();
    (sum_sq / samples.len() as f64).sqrt().clamp(0.0, 1.0) as f32
}

/// Linearly resamples interleaved stereo PCM16 frames from `src_rate` to `dst_rate`.
pub fn resample_stereo_i16(input: &[i16], src_rate: u32, dst_rate: u32) -> Vec<i16> {
    let frames = input.len() / 2;
    if frames == 0 || src_rate == 0 || src_rate == dst_rate {
        return input.to_vec();
    }
    let out_frames = ((frames as u64) * (dst_rate as u64) / (src_rate as u64)).max(1) as usize;
    let ratio = src_rate as f64 / dst_rate as f64;
    let mut out = Vec::with_capacity(out_frames * 2);
    for i in 0..out_frames {
        let pos = i as f64 * ratio;
        let idx = (pos.floor() as usize).min(frames - 1);
        let next_idx = (idx + 1).min(frames - 1);
        let frac = pos - idx as f64;
        for ch in 0..2 {
            let s0 = input[idx * 2 + ch] as f64;
            let s1 = input[next_idx * 2 + ch] as f64;
            out.push((s0 + (s1 - s0) * frac).round().clamp(i16::MIN as f64, i16::MAX as f64) as i16);
        }
    }
    out
}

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
    paused_flag: Arc<AtomicBool>,
    rms_bits: Arc<AtomicU32>,
    join: Option<JoinHandle<Vec<i16>>>,
}

impl WasapiLoopbackCapture {
    pub fn start() -> Self {
        let stop_flag = Arc::new(AtomicBool::new(false));
        let paused_flag = Arc::new(AtomicBool::new(false));
        let rms_bits = Arc::new(AtomicU32::new(0.0f32.to_bits()));
        let stop_bg = Arc::clone(&stop_flag);
        let paused_bg = Arc::clone(&paused_flag);
        let rms_bg = Arc::clone(&rms_bits);
        let handle = thread::Builder::new()
            .name("sm-wasapi-loopback".into())
            .spawn(move || loopback_capture_loop(stop_bg, paused_bg, rms_bg))
            .ok();
        Self {
            stop_flag,
            paused_flag,
            rms_bits,
            join: handle,
        }
    }

    pub fn set_paused(&self, paused: bool) {
        self.paused_flag.store(paused, Ordering::Relaxed);
        if paused {
            self.rms_bits.store(0.0f32.to_bits(), Ordering::Relaxed);
        }
    }

    pub fn current_rms(&self) -> f32 {
        f32::from_bits(self.rms_bits.load(Ordering::Relaxed))
    }

    pub fn request_stop(&self) {
        self.stop_flag.store(true, Ordering::Relaxed);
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

/// Captures microphone audio into 48kHz stereo PCM16 for real-time mixing with WASAPI Loopback.
pub struct WasapiMicStereoCapture {
    stop_flag: Arc<AtomicBool>,
    paused_flag: Arc<AtomicBool>,
    rms_bits: Arc<AtomicU32>,
    join: Option<JoinHandle<Vec<i16>>>,
}

impl WasapiMicStereoCapture {
    pub fn start(device_id: Option<String>) -> Self {
        let stop_flag = Arc::new(AtomicBool::new(false));
        let paused_flag = Arc::new(AtomicBool::new(false));
        let rms_bits = Arc::new(AtomicU32::new(0.0f32.to_bits()));
        let stop_bg = Arc::clone(&stop_flag);
        let paused_bg = Arc::clone(&paused_flag);
        let rms_bg = Arc::clone(&rms_bits);
        let handle = thread::Builder::new()
            .name("sm-wasapi-mic-rec".into())
            .spawn(move || mic_stereo_capture_loop(stop_bg, paused_bg, rms_bg, device_id))
            .ok();
        Self {
            stop_flag,
            paused_flag,
            rms_bits,
            join: handle,
        }
    }

    pub fn set_paused(&self, paused: bool) {
        self.paused_flag.store(paused, Ordering::Relaxed);
        if paused {
            self.rms_bits.store(0.0f32.to_bits(), Ordering::Relaxed);
        }
    }

    pub fn current_rms(&self) -> f32 {
        f32::from_bits(self.rms_bits.load(Ordering::Relaxed))
    }

    pub fn request_stop(&self) {
        self.stop_flag.store(true, Ordering::Relaxed);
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

impl Drop for WasapiMicStereoCapture {
    fn drop(&mut self) {
        self.stop_flag.store(true, Ordering::Relaxed);
        if let Some(h) = self.join.take() {
            let _ = h.join();
        }
    }
}

#[cfg(windows)]
fn loopback_capture_loop(
    stop_flag: Arc<AtomicBool>,
    paused_flag: Arc<AtomicBool>,
    rms_bits: Arc<AtomicU32>,
) -> Vec<i16> {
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
        let mut src_rate = DEFAULT_AUDIO_SAMPLE_RATE;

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
            src_rate = fmt.nSamplesPerSec.max(8_000);
            let channels = fmt.nChannels.max(1) as usize;
            let bits = fmt.wBitsPerSample;
            let is_float = mix_format_is_ieee_float(mix_ptr);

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
                let is_paused = paused_flag.load(Ordering::Relaxed);
                let mut got_packet = false;
                while let Ok(pkt_len) = capture.GetNextPacketSize() {
                    if pkt_len == 0 {
                        break;
                    }
                    got_packet = true;
                    let mut data_ptr = std::ptr::null_mut();
                    let mut num_frames = 0u32;
                    let mut flags = 0u32;
                    if capture
                        .GetBuffer(&mut data_ptr, &mut num_frames, &mut flags, None, None)
                        .is_err()
                    {
                        break;
                    }
                    const AUDCLNT_BUFFERFLAGS_SILENT: u32 = 0x2;
                    if !is_paused && num_frames > 0 && out.len() < MAX_AUDIO_SAMPLES {
                        let start_idx = out.len();
                        if (flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0 || data_ptr.is_null() {
                            out.resize(
                                (start_idx + (num_frames as usize) * 2).min(MAX_AUDIO_SAMPLES),
                                0i16,
                            );
                            rms_bits.store(0.0f32.to_bits(), Ordering::Relaxed);
                        } else {
                            append_wasapi_packet_stereo_i16(
                                data_ptr,
                                num_frames as usize,
                                channels,
                                bits,
                                is_float,
                                &mut out,
                            );
                            let rms = compute_pcm16_rms(&out[start_idx..]);
                            rms_bits.store(rms.to_bits(), Ordering::Relaxed);
                        }
                    }
                    let _ = capture.ReleaseBuffer(num_frames);
                }
                // WASAPI loopback emits zero packets when no app plays audio; pad 20ms silence
                // so system audio timeline stays 1:1 synchronized with video and mic tracks.
                if !got_packet && !is_paused && out.len() < MAX_AUDIO_SAMPLES {
                    let silent_frames = (src_rate as usize / 50).max(1);
                    out.resize((out.len() + silent_frames * 2).min(MAX_AUDIO_SAMPLES), 0i16);
                    rms_bits.store(0.0f32.to_bits(), Ordering::Relaxed);
                }
            }
            let _ = client.Stop();
            Ok(())
        })();

        if com_ok {
            CoUninitialize();
        }
        resample_stereo_i16(&out, src_rate, DEFAULT_AUDIO_SAMPLE_RATE)
    }
}

#[cfg(not(windows))]
fn loopback_capture_loop(
    _stop_flag: Arc<AtomicBool>,
    _paused_flag: Arc<AtomicBool>,
    _rms_bits: Arc<AtomicU32>,
) -> Vec<i16> {
    Vec::new()
}

#[cfg(windows)]
fn mic_stereo_capture_loop(
    stop_flag: Arc<AtomicBool>,
    paused_flag: Arc<AtomicBool>,
    rms_bits: Arc<AtomicU32>,
    device_id: Option<String>,
) -> Vec<i16> {
    use std::time::Duration;
    use windows::core::PCWSTR;
    use windows::Win32::Media::Audio::{
        eCapture, eConsole, IAudioCaptureClient, IAudioClient, IMMDeviceEnumerator,
        MMDeviceEnumerator, AUDCLNT_SHAREMODE_SHARED, WAVEFORMATEX,
    };
    use windows::Win32::System::Com::{
        CoCreateInstance, CoInitializeEx, CoTaskMemFree, CoUninitialize, CLSCTX_ALL,
        COINIT_MULTITHREADED,
    };

    unsafe {
        let com_ok = CoInitializeEx(None, COINIT_MULTITHREADED).is_ok();
        let mut out = Vec::<i16>::new();
        let mut src_rate = DEFAULT_AUDIO_SAMPLE_RATE;

        let _ = (|| -> Result<(), String> {
            let enumerator: IMMDeviceEnumerator =
                CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL)
                    .map_err(|e| e.to_string())?;
            let device = if let Some(ref uid) =
                device_id.filter(|s| !s.trim().is_empty() && s != "default")
            {
                let wide: Vec<u16> = uid.encode_utf16().chain(std::iter::once(0)).collect();
                enumerator
                    .GetDevice(PCWSTR(wide.as_ptr()))
                    .or_else(|_| enumerator.GetDefaultAudioEndpoint(eCapture, eConsole))
                    .map_err(|e| e.to_string())?
            } else {
                enumerator
                    .GetDefaultAudioEndpoint(eCapture, eConsole)
                    .map_err(|e| e.to_string())?
            };
            let client: IAudioClient = device
                .Activate(CLSCTX_ALL, None)
                .map_err(|e| e.to_string())?;
            let mix_ptr: *mut WAVEFORMATEX = client.GetMixFormat().map_err(|e| e.to_string())?;
            if mix_ptr.is_null() {
                return Err("null mic mix format".into());
            }
            let fmt = *mix_ptr;
            src_rate = fmt.nSamplesPerSec.max(8_000);
            let channels = fmt.nChannels.max(1) as usize;
            let bits = fmt.wBitsPerSample;
            let is_float = mix_format_is_ieee_float(mix_ptr);

            client
                .Initialize(AUDCLNT_SHAREMODE_SHARED, 0, 10_000_000, 0, mix_ptr, None)
                .map_err(|e| {
                    CoTaskMemFree(Some(mix_ptr as *const _));
                    e.to_string()
                })?;
            CoTaskMemFree(Some(mix_ptr as *const _));

            let capture: IAudioCaptureClient = client.GetService().map_err(|e| e.to_string())?;
            client.Start().map_err(|e| e.to_string())?;

            while !stop_flag.load(Ordering::Relaxed) {
                thread::sleep(Duration::from_millis(10));
                let is_paused = paused_flag.load(Ordering::Relaxed);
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
                    // AUDCLNT_BUFFERFLAGS_SILENT = 0x2: fill exact silence frames to preserve A/V sync
                    const AUDCLNT_BUFFERFLAGS_SILENT: u32 = 0x2;
                    if !is_paused && num_frames > 0 && out.len() < MAX_AUDIO_SAMPLES {
                        let start_idx = out.len();
                        if (flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0 || data_ptr.is_null() {
                            out.resize(
                                (start_idx + (num_frames as usize) * 2).min(MAX_AUDIO_SAMPLES),
                                0i16,
                            );
                            rms_bits.store(0.0f32.to_bits(), Ordering::Relaxed);
                        } else {
                            append_wasapi_packet_stereo_i16(
                                data_ptr,
                                num_frames as usize,
                                channels,
                                bits,
                                is_float,
                                &mut out,
                            );
                            let rms = compute_pcm16_rms(&out[start_idx..]);
                            rms_bits.store(rms.to_bits(), Ordering::Relaxed);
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
        resample_stereo_i16(&out, src_rate, DEFAULT_AUDIO_SAMPLE_RATE)
    }
}

#[cfg(not(windows))]
fn mic_stereo_capture_loop(
    _stop_flag: Arc<AtomicBool>,
    _paused_flag: Arc<AtomicBool>,
    _rms_bits: Arc<AtomicU32>,
    _device_id: Option<String>,
) -> Vec<i16> {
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

    #[test]
    fn resamples_stereo_pcm16_and_computes_rms() {
        let src = generate_sine_stereo_48k(0.1, 440.0);
        assert!(compute_pcm16_rms(&src) > 0.1);
        let half = resample_stereo_i16(&src, 48_000, 24_000);
        assert_eq!(half.len(), src.len() / 2);
    }
}
