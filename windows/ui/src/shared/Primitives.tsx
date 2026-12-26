import React, { useEffect, useRef, useState } from 'react';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { SfIcon, SmIcon, type SmIconName } from './Icons';
import { t } from './i18n';
import { isTauriRuntime } from './tauriBridge';
import type { AppLanguageId } from './types';

/* ==========================================================================
   Global ToastHUD Bus (bottom +72px floating capsule)
   ========================================================================== */

type ToastListener = (msg: string) => void;
const toastListeners = new Set<ToastListener>();

export function emitToast(message: string) {
  for (const fn of toastListeners) fn(message);
}

export const ToastHUD: React.FC<{
  message?: string | null;
  icon?: SmIconName;
}> = ({ message: propMessage, icon = 'check' }) => {
  const [busMessage, setBusMessage] = useState<string | null>(null);

  useEffect(() => {
    let timer: ReturnType<typeof setTimeout> | undefined;
    const handler: ToastListener = (msg) => {
      setBusMessage(msg);
      if (timer) clearTimeout(timer);
      timer = setTimeout(() => setBusMessage(null), 2000);
    };
    toastListeners.add(handler);
    return () => {
      toastListeners.delete(handler);
      if (timer) clearTimeout(timer);
    };
  }, []);

  const text = propMessage ?? busMessage;
  if (!text) return null;

  return (
    <div
      role="status"
      aria-live="polite"
      style={{
        position: 'fixed',
        bottom: 72,
        left: '50%',
        transform: 'translateX(-50%)',
        zIndex: 9999,
        pointerEvents: 'none',
      }}
    >
      <div className="sm-toast">
        <span style={{ color: 'var(--sm-accent-ink)', display: 'inline-flex' }}>
          {icon === 'check' ? <SfIcon name="checkmark.circle.fill" pt={12.5} /> : <SmIcon name={icon} size={13} />}
        </span>
        <span>{text}</span>
      </div>
    </div>
  );
};

/* ==========================================================================
   DarkTooltip (charcoal rgba(26,26,30,0.94), r=7px, 120ms hover delay)
   ========================================================================== */

export const DarkTooltip: React.FC<{
  text: string;
  children: React.ReactNode;
  placement?: 'top' | 'bottom';
  align?: 'center' | 'right';
}> = ({ text, children, placement = 'bottom', align = 'center' }) => {
  const [open, setOpen] = useState(false);
  const timerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const show = () => {
    if (timerRef.current) clearTimeout(timerRef.current);
    timerRef.current = setTimeout(() => setOpen(true), 120);
  };
  const hide = () => {
    if (timerRef.current) clearTimeout(timerRef.current);
    setOpen(false);
  };

  useEffect(() => () => { if (timerRef.current) clearTimeout(timerRef.current); }, []);

  return (
    <span
      style={{ position: 'relative', display: 'inline-flex' }}
      onMouseEnter={show}
      onMouseLeave={hide}
      onFocus={show}
      onBlur={hide}
    >
      {children}
      {open && text && (
        <span
          role="tooltip"
          className="sm-tooltip"
          style={{
            position: 'absolute',
            zIndex: 400,
            ...(placement === 'top' ? { bottom: 'calc(100% + 6px)' } : { top: 'calc(100% + 6px)' }),
            ...(align === 'right'
              ? { right: 0 }
              : { left: '50%', transform: 'translateX(-50%)' }),
          }}
        >
          {text}
        </span>
      )}
    </span>
  );
};

/* ==========================================================================
   CompactPopover (10px outer radius, 6px anchor gap, 10px edge clamp)
   ========================================================================== */

export const CompactPopover: React.FC<{
  open: boolean;
  onClose?: () => void;
  width?: number;
  align?: 'left' | 'right';
  placement?: 'bottom' | 'top';
  children: React.ReactNode;
  style?: React.CSSProperties;
}> = ({ open, onClose, width, align = 'right', placement = 'bottom', children, style }) => {
  const ref = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!open || !onClose) return;
    const onDown = (e: MouseEvent) => {
      if (ref.current && !ref.current.contains(e.target as Node)) {
        onClose();
      }
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose();
    };
    window.addEventListener('mousedown', onDown);
    window.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('mousedown', onDown);
      window.removeEventListener('keydown', onKey);
    };
  }, [open, onClose]);

  if (!open) return null;

  return (
    <div
      ref={ref}
      className="sm-popover"
      style={{
        position: 'absolute',
        zIndex: 300,
        width,
        maxWidth: 'calc(100vw - 20px)',
        ...(placement === 'top' ? { bottom: 'calc(100% + 6px)' } : { top: 'calc(100% + 6px)' }),
        ...(align === 'right' ? { right: 0 } : { left: 0 }),
        ...style,
      }}
    >
      {children}
    </div>
  );
};

/* ==========================================================================
   UnifiedExportPopover (218px Scheme-3 Quick Save | Save As… + format rows)
   ========================================================================== */

export interface ExportFormatOption {
  id: string;
  label: string;
  ext: string;
  icon: SmIconName;
  sfIcon?: string;
}

export const UnifiedExportPopover: React.FC<{
  open: boolean;
  lang: AppLanguageId;
  defaultDir: string;
  formats?: ExportFormatOption[];
  initialMode?: 'quick' | 'save_as';
  onExport: (formatId: string, mode: 'quick' | 'save_as') => void;
  onClose: () => void;
  align?: 'left' | 'right';
  placement?: 'bottom' | 'top';
}> = ({
  open,
  lang,
  defaultDir,
  formats,
  initialMode = 'quick',
  onExport,
  onClose,
  align = 'right',
  placement = 'bottom',
}) => {
  const [mode, setMode] = useState<'quick' | 'save_as'>(initialMode);
  const list: ExportFormatOption[] = formats ?? [
    { id: 'png', label: t(lang, '无损原图', 'Lossless'), ext: '.png', icon: 'photo', sfIcon: 'photo' },
    { id: 'jpg', label: t(lang, '压缩图片', 'Compressed'), ext: '.jpg', icon: 'photo', sfIcon: 'photo.stack' },
    { id: 'md', label: 'Markdown', ext: '.md', icon: 'text', sfIcon: 'doc.text' },
  ];

  return (
    <CompactPopover open={open} onClose={onClose} width={218} align={align} placement={placement}>
      <div
        style={{
          display: 'grid',
          gridTemplateColumns: '1fr 1fr',
          gap: 3,
          padding: 2,
          borderRadius: 7,
          background: 'var(--sm-control-fill)',
          marginBottom: 6,
        }}
        role="tablist"
      >
        <button
          type="button"
          role="tab"
          aria-selected={mode === 'quick'}
          data-selected={mode === 'quick' ? 'true' : 'false'}
          style={{
            height: 22,
            border: 0,
            borderRadius: 5.5,
            background: mode === 'quick' ? 'var(--sm-accent)' : 'transparent',
            color: mode === 'quick' ? 'var(--sm-accent-fg)' : 'var(--sm-text-secondary)',
            fontSize: 11.2,
            fontWeight: mode === 'quick' ? 600 : 500,
            cursor: 'pointer',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
          }}
          onClick={() => setMode('quick')}
        >
          {t(lang, '一键保存', 'Quick Save')}
        </button>
        <button
          type="button"
          role="tab"
          aria-selected={mode === 'save_as'}
          data-selected={mode === 'save_as' ? 'true' : 'false'}
          style={{
            height: 22,
            border: 0,
            borderRadius: 5.5,
            background: mode === 'save_as' ? 'var(--sm-accent)' : 'transparent',
            color: mode === 'save_as' ? 'var(--sm-accent-fg)' : 'var(--sm-text-secondary)',
            fontSize: 11.2,
            fontWeight: mode === 'save_as' ? 600 : 500,
            cursor: 'pointer',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
          }}
          onClick={() => setMode('save_as')}
        >
          {t(lang, '另存为…', 'Save As…')}
        </button>
      </div>

      <div className="sm-hdiv" style={{ margin: '6px 0' }} />

      <div style={{ display: 'flex', flexDirection: 'column', gap: 2 }}>
        {list.map((fmt) => (
          <button
            key={fmt.id}
            type="button"
            className="sm-pop-row"
            style={{ fontWeight: 500 }}
            onClick={() => {
              onExport(fmt.id, mode);
              onClose();
            }}
          >
            <span style={{ display: 'inline-flex', alignItems: 'center', gap: 8 }}>
              <span style={{ width: 16, display: 'inline-flex', justifyContent: 'center' }}>
                {fmt.sfIcon ? <SfIcon name={fmt.sfIcon} pt={12.2} /> : <SmIcon name={fmt.icon} size={12.2} />}
              </span>
              <span>{fmt.label}</span>
            </span>
            <span className="sm-kbd" style={{ opacity: 0.85 }}>{fmt.ext}</span>
          </button>
        ))}
      </div>

      <div className="sm-hdiv" style={{ margin: '6px 0' }} />

      <div
        style={{
          fontFamily: 'var(--font-mono)',
          fontSize: 10,
          color: 'var(--sm-text-secondary)',
          padding: '1px 6px',
          whiteSpace: 'nowrap',
          overflow: 'hidden',
          textOverflow: 'ellipsis',
        }}
        title={defaultDir}
      >
        {defaultDir}
      </div>
    </CompactPopover>
  );
};

/* ==========================================================================
   ContextMenu (224px, r=10px, 24px rows, dividers & shortcuts)
   ========================================================================== */

export type ContextMenuEntry =
  | { type: 'sep' }
  | {
      type?: 'item';
      id: string;
      label: string;
      shortcut?: string;
      danger?: boolean;
      checked?: boolean;
      disabled?: boolean;
      onSelect: () => void;
    };

export const ContextMenu: React.FC<{
  open: boolean;
  x: number;
  y: number;
  items: ContextMenuEntry[];
  onClose: () => void;
  width?: number;
}> = ({ open, x, y, items, onClose, width = 224 }) => {
  const ref = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!open) return;
    const onDown = (e: MouseEvent) => {
      if (ref.current && !ref.current.contains(e.target as Node)) onClose();
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose();
    };
    window.addEventListener('mousedown', onDown);
    window.addEventListener('keydown', onKey);
    return () => {
      window.removeEventListener('mousedown', onDown);
      window.removeEventListener('keydown', onKey);
    };
  }, [open, onClose]);

  if (!open) return null;

  const clampedX = typeof window !== 'undefined' ? Math.min(x, window.innerWidth - width - 10) : x;
  const clampedY = typeof window !== 'undefined' ? Math.min(y, window.innerHeight - 280) : y;

  return (
    <div
      ref={ref}
      role="menu"
      className="sm-menu"
      style={{
        position: 'fixed',
        left: Math.max(10, clampedX),
        top: Math.max(10, clampedY),
        width,
        zIndex: 900,
      }}
    >
      {items.map((item, idx) =>
        item.type === 'sep' ? (
          <div key={`sep-${idx}`} className="sm-menu-sep" />
        ) : (
          <button
            key={item.id}
            type="button"
            role="menuitem"
            disabled={item.disabled}
            className={`sm-menu-item ${item.danger ? 'is-danger' : ''}`}
            style={{ opacity: item.disabled ? 0.45 : 1 }}
            onClick={() => {
              item.onSelect();
              onClose();
            }}
          >
            <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
              {item.checked !== undefined && (
                <span style={{ width: 12, display: 'inline-flex', justifyContent: 'center' }}>
                  {item.checked ? '✓' : ''}
                </span>
              )}
              <span>{item.label}</span>
            </span>
            {item.shortcut && <span className="sm-kbd">{item.shortcut}</span>}
          </button>
        ),
      )}
    </div>
  );
};

/* ==========================================================================
   Unified Single-Row Theme-Adapted Window Caption Controls (Win11 Frameless)
   ========================================================================== */

export function handleTitlebarMouseDown(e: React.MouseEvent) {
  if (e.button !== 0) return;
  const target = e.target as HTMLElement | null;
  if (target?.closest('button, input, select, textarea, a, [role="button"], [data-no-drag="true"]')) {
    return;
  }
  if (isTauriRuntime()) {
    getCurrentWindow().startDragging().catch(() => {});
  }
}

export function handleTitlebarDoubleClick(e: React.MouseEvent) {
  const target = e.target as HTMLElement | null;
  if (target?.closest('button, input, select, textarea, a, [role="button"], [data-no-drag="true"]')) {
    return;
  }
  if (isTauriRuntime()) {
    getCurrentWindow().toggleMaximize().catch(() => {});
  }
}

export const WindowCaptionControls: React.FC<{
  lang: AppLanguageId;
  allowMaximize?: boolean;
  onClose?: () => void;
}> = ({ lang, allowMaximize = true, onClose }) => {
  const [maximized, setMaximized] = useState(false);

  useEffect(() => {
    if (!isTauriRuntime() || !allowMaximize) return;
    let alive = true;
    const win = getCurrentWindow();
    const sync = () => {
      win.isMaximized().then((v) => { if (alive) setMaximized(v); }).catch(() => {});
    };
    sync();
    let unlisten: (() => void) | undefined;
    win.onResized(sync).then((fn) => { unlisten = fn; }).catch(() => {});
    return () => {
      alive = false;
      if (unlisten) unlisten();
    };
  }, [allowMaximize]);

  return (
    <div className="sm-caption-group" data-no-drag="true" data-testid="window-caption-controls">
      <button
        type="button"
        className="sm-caption-btn"
        aria-label={t(lang, '最小化', 'Minimize')}
        title={t(lang, '最小化', 'Minimize')}
        onClick={() => {
          if (isTauriRuntime()) getCurrentWindow().minimize().catch(() => {});
        }}
      >
        <svg width="11" height="11" viewBox="0 0 11 11" fill="none" aria-hidden="true">
          <path d="M1.5 5.5H9.5" stroke="currentColor" strokeWidth="1.3" strokeLinecap="round" />
        </svg>
      </button>
      {allowMaximize && (
        <button
          type="button"
          className="sm-caption-btn"
          aria-label={maximized ? t(lang, '还原', 'Restore') : t(lang, '最大化', 'Maximize')}
          title={maximized ? t(lang, '还原', 'Restore') : t(lang, '最大化', 'Maximize')}
          onClick={() => {
            if (isTauriRuntime()) {
              getCurrentWindow()
                .toggleMaximize()
                .then(() => getCurrentWindow().isMaximized().then(setMaximized))
                .catch(() => {});
            } else {
              setMaximized((v) => !v);
            }
          }}
        >
          {maximized ? (
            <svg width="11" height="11" viewBox="0 0 11 11" fill="none" aria-hidden="true">
              <rect x="1.75" y="3.25" width="6" height="6" rx="1.1" stroke="currentColor" strokeWidth="1.2" />
              <path d="M3.5 3.25V2.35C3.5 1.88 3.88 1.5 4.35 1.5H8.65C9.12 1.5 9.5 1.88 9.5 2.35V6.65C9.5 7.12 9.12 7.5 8.65 7.5H7.75" stroke="currentColor" strokeWidth="1.2" strokeLinecap="round" />
            </svg>
          ) : (
            <svg width="11" height="11" viewBox="0 0 11 11" fill="none" aria-hidden="true">
              <rect x="1.75" y="1.75" width="7.5" height="7.5" rx="1.4" stroke="currentColor" strokeWidth="1.25" />
            </svg>
          )}
        </button>
      )}
      <button
        type="button"
        className="sm-caption-btn is-close"
        aria-label={t(lang, '关闭', 'Close')}
        title={t(lang, '关闭', 'Close')}
        onClick={() => {
          if (onClose) {
            onClose();
          } else if (isTauriRuntime()) {
            getCurrentWindow().hide().catch(() => {});
          }
        }}
      >
        <svg width="11" height="11" viewBox="0 0 11 11" fill="none" aria-hidden="true">
          <path d="M2.2 2.2L8.8 8.8M8.8 2.2L2.2 8.8" stroke="currentColor" strokeWidth="1.35" strokeLinecap="round" />
        </svg>
      </button>
    </div>
  );
};
