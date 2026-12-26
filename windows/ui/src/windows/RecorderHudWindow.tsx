import React, { useEffect, useState } from 'react';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { SfIcon } from '../shared/Icons';
import { t } from '../shared/i18n';
import { emitToast } from '../shared/Primitives';
import { isTauriRuntime, safeInvoke } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';

/**
 * Exact 1:1 port of `screenmind-ui-blueprint-pure.html` Section 08 Stage 2 Active HUD:
 * `height: 42px`, `pad 0 10px`, `gap 8px`, accent pulsing dot, tabular mono timer & MB estimate,
 * 5-step ascending green audio meter (`5..15px`), exact 4 action tiles (`pause.fill`/`play.fill`,
 * `pencil.tip.crop.circle.fill` Live Brush, `eraser.fill` Clear Live Strokes, `arrow.counterclockwise` Restart),
 * and `8×8 r=2` solid stop square CTA (`停止并导出`).
 */
export const RecorderHudWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [paused, setPaused] = useState(false);
  const [drawing, setDrawing] = useState(false);
  const [secs, setSecs] = useState(0);

  useEffect(() => {
    if (paused) return;
    const id = window.setInterval(() => setSecs((s) => s + 1), 1000);
    return () => window.clearInterval(id);
  }, [paused]);

  const mm = String(Math.floor(secs / 60)).padStart(2, '0');
  const ss = String(secs % 60).padStart(2, '0');
  const estMb = (secs * 0.28).toFixed(1);
  const meterHeights = [5, 7.5, 10, 12.5, 15];

  return (
    <div
      className="sm-floating-bar"
      onMouseDown={(e) => {
        if ((e.target as HTMLElement).closest('button')) return;
        if (isTauriRuntime()) {
          getCurrentWindow().startDragging().catch(() => {});
        }
      }}
      style={{
        width: '100%',
        height: '100%',
        minHeight: 42,
        padding: '0 10px',
        gap: 8,
        borderRadius: 8,
        justifyContent: 'space-between',
        cursor: 'move',
      }}
    >
      <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8 }}>
        <span style={{ width: 8, height: 8, borderRadius: '50%', background: paused ? 'var(--sm-status-warning)' : 'var(--sm-accent)', flexShrink: 0 }} />
        <strong className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 12.5, fontWeight: 600 }}>
          {mm}:{ss}
        </strong>
        <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 11, color: 'var(--sm-text-secondary)', minWidth: 52 }}>
          {estMb} MB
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
                background: !paused && i < 4 ? 'var(--sm-status-success)' : 'var(--sm-meter-off)',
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
          style={{ width: 28, height: 28, borderRadius: 6, border: 0, background: 'var(--sm-control-fill)', color: 'var(--sm-text-primary)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}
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
          onClick={() => setDrawing((v) => !v)}
        >
          <SfIcon name="pencil.tip.crop.circle.fill" pt={12.5} />
        </button>
        <button
          type="button"
          aria-label={t(lang, '清除实时圈注', 'Clear Live Strokes')}
          data-sm-tip={t(lang, '清除实时圈注', 'Clear Live Strokes')}
          style={{ width: 28, height: 28, borderRadius: 6, border: 0, background: 'var(--sm-control-fill)', color: 'var(--sm-text-primary)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}
          onClick={() => {
            setDrawing(false);
            emitToast(t(lang, '已清除录制画面上的临时圈注', 'Cleared live screen strokes'));
          }}
        >
          <SfIcon name="eraser.fill" pt={12} />
        </button>
        <button
          type="button"
          data-sm-tip={t(lang, '重录', 'Restart')} aria-label={t(lang, '重录', 'Restart')}
          style={{ width: 28, height: 28, borderRadius: 6, border: 0, background: 'var(--sm-control-fill)', color: 'var(--sm-text-primary)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}
          onClick={() => setSecs(0)}
        >
          <SfIcon name="arrow.counterclockwise" pt={12} />
        </button>
        <button
          type="button"
          className="sm-primary-btn"
          style={{ height: 28, padding: '0 11px', borderRadius: 6, fontSize: 11.8, gap: 5, whiteSpace: 'nowrap' }}
          onClick={async () => {
            await safeInvoke('stop_and_export_recording', { format: 'mp4' });
            await safeInvoke('close_recorder_hud');
            await safeInvoke('open_recorder_studio_window');
          }}
        >
          <span style={{ width: 8, height: 8, borderRadius: 2, background: 'var(--sm-accent-fg)', display: 'inline-block' }} />
          {t(lang, '停止并导出', 'Stop & Edit')}
        </button>
      </div>
    </div>
  );
};
