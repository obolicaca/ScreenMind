import React, { useState } from 'react';
import { Columns2, Search, ShieldCheck } from 'lucide-react';
import { SecondaryButton } from '../shared/components';
import { t } from '../shared/i18n';
import type { AppLanguageId } from '../shared/types';

export const SuperClipboardWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [expanded, setExpanded] = useState(false);
  const [sortOrder, setSortOrder] = useState<'added_time' | 'recent_used'>('added_time');
  const [query, setQuery] = useState('');
  const [filter, setFilter] = useState<'all' | 'image' | 'text' | 'code' | 'link' | 'pinned'>('all');

  return (
    <div style={{ display: 'flex', flexDirection: 'column', width: '100%', height: '100%', background: 'var(--sm-bg-window)' }}>
      <div
        style={{
          height: 44,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          padding: '0 12px',
          borderBottom: '1px solid var(--sm-border-subtle)',
          background: 'var(--sm-chrome-tint)',
        }}
      >
        <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8 }}>
          <strong style={{ fontSize: 13 }}>{t(lang, '超级剪贴板', 'Super Clipboard')}</strong>
          <span
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: 4,
              padding: '2px 8px',
              borderRadius: 999,
              fontSize: 10.5,
              color: 'var(--sm-status-success)',
              background: 'var(--sm-control-fill)',
            }}
          >
            <ShieldCheck size={11} /> {t(lang, '隐私保护', 'Protected')}
          </span>
        </div>
        <div style={{ display: 'flex', gap: 6 }}>
          <SecondaryButton
            onClick={() => setSortOrder(sortOrder === 'added_time' ? 'recent_used' : 'added_time')}
          >
            {sortOrder === 'added_time' ? t(lang, '加入时间', 'Added') : t(lang, '最近使用', 'Recent')}
          </SecondaryButton>
          <SecondaryButton active={expanded} onClick={() => setExpanded(!expanded)}>
            <Columns2 size={13} />
          </SecondaryButton>
        </div>
      </div>

      <div style={{ flex: 1, display: 'flex', minHeight: 0 }}>
        <div style={{ width: expanded ? '50%' : '100%', padding: 12, display: 'flex', flexDirection: 'column', gap: 8, borderRight: expanded ? '1px solid var(--sm-border-subtle)' : 'none' }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 6, padding: '6px 10px', borderRadius: 8, background: 'var(--sm-surface-read)', border: '1px solid var(--sm-border-card)' }}>
            <Search size={13} />
            <input
              value={query}
              onChange={(e) => setQuery(e.target.value)}
              placeholder={t(lang, '搜索剪贴板历史或图内 OCR 文字…', 'Search clipboard history or image OCR text…')}
              style={{ flex: 1, border: 0, background: 'transparent', outline: 'none', color: 'var(--sm-text-primary)', fontSize: 12.5 }}
            />
          </div>
          <div style={{ display: 'flex', gap: 5, flexWrap: 'wrap' }}>
            {(['all', 'image', 'text', 'code', 'link', 'pinned'] as const).map((k) => (
              <SecondaryButton key={k} active={filter === k} onClick={() => setFilter(k)}>
                {k === 'all' ? t(lang, '全部', 'All') : k === 'image' ? t(lang, '图片', 'Image') : k === 'text' ? t(lang, '文本', 'Text') : k === 'code' ? t(lang, '代码', 'Code') : k === 'link' ? t(lang, '链接', 'Link') : t(lang, '置顶', 'Pinned')}
              </SecondaryButton>
            ))}
          </div>
          <div style={{ flex: 1, borderRadius: 10, border: '1px dashed var(--sm-border-strong)', display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 12.5, color: 'var(--sm-text-tertiary)' }}>
            {t(lang, '监听已就绪 · 复制内容将自动入库（SQLite FTS5）', 'Listener ready · Copied items index automatically into SQLite FTS5')}
          </div>
        </div>
        {expanded && (
          <div style={{ flex: 1, padding: 14, color: 'var(--sm-text-secondary)', fontSize: 12.5 }}>
            {t(lang, '双栏详情预览区（1:1 等宽展开）', 'Detail preview pane (1:1 equal split)')}
          </div>
        )}
      </div>
    </div>
  );
};
