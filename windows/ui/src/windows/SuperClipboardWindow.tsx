import React, { useCallback, useEffect, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { Columns2, Copy, Pin, Search, ShieldCheck, Sparkles, Trash2 } from 'lucide-react';
import { PrimaryButton, SecondaryButton } from '../shared/components';
import { t } from '../shared/i18n';
import { isTauriRuntime, safeInvoke, safeListen } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';

export interface ClipboardItemRecord {
  id: string;
  contentType: string;
  contentHash: string;
  textContent?: string | null;
  ocrText?: string | null;
  mediaPath?: string | null;
  thumbPath?: string | null;
  sourceAppName: string;
  metaSummary: string;
  isPinned: boolean;
  copyCount: number;
  createdAt: number;
  lastUsedAt: number;
}

export const SuperClipboardWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [expanded, setExpanded] = useState(false);
  const [sortOrder, setSortOrder] = useState<'added_time' | 'recent_used'>('added_time');
  const [query, setQuery] = useState('');
  const [filter, setFilter] = useState<'all' | 'image' | 'text' | 'code' | 'link' | 'pinned'>('all');
  const [items, setItems] = useState<ClipboardItemRecord[]>([]);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [checkedIds, setCheckedIds] = useState<string[]>([]);
  const [feedback, setFeedback] = useState<string>('');

  const refresh = useCallback(async () => {
    const res = await safeInvoke<ClipboardItemRecord[]>('search_clipboard_items', {
      query,
      filter,
      sortByAdded: sortOrder === 'added_time',
      limit: 100,
    });
    if (res) {
      setItems(res);
      if (res.length > 0 && !res.some((r) => r.id === selectedId)) {
        setSelectedId(res[0].id);
      }
    }
  }, [query, filter, sortOrder, selectedId]);

  useEffect(() => {
    refresh();
  }, [refresh]);

  useEffect(() => {
    let unlisten: (() => void) | undefined;
    safeListen<string>('clipboard-updated', () => {
      refresh();
    }).then((fn) => {
      unlisten = fn;
    });
    return () => {
      if (unlisten) unlisten();
    };
  }, [refresh]);

  const handlePasteItem = useCallback(
    async (item: ClipboardItemRecord) => {
      const text = item.textContent || item.ocrText || '';
      if (!text) return;
      const outcome = await safeInvoke<string>('paste_clipboard_item', {
        text,
        id: item.id,
      });
      if (outcome === 'copiedOnlyUipiFallback') {
        setFeedback(t(lang, '目标为提权窗口，已复制到剪贴板', 'Elevated target; copied to clipboard'));
      } else {
        setFeedback(t(lang, '已复制并尝试粘贴', 'Copied & sent paste'));
      }
    },
    [lang],
  );

  // Keyboard shortcuts: Enter paste selected, Alt+1..9 instant paste, Esc hide floating panel
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && isTauriRuntime()) {
        getCurrentWindow().hide().catch(() => {});
      } else if (e.key === 'Enter' && (e.target as HTMLElement).tagName !== 'INPUT') {
        const cur = items.find((i) => i.id === selectedId);
        if (cur) handlePasteItem(cur);
      } else if (e.altKey && /^[1-9]$/.test(e.key)) {
        const idx = Number(e.key) - 1;
        if (items[idx]) handlePasteItem(items[idx]);
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [items, selectedId, handlePasteItem]);

  const handleTogglePin = async (item: ClipboardItemRecord) => {
    await safeInvoke('set_clipboard_item_pinned', { id: item.id, isPinned: !item.isPinned });
    refresh();
  };

  const handleDelete = async (item: ClipboardItemRecord) => {
    await safeInvoke('delete_clipboard_item', { id: item.id });
    setCheckedIds((prev) => prev.filter((id) => id !== item.id));
    refresh();
  };

  const handleSendCheckedToAi = async () => {
    const picked = items.filter((i) => checkedIds.includes(i.id));
    if (picked.length === 0) return;
    const tuples = picked.map((i) => [i.contentType, i.textContent || i.metaSummary || '', i.ocrText ?? null]);
    const context = await safeInvoke<string>('build_clipboard_ai_context', { items: tuples });
    await safeInvoke('expand_active_ai_to_split', {
      payload: {
        imagePath: picked.find((i) => i.mediaPath)?.mediaPath ?? null,
        ocrText: context || '',
        prompt: null,
        messages: [],
      },
    });
    setCheckedIds([]);
  };

  const selected = items.find((i) => i.id === selectedId) || null;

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
          {feedback && (
            <span style={{ fontSize: 11, color: 'var(--sm-text-secondary)' }}>{feedback}</span>
          )}
        </div>
        <div style={{ display: 'flex', gap: 6 }}>
          {checkedIds.length > 0 && (
            <PrimaryButton onClick={handleSendCheckedToAi}>
              <Sparkles size={12} /> {t(lang, `送入 AI (${checkedIds.length})`, `AI (${checkedIds.length})`)}
            </PrimaryButton>
          )}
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

          {items.length === 0 ? (
            <div style={{ flex: 1, borderRadius: 10, border: '1px dashed var(--sm-border-strong)', display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 12.5, color: 'var(--sm-text-tertiary)' }}>
              {t(lang, '监听已就绪 · 复制内容将自动入库（SQLite FTS5）', 'Listener ready · Copied items index automatically into SQLite FTS5')}
            </div>
          ) : (
            <div style={{ flex: 1, overflowY: 'auto', display: 'flex', flexDirection: 'column', gap: 6 }}>
              {items.map((item) => {
                const thumbSrc =
                  item.thumbPath && isTauriRuntime() ? convertFileSrc(item.thumbPath) : null;
                const isChecked = checkedIds.includes(item.id);
                return (
                  <div
                    key={item.id}
                    onClick={() => setSelectedId(item.id)}
                    onDoubleClick={() => handlePasteItem(item)}
                    style={{
                      padding: '8px 10px',
                      borderRadius: 9,
                      border: selectedId === item.id ? '1px solid var(--sm-accent)' : '1px solid var(--sm-border-card)',
                      background: selectedId === item.id ? 'var(--sm-accent-soft)' : 'var(--sm-surface-read)',
                      cursor: 'pointer',
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      gap: 8,
                    }}
                  >
                    <input
                      type="checkbox"
                      checked={isChecked}
                      onClick={(e) => e.stopPropagation()}
                      onChange={(e) =>
                        setCheckedIds((prev) =>
                          e.target.checked ? [...prev, item.id] : prev.filter((id) => id !== item.id),
                        )
                      }
                    />
                    {thumbSrc && (
                      <img
                        src={thumbSrc}
                        alt="thumb"
                        style={{ width: 42, height: 32, objectFit: 'cover', borderRadius: 5, flexShrink: 0 }}
                      />
                    )}
                    <div style={{ flex: 1, minWidth: 0 }}>
                      <div style={{ fontSize: 12.2, color: 'var(--sm-text-primary)', whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                        {item.textContent || item.ocrText || item.metaSummary || `[${item.contentType}]`}
                      </div>
                      <div style={{ fontSize: 10.5, color: 'var(--sm-text-tertiary)', marginTop: 2 }}>
                        {item.contentType} · {item.sourceAppName || 'System'} · ×{item.copyCount}
                      </div>
                    </div>
                    <div style={{ display: 'flex', gap: 4, flexShrink: 0 }}>
                      <button type="button" title="Paste" onClick={(e) => { e.stopPropagation(); handlePasteItem(item); }} style={{ border: 0, background: 'transparent', cursor: 'pointer', color: 'var(--sm-text-secondary)' }}>
                        <Copy size={12} />
                      </button>
                      <button type="button" title="Pin" onClick={(e) => { e.stopPropagation(); handleTogglePin(item); }} style={{ border: 0, background: 'transparent', cursor: 'pointer', color: item.isPinned ? 'var(--sm-accent)' : 'var(--sm-text-secondary)' }}>
                        <Pin size={12} />
                      </button>
                      <button type="button" title="Delete" onClick={(e) => { e.stopPropagation(); handleDelete(item); }} style={{ border: 0, background: 'transparent', cursor: 'pointer', color: 'var(--sm-text-secondary)' }}>
                        <Trash2 size={12} />
                      </button>
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </div>
        {expanded && (
          <div style={{ flex: 1, padding: 14, color: 'var(--sm-text-secondary)', fontSize: 12.5, overflowY: 'auto', whiteSpace: 'pre-wrap' }}>
            {selected
              ? (selected.textContent || selected.ocrText || selected.metaSummary)
              : t(lang, '双栏详情预览区（1:1 等宽展开）', 'Detail preview pane (1:1 equal split)')}
          </div>
        )}
      </div>
    </div>
  );
};
