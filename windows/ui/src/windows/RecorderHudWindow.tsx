import React, { useEffect, useState } from 'react';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { SfIcon } from '../shared/Icons';
import { t } from '../shared/i18n';
import { emitToast } from '../shared/Primitives';
import { isTauriRuntime, safeInvoke } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';

interface RecordingLiveStatus {
  active: boolean;
  paused: boolean;
  elapsedSecs: number;
  estimatedBytes: number;
  audioRms: number;
  frameCount: number;
  drawing: boolean;
}

/**
 * Exact 1:1 port of `screenmind-ui-blueprint-pure.html` Section 08 Stage 2 Active HUD:
 * `height: 42px`, `pad 0 10px`, `gap 8px`, accent pulsing dot, tabular mono timer & MB estimate,
 * 5-step ascending green audio meter (`5..15px`) driven by live WASAPI RMS, exact 4 action tiles
 * (`pause.fill`/`play.fill`, `pencil.tip.crop.circle.fill` Live Brush, `eraser.fill` Clear Live Strokes,
 * `arrow.counterclockwise` Restart), and `8×8 r=2` solid stop square CTA (`停止并导出`).
 */
export const RecorderHudWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [paused, setPaused] = useState(false);
  const [drawing, setDrawing] = useState(false);
  const [secs, setSecs] = useState(0);
  const [estBytes, setEstBytes] = useState(0);
  const [audioRms, setAudioRms] = useState(0);
  const [stopping, setStopping] = useState(false);

  useEffect(() => {
    if (isTauriRuntime()) {
      const poll = () => {
        safeInvoke<RecordingLiveStatus>('get_recording_live_status').then((st) => {
          if (!st || !st.active) return;
          setPaused(st.paused);
          setSecs(Math.floor(st.elapsedSecs));
          setEstBytes(st.estimatedBytes);
          setAudioRms(st.audioRms);
          setDrawing(st.drawing);
        });
      };
      poll();
      const id = window.setInterval(poll, 220);
      return () => window.clearInterval(id);
    }
    if (paused) return;
    const id = window.setInterval(() => setSecs((s) => s + 1), 1000);
    return () => window.clearInterval(id);
  }, [paused]);

  const mm = String(Math.floor(secs / 60)).padStart(2, '0');
  const ss = String(secs % 60).padStart(2, '0');
  const rawBytes = estBytes > 0 ? estBytes : Math.round(secs * 100_000);
  const sizeLabel =
    rawBytes < 1_000_000
      ? `${Math.max(1, Math.round(rawBytes / 1000))} KB`
      : `${(rawBytes / 1_000_000).toFixed(1)} MB`;
  const meterHeights = [5, 7.5, 10, 12.5, 15];
  // Convert live RMS (0..1) to 0..5 active bars; fallback gently when non-Tauri preview
  const litBars = paused
    ? 0
    : isTauriRuntime()
      ? Math.min(5, Math.max(audioRms > 0.008 ? 1 : 0, Math.round(Math.pow(audioRms * 4.5, 0.7) * 5)))
      : 4;

  return (
    <div
      style={{
        position: 'fixed',
        inset: 0,
        padding: 7,
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        background: 'transparent',
        boxSizing: 'border-box',
      }}
    >
      <div
        onMouseDown={(e) => {
          if ((e.target as HTMLElement).closest('button')) return;
          if (isTauriRuntime()) {
            getCurrentWindow().startDragging().catch(() => {});
          }
        }}
        style={{
          width: '100%',
          height: 44,
          padding: '0 10px',
          gap: 8,
          borderRadius: 12,
          background: 'var(--sm-popover-surface)',
          border: '1px solid var(--sm-popover-border)',
          boxShadow: '0 4px 14px rgba(0, 0, 0, 0.14), 0 1px 3px rgba(0, 0, 0, 0.08)',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          color: 'var(--sm-text-primary)',
          cursor: 'grab',
          boxSizing: 'border-box',
        }}
      >
      <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8 }}>
        <span style={{ width: 8, height: 8, borderRadius: '50%', background: paused ? 'var(--sm-status-warning)' : 'var(--sm-accent)', flexShrink: 0 }} />
        <strong className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 12.5, fontWeight: 600 }}>
          {mm}:{ss}
        </strong>
        <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 11, color: 'var(--sm-text-secondary)', minWidth: 52 }}>
          {sizeLabel}
        </span>
        {/* Exact 5-step ascending staircase green audio meter */}
        <span style={{ display: 'inline-flex', alignItems: 'flex-end', gap: 2, height: 16, padding: '0 2px' }}>
          {meterHeights.map((h, i) => (
            <i
              key={i}
              style={{
                width: 2.5,
                height: h,
                borderRadius: 1,
                background: i < litBars ? 'var(--sm-status-success)' : 'var(--sm-meter-off)',
                transition: 'background 90ms ease',
              }}
            />
          ))}
        </span>
      </div>

      <div style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
        <span className="sm-vdiv-18" />
        <button
          type="button"
          aria-label={paused ? t(lang, '继续', 'Resume') : t(lang, '暂停', 'Pause')}
          style={{
            width: 28,
            height: 28,
            borderRadius: 6,
            border: 0,
            background: paused ? 'color-mix(in srgb, var(--sm-status-warning) 18%, transparent)' : 'var(--sm-control-fill)',
            color: paused ? 'var(--sm-status-warning)' : 'var(--sm-text-primary)',
            display: 'inline-flex',
            alignItems: 'center',
            justifyContent: 'center',
            cursor: 'pointer',
          }}
          onClick={async () => {
            if (paused) {
              await safeInvoke('resume_screen_recording');
              setPaused(false);
            } else {
              await safeInvoke('pause_screen_recording');
              setPaused(true);
            }
          }}
        >
          <SfIcon name={paused ? 'play.fill' : 'pause.fill'} pt={12} />
        </button>
        <button
          type="button"
          aria-label={t(lang, '录制中实时圈注', 'Live Brush')}
          data-sm-tip={t(lang, '录制中实时圈注', 'Live Brush')}
          style={{
            width: 28,
            height: 28,
            borderRadius: 6,
            border: 0,
            background: drawing ? 'var(--sm-accent)' : 'var(--sm-control-fill)',
            color: drawing ? 'var(--sm-accent-fg)' : 'var(--sm-text-primary)',
            display: 'inline-flex',
            alignItems: 'center',
            justifyContent: 'center',
            cursor: 'pointer',
          }}
          onClick={async () => {
            const next = !drawing;
            setDrawing(next);
            await safeInvoke('toggle_recorder_live_brush', { enabled: next });
          }}
        >
          <SfIcon name="pencil.tip.crop.circle.fill" pt={12.5} />
        </button>
        <button
          type="button"
          aria-label={t(lang, '清除实时圈注', 'Clear Live Strokes')}
          data-sm-tip={t(lang, '清除实时圈注', 'Clear Live Strokes')}
          style={{ width: 28, height: 28, borderRadius: 6, border: 0, background: 'var(--sm-control-fill)', color: 'var(--sm-text-primary)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}
          onClick={async () => {
            setDrawing(false);
            await safeInvoke('clear_recorder_live_strokes');
            emitToast(t(lang, '已清除录制画面上的临时圈注', 'Cleared live screen strokes'));
          }}
        >
          <SfIcon name="eraser.fill" pt={12} />
        </button>
        <button
          type="button"
          data-sm-tip={t(lang, '重录', 'Restart')}
          aria-label={t(lang, '重录', 'Restart')}
          style={{ width: 28, height: 28, borderRadius: 6, border: 0, background: 'var(--sm-control-fill)', color: 'var(--sm-text-primary)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}
          onClick={async () => {
            setSecs(0);
            setEstBytes(0);
            setPaused(false);
            setDrawing(false);
            await safeInvoke('restart_screen_recording');
            emitToast(t(lang, '已丢弃旧缓存并重新开始录制', 'Restarted recording'));
          }}
        >
          <SfIcon name="arrow.counterclockwise" pt={12} />
        </button>
        <button
          type="button"
          className="sm-primary-btn"
          disabled={stopping}
          style={{ height: 28, padding: '0 11px', borderRadius: 6, fontSize: 11.8, gap: 5, whiteSpace: 'nowrap', opacity: stopping ? 0.65 : 1 }}
          onClick={async () => {
            setStopping(true);
            try {
              // Rust immediately dismisses HUD/border and pops the pre-warmed Stage 3 Studio window.
              await safeInvoke('stop_and_export_recording', { format: 'mp4' });
            } finally {
              setStopping(false);
            }
          }}
        >
          <span style={{ width: 8, height: 8, borderRadius: 2, background: 'var(--sm-accent-fg)', display: 'inline-block' }} />
          {t(lang, '停止并导出', 'Stop & Edit')}
        </button>
      </div>
      </div>
    </div>
  );
};
