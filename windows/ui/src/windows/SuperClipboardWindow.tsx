import React, { useCallback, useEffect, useRef, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow, LogicalSize } from '@tauri-apps/api/window';
import { WindowBrandBadge } from '../shared/BrandLogo';
import { CustomIcon, SfIcon } from '../shared/Icons';
import { t } from '../shared/i18n';
import { ImagePreviewLightbox } from '../shared/ImagePreviewLightbox';
import {
  CompactPopover,
  ContextMenu,
  DarkTooltip,
  emitExportToast,
  emitToast,
  handleTitlebarDoubleClick,
  handleTitlebarMouseDown,
  UnifiedExportPopover,
  useWindowMaximized,
  WindowCaptionControls,
  type ContextMenuEntry,
} from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, subscribeEvent, syncWindowMinSize } from '../shared/tauriBridge';
import type { AppLanguageId, AppLogoStyleId, AppThemeId } from '../shared/types';
import { useImeGuard } from '../shared/useImeGuard';

export interface ClipboardItemRecord {
  id: string;
  contentType: string;
  contentHash: string;
  textContent?: string | null;
  ocrText?: string | null;
  mediaPath?: string | null;
  thumbPath?: string | null;
  sourceAppId?: string | null;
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
 * Exact 1:1 port of `screenmind-ui-blueprint-pure.html` Section 05:
 * - 480px ↔ 960px (+ Full-Width) Super Clipboard (`WS_EX_NOACTIVATE`)
 * - 5 solid-accent 28×24 filter tiles (`tray.full`, `photo`, `doc.text`, `chevron.left.forwardslash.chevron.right`, `pin`)
 * - Dual-state sort button (`clock` Added vs soft-accent `clock.arrow.circlepath` Recent) + 242px Sort Popover
 * - 268px two-tier ClearAll Popover
 * - 5px `.sm-split-divider`, detail `square.and.arrow.down` export, accent zoom pill, fixed 4-row metadata card with 14×14 app icon
 * - 42px bottom bar (`pin`, `character.book.closed OCR / 翻译`, `textformat 纯文本`, `sparkles 送入 AI`, `return 直接粘贴`)
 * - Complete 10-action + 3-separator context menu.
 */
export const SuperClipboardWindow: React.FC<{
  lang: AppLanguageId;
  theme?: AppThemeId;
  logo?: AppLogoStyleId;
}> = ({ lang, theme = 'mist_frosted', logo = 's_flow_flame' }) => {
  const [expanded, setExpanded] = useState(true);
  const isMaximized = useWindowMaximized();
  const expandedBeforeMaxRef = useRef<boolean | null>(null);

  // L1: Dynamically sync OS min_inner_size (820×480 split / 460×460 compact)
  useEffect(() => {
    void syncWindowMinSize(expanded ? 820 : 460, expanded ? 480 : 460, !isMaximized);
  }, [expanded, isMaximized]);

  // L3: Auto-expand compact clipboard to split view on Maximize, and restore compact on Unmaximize
  useEffect(() => {
    if (isMaximized) {
      if (!expanded) {
        expandedBeforeMaxRef.current = false;
        setExpanded(true);
      } else if (expandedBeforeMaxRef.current === null) {
        expandedBeforeMaxRef.current = true;
      }
    } else if (expandedBeforeMaxRef.current === false) {
      expandedBeforeMaxRef.current = null;
      setExpanded(false);
    } else {
      expandedBeforeMaxRef.current = null;
    }
  }, [isMaximized]);
  const [windowPinned, setWindowPinned] = useState(true);
  const [detailTab, setDetailTab] = useState<'image' | 'ocr'>('image');
  const [sortOrder, setSortOrder] = useState<'added_time' | 'recent_used'>('added_time');
  const [sortPopoverOpen, setSortPopoverOpen] = useState(false);
  const [clearPopoverOpen, setClearPopoverOpen] = useState(false);
  const [exportOpen, setExportOpen] = useState(false);
  const [multiSelectMode, setMultiSelectMode] = useState(false);
  const [flashBadge, setFlashBadge] = useState<{ id: string; mode: 'pasted' | 'copied' } | null>(null);
  const flashTimerRef = useRef<number | null>(null);
  const [lightboxOpen, setLightboxOpen] = useState(false);
  const [singleClickPaste, setSingleClickPaste] = useState(true);
  const [defaultExportDir, setDefaultExportDir] = useState('%USERPROFILE%\\Documents\\ScreenMind');
  const [exeIcons, setExeIcons] = useState<Record<string, string>>({});

  const [query, setQuery] = useState('');
  const [debouncedQuery, setDebouncedQuery] = useState('');
  const [filter, setFilter] = useState<'all' | 'image' | 'text' | 'code' | 'pinned'>('all');
  const [items, setItems] = useState<ClipboardItemRecord[]>([]);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [checkedIds, setCheckedIds] = useState<string[]>([]);
  const [menuState, setMenuState] = useState<{ x: number; y: number; item: ClipboardItemRecord } | null>(null);
  const lastSingleClickPasteRef = useRef<{ id: string; at: number }>({ id: '', at: 0 });
  const selectedIdRef = useRef<string | null>(null);
  const searchInputRef = useRef<HTMLInputElement | null>(null);
  const itemRowRefs = useRef<Record<string, HTMLDivElement | null>>({});
  const ime = useImeGuard();

  useEffect(() => {
    selectedIdRef.current = selectedId;
  }, [selectedId]);

  useEffect(() => {
    if (!query) {
      setDebouncedQuery('');
      return;
    }
    const timer = setTimeout(() => setDebouncedQuery(query), 100);
    return () => clearTimeout(timer);
  }, [query]);

  const applyClipboardSettings = useCallback((remote: Record<string, unknown> | null) => {
    if (!remote) return;
    if (typeof remote.clipboardSingleClickCopies === 'boolean') {
      setSingleClickPaste(remote.clipboardSingleClickCopies);
    }
    if (remote.clipboardSortOrder === 'added_time' || remote.clipboardSortOrder === 'recent_used') {
      setSortOrder(remote.clipboardSortOrder);
    }
    if (remote.clipboardInitialLayout === 'slim_list') {
      setExpanded(false);
    } else if (remote.clipboardInitialLayout === 'split_preview') {
      setExpanded(true);
    }
  }, []);

  useEffect(() => {
    safeInvoke<string>('resolve_export_directory', { category: 'screenshot' }).then((p) => {
      if (p) setDefaultExportDir(p);
    });
    safeInvoke<Record<string, unknown>>('get_settings').then(applyClipboardSettings);
    return subscribeEvent<Record<string, unknown>>('screenmind://settings-changed', applyClipboardSettings);
  }, [applyClipboardSettings]);

  const persistSortOrder = useCallback((nextOrder: 'added_time' | 'recent_used') => {
    setSortOrder(nextOrder);
    safeInvoke<Record<string, unknown>>('get_settings').then((remote) => {
      if (!remote) return;
      void safeInvoke('save_settings', { next: { ...remote, clipboardSortOrder: nextOrder } });
    });
  }, []);

  const refresh = useCallback(async () => {
    const res = await safeInvoke<ClipboardItemRecord[]>('search_clipboard_items', {
      query: debouncedQuery,
      filter,
      sortByAdded: sortOrder === 'added_time',
      limit: 100,
    });
    if (res) {
      setItems(res);
      if (res.length > 0 && !res.some((r) => r.id === selectedIdRef.current)) {
        setSelectedId(res[0].id);
      } else if (res.length === 0) {
        setSelectedId(null);
      }
    }
  }, [debouncedQuery, filter, sortOrder]);

  useEffect(() => {
    refresh();
  }, [refresh]);

  useEffect(() => {
    const focusSearch = () => {
      requestAnimationFrame(() => {
        searchInputRef.current?.focus();
      });
    };
    focusSearch();
    const onFocus = () => focusSearch();
    const onVis = () => {
      if (!document.hidden) focusSearch();
    };
    window.addEventListener('focus', onFocus);
    document.addEventListener('visibilitychange', onVis);
    const unsubShown = subscribeEvent('screenmind://clipboard-shown', () => {
      focusSearch();
      void refresh();
    });
    return () => {
      window.removeEventListener('focus', onFocus);
      document.removeEventListener('visibilitychange', onVis);
      unsubShown();
    };
  }, [refresh]);

  // Lazily extract and cache real Windows .exe icons via ExtractIconExW
  useEffect(() => {
    if (!isTauriRuntime() || items.length === 0) return;
    const missing = new Set<string>();
    for (const item of items) {
      const key = item.sourceAppId || (item.sourceAppName ? `${item.sourceAppName}.exe` : '');
      if (key && !(key in exeIcons)) {
        missing.add(key);
      }
    }
    if (missing.size === 0) return;
    let cancelled = false;
    Promise.all(
      Array.from(missing).map(async (exeName) => {
        const iconPath = await safeInvoke<string | null>('extract_app_icon', { exeName });
        return [exeName, iconPath || ''] as const;
      }),
    ).then((entries) => {
      if (cancelled) return;
      setExeIcons((prev) => {
        const next = { ...prev };
        for (const [k, v] of entries) next[k] = v;
        return next;
      });
    });
    return () => {
      cancelled = true;
    };
  }, [items, exeIcons]);

  useEffect(() => {
    return subscribeEvent<string>('clipboard-updated', () => {
      void refresh();
    });
  }, [refresh]);

  const handleCopyItem = useCallback(
    async (item: ClipboardItemRecord, plainOnly = false) => {
      if (!plainOnly && item.contentType === 'image' && item.mediaPath) {
        await safeInvoke('write_image_to_clipboard', {
          path: item.mediaPath,
          alsoIngestHistory: false,
          sourceName: item.sourceAppName || 'ScreenMind',
        });
        emitToast(t(lang, '已复制原图位图到剪贴板', 'Copied image bitmap to clipboard'));
        return;
      }
      if (!plainOnly && item.contentType === 'file' && item.mediaPath) {
        await safeInvoke('write_files_to_clipboard', { paths: [item.mediaPath] });
        emitToast(t(lang, '已复制文件到剪贴板', 'Copied file to clipboard'));
        return;
      }
      const text = item.textContent || item.ocrText || item.mediaPath || '';
      if (!text) return;
      await safeInvoke('write_text_to_clipboard', { text });
      emitToast(plainOnly ? t(lang, '已复制纯文本', 'Copied plain text') : t(lang, '已复制', 'Copied'));
    },
    [lang],
  );

  const handlePasteItem = useCallback(
    async (item: ClipboardItemRecord, plainOnly = false) => {
      const text = item.textContent || item.ocrText || '';
      if (!text && !item.mediaPath) return;
      const outcome = await safeInvoke<string>('paste_clipboard_item', {
        text,
        id: item.id,
        mediaPath: !plainOnly && item.contentType === 'image' ? item.mediaPath ?? null : null,
        plainTextOnly: plainOnly,
      });
      const wasDirectPaste = outcome !== 'copiedOnlyUipiFallback' && outcome !== 'copiedOnlyNoTarget';
      setFlashBadge({ id: item.id, mode: wasDirectPaste ? 'pasted' : 'copied' });
      if (flashTimerRef.current) window.clearTimeout(flashTimerRef.current);
      flashTimerRef.current = window.setTimeout(() => setFlashBadge((cur) => (cur?.id === item.id ? null : cur)), 1800);
      if (outcome === 'copiedOnlyUipiFallback') {
        emitToast(t(lang, '目标为提权窗口，已复制到剪贴板', 'Elevated target; copied to clipboard'));
      } else if (outcome === 'copiedOnlyNoTarget') {
        emitToast(t(lang, '已复制到剪贴板', 'Copied to clipboard'));
      } else {
        emitToast(plainOnly ? t(lang, '已纯文本粘贴', 'Pasted as plain text') : t(lang, '已直接粘贴至原光标处', 'Pasted at active cursor'));
      }
      refresh();
    },
    [lang, refresh],
  );

  const handleExportItem = useCallback(
    async (item: ClipboardItemRecord, fmt: string, mode: 'quick' | 'save_as') => {
      const isImgFmt = fmt === 'png' || fmt === 'jpg';
      if (isImgFmt && !item.mediaPath) {
        emitToast(t(lang, '该条目不是图片，无法导出为图像格式', 'This item has no image to export'));
        return;
      }
      const textBody = item.ocrText || item.textContent || '';
      if (!isImgFmt && !textBody.trim()) {
        emitToast(t(lang, '该条目暂无可导出的文本内容', 'No text content to export'));
        return;
      }
      const saved = await safeInvoke<string | null>('export_payload', {
        category: isImgFmt ? 'screenshot' : 'ocrText',
        format: fmt,
        mode,
        sourcePath: isImgFmt ? item.mediaPath : null,
        textContent: isImgFmt ? null : textBody,
        pngBase64: null,
        suggestedName: null,
      });
      if (saved) {
        emitExportToast(t(lang, '已导出剪贴板内容', 'Exported clipboard item'), saved, lang, (p) => {
          void safeInvoke('reveal_in_explorer', { path: p });
        });
      }
    },
    [lang],
  );

  const handleEditOriginalImage = useCallback(async (item: ClipboardItemRecord) => {
    if (!item.mediaPath) return;
    await safeInvoke('open_long_image_studio_window', {
      context: {
        imagePath: item.mediaPath,
        sourceKind: 'clipboard',
        sourceId: item.id,
        startScroll: false,
      },
    });
  }, []);

  const toggleExpanded = useCallback(() => {
    setExpanded((prev) => {
      const next = !prev;
      if (isTauriRuntime()) {
        const win = getCurrentWindow();
        win
          .isMaximized()
          .then(async (max) => {
            if (max) return;
            const [size, scale] = await Promise.all([win.innerSize(), win.scaleFactor()]);
            const logicalH = Math.max(460, Math.round(size.height / (scale || 1)));
            await win.setSize(new LogicalSize(next ? 960 : 480, logicalH));
          })
          .catch(() => {});
      }
      return next;
    });
  }, []);

  const handleTogglePin = useCallback(async (item: ClipboardItemRecord) => {
    await safeInvoke('set_clipboard_item_pinned', { id: item.id, isPinned: !item.isPinned });
    refresh();
  }, [refresh]);

  const handleDelete = useCallback(async (item: ClipboardItemRecord) => {
    await safeInvoke('delete_clipboard_item', { id: item.id });
    setCheckedIds((prev) => prev.filter((id) => id !== item.id));
    refresh();
  }, [refresh]);

  const handleDeleteChecked = useCallback(async () => {
    if (checkedIds.length === 0) return;
    await Promise.all(checkedIds.map((id) => safeInvoke('delete_clipboard_item', { id })));
    const count = checkedIds.length;
    setCheckedIds([]);
    setMultiSelectMode(false);
    refresh();
    emitToast(t(lang, `已删除 ${count} 条剪贴板记录`, `Deleted ${count} items`));
  }, [checkedIds, lang, refresh]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (ime.isComposing(e)) return;
      const inInput = (e.target as HTMLElement)?.tagName === 'INPUT';
      if (e.key === 'Escape') {
        if (menuState) {
          setMenuState(null);
          return;
        }
        if (sortPopoverOpen || clearPopoverOpen) {
          setSortPopoverOpen(false);
          setClearPopoverOpen(false);
          return;
        }
        if (lightboxOpen) {
          setLightboxOpen(false);
          return;
        }
        if (query.trim().length > 0) {
          setQuery('');
          return;
        }
        if (isTauriRuntime()) {
          getCurrentWindow().hide().catch(() => {});
        }
      } else if (e.ctrlKey && e.key.toLowerCase() === 'f') {
        e.preventDefault();
        searchInputRef.current?.focus();
        searchInputRef.current?.select();
      } else if (e.ctrlKey && e.key.toLowerCase() === 'i') {
        e.preventDefault();
        toggleExpanded();
      } else if (e.ctrlKey && e.key.toLowerCase() === 'c' && !inInput) {
        const cur = items.find((i) => i.id === selectedId);
        if (cur) {
          e.preventDefault();
          void handleCopyItem(cur, false);
        }
      } else if (e.key === 'ArrowDown' && items.length > 0) {
        e.preventDefault();
        const curIdx = items.findIndex((i) => i.id === selectedId);
        const nextIdx = curIdx < 0 ? 0 : Math.min(items.length - 1, curIdx + 1);
        const nextId = items[nextIdx].id;
        setSelectedId(nextId);
        itemRowRefs.current[nextId]?.scrollIntoView?.({ block: 'nearest' });
      } else if (e.key === 'ArrowUp' && items.length > 0) {
        e.preventDefault();
        const curIdx = items.findIndex((i) => i.id === selectedId);
        const nextIdx = curIdx <= 0 ? 0 : curIdx - 1;
        const nextId = items[nextIdx].id;
        setSelectedId(nextId);
        itemRowRefs.current[nextId]?.scrollIntoView?.({ block: 'nearest' });
      } else if (e.key === 'Enter') {
        const cur = items.find((i) => i.id === selectedId) || items[0];
        if (cur) {
          e.preventDefault();
          void handlePasteItem(cur, e.shiftKey);
        }
      } else if (e.altKey && e.key.toLowerCase() === 'p') {
        e.preventDefault();
        const cur = items.find((i) => i.id === selectedId);
        if (cur) handleTogglePin(cur);
      } else if ((e.key === 'Delete' || (e.key === 'Backspace' && e.ctrlKey)) && !inInput) {
        const cur = items.find((i) => i.id === selectedId);
        if (cur) handleDelete(cur);
      } else if (e.altKey && /^[1-9]$/.test(e.key)) {
        const idx = Number(e.key) - 1;
        if (items[idx]) handlePasteItem(items[idx]);
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [
    ime,
    items,
    selectedId,
    lightboxOpen,
    menuState,
    sortPopoverOpen,
    clearPopoverOpen,
    query,
    handleCopyItem,
    handlePasteItem,
    handleTogglePin,
    handleDelete,
    toggleExpanded,
  ]);

  const handleSendToAi = async (picked: ClipboardItemRecord[], focusAi = true) => {
    if (picked.length === 0) return;
    const tuples = picked.map((i) => [i.contentType, i.textContent || i.metaSummary || '', i.ocrText ?? null]);
    const context = await safeInvoke<string>('build_clipboard_ai_context', { items: tuples });
    await safeInvoke('expand_active_ai_to_split', {
      payload: {
        imagePath: picked.find((i) => i.mediaPath)?.mediaPath ?? null,
        ocrText: context || picked[0].textContent || picked[0].ocrText || '',
        prompt: null,
        messages: [],
        focusAi,
      },
    });
    setCheckedIds([]);
  };

  const getAppIconUrl = (item: ClipboardItemRecord | null): string | null => {
    if (!item || !isTauriRuntime()) return null;
    const key = item.sourceAppId || (item.sourceAppName ? `${item.sourceAppName}.exe` : '');
    const p = key ? exeIcons[key] : '';
    return p ? convertFileSrc(p) : null;
  };

  const selected = items.find((i) => i.id === selectedId) || null;
  const selectedImgUrl = selected?.mediaPath && isTauriRuntime() ? convertFileSrc(selected.mediaPath) : null;
  const isRecent = sortOrder === 'recent_used';

  // Exact 5 Solid-Accent Filter Buttons from Blueprint-1 (with doc.plaintext for Text)
  const filterTabs: { id: typeof filter; sfName: string; zh: string; en: string }[] = [
    { id: 'all', sfName: 'tray.full', zh: '全部', en: 'All' },
    { id: 'image', sfName: 'photo', zh: '图片', en: 'Image' },
    { id: 'text', sfName: 'doc.plaintext', zh: '文本', en: 'Text' },
    { id: 'code', sfName: 'chevron.left.forwardslash.chevron.right', zh: '代码', en: 'Code' },
    { id: 'pinned', sfName: 'pin', zh: '置顶', en: 'Pinned' },
  ];

  // Exact 10-Action + 3-Separator Clipboard Context Menu (all wired to real backend commands)
  const buildContextItems = (item: ClipboardItemRecord): ContextMenuEntry[] => [
    { id: 'copy', label: t(lang, '复制', 'Copy'), shortcut: 'Ctrl+C', onSelect: () => void handleCopyItem(item, false) },
    { id: 'plain', label: t(lang, '复制纯文本', 'Copy Plain Text'), onSelect: () => void handleCopyItem(item, true) },
    { id: 'paste', label: t(lang, '直接粘贴', 'Direct Paste'), shortcut: '↵', onSelect: () => void handlePasteItem(item) },
    { type: 'sep' },
    {
      id: 'download',
      label: t(lang, '下载到本地', 'Download'),
      onSelect: () => void handleExportItem(item, item.mediaPath ? 'png' : 'txt', 'quick'),
    },
    {
      id: 'save-as',
      label: t(lang, '另存为…', 'Save As…'),
      children: [
        { id: 'save-png', label: t(lang, '无损原图', 'Original PNG'), shortcut: '.png', disabled: !item.mediaPath, onSelect: () => void handleExportItem(item, 'png', 'save_as') },
        { id: 'save-jpg', label: t(lang, '压缩图', 'Compressed JPG'), shortcut: '.jpg', disabled: !item.mediaPath, onSelect: () => void handleExportItem(item, 'jpg', 'save_as') },
        { id: 'save-md', label: 'OCR Markdown', shortcut: '.md', onSelect: () => void handleExportItem(item, 'md', 'save_as') },
        { id: 'save-txt', label: t(lang, 'OCR 纯文本', 'OCR Text'), shortcut: '.txt', onSelect: () => void handleExportItem(item, 'txt', 'save_as') },
      ],
    },
    { type: 'sep' },
    { id: 'pin', label: item.isPinned ? t(lang, '取消置顶', 'Unpin') : t(lang, '置顶 / 取消置顶', 'Pin / Unpin'), onSelect: () => void handleTogglePin(item) },
    {
      id: 'desk-pin',
      label: t(lang, '贴图', 'Pin to Desktop'),
      disabled: !item.mediaPath,
      onSelect: () => {
        if (item.mediaPath) {
          safeInvoke('create_pin_window', { imagePath: item.mediaPath, x: null, y: null, width: 420, height: 300 });
        }
      },
    },
    ...(item.mediaPath
      ? [{ id: 'edit-img', label: t(lang, '编辑原图', 'Edit Image'), onSelect: () => void handleEditOriginalImage(item) }]
      : []),
    { id: 'ocr-translate', label: t(lang, 'OCR / 翻译', 'OCR / Translate'), onSelect: () => void handleSendToAi([item], false) },
    { id: 'ask-ai', label: t(lang, '问 AI', 'Ask AI'), onSelect: () => void handleSendToAi([item], true) },
    { type: 'sep' },
    { id: 'delete', label: t(lang, '删除', 'Delete'), shortcut: '⌫', danger: true, onSelect: () => void handleDelete(item) },
  ];

  return (
    <div
      className="sm-win"
      style={{
        display: 'flex',
        flexDirection: 'column',
        width: '100%',
        height: '100%',
        borderRadius: 'var(--sm-radius-window)',
        overflow: 'hidden',
      }}
    >
      {/* 44px Unified Single-Row Titlebar + Privacy Guard + Consistent Window Controls */}
      <div
        data-tauri-drag-region
        onMouseDown={handleTitlebarMouseDown}
        onDoubleClick={handleTitlebarDoubleClick}
        style={{
          height: 44,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          padding: '0 10px 0 14px',
          borderBottom: '1px solid var(--sm-border-subtle)',
          background: 'var(--sm-titlebar-bg)',
          flexShrink: 0,
        }}
      >
        <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8 }}>
          <WindowBrandBadge theme={theme} logo={logo} size={18} />
          <strong style={{ fontSize: 13.2, fontWeight: 600 }}>{t(lang, '超级剪贴板', 'Super Clipboard')}</strong>
          <span
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: 4,
              padding: '3px 7px',
              borderRadius: 999,
              background: 'color-mix(in srgb,var(--sm-status-success) 16%,transparent)',
              color: 'var(--sm-status-success)',
              fontSize: 10.6,
              fontWeight: 500,
            }}
          >
            <span style={{ width: 6, height: 6, borderRadius: '50%', background: 'var(--sm-status-success)' }} />
            {t(lang, '隐私保护', 'Privacy Guard')}
          </span>
          {windowPinned && expanded && (
            <span
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 4,
                padding: '3px 7px',
                borderRadius: 999,
                background: 'var(--sm-accent-soft)',
                color: 'var(--sm-accent-ink)',
                fontSize: 10.4,
                fontWeight: 600,
              }}
            >
              <SfIcon name="pin.fill" pt={9} />
              {t(lang, '已置顶', 'Pinned')}
            </span>
          )}
        </div>
        <div style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
          {checkedIds.length > 0 && (
            <button type="button" className="sm-primary-btn" onClick={() => handleSendToAi(items.filter((i) => checkedIds.includes(i.id)))}>
              <SfIcon name="sparkles" pt={11} /> {t(lang, `送入 AI (${checkedIds.length})`, `AI (${checkedIds.length})`)}
            </button>
          )}
          <DarkTooltip text={t(lang, '收起 / 展开预览栏 (Ctrl+I)', 'Toggle Preview Pane (Ctrl+I)')} align="right">
            <button
              type="button"
              aria-label={t(lang, '切换双栏预览', 'Toggle Split Preview')}
              className={`sm-tile-28-r7 ${expanded ? 'is-soft-active' : ''}`}
              onClick={toggleExpanded}
            >
              <SfIcon name="sidebar.right" pt={13} />
            </button>
          </DarkTooltip>
          <span className="sm-vdiv" />
          <button
            type="button"
            className="sm-tile-28-r7"
            aria-label={t(lang, '偏好设置', 'Settings')}
            onClick={() => safeInvoke('open_settings_window', { tab: 'clipboard' })}
          >
            <SfIcon name="gearshape" pt={13} />
          </button>
          <button
            type="button"
            className={`sm-tile-28-r7 ${windowPinned ? 'is-soft-active' : ''}`}
            aria-label={t(lang, '置顶窗口', 'Pin Window')}
            onClick={() => {
              const next = !windowPinned;
              setWindowPinned(next);
              if (isTauriRuntime()) getCurrentWindow().setAlwaysOnTop(next).catch(() => {});
              emitToast(next ? t(lang, '已置顶窗口', 'Window pinned') : t(lang, '已取消置顶', 'Window unpinned'));
            }}
          >
            <SfIcon name={windowPinned ? 'pin.fill' : 'pin'} pt={12.5} />
          </button>
          <span className="sm-vdiv" />
          <WindowCaptionControls lang={lang} />
        </div>
      </div>

      {/* Main Split Body */}
      <div style={{ flex: 1, display: 'flex', minHeight: 0, minWidth: 0 }}>
        {/* Left List Pane (fluid clamp(380px, 46%, 560px) in split, 100% in compact) */}
        <div
          data-testid="clipboard-list-pane"
          className="sm-clip-list-pane"
          style={{
            width: expanded ? 'clamp(380px, 46%, 560px)' : '100%',
            flexShrink: 0,
            display: 'flex',
            flexDirection: 'column',
            minHeight: 0,
            minWidth: 0,
            overflow: 'hidden',
            background: 'var(--sm-pane-bg)',
          }}
        >
          {/* Search (32px r=8.5) + 5 Solid Filter Tiles + Dual Sort + Select + Clear */}
          <div style={{ padding: '10px 10px 8px', borderBottom: '1px solid var(--sm-border-subtle)', display: 'flex', flexDirection: 'column', gap: 8 }}>
            <div style={{ height: 32, padding: '0 10px', borderRadius: 'var(--sm-radius-control-lg)', background: 'var(--sm-btn-sec-bg)', border: '1px solid var(--sm-border-card)', display: 'flex', alignItems: 'center', gap: 7, color: 'var(--sm-text-secondary)', fontSize: 12.6 }}>
              <SfIcon name="magnifyingglass" pt={12} />
              <input
                ref={searchInputRef}
                value={query}
                autoComplete="off"
                spellCheck={false}
                onMouseDown={() => {
                  if (isTauriRuntime()) getCurrentWindow().setFocus().catch(() => {});
                }}
                {...ime.compositionProps}
                onChange={(e) => setQuery(e.target.value)}
                placeholder={t(lang, '搜索剪贴板历史或图内 OCR 文字…', 'Search clipboard history or image OCR…')}
                style={{ flex: 1, border: 0, background: 'transparent', outline: 'none', color: 'var(--sm-text-primary)', fontSize: 12.6 }}
              />
            </div>

            <div style={{ display: 'flex', alignItems: 'center', flexWrap: 'nowrap', gap: 3, minWidth: 0 }}>
              {filterTabs.map((ft) => {
                const active = filter === ft.id;
                return (
                  <button
                    key={ft.id}
                    type="button"
                    data-sm-tip={t(lang, ft.zh, ft.en)}
                    aria-label={t(lang, ft.zh, ft.en)}
                    onClick={() => setFilter(ft.id)}
                    style={{
                      width: 24,
                      height: 24,
                      borderRadius: 6.5,
                      display: 'inline-flex',
                      alignItems: 'center',
                      justifyContent: 'center',
                      background: active ? 'var(--sm-accent)' : 'var(--sm-card-surface)',
                      color: active ? 'var(--sm-accent-fg)' : 'var(--sm-text-primary)',
                      border: active ? 0 : '1px solid var(--sm-border-card)',
                      flexShrink: 0,
                      cursor: 'pointer',
                    }}
                  >
                    <SfIcon name={ft.sfName} pt={11.5} />
                  </button>
                );
              })}
              <span className="sm-vdiv" style={{ margin: '0 1px', flexShrink: 0 }} />

              {/* Dual-State Sort Button + 242px Popover */}
              <span style={{ position: 'relative', display: 'inline-flex', flexShrink: 0 }}>
                <button
                  type="button"
                  data-sm-tip={isRecent ? t(lang, '按最近使用排序', 'Sort by Recently Used') : t(lang, '按加入时间排序', 'Sort by Time Added')}
                  onClick={() => setSortPopoverOpen((o) => !o)}
                  style={{
                    height: 24,
                    padding: '0 5.5px',
                    borderRadius: 6.5,
                    background: isRecent ? 'var(--sm-accent-soft)' : 'var(--sm-card-surface)',
                    border: isRecent ? '1px solid color-mix(in srgb,var(--sm-accent) 45%,transparent)' : '1px solid var(--sm-border-card)',
                    color: isRecent ? 'var(--sm-accent-ink)' : 'var(--sm-text-primary)',
                    fontSize: 10.6,
                    display: 'inline-flex',
                    alignItems: 'center',
                    gap: 3,
                    whiteSpace: 'nowrap',
                    cursor: 'pointer',
                  }}
                >
                  <SfIcon name={isRecent ? 'clock.arrow.circlepath' : 'clock'} pt={10.5} />
                  <span className="sm-clip-tb-label">{isRecent ? t(lang, '最近使用', 'Recent') : t(lang, '加入时间', 'Added')}</span>
                  <SfIcon name="chevron.down" pt={8} />
                </button>
                <CompactPopover open={sortPopoverOpen} onClose={() => setSortPopoverOpen(false)} width={242} align="left">
                  <div style={{ fontSize: 11.5, fontWeight: 600, color: 'var(--sm-text-secondary)', padding: '2px 6px 5px' }}>{t(lang, '排序方式', 'Sort Order')}</div>
                  <button
                    type="button"
                    className={`sm-pop-row ${!isRecent ? 'is-active' : ''}`}
                    onClick={() => { persistSortOrder('added_time'); setSortPopoverOpen(false); }}
                  >
                    <div style={{ display: 'flex', alignItems: 'flex-start', gap: 7 }}>
                      <span style={{ width: 16, paddingTop: 2, display: 'inline-flex', justifyContent: 'center' }}><SfIcon name="clock" pt={12} /></span>
                      <div>
                        <div style={{ fontWeight: !isRecent ? 600 : 500 }}>{t(lang, '按加入时间', 'By Time Added')}</div>
                        <div style={{ fontSize: 10, opacity: 0.85 }}>{t(lang, '按复制入库先后固定排列', 'Fixed order by time added')}</div>
                      </div>
                    </div>
                    {!isRecent && <SfIcon name="checkmark" pt={11} />}
                  </button>
                  <button
                    type="button"
                    className={`sm-pop-row ${isRecent ? 'is-active' : ''}`}
                    onClick={() => { persistSortOrder('recent_used'); setSortPopoverOpen(false); }}
                  >
                    <div style={{ display: 'flex', alignItems: 'flex-start', gap: 7 }}>
                      <span style={{ width: 16, paddingTop: 2, display: 'inline-flex', justifyContent: 'center' }}><SfIcon name="clock.arrow.circlepath" pt={12} /></span>
                      <div>
                        <div style={{ fontWeight: isRecent ? 600 : 500 }}>{t(lang, '按最近使用', 'By Recently Used')}</div>
                        <div style={{ fontSize: 10, opacity: 0.85 }}>{t(lang, '单击条目实时置顶到第一位', 'Moves clicked item to top live')}</div>
                      </div>
                    </div>
                    {isRecent && <SfIcon name="checkmark" pt={11} />}
                  </button>
                </CompactPopover>
              </span>

              <div style={{ flex: 1 }} />

              <button
                type="button"
                data-sm-tip={checkedIds.length > 0 ? t(lang, `删除已勾选的 ${checkedIds.length} 条记录`, `Delete ${checkedIds.length} selected`) : t(lang, '多选清空', 'Select to Clear')}
                onClick={() => {
                  if (checkedIds.length > 0) {
                    void handleDeleteChecked();
                  } else {
                    setMultiSelectMode((v) => !v);
                  }
                }}
                style={{
                  height: 24,
                  padding: '0 6px',
                  borderRadius: 6.5,
                  background: checkedIds.length > 0 ? 'var(--sm-accent)' : multiSelectMode ? 'var(--sm-accent-soft)' : 'var(--sm-card-surface)',
                  border: checkedIds.length > 0 ? '0.9px solid transparent' : '0.9px solid var(--sm-border-strong)',
                  color: checkedIds.length > 0 ? 'var(--sm-accent-fg)' : multiSelectMode ? 'var(--sm-accent-ink)' : 'var(--sm-text-primary)',
                  fontSize: 10.6,
                  fontWeight: 500,
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: 3,
                  whiteSpace: 'nowrap',
                  flexShrink: 0,
                  cursor: 'pointer',
                }}
              >
                <SfIcon name="checkmark.square" pt={10.5} />
                <span className="sm-clip-tb-label">
                  {checkedIds.length > 0
                    ? t(lang, `多选清空 (${checkedIds.length})`, `Select (${checkedIds.length})`)
                    : t(lang, '多选清空', 'Select')}
                </span>
                {checkedIds.length > 0 && <span className="sm-clip-tb-count">({checkedIds.length})</span>}
              </button>

              {/* 268px Two-Tier ClearAll Popover */}
              <span style={{ position: 'relative', display: 'inline-flex', flexShrink: 0 }}>
                <button
                  type="button"
                  data-sm-tip={t(lang, '一键清空剪贴板历史', 'Clear Clipboard History')}
                  onClick={() => setClearPopoverOpen((o) => !o)}
                  style={{
                    height: 24,
                    padding: '0 6px',
                    borderRadius: 6.5,
                    background: 'var(--sm-card-surface)',
                    border: '0.9px solid color-mix(in srgb,var(--sm-status-danger) 42%,transparent)',
                    color: 'var(--sm-status-danger)',
                    fontSize: 10.6,
                    fontWeight: 500,
                    display: 'inline-flex',
                    alignItems: 'center',
                    gap: 3,
                    whiteSpace: 'nowrap',
                    flexShrink: 0,
                    cursor: 'pointer',
                  }}
                >
                  <SfIcon name="trash" pt={10.5} /> <span className="sm-clip-tb-label">{t(lang, '一键清空', 'Clear')}</span>
                </button>
                <CompactPopover open={clearPopoverOpen} onClose={() => setClearPopoverOpen(false)} width={268} align="right" style={{ padding: 12 }}>
                  <strong style={{ fontSize: 12 }}>{t(lang, '清空剪贴板历史', 'Clear Clipboard History')}</strong>
                  <p style={{ margin: '5px 0 8px', fontSize: 11, color: 'var(--sm-text-secondary)', lineHeight: 1.45 }}>
                    {t(lang, '置顶收藏记录默认免受普通清理影响，同步清理磁盘截图缓存。', 'Pinned items are protected by default. Cached screenshot files are pruned too.')}
                  </p>
                  <div className="sm-hdiv" style={{ marginBottom: 8 }} />
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                    <button
                      type="button"
                      className="sm-secondary-btn"
                      style={{ height: 'auto', padding: '6px 10px', flexDirection: 'column', alignItems: 'flex-start', gap: 1 }}
                      onClick={async () => {
                        await safeInvoke('clear_unpinned_clipboard');
                        setClearPopoverOpen(false);
                        refresh();
                        emitToast(t(lang, '已清空未置顶记录', 'Cleared unpinned items'));
                      }}
                    >
                      <span style={{ fontSize: 11.6, fontWeight: 600 }}>{t(lang, '清空未置顶记录（保留收藏）', 'Clear Unpinned (Keep Pinned)')}</span>
                      <span style={{ fontSize: 10, color: 'var(--sm-text-secondary)' }}>{t(lang, '推荐 · 保留你固定置顶的常用片段', 'Recommended · Keeps your pinned favorites')}</span>
                    </button>
                    <button
                      type="button"
                      className="sm-secondary-btn is-danger"
                      style={{ height: 'auto', padding: '6px 10px', flexDirection: 'column', alignItems: 'flex-start', gap: 1 }}
                      onClick={async () => {
                        await safeInvoke('clear_all_clipboard');
                        setClearPopoverOpen(false);
                        setCheckedIds([]);
                        refresh();
                        emitToast(t(lang, '已彻底清空全部记录（含置顶）', 'Erased all clipboard history'));
                      }}
                    >
                      <span style={{ fontSize: 11.6, fontWeight: 600 }}>{t(lang, '彻底清空全部（含置顶）', 'Erase All History (Including Pinned)')}</span>
                      <span style={{ fontSize: 10, opacity: 0.85 }}>{t(lang, '不可撤销 · 删除全部历史记录与缓存图', 'Cannot be undone · Removes all items & caches')}</span>
                    </button>
                  </div>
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
            <div style={{ flex: 1, overflowY: 'auto', padding: '8px 10px', display: 'flex', flexDirection: 'column', gap: 4 }}>
              {items.map((item, idx) => {
                const thumbSrc = item.thumbPath && isTauriRuntime() ? convertFileSrc(item.thumbPath) : null;
                const appIconSrc = getAppIconUrl(item);
                const isSelected = selectedId === item.id;
                const isChecked = checkedIds.includes(item.id);
                const hasAnyMultiSelection = multiSelectMode || checkedIds.length > 0;
                const hasOcr = Boolean(item.ocrText);
                const ocrHit = Boolean(query.trim() && item.ocrText && item.ocrText.toLowerCase().includes(query.trim().toLowerCase()));
                const rowFlash = flashBadge?.id === item.id ? flashBadge.mode : null;
                return (
                  <div
                    key={item.id}
                    className={`sm-clip-row${isSelected ? ' is-selected' : ''}`}
                    ref={(el) => {
                      itemRowRefs.current[item.id] = el;
                    }}
                    onClick={() => {
                      setSelectedId(item.id);
                      if (singleClickPaste && isTauriRuntime()) {
                        const now = Date.now();
                        const prev = lastSingleClickPasteRef.current;
                        if (prev.id === item.id && now - prev.at < 350) return;
                        lastSingleClickPasteRef.current = { id: item.id, at: now };
                        void handlePasteItem(item, false);
                      }
                    }}
                    onDoubleClick={() => {
                      if (!expanded) {
                        toggleExpanded();
                        return;
                      }
                      const now = Date.now();
                      const prev = lastSingleClickPasteRef.current;
                      if (singleClickPaste && prev.id === item.id && now - prev.at < 450) return;
                      void handlePasteItem(item);
                    }}
                    onContextMenu={(e) => {
                      e.preventDefault();
                      setSelectedId(item.id);
                      setMenuState({ x: e.clientX, y: e.clientY, item });
                    }}
                    style={{
                      height: 48,
                      minHeight: 48,
                      maxHeight: 48,
                      boxSizing: 'border-box',
                      flexShrink: 0,
                      padding: '0 9px',
                      borderRadius: 9,
                      border: isSelected ? '1.2px solid color-mix(in srgb,var(--sm-accent) 60%,transparent)' : '0.85px solid var(--sm-border-subtle)',
                      background: isSelected ? 'var(--sm-accent-soft)' : 'var(--sm-card-surface)',
                      cursor: 'pointer',
                      display: 'flex',
                      alignItems: 'center',
                      gap: 8,
                    }}
                  >
                    <div
                      className={`sm-clip-check-slot${hasAnyMultiSelection || isChecked ? ' is-visible' : ''}`}
                      onClick={(e) => e.stopPropagation()}
                    >
                      <button
                        type="button"
                        aria-label={t(lang, '选择剪贴板条目', 'Select clipboard item')}
                        aria-pressed={isChecked}
                        data-sm-tip={isChecked ? t(lang, '取消勾选', 'Deselect item') : t(lang, '勾选用于批量清理或多选送入 AI', 'Select for batch delete or Send to AI')}
                        onClick={(e) => {
                          e.stopPropagation();
                          setCheckedIds((prev) => {
                            const next = prev.includes(item.id)
                              ? prev.filter((id) => id !== item.id)
                              : [...prev, item.id];
                            if (next.length === 0) setMultiSelectMode(false);
                            return next;
                          });
                        }}
                        style={{
                          width: 18,
                          height: 18,
                          padding: 0,
                          border: 0,
                          background: 'transparent',
                          color: isChecked ? 'var(--sm-accent-ink)' : 'var(--sm-text-secondary)',
                          display: 'inline-flex',
                          alignItems: 'center',
                          justifyContent: 'center',
                          cursor: 'pointer',
                        }}
                      >
                        <SfIcon name={isChecked ? 'checkmark.square.fill' : 'square'} pt={12.5} />
                      </button>
                    </div>
                    <span style={{ width: 20, height: 20, borderRadius: 4.5, background: 'var(--sm-control-fill)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', flexShrink: 0, overflow: 'hidden' }}>
                      {appIconSrc ? (
                        <img src={appIconSrc} alt={item.sourceAppName} style={{ width: 16, height: 16, objectFit: 'contain' }} />
                      ) : (
                        <SfIcon name={item.contentType === 'image' ? 'photo' : item.contentType === 'code' ? 'chevron.left.forwardslash.chevron.right' : 'doc.plaintext'} pt={11} />
                      )}
                    </span>
                    {thumbSrc && (
                      <img src={thumbSrc} alt="thumb" style={{ width: 44, height: 28, objectFit: 'cover', borderRadius: 5, border: '0.7px solid var(--sm-border-card)', flexShrink: 0 }} />
                    )}
                    <div style={{ flex: 1, minWidth: 0 }}>
                      <div style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                        <span style={{ fontSize: 12.2, fontWeight: 500, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis', fontFamily: item.contentType === 'code' ? 'var(--font-mono)' : 'inherit' }}>
                          {item.textContent || item.ocrText || item.metaSummary || `[${item.contentType}]`}
                        </span>
                        {ocrHit ? (
                          <span style={{ padding: '1.5px 5.5px', borderRadius: 999, background: 'var(--sm-accent)', color: 'var(--sm-accent-fg)', fontSize: 9.2, fontWeight: 600, flexShrink: 0 }}>
                            {t(lang, 'OCR 命中', 'OCR Hit')}
                          </span>
                        ) : hasOcr ? (
                          <span style={{ padding: '1.5px 5px', borderRadius: 999, background: 'var(--sm-accent-soft)', color: 'var(--sm-accent-ink)', fontSize: 9.2, fontWeight: 600, flexShrink: 0 }}>
                            OCR
                          </span>
                        ) : null}
                      </div>
                      <div style={{ fontSize: 10.2, color: 'var(--sm-text-secondary)', marginTop: 2, display: 'flex', alignItems: 'center', gap: 4, minWidth: 0, overflow: 'hidden', whiteSpace: 'nowrap' }}>
                        <span style={{ fontSize: 10.4, fontWeight: 500, flexShrink: 0 }}>{item.sourceAppName || 'System'}</span>
                        <span className="tabular" style={{ fontFamily: 'var(--font-mono)', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap', minWidth: 0 }}>· {item.metaSummary || item.contentType}</span>
                        {item.copyCount > 1 && (
                          <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 10, fontWeight: 600, color: 'var(--sm-accent-ink)', flexShrink: 0 }}>
                            ×{item.copyCount}
                          </span>
                        )}
                      </div>
                    </div>
                    {rowFlash ? (
                      <span
                        style={{
                          padding: '3px 7px',
                          borderRadius: 999,
                          background: 'color-mix(in srgb,var(--sm-status-success) 13%,transparent)',
                          color: 'var(--sm-status-success)',
                          fontSize: 10.5,
                          fontWeight: 600,
                          display: 'inline-flex',
                          alignItems: 'center',
                          gap: 3,
                          flexShrink: 0,
                        }}
                      >
                        <SfIcon name="checkmark" pt={9.5} />
                        {rowFlash === 'pasted' ? t(lang, '已粘贴', 'Pasted') : t(lang, '已复制', 'Copied')}
                      </span>
                    ) : (
                      <div style={{ display: 'inline-flex', alignItems: 'center', gap: 4, flexShrink: 0 }}>
                        <button
                          type="button"
                          className={`sm-clip-pin-btn${item.isPinned ? ' is-pinned' : ''}`}
                          aria-label={item.isPinned ? t(lang, '取消置顶收藏', 'Unpin item') : t(lang, '置顶收藏', 'Pin item')}
                          data-sm-tip={item.isPinned ? t(lang, '取消置顶收藏', 'Unpin item') : t(lang, '置顶收藏（免受自动清理）', 'Pin item (exempt from auto-cleanup)')}
                          onClick={(e) => {
                            e.stopPropagation();
                            void handleTogglePin(item);
                          }}
                        >
                          <SfIcon name={item.isPinned ? 'pin.fill' : 'pin'} pt={10.5} />
                        </button>
                        {idx < 9 && (
                          <span className="tabular" style={{ padding: '2px 5px', borderRadius: 4.5, background: 'var(--sm-control-fill)', fontFamily: 'var(--font-mono)', fontSize: 10, color: 'var(--sm-text-secondary)', flexShrink: 0 }}>
                            Alt+{idx + 1}
                          </span>
                        )}
                      </div>
                    )}
                  </div>
                );
              })}
            </div>
          )}

          {/* 36px Footer (switches cleanly to Multi-Select AI CTA when items are checked) */}
          <div style={{ height: 36, padding: '0 12px', borderTop: '1px solid var(--sm-border-subtle)', display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexShrink: 0 }}>
            <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8 }}>
              <button
                type="button"
                onClick={() => {
                  const allChecked = checkedIds.length === items.length && items.length > 0;
                  setCheckedIds(allChecked ? [] : items.map((i) => i.id));
                  setMultiSelectMode(!allChecked);
                }}
                style={{ border: 0, background: 'none', display: 'inline-flex', alignItems: 'center', gap: 4, fontSize: 11.2, color: 'var(--sm-text-primary)', cursor: 'pointer', padding: 0 }}
              >
                <SfIcon name={checkedIds.length === items.length && items.length > 0 ? 'checkmark.square.fill' : 'square'} pt={11.5} /> {t(lang, '全选', 'Select All')}
              </button>
              <span className="tabular" style={{ fontSize: 10.8, color: 'var(--sm-text-secondary)' }}>
                {checkedIds.length > 0
                  ? t(lang, `已勾选 ${checkedIds.length} / ${items.length}`, `${checkedIds.length} / ${items.length} selected`)
                  : t(lang, `共 ${items.length} 条`, `${items.length} items`)}
              </span>
            </div>
            {checkedIds.length > 0 ? (
              <button
                type="button"
                className="sm-primary-btn"
                style={{ height: 24, padding: '0 9px', borderRadius: 6, fontSize: 11 }}
                onClick={() => handleSendToAi(items.filter((i) => checkedIds.includes(i.id)))}
              >
                <SfIcon name="sparkles" pt={10.5} /> {t(lang, `多选送入 AI (${checkedIds.length})`, `Send ${checkedIds.length} to AI`)}
              </button>
            ) : (
              <span style={{ fontSize: 10.5, color: 'var(--sm-text-secondary)' }}>
                {expanded ? t(lang, '单击直贴 · Ctrl+I 收起', 'Click Paste · Ctrl+I Collapse') : t(lang, '单击直贴 · 双击详情 · Ctrl+I 展开', 'Click Paste · Double-Click · Ctrl+I')}
              </span>
            )}
          </div>
        </div>

        {/* Right Detail Pane (960px Split — flush 1px hairline border) */}
        {expanded && (
          <div style={{ flex: 1, minWidth: 0, borderLeft: '1px solid var(--sm-border-subtle)', display: 'flex', flexDirection: 'column', background: 'var(--sm-pane-bg)' }}>
            {/* 40px Detail Header */}
            <div style={{ height: 40, padding: '0 12px', borderBottom: '1px solid var(--sm-border-subtle)', display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8 }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: 7, minWidth: 0 }}>
                <span style={{ width: 18, height: 18, borderRadius: 4, background: 'var(--sm-control-fill)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', flexShrink: 0, overflow: 'hidden' }}>
                  {getAppIconUrl(selected) ? (
                    <img src={getAppIconUrl(selected)!} alt={selected?.sourceAppName || ''} style={{ width: 15, height: 15, objectFit: 'contain' }} />
                  ) : (
                    <SfIcon name="macwindow" pt={10.5} />
                  )}
                </span>
                <strong style={{ fontSize: 12.2, fontWeight: 600, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                  {selected?.sourceAppName || 'ScreenMind'}
                </strong>
                {selected && (
                  <span style={{ padding: '2px 6px', borderRadius: 999, background: 'var(--sm-control-fill)', color: 'var(--sm-text-secondary)', fontSize: 10.2, fontWeight: 500 }}>
                    {selected.contentType}
                  </span>
                )}
              </div>
              <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                <div style={{ display: 'inline-flex', gap: 2, padding: 2, borderRadius: 7, background: 'var(--sm-control-fill)' }}>
                  <button
                    type="button"
                    onClick={() => setDetailTab('image')}
                    style={{
                      height: 22,
                      padding: '0 9px',
                      borderRadius: 5.5,
                      border: 0,
                      fontSize: 10.8,
                      fontWeight: detailTab === 'image' ? 600 : 500,
                      background: detailTab === 'image' ? 'var(--sm-control-active)' : 'transparent',
                      color: detailTab === 'image' ? 'var(--sm-text-primary)' : 'var(--sm-text-secondary)',
                      cursor: 'pointer',
                    }}
                  >
                    {t(lang, '原图', 'Image')}
                  </button>
                  <button
                    type="button"
                    onClick={() => setDetailTab('ocr')}
                    style={{
                      height: 22,
                      padding: '0 9px',
                      borderRadius: 5.5,
                      border: 0,
                      fontSize: 10.8,
                      fontWeight: detailTab === 'ocr' ? 600 : 500,
                      background: detailTab === 'ocr' ? 'var(--sm-control-active)' : 'transparent',
                      color: detailTab === 'ocr' ? 'var(--sm-text-primary)' : 'var(--sm-text-secondary)',
                      cursor: 'pointer',
                    }}
                  >
                    {t(lang, '图内 OCR 文字', 'OCR Text')}
                  </button>
                </div>
                <span style={{ position: 'relative', display: 'inline-flex' }}>
                  <button type="button" className="sm-btn-24" data-sm-tip={t(lang, '导出', 'Export')} aria-label={t(lang, '导出', 'Export')} onClick={() => setExportOpen((o) => !o)}>
                    <SfIcon name="square.and.arrow.down" pt={11.8} />
                  </button>
                  <UnifiedExportPopover
                    open={exportOpen}
                    lang={lang}
                    defaultDir={defaultExportDir}
                    formats={
                      selected?.mediaPath
                        ? [
                            { id: 'png', icon: 'photo', sfIcon: 'photo', label: t(lang, '无损原图', 'Original PNG'), ext: '.png' },
                            { id: 'jpg', icon: 'photo', sfIcon: 'photo.stack', label: t(lang, '压缩图', 'Compressed JPG'), ext: '.jpg' },
                            { id: 'md', icon: 'text', sfIcon: 'doc.text', label: 'OCR Markdown', ext: '.md' },
                            { id: 'txt', icon: 'text', sfIcon: 'doc.plaintext', label: t(lang, '纯文本', 'Plain Text'), ext: '.txt' },
                          ]
                        : [
                            { id: 'md', icon: 'text', sfIcon: 'doc.text', label: 'Markdown', ext: '.md' },
                            { id: 'txt', icon: 'text', sfIcon: 'doc.plaintext', label: t(lang, '纯文本', 'Plain Text'), ext: '.txt' },
                          ]
                    }
                    onClose={() => setExportOpen(false)}
                    onExport={(fmt, mode) => {
                      if (selected) void handleExportItem(selected, fmt, mode);
                    }}
                  />
                </span>
                {selected && (
                  <>
                    <button type="button" className={`sm-btn-24 ${selected.isPinned ? 'is-active' : ''}`} onClick={() => handleTogglePin(selected)}>
                      <SfIcon name="pin" pt={11.8} />
                    </button>
                    <button type="button" className="sm-btn-24" style={{ color: 'var(--sm-status-danger)' }} onClick={() => handleDelete(selected)}>
                      <SfIcon name="trash" pt={11.8} />
                    </button>
                  </>
                )}
              </div>
            </div>

            {/* Preview Sheet + Fixed 4-Row Metadata Card (with 14×14 source app icon) */}
            <div style={{ flex: 1, padding: 12, display: 'flex', flexDirection: 'column', gap: 10, minHeight: 0 }}>
              <div className="sm-read-sheet" style={{ flex: 1, display: 'flex', flexDirection: 'column', overflow: 'hidden', minHeight: 140 }}>
                {!selected ? (
                  <div style={{ padding: 14, color: 'var(--sm-text-tertiary)', fontSize: 12.2 }}>
                    {t(lang, '选择左侧任意剪贴板记录以预览详情与图内 OCR。', 'Select an item on the left to inspect content and offline OCR.')}
                  </div>
                ) : detailTab === 'image' && selectedImgUrl ? (
                  <>
                    <div
                      onClick={() => setLightboxOpen(true)}
                      style={{ flex: 1, background: 'color-mix(in srgb,var(--sm-code-bg) 65%,transparent)', display: 'flex', alignItems: 'center', justifyContent: 'center', position: 'relative', overflow: 'hidden', cursor: 'zoom-in' }}
                    >
                      <img src={selectedImgUrl} alt="preview" style={{ maxWidth: '100%', maxHeight: '100%', objectFit: 'contain' }} />
                      <div style={{ position: 'absolute', right: 10, bottom: 10, display: 'inline-flex', gap: 6 }}>
                        <button
                          type="button"
                          onClick={(e) => {
                            e.stopPropagation();
                            if (selected) void handleEditOriginalImage(selected);
                          }}
                          style={{ border: '1px solid var(--sm-border-card)', display: 'inline-flex', alignItems: 'center', gap: 4, padding: '4px 8px', borderRadius: 999, background: 'var(--sm-card-surface)', color: 'var(--sm-text-primary)', fontSize: 10.5, fontWeight: 500, cursor: 'pointer' }}
                        >
                          <SfIcon name="pencil" pt={10} /> {t(lang, '编辑原图', 'Edit Image')}
                        </button>
                        <button
                          type="button"
                          onClick={(e) => { e.stopPropagation(); setLightboxOpen(true); }}
                          style={{ border: 0, display: 'inline-flex', alignItems: 'center', gap: 4, padding: '4px 8px', borderRadius: 999, background: 'color-mix(in srgb,var(--sm-accent) 92%,transparent)', color: 'var(--sm-accent-fg)', fontSize: 10.5, fontWeight: 500, cursor: 'pointer' }}
                        >
                          <SfIcon name="magnifyingglass" pt={10} /> {t(lang, '点击放大预览', 'Click to Preview')}
                        </button>
                      </div>
                    </div>
                    {selected.ocrText && (
                      <>
                        <div className="sm-hdiv" />
                        <div style={{ padding: '8px 12px', background: 'var(--sm-read-footer-bg)', display: 'flex', alignItems: 'center', justifyContent: 'space-between', fontSize: 11.2 }}>
                          <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6, color: 'var(--sm-read-text2)', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                            <span style={{ color: 'var(--sm-read-accent)', display: 'inline-flex' }}><SfIcon name="text.viewfinder" pt={11.5} /></span>
                            {selected.ocrText}
                          </span>
                          <button type="button" onClick={() => setDetailTab('ocr')} style={{ border: 0, background: 'none', color: 'var(--sm-read-accent)', fontWeight: 600, fontSize: 11.2, cursor: 'pointer', flexShrink: 0 }}>
                            {t(lang, '查看完整 OCR', 'View Full OCR')}
                          </button>
                        </div>
                      </>
                    )}
                  </>
                ) : (
                  <div style={{ flex: 1, padding: 12, display: 'flex', flexDirection: 'column', justifyContent: 'space-between', overflowY: 'auto' }}>
                    <div style={{ fontSize: 12.8, lineHeight: 1.6, whiteSpace: 'pre-wrap' }}>
                      {detailTab === 'ocr'
                        ? selected.ocrText || t(lang, '该条目暂无图内 OCR 文本。', 'No OCR text indexed for this item.')
                        : selected.textContent || selected.ocrText || selected.metaSummary}
                    </div>
                    {detailTab === 'ocr' && selected.ocrText && (
                      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', paddingTop: 8, borderTop: '1px solid var(--sm-border-subtle)', fontSize: 11, color: 'var(--sm-read-text2)' }}>
                        <span>{t(lang, '离线 OCR 识别结果 · 支持自由划选', 'Offline OCR · Selectable')}</span>
                        <button
                          type="button"
                          className="sm-primary-btn"
                          style={{ height: 24, padding: '0 9px', borderRadius: 6, fontSize: 11 }}
                          onClick={() => {
                            safeInvoke('write_text_to_clipboard', { text: selected.ocrText || '' });
                            emitToast(t(lang, '已复制 OCR 全文', 'Copied OCR text'));
                          }}
                        >
                          <CustomIcon name="copy_squares" size={12} /> {t(lang, '复制 OCR 全文', 'Copy OCR')}
                        </button>
                      </div>
                    )}
                  </div>
                )}
              </div>

              {/* Fixed 4-Row Metadata Card with 14×14 App Icon */}
              <div className="sm-card" style={{ padding: '8px 12px', display: 'flex', flexDirection: 'column', gap: 6, fontSize: 11.4, flexShrink: 0 }}>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                  <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '应用', 'Application')}</span>
                  <span style={{ display: 'inline-flex', alignItems: 'center', gap: 5 }}>
                    <span style={{ width: 14, height: 14, borderRadius: 3, background: 'var(--sm-control-fill)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', overflow: 'hidden' }}>
                      {getAppIconUrl(selected) ? (
                        <img src={getAppIconUrl(selected)!} alt={selected?.sourceAppName || ''} style={{ width: 13, height: 13, objectFit: 'contain' }} />
                      ) : (
                        <SfIcon name="macwindow" pt={9.5} />
                      )}
                    </span>
                    <span style={{ fontWeight: 500 }}>{selected?.sourceAppName || '—'}</span>
                    {selected && <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 11, color: 'var(--sm-text-secondary)' }}>· {selected.metaSummary || selected.contentType}</span>}
                  </span>
                </div>
                <div className="sm-hdiv" />
                <div style={{ display: 'flex', justifyContent: 'space-between' }}>
                  <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '首次复制时间', 'First Copied')}</span>
                  <span className="tabular" style={{ fontFamily: 'var(--font-mono)' }}>{selected ? formatTs(selected.createdAt) : '—'}</span>
                </div>
                <div className="sm-hdiv" />
                <div style={{ display: 'flex', justifyContent: 'space-between' }}>
                  <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '上次复制时间', 'Last Copied')}</span>
                  <span className="tabular" style={{ fontFamily: 'var(--font-mono)' }}>{selected ? formatTs(selected.lastUsedAt) : '—'}</span>
                </div>
                <div className="sm-hdiv" />
                <div style={{ display: 'flex', justifyContent: 'space-between' }}>
                  <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '复制次数', 'Copy Count')}</span>
                  <span className="tabular" style={{ fontSize: 11.5, fontWeight: 600, color: 'var(--sm-accent-ink)' }}>
                    {selected ? t(lang, `${selected.copyCount} 次`, `${selected.copyCount}x`) : '—'}
                  </span>
                </div>
              </div>
            </div>

            {/* 42px Bottom Action Bar */}
            <div style={{ height: 42, padding: '0 12px', borderTop: '1px solid var(--sm-border-subtle)', display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 6, flexShrink: 0 }}>
              <div style={{ display: 'flex', gap: 5 }}>
                <button
                  type="button"
                  className="sm-secondary-btn"
                  style={{ height: 26, padding: '0 8px', fontSize: 11, borderColor: 'var(--sm-border-card)' }}
                  disabled={!selected?.mediaPath}
                  onClick={() => selected?.mediaPath && safeInvoke('create_pin_window', { imagePath: selected.mediaPath, x: null, y: null, width: 420, height: 300 })}
                >
                  <SfIcon name="pin" pt={10.5} /> {t(lang, '贴图', 'Pin')}
                </button>
                <button
                  type="button"
                  className="sm-secondary-btn"
                  style={{ height: 26, padding: '0 8px', fontSize: 11, borderColor: 'var(--sm-border-card)' }}
                  disabled={!selected}
                  onClick={() => selected && handleSendToAi([selected], false)}
                >
                  <SfIcon name="character.book.closed" pt={10.5} /> {t(lang, 'OCR / 翻译', 'OCR / Translate')}
                </button>
                <button
                  type="button"
                  className="sm-secondary-btn"
                  style={{ height: 26, padding: '0 8px', fontSize: 11, borderColor: 'var(--sm-border-card)' }}
                  disabled={!selected}
                  onClick={() => selected && handlePasteItem(selected, true)}
                >
                  <SfIcon name="textformat" pt={10.5} /> {t(lang, '纯文本', 'Plain Text')}
                </button>
                <button
                  type="button"
                  className="sm-secondary-btn"
                  style={{ height: 26, padding: '0 8px', fontSize: 11, borderColor: 'var(--sm-border-card)' }}
                  disabled={!selected}
                  onClick={() => selected && handleSendToAi([selected], true)}
                >
                  <SfIcon name="sparkles" pt={10.5} /> {t(lang, '送入 AI', 'Send AI')}
                </button>
              </div>
              <button
                type="button"
                className="sm-primary-btn"
                style={{ height: 26, padding: '0 11px', fontSize: 11.5 }}
                disabled={!selected}
                onClick={() => selected && handlePasteItem(selected)}
              >
                <SfIcon name="return" pt={10.5} /> {t(lang, '直接粘贴', 'Direct Paste')}
              </button>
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

      <ImagePreviewLightbox
        open={lightboxOpen && Boolean(selectedImgUrl)}
        src={selectedImgUrl}
        title={selected?.sourceAppName || t(lang, '剪贴板图片预览', 'Clipboard Image Preview')}
        dimensions={selected?.metaSummary || undefined}
        lang={lang}
        theme={theme}
        logo={logo}
        onClose={() => setLightboxOpen(false)}
        onCopy={() => {
          if (selected) void handleCopyItem(selected, false);
        }}
      />
    </div>
  );
};
