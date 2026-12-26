import React, { useEffect, useState } from 'react';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { Pause, Play, Square, Trash2 } from 'lucide-react';
import { PrimaryButton, SecondaryButton } from '../shared/components';
import { t } from '../shared/i18n';
import { isTauriRuntime, safeInvoke } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';

export const RecorderHudWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [paused, setPaused] = useState(false);
  const [secs, setSecs] = useState(0);

  useEffect(() => {
    if (paused) return;
    const id = window.setInterval(() => setSecs((s) => s + 1), 1000);
    return () => window.clearInterval(id);
  }, [paused]);

  const mm = String(Math.floor(secs / 60)).padStart(2, '0');
  const ss = String(secs % 60).padStart(2, '0');

  return (
    <div
      onMouseDown={(e) => {
        if ((e.target as HTMLElement).closest('button')) return;
        if (isTauriRuntime()) {
          getCurrentWindow().startDragging().catch(() => {});
        }
      }}
      style={{
        width: '100%',
        height: '100%',
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'space-between',
        padding: '0 12px',
        borderRadius: 12,
        border: '1px solid var(--sm-border-outer)',
        background: 'var(--sm-popover-surface)',
        backdropFilter: 'var(--sm-backdrop)',
        color: 'var(--sm-text-primary)',
        cursor: 'move',
      }}
    >
      <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8, fontSize: 12.5, fontWeight: 600 }}>
        <span
          style={{
            width: 8,
            height: 8,
            borderRadius: 999,
            background: paused ? '#F59E0B' : '#EF4444',
          }}
        />
        <span>
          {mm}:{ss}
        </span>
      </div>
      <div style={{ display: 'flex', gap: 6 }}>
        <SecondaryButton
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
          {paused ? <Play size={12} /> : <Pause size={12} />} {paused ? t(lang, '继续', 'Resume') : t(lang, '暂停', 'Pause')}
        </SecondaryButton>
        <PrimaryButton
          onClick={async () => {
            await safeInvoke('stop_and_export_recording', { format: 'mp4' });
            await safeInvoke('close_recorder_hud');
          }}
        >
          <Square size={11} /> {t(lang, '停止并导出', 'Stop')}
        </PrimaryButton>
        <SecondaryButton onClick={() => safeInvoke('close_recorder_hud')}>
          <Trash2 size={12} />
        </SecondaryButton>
      </div>
    </div>
  );
};
