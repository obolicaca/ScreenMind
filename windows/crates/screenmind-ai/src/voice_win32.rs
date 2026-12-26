//! WASAPI default microphone capture (live RMS + 2.5s silence auto-stop + 16kHz mono PCM16 WAV)
//! and OpenAI Whisper-compatible multipart transcription client.

use crate::web_search::encode_pcm16_wav;
use reqwest::multipart::{Form, Part};
use serde::{Deserialize, Serialize};
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::Arc;
use std::thread::{self, JoinHandle};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AudioInputDevice {
    pub id: String,
    pub name: String,
    pub is_default: bool,
}

/// Enumerates active Windows WASAPI microphone input devices (`eCapture`, `DEVICE_STATE_ACTIVE`).
#[cfg(windows)]
pub fn list_audio_input_devices() -> Vec<AudioInputDevice> {
    use windows::Win32::Devices::FunctionDiscovery::PKEY_Device_FriendlyName;
    use windows::Win32::Media::Audio::{
        eCapture, eConsole, IMMDeviceEnumerator, MMDeviceEnumerator, DEVICE_STATE_ACTIVE,
    };
    use windows::Win32::System::Com::{
        CoCreateInstance, CoInitializeEx, CoTaskMemFree, CoUninitialize, CLSCTX_ALL,
        COINIT_MULTITHREADED, STGM_READ,
    };

    let mut out = Vec::new();
    unsafe {
        let com_ok = CoInitializeEx(None, COINIT_MULTITHREADED).is_ok();
        let _ = (|| -> Result<(), String> {
            let enumerator: IMMDeviceEnumerator =
                CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL)
                    .map_err(|e| e.to_string())?;
            let default_id = enumerator
                .GetDefaultAudioEndpoint(eCapture, eConsole)
                .ok()
                .and_then(|d| {
                    d.GetId().ok().map(|pw| {
                        let s = pw.to_string().unwrap_or_default();
                        CoTaskMemFree(Some(pw.0 as *const _));
                        s
                    })
                })
                .unwrap_or_default();
            let collection = enumerator
                .EnumAudioEndpoints(eCapture, DEVICE_STATE_ACTIVE)
                .map_err(|e| e.to_string())?;
            let count = collection.GetCount().unwrap_or(0);
            for i in 0..count {
                if let Ok(dev) = collection.Item(i) {
                    let id = dev
                        .GetId()
                        .ok()
                        .map(|pw| {
                            let s = pw.to_string().unwrap_or_default();
                            CoTaskMemFree(Some(pw.0 as *const _));
                            s
                        })
                        .unwrap_or_default();
                    let name = dev
                        .OpenPropertyStore(STGM_READ)
                        .ok()
                        .and_then(|store| store.GetValue(&PKEY_Device_FriendlyName).ok())
                        .map(|pv| pv.to_string())
                        .filter(|s| !s.trim().is_empty())
                        .unwrap_or_else(|| format!("Microphone #{}", i + 1));
                    out.push(AudioInputDevice {
                        is_default: !default_id.is_empty() && id == default_id,
                        id,
                        name,
                    });
                }
            }
            Ok(())
        })();
        if com_ok {
            CoUninitialize();
        }
    }
    out
}

#[cfg(not(windows))]
pub fn list_audio_input_devices() -> Vec<AudioInputDevice> {
    Vec::new()
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VoiceCaptureResult {
    pub wav_bytes: Vec<u8>,
    pub duration_secs: f32,
    pub sample_rate_hz: u32,
    #[serde(default)]
    pub auto_stopped: bool,
    #[serde(default)]
    pub error: Option<String>,
}

/// Computes normalized RMS amplitude `[0.0, 1.0]` for PCM16 samples.
pub fn compute_rms_level(samples: &[i16]) -> f32 {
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

/// Simple linear resampler converting mono PCM16 samples to target sample rate (e.g. 16kHz).
pub fn resample_mono_i16(input: &[i16], src_rate: u32, dst_rate: u32) -> Vec<i16> {
    if input.is_empty() || src_rate == 0 || src_rate == dst_rate {
        return input.to_vec();
    }
    let out_len = ((input.len() as u64) * (dst_rate as u64) / (src_rate as u64)).max(1) as usize;
    let ratio = (src_rate as f64) / (dst_rate as f64);
    let mut out = Vec::with_capacity(out_len);
    for i in 0..out_len {
        let pos = i as f64 * ratio;
        let idx = (pos.floor() as usize).min(input.len() - 1);
        let frac = pos - idx as f64;
        let s0 = input[idx] as f64;
        let s1 = input[(idx + 1).min(input.len() - 1)] as f64;
        out.push((s0 + (s1 - s0) * frac).round().clamp(i16::MIN as f64, i16::MAX as f64) as i16);
    }
    out
}

pub struct VoiceRecorder {
    stop_flag: Arc<AtomicBool>,
    rms_bits: Arc<AtomicU32>,
    join: Option<JoinHandle<VoiceCaptureResult>>,
}

impl VoiceRecorder {
    /// Starts capturing the default Windows microphone via WASAPI shared mode.
    /// Automatically stops after `silence_auto_stop_secs` of silence if > 0.
    pub fn start(silence_auto_stop_secs: f32) -> Self {
        Self::start_with_device(silence_auto_stop_secs, None)
    }

    /// Starts capturing a specific WASAPI microphone by `device_id` (falling back to default if `None`).
    pub fn start_with_device(silence_auto_stop_secs: f32, device_id: Option<String>) -> Self {
        Self::start_with_device_and_callback(silence_auto_stop_secs, device_id, None)
    }

    /// Starts capturing with an optional callback invoked when silence auto-stop terminates recording.
    pub fn start_with_device_and_callback(
        silence_auto_stop_secs: f32,
        device_id: Option<String>,
        on_auto_stop: Option<Box<dyn FnOnce() + Send + 'static>>,
    ) -> Self {
        let stop_flag = Arc::new(AtomicBool::new(false));
        let rms_bits = Arc::new(AtomicU32::new(0.0f32.to_bits()));
        let stop_bg = Arc::clone(&stop_flag);
        let rms_bg = Arc::clone(&rms_bits);

        let handle = thread::Builder::new()
            .name("sm-voice-wasapi".into())
            .spawn(move || {
                let res = capture_mic_loop(stop_bg, rms_bg, silence_auto_stop_secs, device_id);
                if res.auto_stopped {
                    if let Some(cb) = on_auto_stop {
                        cb();
                    }
                }
                res
            })
            .ok();

        Self {
            stop_flag,
            rms_bits,
            join: handle,
        }
    }

    pub fn current_rms(&self) -> f32 {
        f32::from_bits(self.rms_bits.load(Ordering::Relaxed))
    }

    pub fn stop(mut self) -> VoiceCaptureResult {
        self.stop_flag.store(true, Ordering::Relaxed);
        if let Some(h) = self.join.take() {
            if let Ok(res) = h.join() {
                return res;
            }
        }
        VoiceCaptureResult {
            wav_bytes: encode_pcm16_wav(&[], 16_000),
            duration_secs: 0.0,
            sample_rate_hz: 16_000,
            auto_stopped: false,
            error: Some("语音采集线程意外中断".into()),
        }
    }
}

impl Drop for VoiceRecorder {
    fn drop(&mut self) {
        self.stop_flag.store(true, Ordering::Relaxed);
        if let Some(h) = self.join.take() {
            let _ = h.join();
        }
    }
}

#[cfg(windows)]
fn capture_mic_loop(
    stop_flag: Arc<AtomicBool>,
    rms_bits: Arc<AtomicU32>,
    silence_auto_stop_secs: f32,
    device_id: Option<String>,
) -> VoiceCaptureResult {
    use std::time::{Duration, Instant};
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
        let mut samples_mono: Vec<i16> = Vec::new();
        let mut src_rate = 16_000u32;
        let mut auto_stopped = false;

        let run = (|| -> Result<(), String> {
            let enumerator: IMMDeviceEnumerator =
                CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL)
                    .map_err(|e| e.to_string())?;
            let device = if let Some(ref uid) = device_id.filter(|s| !s.trim().is_empty() && s != "default") {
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
                return Err("null WASAPI mix format".into());
            }
            let fmt = *mix_ptr;
            src_rate = fmt.nSamplesPerSec.max(8_000);
            let channels = fmt.nChannels.max(1) as usize;
            let bits = fmt.wBitsPerSample;
            let is_float = {
                const WAVE_FORMAT_IEEE_FLOAT: u16 = 3;
                const WAVE_FORMAT_EXTENSIBLE: u16 = 0xFFFE;
                const IEEE_FLOAT_SUBFORMAT: [u8; 16] = [
                    0x03, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10, 0x00,
                    0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71,
                ];
                if fmt.wFormatTag == WAVE_FORMAT_IEEE_FLOAT {
                    true
                } else if fmt.wFormatTag == WAVE_FORMAT_EXTENSIBLE && fmt.cbSize >= 22 {
                    let raw = std::slice::from_raw_parts(mix_ptr as *const u8, 40);
                    raw[24..40] == IEEE_FLOAT_SUBFORMAT
                } else {
                    false
                }
            };
            let max_voice_samples = (src_rate as usize).saturating_mul(300); // cap at 5 minutes

            client
                .Initialize(AUDCLNT_SHAREMODE_SHARED, 0, 10_000_000, 0, mix_ptr, None)
                .map_err(|e| {
                    CoTaskMemFree(Some(mix_ptr as *const _));
                    e.to_string()
                })?;
            CoTaskMemFree(Some(mix_ptr as *const _));

            let capture: IAudioCaptureClient = client.GetService().map_err(|e| e.to_string())?;
            client.Start().map_err(|e| e.to_string())?;

            let mut last_voice = Instant::now();
            const AUDCLNT_BUFFERFLAGS_SILENT: u32 = 0x2;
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
                    if num_frames > 0 && samples_mono.len() < max_voice_samples {
                        let start_len = samples_mono.len();
                        if (flags & AUDCLNT_BUFFERFLAGS_SILENT) != 0 || data_ptr.is_null() {
                            let new_len = (start_len + num_frames as usize).min(max_voice_samples);
                            samples_mono.resize(new_len, 0i16);
                            rms_bits.store(0.0f32.to_bits(), Ordering::Relaxed);
                        } else {
                            if bits == 32 && is_float {
                                let f32s = std::slice::from_raw_parts(
                                    data_ptr as *const f32,
                                    num_frames as usize * channels,
                                );
                                for frame in f32s.chunks_exact(channels) {
                                    let sum: f32 = frame.iter().copied().sum();
                                    let mono = (sum / channels as f32).clamp(-1.0, 1.0);
                                    samples_mono.push((mono * i16::MAX as f32).round() as i16);
                                }
                            } else if bits == 32 {
                                let i32s = std::slice::from_raw_parts(
                                    data_ptr as *const i32,
                                    num_frames as usize * channels,
                                );
                                for frame in i32s.chunks_exact(channels) {
                                    let sum: i64 = frame.iter().map(|&v| (v >> 16) as i64).sum();
                                    samples_mono.push((sum / channels as i64) as i16);
                                }
                            } else if bits == 24 {
                                let bytes = std::slice::from_raw_parts(
                                    data_ptr as *const u8,
                                    num_frames as usize * channels * 3,
                                );
                                for frame in bytes.chunks_exact(channels * 3) {
                                    let mut sum = 0i32;
                                    for c in 0..channels {
                                        let b = &frame[c * 3..c * 3 + 3];
                                        sum += i16::from_le_bytes([b[1], b[2]]) as i32;
                                    }
                                    samples_mono.push((sum / channels as i32) as i16);
                                }
                            } else if bits == 16 {
                                let i16s = std::slice::from_raw_parts(
                                    data_ptr as *const i16,
                                    num_frames as usize * channels,
                                );
                                for frame in i16s.chunks_exact(channels) {
                                    let sum: i32 = frame.iter().map(|&v| v as i32).sum();
                                    samples_mono.push((sum / channels as i32) as i16);
                                }
                            }
                            let rms = compute_rms_level(&samples_mono[start_len..]);
                            rms_bits.store(rms.to_bits(), Ordering::Relaxed);
                            if rms > 0.02 {
                                last_voice = Instant::now();
                            }
                        }
                    }
                    let _ = capture.ReleaseBuffer(num_frames);
                }
                if samples_mono.len() >= max_voice_samples {
                    auto_stopped = true;
                    break;
                }
                if silence_auto_stop_secs > 0.0
                    && last_voice.elapsed().as_secs_f32() >= silence_auto_stop_secs
                    && samples_mono.len() > (src_rate as usize / 2)
                {
                    auto_stopped = true;
                    break;
                }
            }
            let _ = client.Stop();
            Ok(())
        })();

        let capture_err = run.err();
        if com_ok {
            CoUninitialize();
        }
        let resampled = resample_mono_i16(&samples_mono, src_rate, 16_000);
        let duration_secs = resampled.len() as f32 / 16_000.0;
        let wav_bytes = encode_pcm16_wav(&resampled, 16_000);
        VoiceCaptureResult {
            wav_bytes,
            duration_secs,
            sample_rate_hz: 16_000,
            auto_stopped,
            error: capture_err,
        }
    }
}

#[cfg(not(windows))]
fn capture_mic_loop(
    _stop_flag: Arc<AtomicBool>,
    _rms_bits: Arc<AtomicU32>,
    _silence_auto_stop_secs: f32,
    _device_id: Option<String>,
) -> VoiceCaptureResult {
    VoiceCaptureResult {
        wav_bytes: encode_pcm16_wav(&[], 16_000),
        duration_secs: 0.0,
        sample_rate_hz: 16_000,
        auto_stopped: false,
        error: Some("WASAPI microphone capture requires Windows".into()),
    }
}

/// Offline Windows native speech recognition via `System.Speech.Recognition.SpeechRecognitionEngine`
/// against a captured 16kHz mono PCM16 WAV file.
#[cfg(windows)]
pub fn transcribe_windows_speech_wav(wav_bytes: &[u8], locale: &str) -> Result<String, String> {
    use std::os::windows::process::CommandExt;
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;

    struct TempWavGuard(std::path::PathBuf);
    impl Drop for TempWavGuard {
        fn drop(&mut self) {
            let _ = std::fs::remove_file(&self.0);
        }
    }
    let tmp_path = std::env::temp_dir().join(format!(
        "sm_voice_{}.wav",
        uuid::Uuid::new_v4().simple()
    ));
    std::fs::write(&tmp_path, wav_bytes).map_err(|e| format!("写入语音临时文件失败: {e}"))?;
    let _wav_guard = TempWavGuard(tmp_path.clone());
    let safe_locale = locale
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '-')
        .collect::<String>();
    let safe_locale = if safe_locale.is_empty() {
        "zh-CN".to_string()
    } else {
        safe_locale
    };
    let ps_script = format!(
        "[Console]::OutputEncoding=[System.Text.Encoding]::UTF8; \
         Add-Type -AssemblyName System.Speech; \
         $installed = [System.Speech.Recognition.SpeechRecognitionEngine]::InstalledRecognizers(); \
         if (-not $installed -or $installed.Count -eq 0) {{ [Console]::Error.WriteLine('NO_SPEECH_PACK'); exit 2 }} \
         $pick = $installed | Where-Object {{ $_.Culture.Name -ieq '{safe_locale}' }} | Select-Object -First 1; \
         if (-not $pick) {{ $pick = $installed[0] }} \
         $engine = New-Object System.Speech.Recognition.SpeechRecognitionEngine($pick); \
         $engine.LoadGrammar((New-Object System.Speech.Recognition.DictationGrammar)); \
         $engine.SetInputToWaveFile('{}'); \
         $sb = New-Object System.Text.StringBuilder; \
         while ($true) {{ $r = $engine.Recognize(); if ($null -eq $r) {{ break }} if ($r.Text) {{ [void]$sb.Append($r.Text); [void]$sb.Append(' ') }} }} \
         $engine.Dispose(); \
         Write-Output $sb.ToString().Trim()",
        tmp_path.to_string_lossy().replace('\'', "''")
    );
    let mut child = std::process::Command::new("powershell.exe")
        .args(["-NoProfile", "-NonInteractive", "-WindowStyle", "Hidden", "-Command", &ps_script])
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::piped())
        .creation_flags(CREATE_NO_WINDOW)
        .spawn()
        .map_err(|e| format!("调用 Windows 语音识别失败: {e}"))?;

    let deadline = std::time::Instant::now() + std::time::Duration::from_secs(20);
    let status = loop {
        match child.try_wait() {
            Ok(Some(st)) => break st,
            Ok(None) => {
                if std::time::Instant::now() >= deadline {
                    let _ = child.kill();
                    let _ = child.wait();
                    return Err("Windows 语音识别超时 (20s)，请缩短录音或在设置中切换至 OpenAI Whisper。".into());
                }
                thread::sleep(std::time::Duration::from_millis(50));
            }
            Err(e) => {
                let _ = child.kill();
                return Err(format!("等待 Windows 语音识别失败: {e}"));
            }
        }
    };
    let mut stdout_bytes = Vec::new();
    let mut stderr_bytes = Vec::new();
    if let Some(mut s) = child.stdout.take() {
        let _ = std::io::Read::read_to_end(&mut s, &mut stdout_bytes);
    }
    if let Some(mut s) = child.stderr.take() {
        let _ = std::io::Read::read_to_end(&mut s, &mut stderr_bytes);
    }
    if !status.success() {
        let err = String::from_utf8_lossy(&stderr_bytes);
        if err.contains("NO_SPEECH_PACK") {
            return Err("未检测到 Windows 离线语音识别包，请在「系统设置 → 时间和语言 → 语音」安装语音包，或在「偏好设置 → 语音输入」切换至 OpenAI Whisper。".into());
        }
        return Err(format!("Windows 语音识别失败: {}", err.trim()));
    }
    Ok(String::from_utf8_lossy(&stdout_bytes).trim().to_string())
}

#[cfg(not(windows))]
pub fn transcribe_windows_speech_wav(_wav_bytes: &[u8], _locale: &str) -> Result<String, String> {
    Err("Windows Speech Recognition requires Windows".into())
}

/// Uploads a 16kHz PCM16 WAV buffer to an OpenAI Whisper-compatible `/audio/transcriptions` endpoint.
pub async fn transcribe_whisper_wav(
    base_url: &str,
    api_key: Option<&str>,
    model: &str,
    language: Option<&str>,
    wav_bytes: Vec<u8>,
) -> Result<String, String> {
    let base = base_url.trim().trim_end_matches('/');
    let url = if base.ends_with("/v1") {
        format!("{base}/audio/transcriptions")
    } else {
        format!("{base}/v1/audio/transcriptions")
    };
    let file_part = Part::bytes(wav_bytes)
        .file_name("audio.wav")
        .mime_str("audio/wav")
        .map_err(|e| e.to_string())?;
    let mut form = Form::new()
        .text("model", model.to_string())
        .part("file", file_part);
    if let Some(lang) = language.filter(|s| !s.trim().is_empty()) {
        form = form.text("language", lang.to_string());
    }
    let client = reqwest::Client::builder()
        .connect_timeout(std::time::Duration::from_secs(10))
        .timeout(std::time::Duration::from_secs(30))
        .build()
        .unwrap_or_default();
    let mut req = client.post(&url).multipart(form);
    if let Some(k) = api_key.filter(|s| !s.trim().is_empty()) {
        req = req.bearer_auth(k.trim());
    }
    let resp = req.send().await.map_err(|e| {
        if e.is_timeout() {
            "Whisper 语音转写超时，请检查网络连接".to_string()
        } else {
            format!("Whisper 请求失败: {e}")
        }
    })?;
    let status = resp.status();
    let body = resp.text().await.unwrap_or_default();
    if !status.is_success() {
        return Err(match status.as_u16() {
            401 | 403 => "Whisper API Key 无效或无权限 (HTTP 401/403)".to_string(),
            429 => "Whisper 请求过于频繁或额度不足 (HTTP 429)".to_string(),
            code => format!("Whisper HTTP {code}: {}", body.chars().take(180).collect::<String>()),
        });
    }
    let val: serde_json::Value = serde_json::from_str(&body)
        .map_err(|e| format!("Whisper 响应 JSON 解析失败: {e}"))?;
    val.get("text")
        .and_then(|v| v.as_str())
        .map(str::to_string)
        .ok_or_else(|| format!("missing text field in transcription response: {val}"))
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    #[test]
    fn computes_rms_and_resamples_48k_to_16k() {
        assert_eq!(compute_rms_level(&[]), 0.0);
        let tone: Vec<i16> = (0..4800)
            .map(|i| ((i as f32 * 0.1).sin() * 12000.0) as i16)
            .collect();
        let rms = compute_rms_level(&tone);
        assert!(rms > 0.2 && rms < 0.5);
        let out = resample_mono_i16(&tone, 48_000, 16_000);
        assert_eq!(out.len(), 1600);
    }

    #[tokio::test]
    async fn whisper_multipart_upload_parses_text_from_mock_server() {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move {
            let (mut sock, _) = listener.accept().await.unwrap();
            let mut buf = [0u8; 4096];
            let _ = sock.read(&mut buf).await;
            let body = r#"{"text":"你好世界"}"#;
            let resp = format!(
                "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                body.len()
            );
            let _ = sock.write_all(resp.as_bytes()).await;
        });
        let wav = encode_pcm16_wav(&[0, 100, -100, 0], 16_000);
        let text = transcribe_whisper_wav(&format!("http://{addr}/v1"), Some("k"), "whisper-1", Some("zh"), wav)
            .await
            .unwrap();
        assert_eq!(text, "你好世界");
    }
}
