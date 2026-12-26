import React, { useState } from 'react';
import { ArrowUpRight, Sparkles } from 'lucide-react';
import { PrimaryButton, SecondaryButton } from '../shared/components';
import { SLASH_COMMANDS, t } from '../shared/i18n';
import type { AppLanguageId } from '../shared/types';

export const ActiveWindowAI: React.FC<{
  lang: AppLanguageId;
  onExpandToSplit: () => void;
}> = ({ lang, onExpandToSplit }) => {
  const [prompt, setPrompt] = useState('');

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
        {t(lang, '已静默捕获当前活动窗口并提取离线 OCR 文本', 'Active window captured silently with offline Vision/Windows OCR')}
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
        <PrimaryButton>{t(lang, '提问', 'Ask')}</PrimaryButton>
      </div>
    </div>
  );
};
