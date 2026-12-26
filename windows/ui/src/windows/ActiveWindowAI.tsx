import React, { useState } from 'react';
import { ArrowUpRight, Sparkles } from 'lucide-react';
import { PrimaryButton, SecondaryButton } from '../shared/components';
import { SLASH_COMMANDS, t } from '../shared/i18n';
import { safeInvoke } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';

export const ActiveWindowAI: React.FC<{
  lang: AppLanguageId;
  onExpandToSplit: () => void;
}> = ({ lang, onExpandToSplit }) => {
  const [prompt, setPrompt] = useState('');
  const [status, setStatus] = useState<string>('');

  const handleCaptureAndAsk = async () => {
    setStatus(t(lang, '正在捕获前景窗口并执行离线 OCR…', 'Capturing active window & running offline OCR…'));
    const cap = await safeInvoke<{ path: string; title?: string | null }>('capture_frontmost_window');
    if (!cap) {
      setStatus(t(lang, '预览模式（抓窗口需在 Windows 客户端运行）', 'Preview mode (window capture requires Windows runtime)'));
      return;
    }
    const ocr = await safeInvoke<{ text: string }>('run_ocr_on_file', { path: cap.path });
    const snippet = ocr?.text ? ocr.text.slice(0, 140) : '';
    setStatus(
      t(
        lang,
        `已捕获「${cap.title || '前景窗口'}」${snippet ? ` · OCR：${snippet}` : ''}`,
        `Captured "${cap.title || 'Active Window'}"${snippet ? ` · OCR: ${snippet}` : ''}`,
      ),
    );
  };

  return (
    <div
      style={{
        width: 440,
        maxWidth: '100%',
        borderRadius: 14,
        border: 'var(--sm-rim-width) solid var(--sm-border-outer)',
        background: 'var(--sm-bg-window)',
        backdropFilter: 'var(--sm-backdrop)',
        padding: 14,
        display: 'flex',
        flexDirection: 'column',
        gap: 10,
      }}
    >
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
        <div style={{ display: 'inline-flex', alignItems: 'center', gap: 6, fontSize: 13, fontWeight: 600 }}>
          <Sparkles size={14} />
          <span>{t(lang, '抓当前窗口问 AI', 'Active Window AI')}</span>
        </div>
        <SecondaryButton onClick={onExpandToSplit}>
          <span style={{ display: 'inline-flex', alignItems: 'center', gap: 4 }}>
            {t(lang, '展开至双栏', 'Expand')} <ArrowUpRight size={12} />
          </span>
        </SecondaryButton>
      </div>
      <div style={{ fontSize: 11.5, color: 'var(--sm-text-secondary)' }}>
        {status || t(lang, '已静默捕获当前活动窗口并提取离线 OCR 文本', 'Active window captured silently with offline Vision/Windows OCR')}
      </div>
      <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
        {SLASH_COMMANDS.map((c) => (
          <SecondaryButton key={c.cmd} onClick={() => setPrompt(c.body)}>
            {t(lang, c.labelZh, c.labelEn)}
          </SecondaryButton>
        ))}
      </div>
      <div style={{ display: 'flex', gap: 8 }}>
        <input
          value={prompt}
          onChange={(e) => setPrompt(e.target.value)}
          placeholder={t(lang, '针对当前窗口直接提问…', 'Ask about the active window…')}
          style={{
            flex: 1,
            padding: '7px 10px',
            borderRadius: 8,
            border: '1px solid var(--sm-border-card)',
            background: 'var(--sm-surface-read)',
            color: 'var(--sm-text-primary)',
            fontSize: 12.5,
            outline: 'none',
          }}
        />
        <PrimaryButton onClick={handleCaptureAndAsk}>{t(lang, '提问', 'Ask')}</PrimaryButton>
      </div>
    </div>
  );
};
