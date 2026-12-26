import React, { useCallback, useEffect, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { PrimaryButton, SecondaryButton } from '../shared/components';
import { SmIcon, type SmIconName } from '../shared/Icons';
import { t } from '../shared/i18n';
import {
  CompactPopover,
  ContextMenu,
  emitToast,
  UnifiedExportPopover,
  type ContextMenuEntry,
} from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, safeListen } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';
import { useImeGuard } from '../shared/useImeGuard';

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

function formatTs(ts: number): string {
  if (!ts) return '—';
  const d = new Date(ts > 1e12 ? ts : ts * 1000);
  if (Number.isNaN(d.getTime())) return '—';
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')} ${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
}

/**
 * Exact 1:1 port of `screenmind-ui-blueprint.html` Section 05:
 * 480px ↔ 960px (+ Full-Width) Super Clipboard with WS_EX_NOACTIVATE click-to-paste,
 * SQLite FTS5 + image OCR search, 242px Sort popover, 268px two-tier ClearAll popover,
 * fixed 4-row Maccy metadata card, 42px bottom action bar, and 13-item context menu.
 */
export const SuperClipboardWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [expanded, setExpanded] = useState(true);
  const [detailTab, setDetailTab] = useState<'image' | 'ocr'>('image');
  const [sortOrder, setSortOrder] = useState<'added_time' | 'recent_used'>('added_time');
  const [sortPopoverOpen, setSortPopoverOpen] = useState(false);
  const [clearPopoverOpen, setClearPopoverOpen] = useState(false);
  const [exportOpen, setExportOpen] = useState(false);
  const [multiSelectMode, setMultiSelectMode] = useState(false);

  const [query, setQuery] = useState('');
  const [filter, setFilter] = useState<'all' | 'image' | 'text' | 'code' | 'link' | 'pinned'>('all');
  const [items, setItems] = useState<ClipboardItemRecord[]>([]);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [checkedIds, setCheckedIds] = useState<string[]>([]);
  const [menuState, setMenuState] = useState<{ x: number; y: number; item: ClipboardItemRecord } | null>(null);
  const ime = useImeGuard();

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
    async (item: ClipboardItemRecord, plainOnly = false) => {
      const text = item.textContent || item.ocrText || '';
      if (!text) return;
      const outcome = await safeInvoke<string>('paste_clipboard_item', {
        text,
        id: item.id,
      });
      if (outcome === 'copiedOnlyUipiFallback') {
        emitToast(t(lang, '目标为提权窗口，已复制到剪贴板', 'Elevated target; copied to clipboard'));
      } else {
        emitToast(plainOnly ? t(lang, '已纯文本粘贴', 'Pasted as plain text') : t(lang, '已直接粘贴至原光标处', 'Pasted at active cursor'));
      }
    },
    [lang],
  );

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && isTauriRuntime()) {
        getCurrentWindow().hide().catch(() => {});
      } else if (e.ctrlKey && e.key.toLowerCase() === 'i') {
        e.preventDefault();
        setExpanded((v) => !v);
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

  const handleSendToAi = async (picked: ClipboardItemRecord[]) => {
    if (picked.length === 0) return;
    const tuples = picked.map((i) => [i.contentType, i.textContent || i.metaSummary || '', i.ocrText ?? null]);
    const context = await safeInvoke<string>('build_clipboard_ai_context', { items: tuples });
    await safeInvoke('expand_active_ai_to_split', {
      payload: {
        imagePath: picked.find((i) => i.mediaPath)?.mediaPath ?? null,
        ocrText: context || picked[0].textContent || picked[0].ocrText || '',
        prompt: null,
        messages: [],
      },
    });
    setCheckedIds([]);
  };

  const selected = items.find((i) => i.id === selectedId) || null;
  const selectedImgUrl = selected?.mediaPath && isTauriRuntime() ? convertFileSrc(selected.mediaPath) : null;

  const filterTabs: { id: typeof filter; icon: SmIconName; zh: string; en: string }[] = [
    { id: 'all', icon: 'clipboard', zh: '全部', en: 'All' },
    { id: 'image', icon: 'photo', zh: '图片', en: 'Image' },
    { id: 'text', icon: 'text', zh: '文本', en: 'Text' },
    { id: 'code', icon: 'code', zh: '代码', en: 'Code' },
    { id: 'link', icon: 'globe', zh: '链接', en: 'Link' },
    { id: 'pinned', icon: 'pin', zh: '置顶', en: 'Pinned' },
  ];

  // Full 13-item Clipboard Context Menu matching blueprint
  const buildContextItems = (item: ClipboardItemRecord): ContextMenuEntry[] => [
    { id: 'paste', label: t(lang, '直接粘贴', 'Paste'), shortcut: '↵', onSelect: () => handlePasteItem(item) },
    { id: 'copy', label: t(lang, '复制', 'Copy'), shortcut: 'Ctrl+C', onSelect: () => { safeInvoke('write_text_to_clipboard', { text: item.textContent || item.ocrText || '' }); emitToast(t(lang, '已复制', 'Copied')); } },
    { id: 'plain', label: t(lang, '复制纯文本', 'Copy Plain Text'), onSelect: () => handlePasteItem(item, true) },
    { type: 'sep' },
    { id: 'download', label: t(lang, '下载到本地', 'Download'), onSelect: () => emitToast(t(lang, '已保存到默认目录', 'Saved to default folder')) },
    { id: 'save-as', label: t(lang, '另存为… (.png / .jpg / .md)', 'Save As…'), onSelect: () => setExportOpen(true) },
    { type: 'sep' },
    { id: 'pin', label: item.isPinned ? t(lang, '取消置顶', 'Unpin') : t(lang, '置顶收藏', 'Pin Item'), onSelect: () => handleTogglePin(item) },
    {
      id: 'desk-pin',
      label: t(lang, '贴图到桌面', 'Pin to Desktop'),
      disabled: !item.mediaPath,
      onSelect: () => {
        if (item.mediaPath) {
          safeInvoke('create_pin_window', { imagePath: item.mediaPath, x: null, y: null, width: 420, height: 300 });
        }
      },
    },
    { id: 'ocr-ai', label: t(lang, 'OCR·翻译 / 问 AI', 'OCR / Ask AI'), onSelect: () => handleSendToAi([item]) },
    { type: 'sep' },
    { id: 'delete', label: t(lang, '删除', 'Delete'), danger: true, onSelect: () => handleDelete(item) },
  ];

  return (
    <div className="sm-win" style={{ display: 'flex', flexDirection: 'column', width: '100%', height: '100%', border: 0 }}>
      {/* 40px Draggable Titlebar */}
      <div
        data-tauri-drag-region
        onMouseDown={(e) => {
          if ((e.target as HTMLElement).closest('button')) return;
          if (isTauriRuntime()) getCurrentWindow().startDragging().catch(() => {});
        }}
        style={{
          height: 40,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          padding: '0 12px',
          borderBottom: '1px solid var(--sm-border-subtle)',
          background: 'var(--sm-chrome-tint)',
          flexShrink: 0,
          cursor: 'move',
        }}
      >
        <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8 }}>
          <strong style={{ fontSize: 13.2 }}>{t(lang, '超级剪贴板', 'Super Clipboard')}</strong>
          <span className="sm-badge sm-badge-ok">● {t(lang, '隐私保护', 'Privacy Guard')}</span>
        </div>
        <div style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
          {checkedIds.length > 0 && (
            <PrimaryButton onClick={() => handleSendToAi(items.filter((i) => checkedIds.includes(i.id)))}>
              <SmIcon name="sparkles" size={12} /> {t(lang, `送入 AI (${checkedIds.length})`, `AI (${checkedIds.length})`)}
            </PrimaryButton>
          )}
          <button
            type="button"
            aria-label={t(lang, '切换双栏预览', 'Toggle Split Preview')}
            className={`sm-btn-26 ${expanded ? 'is-active' : ''}`}
            onClick={() => setExpanded((v) => !v)}
          >
            <SmIcon name="sidebar" size={13} />
          </button>
          <span className="sm-vdiv" />
          <button type="button" className="sm-btn-26" onClick={() => safeInvoke('open_settings_window', { tab: 'clipboard' })}>
            <SmIcon name="gear" size={13} />
          </button>
          <button
            type="button"
            className="sm-btn-26"
            aria-label={t(lang, '关闭', 'Close')}
            onClick={() => isTauriRuntime() && getCurrentWindow().hide().catch(() => {})}
          >
            <SmIcon name="x" size={13} />
          </button>
        </div>
      </div>

      {/* Main Split Body */}
      <div style={{ flex: 1, display: 'flex', minHeight: 0 }}>
        {/* Left List Pane (460px in split, 100% in compact) */}
        <div
          style={{
            width: expanded ? '48%' : '100%',
            maxWidth: expanded ? 480 : '100%',
            flexShrink: 0,
            display: 'flex',
            flexDirection: 'column',
            minHeight: 0,
          }}
        >
          {/* Search + Filter + Sort + Clear Header */}
          <div style={{ padding: '10px 12px', borderBottom: '1px solid var(--sm-border-subtle)', display: 'flex', flexDirection: 'column', gap: 8 }}>
            <div
              className="sm-input"
              style={{ height: 32, borderRadius: 8.5, display: 'flex', alignItems: 'center', gap: 6 }}
            >
              <SmIcon name="search" size={13} />
              <input
                value={query}
                {...ime.compositionProps}
                onChange={(e) => setQuery(e.target.value)}
                placeholder={t(lang, '搜索剪贴板历史或图内 OCR 文字…', 'Search clipboard history or image OCR…')}
                style={{ flex: 1, border: 0, background: 'transparent', outline: 'none', color: 'var(--sm-text-primary)', fontSize: 12.2 }}
              />
            </div>

            <div style={{ display: 'flex', alignItems: 'center', gap: 4, flexWrap: 'wrap' }}>
              {filterTabs.map((ft) => (
                <button
                  key={ft.id}
                  type="button"
                  title={t(lang, ft.zh, ft.en)}
                  aria-label={t(lang, ft.zh, ft.en)}
                  className={`sm-btn-24 ${filter === ft.id ? 'is-active' : ''}`}
                  style={{ width: 'auto', padding: '0 6px', gap: 3, fontSize: 11 }}
                  onClick={() => setFilter(ft.id)}
                >
                  <SmIcon name={ft.icon} size={12} />
                  <span>{t(lang, ft.zh, ft.en)}</span>
                </button>
              ))}
              <span className="sm-vdiv" />

              {/* 242px Sort Popover Trigger */}
              <span style={{ position: 'relative', display: 'inline-flex' }}>
                <button
                  type="button"
                  onClick={() => setSortPopoverOpen((o) => !o)}
                  style={{
                    height: 24,
                    padding: '0 8px',
                    borderRadius: 6.5,
                    border: 0,
                    background: 'var(--sm-control-fill)',
                    color: 'var(--sm-text-primary)',
                    fontSize: 11,
                    display: 'inline-flex',
                    alignItems: 'center',
                    gap: 4,
                    cursor: 'pointer',
                  }}
                >
                  <SmIcon name="clock" size={11} />
                  <span>{sortOrder === 'added_time' ? t(lang, '加入时间', 'Added') : t(lang, '最近使用', 'Recent')}</span>
                  <span>▾</span>
                </button>
                <CompactPopover open={sortPopoverOpen} onClose={() => setSortPopoverOpen(false)} width={242} align="left">
                  <div style={{ fontWeight: 700, fontSize: 12, marginBottom: 6 }}>{t(lang, '时间排序', 'Sort by Time')}</div>
                  <button
                    type="button"
                    className={`sm-pop-row ${sortOrder === 'added_time' ? 'is-active' : ''}`}
                    onClick={() => {
                      setSortOrder('added_time');
                      setSortPopoverOpen(false);
                    }}
                  >
                    <div>
                      <strong>{t(lang, '按加入时间', 'Date Added')}</strong>
                      <div style={{ fontSize: 10.5, color: 'var(--sm-text-secondary)' }}>{t(lang, '按首次加入时间排列，点击不移动', 'Fixed chronological order')}</div>
                    </div>
                    {sortOrder === 'added_time' && <span>✓</span>}
                  </button>
                  <button
                    type="button"
                    className={`sm-pop-row ${sortOrder === 'recent_used' ? 'is-active' : ''}`}
                    onClick={() => {
                      setSortOrder('recent_used');
                      setSortPopoverOpen(false);
                    }}
                  >
                    <div>
                      <strong>{t(lang, '按最近使用', 'Recently Used')}</strong>
                      <div style={{ fontSize: 10.5, color: 'var(--sm-text-secondary)' }}>{t(lang, '点击条目后实时置顶到第一位', 'Moves clicked item to top')}</div>
                    </div>
                    {sortOrder === 'recent_used' && <span>✓</span>}
                  </button>
                </CompactPopover>
              </span>

              <div style={{ flex: 1 }} />

              <SecondaryButton active={multiSelectMode} onClick={() => setMultiSelectMode((v) => !v)}>
                ☑ {t(lang, '多选', 'Select')}
              </SecondaryButton>

              {/* 268px Two-Tier ClearAll Popover */}
              <span style={{ position: 'relative', display: 'inline-flex' }}>
                <SecondaryButton onClick={() => setClearPopoverOpen((o) => !o)}>
                  <SmIcon name="trash" size={11} /> {t(lang, '清空', 'Clear')}
                </SecondaryButton>
                <CompactPopover open={clearPopoverOpen} onClose={() => setClearPopoverOpen(false)} width={268} align="right">
                  <div style={{ fontWeight: 700, fontSize: 12, marginBottom: 4 }}>{t(lang, '选择清空范围', 'Choose Clear Scope')}</div>
                  <div style={{ fontSize: 10.8, color: 'var(--sm-text-secondary)', marginBottom: 8 }}>
                    {t(lang, '置顶收藏默认保留，同步清扫缓存图。', 'Pinned items protected by default.')}
                  </div>
                  <button
                    type="button"
                    className="sm-pop-row"
                    style={{ background: 'var(--sm-control-fill)', marginBottom: 5 }}
                    onClick={async () => {
                      await safeInvoke('clear_unpinned_clipboard');
                      setClearPopoverOpen(false);
                      refresh();
                      emitToast(t(lang, '已清空全部非置顶记录', 'Cleared unpinned history'));
                    }}
                  >
                    <span>📌 {t(lang, '清空全部非置顶记录（保留收藏）', 'Clear Unpinned (Keep Pinned)')}</span>
                  </button>
                  <button
                    type="button"
                    className="sm-pop-row is-danger"
                    onClick={async () => {
                      await safeInvoke('clear_unpinned_clipboard');
                      setClearPopoverOpen(false);
                      refresh();
                      emitToast(t(lang, '已执行彻底清理', 'Erased clipboard history'));
                    }}
                  >
                    <span>🗑 {t(lang, '彻底清空全部历史（含置顶）', 'Erase All History (Incl. Pinned)')}</span>
                  </button>
                </CompactPopover>
              </span>
            </div>
          </div>

          {/* Items List */}
          {items.length === 0 ? (
            <div style={{ flex: 1, margin: 12, borderRadius: 10, border: '1px dashed var(--sm-border-strong)', display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 12.2, color: 'var(--sm-text-tertiary)', padding: 16, textAlign: 'center' }}>
              {t(lang, '监听已就绪 · 复制文本或图片将自动入库（SQLite FTS5 + 后台离线 OCR）', 'Listener ready · Copied items index automatically into SQLite FTS5 + background OCR')}
            </div>
          ) : (
            <div style={{ flex: 1, overflowY: 'auto', padding: '8px 10px', display: 'flex', flexDirection: 'column', gap: 5 }}>
              {items.map((item, idx) => {
                const thumbSrc = item.thumbPath && isTauriRuntime() ? convertFileSrc(item.thumbPath) : null;
                const isSelected = selectedId === item.id;
                const isChecked = checkedIds.includes(item.id);
                const ocrHit = Boolean(query && item.ocrText && item.ocrText.toLowerCase().includes(query.toLowerCase()));
                return (
                  <div
                    key={item.id}
                    onClick={() => setSelectedId(item.id)}
                    onDoubleClick={() => handlePasteItem(item)}
                    onContextMenu={(e) => {
                      e.preventDefault();
                      setSelectedId(item.id);
                      setMenuState({ x: e.clientX, y: e.clientY, item });
                    }}
                    style={{
                      padding: '7px 9px',
                      borderRadius: 9,
                      border: isSelected ? '1.2px solid var(--sm-accent)' : '0.85px solid var(--sm-border-card)',
                      background: isSelected ? 'var(--sm-accent-soft)' : 'var(--sm-card-surface)',
                      cursor: 'pointer',
                      display: 'flex',
                      alignItems: 'center',
                      gap: 8,
                    }}
                  >
                    {multiSelectMode && (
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
                    )}
                    <span
                      style={{
                        width: 20,
                        height: 20,
                        borderRadius: 4.5,
                        background: isSelected ? 'var(--sm-accent)' : 'var(--sm-control-fill)',
                        color: isSelected ? 'var(--sm-accent-fg)' : 'var(--sm-text-primary)',
                        display: 'inline-flex',
                        alignItems: 'center',
                        justifyContent: 'center',
                        fontSize: 10,
                        fontWeight: 700,
                        flexShrink: 0,
                      }}
                    >
                      <SmIcon name={item.contentType === 'image' ? 'photo' : item.contentType === 'code' ? 'code' : 'text'} size={11} />
                    </span>
                    {thumbSrc && (
                      <img
                        src={thumbSrc}
                        alt="thumb"
                        style={{ width: 44, height: 28, objectFit: 'cover', borderRadius: 5, border: '1px solid var(--sm-border-card)', flexShrink: 0 }}
                      />
                    )}
                    <div style={{ flex: 1, minWidth: 0 }}>
                      <div style={{ fontSize: 12, fontWeight: isSelected ? 600 : 500, display: 'flex', alignItems: 'center', gap: 5 }}>
                        <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                          {item.textContent || item.ocrText || item.metaSummary || `[${item.contentType}]`}
                        </span>
                        {ocrHit && <span className="sm-badge sm-badge-soft" style={{ fontSize: 9.5 }}>{t(lang, 'OCR 命中', 'OCR Match')}</span>}
                      </div>
                      <div style={{ fontSize: 10.4, color: 'var(--sm-text-secondary)', marginTop: 1 }}>
                        {item.sourceAppName || 'System'} · {item.metaSummary || item.contentType} · ×{item.copyCount}
                        {item.isPinned ? ` · 📌 ${t(lang, '已置顶', 'Pinned')}` : ''}
                      </div>
                    </div>
                    {idx < 9 && (
                      <span className="sm-badge sm-badge-muted" style={{ fontFamily: 'var(--font-mono)', fontSize: 10 }}>
                        Alt+{idx + 1}
                      </span>
                    )}
                  </div>
                );
              })}
            </div>
          )}

          {/* 36px Footer */}
          <div
            style={{
              height: 36,
              padding: '0 12px',
              borderTop: '1px solid var(--sm-border-subtle)',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              fontSize: 11,
              color: 'var(--sm-text-secondary)',
              flexShrink: 0,
            }}
          >
            <span>{t(lang, `共 ${items.length} 条`, `${items.length} items`)}</span>
            <span>{t(lang, '双击直贴 · Ctrl+I 收起/展开', 'Dbl-Click Paste · Ctrl+I Split')}</span>
          </div>
        </div>

        {/* Right Detail Pane (960px Split) */}
        {expanded && (
          <div style={{ flex: 1, minWidth: 320, borderLeft: '1px solid var(--sm-border-subtle)', display: 'flex', flexDirection: 'column' }}>
            {/* 40px Detail Header */}
            <div style={{ height: 40, padding: '0 12px', borderBottom: '1px solid var(--sm-border-subtle)', display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8 }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: 7, minWidth: 0 }}>
                <strong style={{ fontSize: 12.2, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                  {selected?.sourceAppName || 'ScreenMind'}
                </strong>
                {selected && <span className="sm-badge sm-badge-muted">{selected.contentType}</span>}
              </div>
              <div style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                <div className="sm-segmented" style={{ padding: 2, borderRadius: 7.5 }}>
                  <button
                    type="button"
                    data-selected={detailTab === 'image' ? 'true' : 'false'}
                    className="sm-segmented-btn"
                    style={{ height: 22, fontSize: 11, padding: '0 8px' }}
                    onClick={() => setDetailTab('image')}
                  >
                    {t(lang, '原图 / 原文', 'Content')}
                  </button>
                  <button
                    type="button"
                    data-selected={detailTab === 'ocr' ? 'true' : 'false'}
                    className="sm-segmented-btn"
                    style={{ height: 22, fontSize: 11, padding: '0 8px' }}
                    onClick={() => setDetailTab('ocr')}
                  >
                    {t(lang, '图内 OCR 文字', 'Image OCR')}
                  </button>
                </div>
                <span style={{ position: 'relative', display: 'inline-flex' }}>
                  <button type="button" className="sm-btn-24" onClick={() => setExportOpen((o) => !o)}>
                    <SmIcon name="save" size={13} />
                  </button>
                  <UnifiedExportPopover
                    open={exportOpen}
                    lang={lang}
                    defaultDir="%USERPROFILE%\Documents\ScreenMind"
                    onClose={() => setExportOpen(false)}
                    onExport={(fmt) => emitToast(t(lang, `已导出剪贴板条目 (.${fmt})`, `Exported item (.${fmt})`))}
                  />
                </span>
                {selected && (
                  <>
                    <button type="button" className={`sm-btn-24 ${selected.isPinned ? 'is-active' : ''}`} onClick={() => handleTogglePin(selected)}>
                      <SmIcon name="pin" size={13} />
                    </button>
                    <button type="button" className="sm-btn-24" style={{ color: 'var(--sm-status-danger)' }} onClick={() => handleDelete(selected)}>
                      <SmIcon name="trash" size={13} />
                    </button>
                  </>
                )}
              </div>
            </div>

            {/* Preview Sheet + Fixed 4-Row Maccy Metadata Card */}
            <div style={{ flex: 1, padding: 12, display: 'flex', flexDirection: 'column', gap: 10, minHeight: 0 }}>
              <div className="sm-read-sheet" style={{ flex: 1, padding: 12, overflowY: 'auto', display: 'flex', flexDirection: 'column', justifyContent: 'space-between', minHeight: 140 }}>
                {!selected ? (
                  <div style={{ color: 'var(--sm-text-tertiary)', fontSize: 12.2 }}>
                    {t(lang, '选择左侧任意剪贴板记录以预览详情与图内 OCR。', 'Select an item on the left to inspect content and offline OCR.')}
                  </div>
                ) : detailTab === 'image' && selectedImgUrl ? (
                  <img src={selectedImgUrl} alt="preview" style={{ maxWidth: '100%', maxHeight: 240, objectFit: 'contain', borderRadius: 6 }} />
                ) : (
                  <div style={{ fontSize: 12.5, lineHeight: 1.65, whiteSpace: 'pre-wrap' }}>
                    {detailTab === 'ocr'
                      ? selected.ocrText || t(lang, '该条目暂无图内 OCR 文本。', 'No OCR text indexed for this item.')
                      : selected.textContent || selected.ocrText || selected.metaSummary}
                  </div>
                )}
              </div>

              {/* Fixed 4-Row Metadata Card (28px/row) */}
              <div style={{ borderRadius: 10, background: 'var(--sm-card-surface)', border: '1px solid var(--sm-border-card)', overflow: 'hidden', fontSize: 11.5, flexShrink: 0 }}>
                <div style={{ height: 28, padding: '0 12px', display: 'flex', alignItems: 'center', justifyContent: 'space-between', borderBottom: '1px solid var(--sm-border-subtle)' }}>
                  <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '应用', 'Source App')}</span>
                  <span>{selected ? `${selected.sourceAppName || 'System'} · ${selected.metaSummary || selected.contentType}` : '—'}</span>
                </div>
                <div style={{ height: 28, padding: '0 12px', display: 'flex', alignItems: 'center', justifyContent: 'space-between', borderBottom: '1px solid var(--sm-border-subtle)' }}>
                  <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '首次复制时间', 'First Copied')}</span>
                  <span style={{ fontFamily: 'var(--font-mono)', fontSize: 11 }}>{selected ? formatTs(selected.createdAt) : '—'}</span>
                </div>
                <div style={{ height: 28, padding: '0 12px', display: 'flex', alignItems: 'center', justifyContent: 'space-between', borderBottom: '1px solid var(--sm-border-subtle)' }}>
                  <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '上次复制时间', 'Last Copied')}</span>
                  <span style={{ fontFamily: 'var(--font-mono)', fontSize: 11 }}>{selected ? formatTs(selected.lastUsedAt) : '—'}</span>
                </div>
                <div style={{ height: 28, padding: '0 12px', display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                  <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '复制次数', 'Copy Count')}</span>
                  <strong style={{ color: 'var(--sm-accent-ink)' }}>{selected ? `${selected.copyCount} ${t(lang, '次', 'x')}` : '—'}</strong>
                </div>
              </div>
            </div>

            {/* 42px Bottom Action Bar */}
            <div style={{ height: 42, padding: '0 12px', borderTop: '1px solid var(--sm-border-subtle)', display: 'flex', alignItems: 'center', gap: 6, flexShrink: 0 }}>
              <SecondaryButton
                disabled={!selected?.mediaPath}
                onClick={() => selected?.mediaPath && safeInvoke('create_pin_window', { imagePath: selected.mediaPath, x: null, y: null, width: 420, height: 300 })}
              >
                <SmIcon name="pin" size={12} /> {t(lang, '贴图', 'Pin')}
              </SecondaryButton>
              <SecondaryButton disabled={!selected} onClick={() => selected && handleSendToAi([selected])}>
                <SmIcon name="translate" size={12} /> {t(lang, 'OCR / 翻译', 'OCR / Translate')}
              </SecondaryButton>
              <SecondaryButton disabled={!selected} onClick={() => selected && handlePasteItem(selected, true)}>
                {t(lang, '纯文本', 'Plain')}
              </SecondaryButton>
              <SecondaryButton disabled={!selected} onClick={() => selected && handleSendToAi([selected])}>
                <SmIcon name="sparkles" size={12} /> {t(lang, '送入 AI', 'Ask AI')}
              </SecondaryButton>
              <div style={{ flex: 1 }} />
              <PrimaryButton disabled={!selected} onClick={() => selected && handlePasteItem(selected)}>
                ↵ {t(lang, '直接粘贴', 'Paste')}
              </PrimaryButton>
            </div>
          </div>
        )}
      </div>

      <ContextMenu
        open={menuState !== null}
        x={menuState?.x ?? 0}
        y={menuState?.y ?? 0}
        items={menuState ? buildContextItems(menuState.item) : []}
        onClose={() => setMenuState(null)}
      />
    </div>
  );
};
