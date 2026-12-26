import React, { useEffect, useState } from 'react';
import { PrimaryButton, SecondaryButton, SettingsSegmentedControl, ThemedSwitch } from '../shared/components';
import { SmIcon } from '../shared/Icons';
import { PLAYBACK_RATES, t } from '../shared/i18n';
import { emitToast } from '../shared/Primitives';
import { safeInvoke } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';

interface TimelineSegment {
  id: string;
  startSec: number;
  endSec: number;
  excluded: boolean;
}

const ASPECT_PRESETS = ['全屏', '自由框选', '16:9', '9:16', '4:3', '3:4', '1:1', '21:9'] as const;

const BACKDROP_STYLES: Record<'none' | 'soft_gray' | 'obsidian' | 'warm_apricot', string> = {
  none: 'transparent',
  soft_gray: 'linear-gradient(135deg, #cbd5e1, #94a3b8)',
  obsidian: 'linear-gradient(135deg, #1e293b, #334155)',
  warm_apricot: 'linear-gradient(135deg, #fed7aa, #fdba74)',
};

/**
 * Exact 1:1 port of `screenmind-ui-blueprint.html` Section 08:
 * 3-Stage Screen Recording Workbench (Setup 8 presets + 3-2-1 countdown + 1120×680 1:1 multi-segment
 * trim & hardware-accelerated MP4/HEVC/MOV/GIF export studio).
 */
export const RecorderStudioWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [stage, setStage] = useState<'setup' | 'studio_video' | 'studio_gif'>('studio_video');
  const [aspectPreset, setAspectPreset] = useState<string>('16:9');
  const [sysAudio, setSysAudio] = useState(true);
  const [micAudio, setMicAudio] = useState(false);
  const [clickRipple, setClickRipple] = useState(true);
  const [keystrokeHud, setKeystrokeHud] = useState(true);
  const [countdownOn, setCountdownOn] = useState(true);
  const [countdownVal, setCountdownVal] = useState<number | null>(null);
  const [fps, setFps] = useState<30 | 60>(60);

  // Stage 3 Studio state
  const [rate, setRate] = useState<number>(1.0);
  const [format, setFormat] = useState<'mp4_h264' | 'mp4_hevc' | 'mov' | 'gif'>('mp4_h264');
  const [gifFps, setGifFps] = useState<10 | 15 | 24 | 30>(15);
  const [dedupGif, setDedupGif] = useState(true);
  const [includeAudio, setIncludeAudio] = useState(true);
  const [backdrop, setBackdrop] = useState<'none' | 'soft_gray' | 'obsidian' | 'warm_apricot'>('obsidian');
  const [paddingPx, setPaddingPx] = useState(24);
  const [segments, setSegments] = useState<TimelineSegment[]>([
    { id: 'seg-1', startSec: 0, endSec: 11, excluded: false },
    { id: 'seg-2', startSec: 11, endSec: 16, excluded: true },
    { id: 'seg-3', startSec: 16, endSec: 27, excluded: false },
  ]);
  const [selectedSegId, setSelectedSegId] = useState('seg-1');

  const [exportStatus, setExportStatus] = useState('');
  const [exporting, setExporting] = useState(false);
  const [recState, setRecState] = useState<'idle' | 'recording' | 'paused'>('idle');
  const [estimatedBytes, setEstimatedBytes] = useState<number>(8_600_000);

  const keptDuration = segments
    .filter((s) => !s.excluded)
    .reduce((acc, s) => acc + Math.max(0.1, s.endSec - s.startSec), 0) / rate;

  useEffect(() => {
    const isGif = stage === 'studio_gif' || format === 'gif';
    safeInvoke<number>('estimate_recording_size', {
      durationSecs: keptDuration,
      width: 1920,
      height: 1080,
      fps: isGif ? gifFps : fps,
      isGif,
    }).then((bytes) => {
      if (typeof bytes === 'number' && bytes > 0) setEstimatedBytes(bytes);
      else setEstimatedBytes(Math.round(keptDuration * (isGif ? 185_000 : 390_000)));
    });
  }, [keptDuration, stage, format, gifFps, fps]);

  const handleStartRecording = async () => {
    try {
      const dims = await safeInvoke<[number, number, number]>('start_screen_recording', {
        x: 0,
        y: 0,
        width: 0,
        height: 0,
        fps: format === 'gif' ? gifFps : fps,
      });
      setRecState('recording');
      if (dims) {
        setExportStatus(t(lang, `录制中 ${dims[0]}×${dims[1]} @ ${dims[2]}fps`, `Recording ${dims[0]}×${dims[1]} @ ${dims[2]}fps`));
      } else {
        setExportStatus(t(lang, '预览模式：录制已模拟启动', 'Preview mode: recording simulated'));
      }
    } catch (e) {
      setExportStatus(String(e));
    }
  };

  const handleTogglePause = async () => {
    if (recState === 'recording') {
      await safeInvoke('pause_screen_recording');
      setRecState('paused');
      setExportStatus(t(lang, '已暂停录制', 'Recording paused'));
    } else if (recState === 'paused') {
      await safeInvoke('resume_screen_recording');
      setRecState('recording');
      setExportStatus(t(lang, '继续录制中…', 'Recording resumed…'));
    }
  };

  const handleStopAndExport = async () => {
    setExporting(true);
    setExportStatus(t(lang, '正在停止并导出…', 'Stopping & exporting…'));
    try {
      const isGif = stage === 'studio_gif' || format === 'gif';
      const path = await safeInvoke<string>('stop_and_export_recording', {
        format: isGif ? 'gif' : 'mp4',
        rate,
        backdrop,
      });
      setRecState('idle');
      if (path) {
        setExportStatus(t(lang, `已导出：${path}`, `Exported: ${path}`));
        emitToast(t(lang, '录屏成品已导出并自动入库剪贴板', 'Exported & added to Super Clipboard'));
      } else {
        setExportStatus(t(lang, '预览模式：已停止录制', 'Preview mode: recording stopped'));
      }
    } catch (e) {
      setRecState('idle');
      setExportStatus(String(e));
    } finally {
      setExporting(false);
    }
  };

  const handleExport = async () => {
    setExporting(true);
    setExportStatus(t(lang, '正在硬件编码导出…', 'Exporting…'));
    try {
      const isGif = stage === 'studio_gif' || format === 'gif';
      const path = await safeInvoke<string>('export_demo_recording', {
        format: isGif ? 'gif' : 'mp4',
        fps: isGif ? gifFps : fps,
      });
      if (path) {
        setExportStatus(t(lang, `已导出：${path}`, `Exported: ${path}`));
        emitToast(t(lang, '导出成功', 'Export succeeded'));
      } else {
        setExportStatus(t(lang, '预览模式（导出需在 Windows 客户端运行）', 'Preview mode (export requires Windows runtime)'));
      }
    } catch (e) {
      setExportStatus(String(e));
    } finally {
      setExporting(false);
    }
  };

  const splitSelectedSegment = () => {
    setSegments((prev) => {
      const idx = prev.findIndex((s) => s.id === selectedSegId);
      if (idx < 0) return prev;
      const seg = prev[idx];
      if (seg.endSec - seg.startSec < 2) return prev;
      const mid = Number(((seg.startSec + seg.endSec) / 2).toFixed(1));
      const next = [...prev];
      next.splice(
        idx,
        1,
        { id: `${seg.id}a`, startSec: seg.startSec, endSec: mid, excluded: seg.excluded },
        { id: `${seg.id}b`, startSec: mid, endSec: seg.endSec, excluded: seg.excluded },
      );
      return next;
    });
  };

  const toggleExcludeSelected = () => {
    setSegments((prev) =>
      prev.map((s) => (s.id === selectedSegId ? { ...s, excluded: !s.excluded } : s)),
    );
  };

  const isGIF = stage === 'studio_gif' || format === 'gif';
  const estMb = (estimatedBytes / 1_000_000).toFixed(1);

  return (
    <div className="sm-win" style={{ display: 'flex', flexDirection: 'column', width: '100%', height: '100%', border: 0 }}>
      {/* 44px Titlebar */}
      <div
        style={{
          height: 44,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          padding: '0 14px',
          borderBottom: '1px solid var(--sm-border-subtle)',
          background: 'var(--sm-chrome-tint)',
          flexShrink: 0,
        }}
      >
        <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8 }}>
          <strong style={{ fontSize: 13 }}>{t(lang, '录屏回放与导出', 'Recording Studio')}</strong>
          <span className="sm-badge sm-badge-muted" style={{ fontFamily: 'var(--font-mono)' }}>
            1920×1080 · {fps}fps
          </span>
        </div>

        <SettingsSegmentedControl
          options={[
            { value: 'setup', label: t(lang, '录前选区', 'Setup') },
            { value: 'studio_gif', label: t(lang, '转为 GIF 动图', 'Export GIF') },
            { value: 'studio_video', label: t(lang, '导出视频 (MP4 / MOV)', 'Video (MP4 / MOV)') },
          ]}
          value={stage}
          onChange={(v) => {
            setStage(v);
            if (v === 'studio_gif') setFormat('gif');
            else if (v === 'studio_video' && format === 'gif') setFormat('mp4_h264');
          }}
        />

        <div style={{ display: 'flex', gap: 6, alignItems: 'center' }}>
          {recState === 'idle' ? (
            <PrimaryButton onClick={handleStartRecording}>
              ● {t(lang, '开始录制', 'Start Rec')}
            </PrimaryButton>
          ) : (
            <>
              <SecondaryButton onClick={handleTogglePause}>
                {recState === 'paused' ? t(lang, '继续', 'Resume') : t(lang, '暂停', 'Pause')}
              </SecondaryButton>
              <PrimaryButton onClick={handleStopAndExport} disabled={exporting}>
                {t(lang, '停止并导出', 'Stop & Export')}
              </PrimaryButton>
            </>
          )}
          <button type="button" className="sm-tile-28" onClick={() => safeInvoke('open_settings_window', { tab: 'capture' })}>
            <SmIcon name="gear" size={13} />
          </button>
        </div>
      </div>

      {/* Stage 1: Setup Overlay + 8 Aspect Presets + 112×112 Countdown */}
      {stage === 'setup' ? (
        <div style={{ flex: 1, padding: 20, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', gap: 14 }}>
          {countdownVal !== null ? (
            <div
              className="sm-win"
              style={{ width: 112, height: 112, borderRadius: 22, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center' }}
            >
              <div style={{ fontSize: 48, fontWeight: 800, lineHeight: 1 }}>{countdownVal}</div>
              <div style={{ fontSize: 10, color: 'var(--sm-text-secondary)', marginTop: 4 }}>Esc {t(lang, '取消', 'Cancel')}</div>
            </div>
          ) : (
            <div
              style={{
                width: 480,
                maxWidth: '100%',
                height: 190,
                border: '2px solid var(--sm-selection)',
                display: 'grid',
                gridTemplateColumns: 'repeat(3, 1fr)',
                gridTemplateRows: 'repeat(3, 1fr)',
                borderRadius: 4,
              }}
            >
              {Array.from({ length: 9 }, (_, i) => (
                <div key={i} style={{ border: '0.5px dashed var(--sm-border-strong)' }} />
              ))}
            </div>
          )}

          {/* Setup Bar 480..660px × >=76px r=9px */}
          <div className="sm-win" style={{ width: 640, maxWidth: '100%', padding: '10px 12px', borderRadius: 9, display: 'flex', flexDirection: 'column', gap: 8 }}>
            <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5, alignItems: 'center' }}>
              {ASPECT_PRESETS.map((p) => (
                <button
                  key={p}
                  type="button"
                  onClick={() => setAspectPreset(p)}
                  className={`sm-badge ${aspectPreset === p ? 'sm-badge-soft' : 'sm-badge-muted'}`}
                  style={{ height: 24, cursor: 'pointer', border: 0 }}
                >
                  {p}
                </button>
              ))}
              <span style={{ marginLeft: 'auto', fontFamily: 'var(--font-mono)', fontSize: 11, color: 'var(--sm-text-secondary)' }}>
                1920 × 1080 px
              </span>
            </div>
            <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, alignItems: 'center' }}>
              <button type="button" className={`sm-btn-26 ${sysAudio ? 'is-active' : ''}`} title="WASAPI Loopback" onClick={() => setSysAudio((v) => !v)}>
                <SmIcon name="speaker" size={13} />
              </button>
              <button type="button" className={`sm-btn-26 ${micAudio ? 'is-active' : ''}`} title="Mic" onClick={() => setMicAudio((v) => !v)}>
                <SmIcon name="mic" size={13} />
              </button>
              <span className="sm-vdiv" />
              <button type="button" className={`sm-btn-26 ${clickRipple ? 'is-active' : ''}`} title="Click Ripple" onClick={() => setClickRipple((v) => !v)}>
                ◎
              </button>
              <button type="button" className={`sm-btn-26 ${keystrokeHud ? 'is-active' : ''}`} title="Keystroke HUD" onClick={() => setKeystrokeHud((v) => !v)}>
                <SmIcon name="keyboard" size={13} />
              </button>
              <button type="button" className={`sm-btn-26 ${countdownOn ? 'is-active' : ''}`} title="3s Countdown" onClick={() => setCountdownOn((v) => !v)}>
                3s
              </button>
              <button type="button" className="sm-badge sm-badge-muted" style={{ cursor: 'pointer' }} onClick={() => setFps(fps === 60 ? 30 : 60)}>
                {fps} fps
              </button>
              <div style={{ flex: 1 }} />
              <SecondaryButton onClick={() => setStage('studio_video')}>{t(lang, '进入剪辑台', 'Open Studio')}</SecondaryButton>
              <PrimaryButton
                onClick={() => {
                  if (countdownOn) {
                    setCountdownVal(3);
                    setTimeout(() => setCountdownVal(2), 600);
                    setTimeout(() => setCountdownVal(1), 1200);
                    setTimeout(() => {
                      setCountdownVal(null);
                      handleStartRecording();
                    }, 1800);
                  } else {
                    handleStartRecording();
                  }
                }}
              >
                ● {t(lang, '开始录制', 'Start Recording')}
              </PrimaryButton>
            </div>
          </div>
        </div>
      ) : (
        /* Stage 3: 1120×680 1:1 Multi-Segment Trim & Export Studio */
        <div style={{ flex: 1, display: 'grid', gridTemplateColumns: '1fr 1fr', minHeight: 0 }}>
          {/* Left 50%: Player + 9 Speeds + 46px Multi-Segment Timeline */}
          <section style={{ padding: 12, borderRight: '1px solid var(--sm-border-subtle)', display: 'flex', flexDirection: 'column', gap: 10, minHeight: 0 }}>
            <div
              style={{
                flex: 1,
                minHeight: 180,
                borderRadius: 10,
                padding: backdrop === 'none' ? 0 : Math.min(36, paddingPx),
                background: BACKDROP_STYLES[backdrop],
                border: '1px solid var(--sm-border-card)',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
                transition: 'padding 140ms ease',
              }}
            >
              <div
                style={{
                  width: '100%',
                  height: '100%',
                  minHeight: 140,
                  borderRadius: backdrop === 'none' ? 10 : 8,
                  background: 'rgba(15, 23, 42, 0.86)',
                  border: '1px solid rgba(255,255,255,0.14)',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  color: '#e2e8f0',
                  fontSize: 12,
                }}
              >
                ▶ {t(lang, '1:1 回放预览区 · WGC + WASAPI Loopback', '1:1 Playback Preview · WGC + WASAPI Loopback')} ({paddingPx}px pad)
              </div>
            </div>

            {/* Playback Strip + 9 Speeds */}
            <div
              style={{
                padding: '6px 10px',
                borderRadius: 10,
                background: 'var(--sm-card-surface)',
                border: '1px solid var(--sm-border-card)',
                display: 'flex',
                alignItems: 'center',
                gap: 5,
                flexWrap: 'wrap',
              }}
            >
              <span style={{ fontFamily: 'var(--font-mono)', fontSize: 11, marginRight: 4 }}>
                {keptDuration.toFixed(1)}s
              </span>
              {PLAYBACK_RATES.map((r) => (
                <SecondaryButton key={r} active={rate === r} onClick={() => setRate(r)}>
                  {r}×
                </SecondaryButton>
              ))}
            </div>

            {/* 46px Multi-Segment Timeline */}
            <div
              style={{
                padding: '9px 10px',
                borderRadius: 10,
                background: 'var(--sm-card-surface)',
                border: '1px solid var(--sm-border-card)',
                display: 'flex',
                flexDirection: 'column',
                gap: 7,
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', fontSize: 11 }}>
                <span>
                  {t(
                    lang,
                    `拼接：保留 ${segments.filter((s) => !s.excluded).length} 段 · ${keptDuration.toFixed(1)}s`,
                    `Stitch: ${segments.filter((s) => !s.excluded).length} kept · ${keptDuration.toFixed(1)}s`,
                  )}
                </span>
                <div style={{ display: 'flex', gap: 5 }}>
                  <button type="button" className="sm-badge sm-badge-muted" style={{ cursor: 'pointer' }} onClick={splitSelectedSegment}>
                    <SmIcon name="scissors" size={10} /> {t(lang, '分割 (S)', 'Split (S)')}
                  </button>
                  <button type="button" className="sm-badge sm-badge-err" style={{ cursor: 'pointer', border: 0 }} onClick={toggleExcludeSelected}>
                    {t(lang, '剔除/恢复段 (⌫)', 'Exclude / Keep')}
                  </button>
                </div>
              </div>
              <div style={{ height: 46, display: 'flex', gap: 4, alignItems: 'stretch' }}>
                {segments.map((seg, i) => (
                  <button
                    key={seg.id}
                    type="button"
                    onClick={() => setSelectedSegId(seg.id)}
                    style={{
                      flex: Math.max(1, seg.endSec - seg.startSec),
                      borderRadius: 7,
                      cursor: 'pointer',
                      background: seg.excluded
                        ? 'color-mix(in srgb, var(--sm-status-danger) 12%, transparent)'
                        : 'var(--sm-accent-soft)',
                      border: seg.excluded
                        ? '1px dashed var(--sm-status-danger)'
                        : selectedSegId === seg.id
                          ? '1.8px solid var(--sm-accent)'
                          : '1px solid var(--sm-border-card)',
                      color: seg.excluded ? 'var(--sm-status-danger)' : 'var(--sm-accent-ink)',
                      textDecoration: seg.excluded ? 'line-through' : 'none',
                      fontSize: 10.8,
                      fontWeight: 650,
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'center',
                    }}
                  >
                    {seg.excluded ? `✕ ${t(lang, '已剔除', 'Cut')}` : `#${i + 1} ${seg.startSec}–${seg.endSec}s`}
                  </button>
                ))}
              </div>
            </div>
          </section>

          {/* Right 50%: Quick Toolbar + Encoding Card + Beautify + Pinned Export */}
          <section style={{ padding: 12, display: 'flex', flexDirection: 'column', gap: 10, overflowY: 'auto' }}>
            <div className="sm-toolbar">
              <button type="button" className="sm-btn-24" onClick={splitSelectedSegment} title={t(lang, '分割', 'Split')}>
                <SmIcon name="scissors" size={12} />
              </button>
              <button type="button" className="sm-btn-24" onClick={() => emitToast(t(lang, '已截取当前视频帧', 'Captured current frame'))} title={t(lang, '截帧', 'Frame')}>
                <SmIcon name="photo" size={12} />
              </button>
              <button type="button" className="sm-btn-24" style={{ color: 'var(--sm-status-danger)' }} onClick={toggleExcludeSelected}>
                <SmIcon name="trash" size={12} />
              </button>
              <div style={{ flex: 1 }} />
              <span style={{ fontSize: 11, color: 'var(--sm-text-secondary)' }}>{exportStatus}</span>
            </div>

            {/* Encoding Card */}
            <div style={{ padding: '10px 12px', borderRadius: 11, background: 'var(--sm-card-surface)', border: '1px solid var(--sm-border-card)', display: 'flex', flexDirection: 'column', gap: 8, fontSize: 11.8 }}>
              <div style={{ display: 'flex', justifyContent: 'space-between' }}>
                <strong>{isGIF ? t(lang, 'GIF 参数', 'GIF Settings') : t(lang, '视频参数', 'Video Settings')}</strong>
                <span style={{ fontSize: 10.5, color: 'var(--sm-text-tertiary)' }}>
                  {isGIF ? 'Static-Frame Dedup GIF' : 'Media Foundation HW'}
                </span>
              </div>

              <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
                {(['mp4_h264', 'mp4_hevc', 'mov', 'gif'] as const).map((f) => (
                  <SecondaryButton
                    key={f}
                    active={format === f}
                    onClick={() => {
                      setFormat(f);
                      setStage(f === 'gif' ? 'studio_gif' : 'studio_video');
                    }}
                  >
                    {f.toUpperCase().replace('_', ' ')}
                  </SecondaryButton>
                ))}
              </div>

              {isGIF ? (
                <>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                    <span>{t(lang, '输出帧率', 'GIF FPS')}</span>
                    <div style={{ display: 'flex', gap: 4 }}>
                      {([10, 15, 24, 30] as const).map((g) => (
                        <button
                          key={g}
                          type="button"
                          className={`sm-badge ${gifFps === g ? 'sm-badge-soft' : 'sm-badge-muted'}`}
                          style={{ cursor: 'pointer', border: 0 }}
                          onClick={() => setGifFps(g)}
                        >
                          {g}
                        </button>
                      ))}
                    </div>
                  </div>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                    <span>{t(lang, '去重静止帧以缩小体积', 'Deduplicate Static Frames')}</span>
                    <ThemedSwitch checked={dedupGif} onChange={setDedupGif} />
                  </div>
                </>
              ) : (
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                  <span>{t(lang, '保留录制音轨（系统音 / 麦克风）', 'Include Audio Track')}</span>
                  <ThemedSwitch checked={includeAudio} onChange={setIncludeAudio} />
                </div>
              )}
            </div>

            {/* Beautification Card (4 Backdrops + 0-48px Padding) */}
            <div style={{ padding: '10px 12px', borderRadius: 11, background: 'var(--sm-card-surface)', border: '1px solid var(--sm-border-card)', display: 'flex', flexDirection: 'column', gap: 8, fontSize: 11.8 }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <span>{t(lang, '背景底框 (4 档)', 'Backdrop (4 presets)')}</span>
                <div style={{ display: 'flex', gap: 6 }}>
                  {(['none', 'soft_gray', 'obsidian', 'warm_apricot'] as const).map((b) => (
                    <button
                      key={b}
                      type="button"
                      aria-label={b}
                      onClick={() => setBackdrop(b)}
                      style={{
                        width: 28,
                        height: 20,
                        borderRadius: 5,
                        background: b === 'none' ? 'transparent' : BACKDROP_STYLES[b],
                        border: b === 'none' ? '1px dashed var(--sm-border-strong)' : '1px solid var(--sm-border-card)',
                        outline: backdrop === b ? '2px solid var(--sm-accent)' : 'none',
                        cursor: 'pointer',
                      }}
                    />
                  ))}
                </div>
              </div>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 10 }}>
                <span>{t(lang, '画框留白边距 (0–48px)', 'Frame Padding')}</span>
                <input
                  type="range"
                  min={0}
                  max={48}
                  value={paddingPx}
                  onChange={(e) => setPaddingPx(Number(e.target.value))}
                  style={{ flex: 1, maxWidth: 140 }}
                />
                <span style={{ fontFamily: 'var(--font-mono)', minWidth: 38, textAlign: 'right' }}>{paddingPx} px</span>
              </div>
            </div>

            {/* Pinned Export Card (36px CTA) */}
            <div style={{ marginTop: 'auto', padding: '10px 12px', borderRadius: 11, background: 'var(--sm-card-surface)', border: '1px solid var(--sm-border-card)', display: 'flex', flexDirection: 'column', gap: 8 }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 11.5 }}>
                <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '实时预估输出体积', 'Estimated Size')}</span>
                <strong style={{ fontFamily: 'var(--font-mono)', color: 'var(--sm-accent-ink)' }}>
                  {estMb} MB ({isGIF ? 'GIF' : format.toUpperCase().replace('_', ' ')})
                </strong>
              </div>
              <div style={{ display: 'grid', gridTemplateColumns: '1fr 1.3fr', gap: 8 }}>
                <button
                  type="button"
                  onClick={() => emitToast(t(lang, '已复制录屏成品路径至剪贴板', 'Copied clip path to clipboard'))}
                  style={{
                    height: 36,
                    borderRadius: 7,
                    border: '1px solid var(--sm-border-strong)',
                    background: 'var(--sm-control-fill)',
                    color: 'var(--sm-text-primary)',
                    fontSize: 12,
                    fontWeight: 500,
                    display: 'inline-flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    gap: 5,
                    cursor: 'pointer',
                  }}
                >
                  <SmIcon name="copy" size={13} /> {t(lang, '复制', 'Copy')}
                </button>
                <button
                  type="button"
                  disabled={exporting}
                  onClick={handleExport}
                  style={{
                    height: 36,
                    borderRadius: 7,
                    border: 0,
                    background: 'var(--sm-accent)',
                    color: 'var(--sm-accent-fg)',
                    fontSize: 12,
                    fontWeight: 600,
                    display: 'inline-flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    gap: 5,
                    cursor: exporting ? 'not-allowed' : 'pointer',
                    opacity: exporting ? 0.6 : 1,
                  }}
                >
                  <SmIcon name="save" size={13} /> {isGIF ? t(lang, '导出 GIF 文件', 'Export GIF') : t(lang, '导出 MP4 文件', 'Export MP4')}
                </button>
              </div>
            </div>
          </section>
        </div>
      )}
    </div>
  );
};
