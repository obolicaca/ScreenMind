import React, { useState } from 'react';
import { Film, Scissors, Trash2 } from 'lucide-react';
import { PrimaryButton, SecondaryButton } from '../shared/components';
import { PLAYBACK_RATES, t } from '../shared/i18n';
import type { AppLanguageId } from '../shared/types';

export const RecorderStudioWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [rate, setRate] = useState<number>(1.0);
  const [format, setFormat] = useState<'mp4_h264' | 'mp4_hevc' | 'mov' | 'gif'>('mp4_h264');
  const [backdrop, setBackdrop] = useState<'none' | 'soft_gray' | 'obsidian' | 'warm_apricot'>('none');

  return (
    <div style={{ display: 'flex', flexDirection: 'column', width: '100%', height: '100%', background: 'var(--sm-bg-window)' }}>
      <div
        style={{
          height: 44,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          padding: '0 14px',
          borderBottom: '1px solid var(--sm-border-subtle)',
          background: 'var(--sm-chrome-tint)',
        }}
      >
        <div style={{ display: 'inline-flex', alignItems: 'center', gap: 6, fontSize: 13, fontWeight: 600 }}>
          <Film size={14} />
          <span>{t(lang, '录屏剪辑与导出工作台', 'Recording Studio')}</span>
        </div>
        <div style={{ display: 'flex', gap: 6 }}>
          <SecondaryButton>
            <span style={{ display: 'inline-flex', alignItems: 'center', gap: 4 }}>
              <Scissors size={12} /> {t(lang, '切分 (S)', 'Split (S)')}
            </span>
          </SecondaryButton>
          <SecondaryButton>
            <Trash2 size={12} />
          </SecondaryButton>
        </div>
      </div>

      <div style={{ flex: 1, display: 'flex', minHeight: 0 }}>
        <section style={{ flex: 1, padding: 14, display: 'flex', flexDirection: 'column', gap: 10, borderRight: '1px solid var(--sm-border-subtle)' }}>
          <div style={{ flex: 1, borderRadius: 12, background: 'var(--sm-code-block)', border: '1px solid var(--sm-border-card)', display: 'flex', alignItems: 'center', justifyContent: 'center', color: 'var(--sm-text-tertiary)', fontSize: 12.5 }}>
            {t(lang, '1:1 回放预览区 · WGC + WASAPI Loopback', '1:1 Playback Preview · WGC + WASAPI Loopback')}
          </div>
          <div style={{ display: 'flex', gap: 4, flexWrap: 'wrap' }}>
            {PLAYBACK_RATES.map((r) => (
              <SecondaryButton key={r} active={rate === r} onClick={() => setRate(r)}>
                {r}×
              </SecondaryButton>
            ))}
          </div>
        </section>
        <section style={{ flex: 1, padding: 14, display: 'flex', flexDirection: 'column', gap: 12 }}>
          <div>
            <div style={{ fontSize: 11.5, color: 'var(--sm-text-secondary)', marginBottom: 6 }}>
              {t(lang, '导出格式', 'Export Format')}
            </div>
            <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
              {(['mp4_h264', 'mp4_hevc', 'mov', 'gif'] as const).map((f) => (
                <SecondaryButton key={f} active={format === f} onClick={() => setFormat(f)}>
                  {f.toUpperCase().replace('_', ' ')}
                </SecondaryButton>
              ))}
            </div>
          </div>
          <div>
            <div style={{ fontSize: 11.5, color: 'var(--sm-text-secondary)', marginBottom: 6 }}>
              {t(lang, '画框美化背景', 'Framing Backdrop')}
            </div>
            <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
              {(['none', 'soft_gray', 'obsidian', 'warm_apricot'] as const).map((b) => (
                <SecondaryButton key={b} active={backdrop === b} onClick={() => setBackdrop(b)}>
                  {b}
                </SecondaryButton>
              ))}
            </div>
          </div>
          <div style={{ marginTop: 'auto', display: 'flex', justifyContent: 'flex-end' }}>
            <PrimaryButton>{t(lang, '导出成品', 'Export Clip')}</PrimaryButton>
          </div>
        </section>
      </div>
    </div>
  );
};
