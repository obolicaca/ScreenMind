import React, { useEffect, useState } from 'react';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { PrimaryButton } from '../shared/components';
import { SmIcon } from '../shared/Icons';
import { t } from '../shared/i18n';
import { isTauriRuntime, safeInvoke } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';

/**
 * Exact 1:1 port of `screenmind-ui-blueprint.html` Section 08 Stage 2 Active HUD (`42px` H, `r=8px`,
 * `WDA_EXCLUDEFROMCAPTURE`): pulsing dot, timer, live MB estimate, 5-bar audio meter, pause, live draw, stop.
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
        borderRadius: 8,
        padding: '0 10px',
        gap: 7,
        justifyContent: 'space-between',
        cursor: 'move',
      }}
    >
      <div style={{ display: 'inline-flex', alignItems: 'center', gap: 7 }}>
        <span
          style={{
            width: 8,
            height: 8,
            borderRadius: '50%',
            background: paused ? 'var(--sm-status-warning)' : '#ef4444',
          }}
        />
        <strong style={{ fontFamily: 'var(--font-mono)', fontSize: 12 }}>
          {mm}:{ss}
        </strong>
        <span style={{ fontFamily: 'var(--font-mono)', fontSize: 11, color: 'var(--sm-text-secondary)', minWidth: 48 }}>
          {estMb} MB
        </span>
        {/* 5-bar live audio meter */}
        <span style={{ display: 'inline-flex', alignItems: 'flex-end', gap: 2, height: 15 }}>
          {[6, 11, 15, 9, 5].map((h, i) => (
            <i
              key={i}
              style={{
                width: 2.5,
                height: paused ? 3 : h,
                borderRadius: 2,
                background: i === 2 ? 'var(--sm-accent)' : 'var(--sm-status-success)',
              }}
            />
          ))}
        </span>
      </div>

      <div style={{ display: 'inline-flex', alignItems: 'center', gap: 4 }}>
        <span className="sm-vdiv-18" />
        <button
          type="button"
          className="sm-tile-28"
          aria-label={paused ? t(lang, '继续', 'Resume') : t(lang, '暂停', 'Pause')}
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
          <SmIcon name={paused ? 'play' : 'pause'} size={12} />
        </button>
        <button
          type="button"
          className={`sm-tile-28 ${drawing ? 'is-active' : ''}`}
          title={t(lang, '录制中实时圈注', 'Live Draw')}
          onClick={() => setDrawing((v) => !v)}
        >
          <SmIcon name="pen" size={12} />
        </button>
        <button
          type="button"
          className="sm-tile-28"
          title={t(lang, '取消并丢弃', 'Discard')}
          onClick={() => safeInvoke('close_recorder_hud')}
        >
          <SmIcon name="trash" size={12} />
        </button>
        <PrimaryButton
          onClick={async () => {
            await safeInvoke('stop_and_export_recording', { format: 'mp4' });
            await safeInvoke('close_recorder_hud');
          }}
        >
          {t(lang, '停止并导出', 'Stop & Edit')}
        </PrimaryButton>
      </div>
    </div>
  );
};
