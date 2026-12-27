import React, { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { createPortal } from 'react-dom';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { WindowBrandBadge } from './BrandLogo';
import { SfIcon, SmIcon, type SmIconName } from './Icons';
import { t } from './i18n';
import {
  getWindowMaximizedState,
  isTauriRuntime,
  refreshWindowMaximizedState,
  subscribeWindowMaximized,
  toggleCurrentWindowMaximize,
} from './tauriBridge';
import type { AppLanguageId, AppLogoStyleId, AppThemeId } from './types';

/* ==========================================================================
   Global ToastHUD Bus (bottom +72px floating capsule)
   ========================================================================== */

export interface ToastOptions {
  actionLabel?: string;
  onAction?: () => void;
  durationMs?: number;
  tone?: 'default' | 'error';
}

interface ToastPayload extends ToastOptions {
  message: string;
}

type ToastListener = (payload: ToastPayload) => void;
const toastListeners = new Set<ToastListener>();

export function emitToast(message: string, options?: ToastOptions) {
  const payload: ToastPayload = { message, ...options };
  for (const fn of toastListeners) fn(payload);
}

/** Convenience helper for file exports: displays toast with a clickable "打开文件夹 / Reveal" action. */
export function emitExportToast(
  message: string,
  filePath: string,
  lang: AppLanguageId,
  onReveal: (path: string) => void,
) {
  emitToast(message, {
    actionLabel: t(lang, '打开文件夹', 'Open Folder'),
    onAction: () => onReveal(filePath),
    durationMs: 4200,
  });
}

export const ToastHUD: React.FC<{
  message?: string | null;
  icon?: SmIconName;
}> = ({ message: propMessage, icon = 'check' }) => {
  const [busToast, setBusToast] = useState<ToastPayload | null>(null);
  const timerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const hoverRef = useRef(false);
  const activeToastRef = useRef<ToastPayload | null>(null);

  const scheduleHide = (ms: number) => {
    if (timerRef.current) clearTimeout(timerRef.current);
    timerRef.current = setTimeout(() => {
      if (hoverRef.current) return;
      activeToastRef.current = null;
      setBusToast(null);
    }, ms);
  };

  useEffect(() => {
    const handler: ToastListener = (payload) => {
      activeToastRef.current = payload;
      setBusToast(payload);
      const duration = payload.durationMs ?? (payload.actionLabel ? 4200 : 2200);
      scheduleHide(duration);
    };
    toastListeners.add(handler);
    return () => {
      toastListeners.delete(handler);
      if (timerRef.current) clearTimeout(timerRef.current);
    };
  }, []);

  const text = propMessage ?? busToast?.message ?? null;
  if (!text) return null;
  const isError = busToast?.tone === 'error';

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
        maxWidth: 'calc(100vw - 24px)',
      }}
    >
      <div
        className="sm-toast"
        onMouseEnter={() => {
          hoverRef.current = true;
          if (timerRef.current) clearTimeout(timerRef.current);
        }}
        onMouseLeave={() => {
          hoverRef.current = false;
          if (activeToastRef.current) {
            scheduleHide(1400);
          }
        }}
      >
        <span style={{ color: isError ? 'var(--sm-status-danger)' : 'var(--sm-accent-ink)', display: 'inline-flex', flexShrink: 0 }}>
          {isError ? (
            <SfIcon name="exclamationmark.triangle.fill" pt={12.5} />
          ) : icon === 'check' ? (
            <SfIcon name="checkmark.circle.fill" pt={12.5} />
          ) : (
            <SmIcon name={icon} size={13} />
          )}
        </span>
        <span className="sm-toast-text">{text}</span>
        {busToast?.actionLabel && busToast?.onAction && (
          <button
            type="button"
            className="sm-toast-action"
            onClick={() => {
              const fn = busToast.onAction;
              activeToastRef.current = null;
              setBusToast(null);
              fn?.();
            }}
          >
            {busToast.actionLabel}
          </button>
        )}
      </div>
    </div>
  );
};

/* ==========================================================================
   DarkTooltip (Portal-rendered charcoal rgba(26,26,30,0.94), r=7px, 120ms/35ms/0ms)
   ========================================================================== */

let sharedTooltipLastHideAt = 0;

function computeTooltipCoords(
  anchorRect: DOMRect,
  tipW: number,
  tipH: number,
  placement: 'top' | 'bottom',
  align: 'center' | 'right',
): { left: number; top: number } {
  const vw = typeof window !== 'undefined' ? window.innerWidth || 1080 : 1080;
  const vh = typeof window !== 'undefined' ? window.innerHeight || 700 : 700;
  const margin = 8;
  const gap = 6;
  let left =
    align === 'right'
      ? anchorRect.right - tipW
      : anchorRect.left + anchorRect.width / 2 - tipW / 2;
  left = Math.max(margin, Math.min(vw - tipW - margin, left));

  let top = placement === 'top' ? anchorRect.top - tipH - gap : anchorRect.bottom + gap;
  if (placement === 'bottom' && top + tipH > vh - margin && anchorRect.top - tipH - gap >= margin) {
    top = anchorRect.top - tipH - gap;
  } else if (placement === 'top' && top < margin && anchorRect.bottom + tipH + gap <= vh - margin) {
    top = anchorRect.bottom + gap;
  }
  top = Math.max(margin, Math.min(vh - tipH - margin, top));
  return { left: Math.round(left), top: Math.round(top) };
}

export const DarkTooltip: React.FC<{
  text: string;
  children: React.ReactNode;
  placement?: 'top' | 'bottom';
  align?: 'center' | 'right';
}> = ({ text, children, placement = 'bottom', align = 'center' }) => {
  const [open, setOpen] = useState(false);
  const timerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const hostRef = useRef<HTMLSpanElement>(null);
  const tipRef = useRef<HTMLSpanElement>(null);
  const [coords, setCoords] = useState<{ left: number; top: number; ready: boolean }>({
    left: 8,
    top: 8,
    ready: false,
  });

  const show = () => {
    if (timerRef.current) clearTimeout(timerRef.current);
    const delay = Date.now() - sharedTooltipLastHideAt < 350 ? 35 : 120;
    timerRef.current = setTimeout(() => setOpen(true), delay);
  };
  const hide = () => {
    if (timerRef.current) clearTimeout(timerRef.current);
    if (open) sharedTooltipLastHideAt = Date.now();
    setOpen(false);
  };

  useEffect(() => () => { if (timerRef.current) clearTimeout(timerRef.current); }, []);

  useLayoutEffect(() => {
    if (!open || !hostRef.current) {
      setCoords((c) => (c.ready ? { ...c, ready: false } : c));
      return;
    }
    const ar = hostRef.current.getBoundingClientRect();
    const tw = tipRef.current?.offsetWidth || Math.max(64, text.length * 9 + 18);
    const th = tipRef.current?.offsetHeight || 26;
    const pos = computeTooltipCoords(ar, tw, th, placement, align);
    setCoords({ ...pos, ready: true });
  }, [open, text, placement, align]);

  const tipEl = open && text ? (
    <span
      ref={tipRef}
      role="tooltip"
      className="sm-tooltip"
      style={{
        position: 'fixed',
        zIndex: 9950,
        left: coords.left,
        top: coords.top,
        visibility: coords.ready || typeof window === 'undefined' ? 'visible' : 'hidden',
      }}
    >
      {text}
    </span>
  ) : null;

  return (
    <span
      ref={hostRef}
      style={{ position: 'relative', display: 'inline-flex' }}
      onMouseEnter={show}
      onMouseLeave={hide}
      onMouseDown={hide}
      onFocus={show}
      onBlur={hide}
    >
      {children}
      {tipEl && (typeof document !== 'undefined' ? createPortal(tipEl, document.body) : tipEl)}
    </span>
  );
};

/* ==========================================================================
   GlobalDarkTooltipLayer — Replaces ALL native browser grey `title="..."` tips
   with Blueprint-1 Portal Charcoal DarkTooltip via `[data-sm-tip]`
   ========================================================================== */

export const GlobalDarkTooltipLayer: React.FC = () => {
  const [state, setState] = useState<{
    text: string;
    rect: DOMRect;
    placement: 'top' | 'bottom';
  } | null>(null);
  const tipRef = useRef<HTMLSpanElement>(null);
  const timerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const activeElRef = useRef<Element | null>(null);
  const [coords, setCoords] = useState<{ left: number; top: number; ready: boolean }>({
    left: 8,
    top: 8,
    ready: false,
  });

  useEffect(() => {
    const clearPending = () => {
      if (timerRef.current) {
        clearTimeout(timerRef.current);
        timerRef.current = null;
      }
    };
    const dismiss = () => {
      clearPending();
      if (activeElRef.current) {
        sharedTooltipLastHideAt = Date.now();
        activeElRef.current = null;
      }
      setState(null);
    };
    const onOver = (e: PointerEvent) => {
      const target = (e.target as Element | null)?.closest?.('[data-sm-tip]');
      if (!target) {
        if (activeElRef.current) dismiss();
        return;
      }
      if (target === activeElRef.current) return;
      const text = target.getAttribute('data-sm-tip')?.trim();
      if (!text) {
        dismiss();
        return;
      }
      clearPending();
      activeElRef.current = target;
      const placement = target.getAttribute('data-sm-tip-pos') === 'top' ? 'top' : 'bottom';
      const delay = Date.now() - sharedTooltipLastHideAt < 350 ? 35 : 120;
      timerRef.current = setTimeout(() => {
        if (activeElRef.current !== target) return;
        setState({ text, rect: target.getBoundingClientRect(), placement });
      }, delay);
    };
    const onOut = (e: PointerEvent) => {
      if (!activeElRef.current) return;
      const rel = e.relatedTarget as Element | null;
      if (rel && activeElRef.current.contains(rel)) return;
      dismiss();
    };
    window.addEventListener('pointerover', onOver, true);
    window.addEventListener('pointerout', onOut, true);
    window.addEventListener('pointerdown', dismiss, true);
    window.addEventListener('wheel', dismiss, true);
    window.addEventListener('keydown', dismiss, true);
    window.addEventListener('blur', dismiss);
    return () => {
      clearPending();
      window.removeEventListener('pointerover', onOver, true);
      window.removeEventListener('pointerout', onOut, true);
      window.removeEventListener('pointerdown', dismiss, true);
      window.removeEventListener('wheel', dismiss, true);
      window.removeEventListener('keydown', dismiss, true);
      window.removeEventListener('blur', dismiss);
    };
  }, []);

  useLayoutEffect(() => {
    if (!state) {
      setCoords((c) => (c.ready ? { ...c, ready: false } : c));
      return;
    }
    const tw = tipRef.current?.offsetWidth || Math.max(64, state.text.length * 9 + 18);
    const th = tipRef.current?.offsetHeight || 26;
    const pos = computeTooltipCoords(state.rect, tw, th, state.placement, 'center');
    setCoords({ ...pos, ready: true });
  }, [state]);

  if (!state) return null;
  const el = (
    <span
      ref={tipRef}
      role="tooltip"
      data-testid="global-dark-tooltip"
      className="sm-tooltip"
      style={{
        position: 'fixed',
        zIndex: 9950,
        left: coords.left,
        top: coords.top,
        visibility: coords.ready || typeof window === 'undefined' ? 'visible' : 'hidden',
      }}
    >
      {state.text}
    </span>
  );
  return typeof document !== 'undefined' ? createPortal(el, document.body) : el;
};

/* ==========================================================================
   CompactPopover (10px outer radius, Portal-rendered, viewport auto-clamp & flip)
   ========================================================================== */

export const CompactPopover: React.FC<{
  open: boolean;
  onClose?: () => void;
  width?: number;
  align?: 'left' | 'right';
  placement?: 'bottom' | 'top';
  darkOverride?: boolean;
  children: React.ReactNode;
  style?: React.CSSProperties;
}> = ({ open, onClose, width, align = 'right', placement = 'bottom', darkOverride = false, children, style }) => {
  const anchorRef = useRef<HTMLSpanElement>(null);
  const popRef = useRef<HTMLDivElement>(null);
  const [coords, setCoords] = useState<{
    left: number;
    top?: number;
    bottom?: number;
    maxHeight: number;
    resolvedPlacement: 'top' | 'bottom';
    ready: boolean;
  }>({
    left: 10,
    top: 10,
    bottom: undefined,
    maxHeight: 680,
    resolvedPlacement: placement,
    ready: false,
  });

  useLayoutEffect(() => {
    if (!open) {
      setCoords((c) => (c.ready ? { ...c, ready: false } : c));
      return;
    }
    const compute = () => {
      const anchorEl = anchorRef.current?.parentElement;
      const popEl = popRef.current;
      if (!anchorEl || typeof window === 'undefined') return;
      const ar = anchorEl.getBoundingClientRect();
      const vw = window.innerWidth || 1080;
      const vh = window.innerHeight || 700;
      const margin = 10;
      const gap = 6;
      const maxViewportH = Math.max(120, vh - margin * 2);
      const pw = popEl?.offsetWidth || width || 240;
      const naturalH = popEl ? Math.max(popEl.offsetHeight, popEl.scrollHeight) : 180;
      const ph = Math.min(naturalH || 180, maxViewportH);

      let left = align === 'right' ? ar.right - pw : ar.left;
      left = Math.max(margin, Math.min(vw - pw - margin, left));

      const spaceAbove = Math.max(0, ar.top - gap - margin);
      const spaceBelow = Math.max(0, vh - ar.bottom - gap - margin);

      let resolvedPlacement: 'top' | 'bottom' = placement;
      if (placement === 'bottom' && ph > spaceBelow && spaceAbove > spaceBelow) {
        resolvedPlacement = 'top';
      } else if (placement === 'top' && ph > spaceAbove && spaceBelow > spaceAbove) {
        resolvedPlacement = 'bottom';
      }

      let top: number | undefined;
      let bottom: number | undefined;
      let maxHeight = maxViewportH;

      if (resolvedPlacement === 'top') {
        // Anchor by CSS `bottom` so dynamic / async content growth expands UPWARD
        // instead of shooting downward past the bottom edge of the window.
        const rawBottom = Math.round(vh - ar.top + gap);
        bottom = Math.max(margin, Math.min(Math.max(margin, vh - margin - 80), rawBottom));
        maxHeight = Math.max(120, Math.min(maxViewportH, Math.floor(vh - bottom - margin)));
      } else {
        const idealTop = Math.round(ar.bottom + gap);
        top = Math.max(margin, Math.min(Math.round(vh - ph - margin), idealTop));
        maxHeight = Math.max(120, Math.min(maxViewportH, Math.floor(vh - top - margin)));
      }

      const next = {
        left: Math.round(left),
        top,
        bottom,
        maxHeight,
        resolvedPlacement,
        ready: true,
      };
      setCoords((prev) =>
        prev.ready &&
        prev.left === next.left &&
        prev.top === next.top &&
        prev.bottom === next.bottom &&
        prev.maxHeight === next.maxHeight &&
        prev.resolvedPlacement === next.resolvedPlacement
          ? prev
          : next,
      );
    };

    compute();
    const rafId = window.requestAnimationFrame(compute);
    const anchorEl = anchorRef.current?.parentElement;
    const popEl = popRef.current;

    let ro: ResizeObserver | null = null;
    if (typeof ResizeObserver !== 'undefined') {
      ro = new ResizeObserver(() => compute());
      if (popEl) ro.observe(popEl);
      if (anchorEl) ro.observe(anchorEl);
    }

    let mo: MutationObserver | null = null;
    if (typeof MutationObserver !== 'undefined' && popEl) {
      mo = new MutationObserver(() => compute());
      mo.observe(popEl, { childList: true, subtree: true });
    }

    window.addEventListener('resize', compute);
    window.addEventListener('scroll', compute, true);
    return () => {
      window.cancelAnimationFrame(rafId);
      ro?.disconnect();
      mo?.disconnect();
      window.removeEventListener('resize', compute);
      window.removeEventListener('scroll', compute, true);
    };
  }, [open, align, placement, width]);

  useEffect(() => {
    if (!open || !onClose) return;
    const onDown = (e: MouseEvent) => {
      const target = e.target as Node | null;
      if (!target) return;
      if (popRef.current?.contains(target)) return;
      if (anchorRef.current?.parentElement?.contains(target)) return;
      if (target instanceof Element && target.closest('[data-sm-select-menu="true"]')) return;
      onClose();
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.isComposing || e.keyCode === 229) return;
      if (e.key === 'Escape') {
        if (typeof document !== 'undefined' && document.querySelector('[data-sm-select-menu="true"]')) {
          return;
        }
        e.preventDefault();
        e.stopPropagation();
        e.stopImmediatePropagation();
        onClose();
      }
    };
    window.addEventListener('mousedown', onDown, true);
    window.addEventListener('keydown', onKey, true);
    return () => {
      window.removeEventListener('mousedown', onDown, true);
      window.removeEventListener('keydown', onKey, true);
    };
  }, [open, onClose]);

  const portalContent = open ? (
    <div
      ref={popRef}
      data-sm-popover="true"
      data-placement={coords.resolvedPlacement}
      className={`sm-popover ${darkOverride ? 'is-dark-override' : ''}`}
      style={{
        position: 'fixed',
        zIndex: 9600,
        left: coords.left,
        top: coords.top,
        bottom: coords.bottom,
        width,
        maxWidth: 'calc(100vw - 20px)',
        maxHeight: coords.maxHeight,
        overflowY: 'auto',
        visibility: coords.ready || typeof window === 'undefined' ? 'visible' : 'hidden',
        ...style,
      }}
    >
      {children}
    </div>
  ) : null;

  return (
    <>
      <span ref={anchorRef} style={{ display: 'none' }} aria-hidden="true" />
      {portalContent && (typeof document !== 'undefined' ? createPortal(portalContent, document.body) : portalContent)}
    </>
  );
};

/* ==========================================================================
   ColorPalettePopover — 1:1 macOS ColorPalettePopoverView.swift
   Header (`调色板` + `系统取色`), 6×3 Curated Swatches (18 colors), HEX + Apply
   ========================================================================== */

export const CURATED_PALETTE_18 = [
  '#E30000', '#F84840', '#EA580C', '#F59E0B', '#EAB308', '#84CC16',
  '#248A3D', '#10B981', '#06B6D4', '#0EA5E9', '#2563EB', '#6366F1',
  '#8B5CF6', '#EC4899', '#1D1D1F', '#6E6E73', '#D1D5DB', '#FFFFFF',
];

export function normalizeHexColor(input: string): string | null {
  const cleaned = input.trim().replace(/^#/, '');
  if (/^[0-9a-fA-F]{6}$/.test(cleaned)) {
    return `#${cleaned.toUpperCase()}`;
  }
  if (/^[0-9a-fA-F]{3}$/.test(cleaned)) {
    const expanded = cleaned
      .split('')
      .map((ch) => ch + ch)
      .join('');
    return `#${expanded.toUpperCase()}`;
  }
  return null;
}

export const ColorPalettePopover: React.FC<{
  open: boolean;
  onClose: () => void;
  value: string;
  lang: AppLanguageId;
  placement?: 'bottom' | 'top';
  align?: 'left' | 'right';
  onSelect: (hex: string) => void;
  /** Optional custom screen eyedropper callback (e.g. SelectionOverlay frozen-frame loupe).
   *  When omitted, invokes the native Windows Chromium EyeDropper API automatically. */
  onSystemPick?: () => void;
}> = ({
  open,
  onClose,
  value,
  lang,
  placement = 'bottom',
  align = 'right',
  onSelect,
  onSystemPick,
}) => {
  const [hexDraft, setHexDraft] = useState(() => value.toUpperCase());

  useEffect(() => {
    setHexDraft(value.toUpperCase());
  }, [value, open]);

  const applyHex = () => {
    const parsed = normalizeHexColor(hexDraft);
    if (!parsed) return;
    setHexDraft(parsed);
    onSelect(parsed);
    onClose();
  };

  const handleSystemPick = async () => {
    onClose();
    if (onSystemPick) {
      onSystemPick();
      return;
    }
    const win = window as unknown as {
      EyeDropper?: new () => { open: () => Promise<{ sRGBHex: string }> };
    };
    if (typeof win.EyeDropper === 'function') {
      try {
        const picker = new win.EyeDropper();
        const res = await picker.open();
        const parsed = normalizeHexColor(res?.sRGBHex ?? '');
        if (parsed) {
          onSelect(parsed);
          emitToast(t(lang, `已取色 ${parsed}`, `Picked ${parsed}`));
        }
      } catch {
        // User pressed Esc to cancel EyeDropper
      }
      return;
    }
    emitToast(t(lang, '当前环境不支持系统取色器，请直接输入 HEX', 'System eyedropper unavailable; enter HEX directly'));
  };

  const normalizedVal = value.trim().toUpperCase();

  return (
    <CompactPopover
      open={open}
      onClose={onClose}
      width={214}
      placement={placement}
      align={align}
      style={{ padding: '10px 11px', overflow: 'visible', boxSizing: 'border-box' }}
    >
      <div
        data-sm-wheel-passthrough="true"
        data-testid="color-palette-popover"
        style={{ display: 'flex', flexDirection: 'column', gap: 9, width: '100%', boxSizing: 'border-box' }}
      >
        {/* Header: 调色板 + 系统取色 */}
        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8 }}>
          <span style={{ fontSize: 11.5, fontWeight: 600, color: 'var(--sm-text-secondary)', lineHeight: 1 }}>
            {t(lang, '调色板', 'Palette')}
          </span>
          <button
            type="button"
            className="sm-palette-picker-btn"
            onClick={() => void handleSystemPick()}
          >
            <SfIcon name="eyedropper" pt={10.5} />
            <span>{t(lang, '系统取色', 'System Picker')}</span>
          </button>
        </div>

        {/* 18 Curated Swatches (6 × 3) */}
        <div
          style={{
            display: 'grid',
            gridTemplateColumns: 'repeat(6, 22px)',
            justifyContent: 'space-between',
            rowGap: 8,
            width: '100%',
          }}
        >
          {CURATED_PALETTE_18.map((c) => {
            const isSelected = c.toUpperCase() === normalizedVal;
            return (
              <button
                key={c}
                type="button"
                className="sm-palette-swatch"
                aria-label={`Palette ${c}`}
                data-sm-tip={c}
                data-sm-tip-pos="top"
                onClick={() => {
                  setHexDraft(c);
                  onSelect(c);
                }}
                style={{
                  background: c,
                  border: isSelected ? '2px solid var(--sm-accent)' : '1px solid var(--sm-border-strong)',
                  boxShadow: isSelected ? 'inset 0 0 0 1.5px rgba(255, 255, 255, 0.85)' : undefined,
                }}
              />
            );
          })}
        </div>

        {/* Bottom HEX Input + Theme Apply Button */}
        <div style={{ display: 'flex', alignItems: 'center', gap: 6, width: '100%' }}>
          <span
            style={{
              fontFamily: 'var(--font-mono)',
              fontSize: 10.5,
              fontWeight: 500,
              color: 'var(--sm-text-secondary)',
              flexShrink: 0,
            }}
          >
            HEX
          </span>
          <input
            autoComplete="off"
            spellCheck={false}
            size={1}
            placeholder="#E30000"
            aria-label={t(lang, 'HEX 色值', 'HEX Color')}
            value={hexDraft}
            onChange={(e) => setHexDraft(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === 'Escape') return;
              e.stopPropagation();
              if (e.key === 'Enter') {
                e.preventDefault();
                applyHex();
              }
            }}
            style={{
              flex: 1,
              minWidth: 0,
              width: 0,
              height: 25,
              padding: '0 7px',
              borderRadius: 'var(--sm-radius-sm)',
              border: '1px solid var(--sm-border-card)',
              background: 'var(--sm-control-fill)',
              color: 'var(--sm-text-primary)',
              fontFamily: 'var(--font-mono)',
              fontSize: 11,
              boxSizing: 'border-box',
              outline: 'none',
            }}
          />
          <button
            type="button"
            className="sm-primary-btn"
            style={{
              height: 25,
              padding: '0 10px',
              borderRadius: 'var(--sm-radius-sm)',
              fontSize: 11,
              fontWeight: 600,
              flexShrink: 0,
              whiteSpace: 'nowrap',
            }}
            onClick={applyHex}
          >
            {t(lang, '应用', 'Apply')}
          </button>
        </div>
      </div>
    </CompactPopover>
  );
};

/* ==========================================================================
   ThemedSelect — Blueprint-1 Frosted Rounded Dropdown (Replaces ALL native <select>)
   ========================================================================== */

export interface ThemedSelectOption {
  value: string;
  label: string;
  group?: string;
  subtitle?: string;
  badge?: string;
  mono?: boolean;
  fontFamily?: string;
}

export const ThemedSelect: React.FC<{
  value: string;
  options: ThemedSelectOption[];
  onChange: (value: string) => void;
  ariaLabel?: string;
  leadingSfIcon?: string;
  width?: number | string;
  maxWidth?: number | string;
  height?: number;
  menuWidth?: number;
  align?: 'left' | 'right';
  placement?: 'bottom' | 'top';
  triggerStyle?: React.CSSProperties;
}> = ({
  value,
  options,
  onChange,
  ariaLabel,
  leadingSfIcon,
  width,
  maxWidth,
  height = 26,
  menuWidth,
  align = 'left',
  placement = 'bottom',
  triggerStyle,
}) => {
  const [open, setOpen] = useState(false);
  const [highlightIdx, setHighlightIdx] = useState(0);
  const triggerRef = useRef<HTMLButtonElement>(null);
  const menuRef = useRef<HTMLDivElement>(null);
  const [coords, setCoords] = useState<{ left: number; top: number; menuW: number; ready: boolean }>({
    left: 10,
    top: 10,
    menuW: 120,
    ready: false,
  });

  const selected = options.find((o) => o.value === value) ?? options[0];

  useEffect(() => {
    if (!open) return;
    const idx = Math.max(0, options.findIndex((o) => o.value === value));
    setHighlightIdx(idx);
  }, [open, options, value]);

  useLayoutEffect(() => {
    if (!open) {
      setCoords((c) => (c.ready ? { ...c, ready: false } : c));
      return;
    }
    const compute = () => {
      const tr = triggerRef.current?.getBoundingClientRect();
      if (!tr || typeof window === 'undefined') return;
      const vw = window.innerWidth || 1080;
      const vh = window.innerHeight || 700;
      const margin = 10;
      const gap = 5;
      const rawW = menuWidth ?? Math.max(Math.round(tr.width), 108);
      const pw = Math.min(rawW, Math.max(108, vw - margin * 2));
      const ph = menuRef.current?.offsetHeight || Math.min(280, options.length * 28 + 14);

      let left = align === 'right' ? tr.right - pw : tr.left;
      left = Math.max(margin, Math.min(vw - pw - margin, left));

      let top = placement === 'top' ? tr.top - ph - gap : tr.bottom + gap;
      if (placement === 'bottom' && top + ph > vh - margin && tr.top - ph - gap >= margin) {
        top = tr.top - ph - gap;
      } else if (placement === 'top' && top < margin && tr.bottom + ph + gap <= vh - margin) {
        top = tr.bottom + gap;
      }
      top = Math.max(margin, Math.min(vh - ph - margin, top));

      setCoords({ left: Math.round(left), top: Math.round(top), menuW: pw, ready: true });
    };
    compute();
    window.addEventListener('resize', compute);
    window.addEventListener('scroll', compute, true);
    return () => {
      window.removeEventListener('resize', compute);
      window.removeEventListener('scroll', compute, true);
    };
  }, [open, align, placement, menuWidth, options.length]);

  useEffect(() => {
    if (!open) return;
    const onDown = (e: MouseEvent) => {
      const target = e.target as Node | null;
      if (!target) return;
      if (menuRef.current?.contains(target) || triggerRef.current?.contains(target)) return;
      setOpen(false);
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.isComposing || e.keyCode === 229) return;
      if (e.key === 'Escape') {
        e.preventDefault();
        e.stopPropagation();
        e.stopImmediatePropagation();
        setOpen(false);
      } else if (e.key === 'ArrowDown') {
        e.preventDefault();
        setHighlightIdx((i) => (i + 1) % Math.max(1, options.length));
      } else if (e.key === 'ArrowUp') {
        e.preventDefault();
        setHighlightIdx((i) => (i - 1 + Math.max(1, options.length)) % Math.max(1, options.length));
      } else if (e.key === 'Enter') {
        e.preventDefault();
        const opt = options[highlightIdx];
        if (opt) {
          onChange(opt.value);
          setOpen(false);
        }
      }
    };
    window.addEventListener('mousedown', onDown, true);
    window.addEventListener('keydown', onKey, true);
    return () => {
      window.removeEventListener('mousedown', onDown, true);
      window.removeEventListener('keydown', onKey, true);
    };
  }, [open, options, highlightIdx, onChange]);

  const menuEl = open ? (
    <div
      ref={menuRef}
      role="listbox"
      data-testid="themed-select-menu"
      data-sm-select-menu="true"
      className="sm-popover"
      style={{
        position: 'fixed',
        zIndex: 9700,
        left: coords.left,
        top: coords.top,
        width: coords.menuW,
        maxWidth: 'calc(100vw - 20px)',
        maxHeight: 268,
        overflowY: 'auto',
        padding: 4,
        boxSizing: 'border-box',
        display: 'flex',
        flexDirection: 'column',
        gap: 1.5,
        visibility: coords.ready || typeof window === 'undefined' ? 'visible' : 'hidden',
      }}
    >
      {options.map((opt, idx) => {
        const isSelected = opt.value === value;
        const isHighlighted = idx === highlightIdx;
        const prevGroup = idx > 0 ? options[idx - 1].group : undefined;
        const showGroupHeader = Boolean(opt.group && opt.group !== prevGroup);
        return (
          <React.Fragment key={opt.value}>
            {showGroupHeader && (
              <>
                {idx > 0 && <div className="sm-menu-sep" />}
                <div className="sm-select-group-label">{opt.group}</div>
              </>
            )}
            <button
              type="button"
              role="option"
              aria-selected={isSelected}
              data-sm-tip={opt.label.length > 20 ? opt.label : undefined}
              className={`sm-pop-row ${isSelected ? 'is-active' : ''}`}
              onMouseEnter={() => setHighlightIdx(idx)}
              onClick={() => {
                onChange(opt.value);
                setOpen(false);
              }}
              style={{
                padding: '4.5px 7px',
                gap: 5,
                fontWeight: isSelected ? 600 : 400,
                fontFamily: opt.fontFamily || (opt.mono ? 'var(--font-mono)' : undefined),
                background: !isSelected && isHighlighted ? 'color-mix(in srgb, var(--sm-accent) 14%, transparent)' : undefined,
              }}
            >
              <div style={{ flex: 1, minWidth: 0, overflow: 'hidden', display: 'flex', flexDirection: 'column', gap: 1 }}>
                <span style={{ display: 'block', whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                  {opt.label}
                </span>
                {opt.subtitle && (
                  <span style={{ fontSize: 10, color: 'var(--sm-text-secondary)', fontWeight: 400 }}>
                    {opt.subtitle}
                  </span>
                )}
              </div>
              <span style={{ display: 'inline-flex', alignItems: 'center', gap: 5, flexShrink: 0 }}>
                {opt.badge && (
                  <span className="sm-badge sm-badge-muted" style={{ fontSize: 9.5, padding: '1px 5px' }}>
                    {opt.badge}
                  </span>
                )}
                {isSelected && (
                  <span style={{ color: 'var(--sm-accent-ink)', display: 'inline-flex' }}>
                    <SfIcon name="checkmark" pt={10.5} />
                  </span>
                )}
              </span>
            </button>
          </React.Fragment>
        );
      })}
    </div>
  ) : null;

  return (
    <>
      <button
        ref={triggerRef}
        type="button"
        role="combobox"
        aria-label={ariaLabel}
        aria-expanded={open}
        aria-haspopup="listbox"
        className="sm-picker"
        onClick={() => setOpen((o) => !o)}
        style={{
          width,
          maxWidth,
          height,
          ...triggerStyle,
        }}
      >
        <span style={{ display: 'inline-flex', alignItems: 'center', gap: 5, minWidth: 0, overflow: 'hidden' }}>
          {leadingSfIcon && (
            <span style={{ color: 'var(--sm-text-secondary)', display: 'inline-flex', flexShrink: 0 }}>
              <SfIcon name={leadingSfIcon} pt={11} />
            </span>
          )}
          <span
            style={{
              overflow: 'hidden',
              textOverflow: 'ellipsis',
              whiteSpace: 'nowrap',
              fontFamily: selected?.fontFamily || (selected?.mono ? 'var(--font-mono)' : undefined),
            }}
          >
            {selected?.label ?? value}
          </span>
        </span>
        <span style={{ color: 'var(--sm-text-tertiary)', display: 'inline-flex', flexShrink: 0 }}>
          <SfIcon name="chevron.up.chevron.down" pt={9} />
        </span>
      </button>
      {menuEl && (typeof document !== 'undefined' ? createPortal(menuEl, document.body) : menuEl)}
    </>
  );
};

/* ==========================================================================
   ThemedCombobox — Blueprint-1 Frosted Editable Dropdown (Replaces native <datalist>)
   ========================================================================== */

export const ThemedCombobox: React.FC<{
  value: string;
  options: string[];
  onChange: (value: string) => void;
  placeholder?: string;
  ariaLabel?: string;
  emptyText?: string;
  width?: number | string;
  height?: number;
  menuWidth?: number;
  align?: 'left' | 'right';
  mono?: boolean;
}> = ({
  value,
  options,
  onChange,
  placeholder,
  ariaLabel,
  emptyText = '暂无匹配模型，可直接回车使用当前输入',
  width = 196,
  height = 26,
  menuWidth,
  align = 'right',
  mono = true,
}) => {
  const [open, setOpen] = useState(false);
  const [showAll, setShowAll] = useState(false);
  const [highlightIdx, setHighlightIdx] = useState(0);
  const hostRef = useRef<HTMLDivElement>(null);
  const inputRef = useRef<HTMLInputElement>(null);
  const menuRef = useRef<HTMLDivElement>(null);
  const [coords, setCoords] = useState<{ left: number; top: number; menuW: number; ready: boolean }>({
    left: 10,
    top: 10,
    menuW: 196,
    ready: false,
  });

  const normalized = value.trim().toLowerCase();
  const filtered =
    showAll || !normalized || options.some((o) => o.toLowerCase() === normalized)
      ? options
      : options.filter((o) => o.toLowerCase().includes(normalized));

  useEffect(() => {
    if (!open) return;
    const activeIdx = filtered.findIndex((o) => o === value);
    setHighlightIdx(activeIdx >= 0 ? activeIdx : 0);
  }, [open, value, filtered.length]);

  useLayoutEffect(() => {
    if (!open) {
      setCoords((c) => (c.ready ? { ...c, ready: false } : c));
      return;
    }
    const compute = () => {
      const hr = hostRef.current?.getBoundingClientRect();
      if (!hr || typeof window === 'undefined') return;
      const vw = window.innerWidth || 1080;
      const vh = window.innerHeight || 700;
      const margin = 10;
      const gap = 5;
      const rawW = menuWidth ?? Math.max(Math.round(hr.width), 160);
      const pw = Math.min(rawW, Math.max(160, vw - margin * 2));
      const ph = menuRef.current?.offsetHeight || Math.min(256, Math.max(1, filtered.length) * 28 + 14);

      let left = align === 'right' ? hr.right - pw : hr.left;
      left = Math.max(margin, Math.min(vw - pw - margin, left));
      let top = hr.bottom + gap;
      if (top + ph > vh - margin && hr.top - ph - gap >= margin) {
        top = hr.top - ph - gap;
      }
      top = Math.max(margin, Math.min(vh - ph - margin, top));
      setCoords({ left: Math.round(left), top: Math.round(top), menuW: pw, ready: true });
    };
    compute();
    window.addEventListener('resize', compute);
    window.addEventListener('scroll', compute, true);
    return () => {
      window.removeEventListener('resize', compute);
      window.removeEventListener('scroll', compute, true);
    };
  }, [open, align, menuWidth, filtered.length]);

  useEffect(() => {
    if (!open) return;
    const onDown = (e: MouseEvent) => {
      const target = e.target as Node | null;
      if (!target) return;
      if (menuRef.current?.contains(target) || hostRef.current?.contains(target)) return;
      setOpen(false);
    };
    window.addEventListener('mousedown', onDown, true);
    return () => window.removeEventListener('mousedown', onDown, true);
  }, [open]);

  const handleKeyDown = (e: React.KeyboardEvent<HTMLInputElement>) => {
    if (e.nativeEvent.isComposing || e.keyCode === 229) return;
    if (e.key === 'ArrowDown') {
      e.preventDefault();
      if (!open) {
        setShowAll(false);
        setOpen(true);
      } else if (filtered.length > 0) {
        setHighlightIdx((i) => (i + 1) % filtered.length);
      }
    } else if (e.key === 'ArrowUp') {
      e.preventDefault();
      if (!open) {
        setShowAll(false);
        setOpen(true);
      } else if (filtered.length > 0) {
        setHighlightIdx((i) => (i - 1 + filtered.length) % filtered.length);
      }
    } else if (e.key === 'Enter') {
      if (open && filtered[highlightIdx]) {
        e.preventDefault();
        onChange(filtered[highlightIdx]);
        setOpen(false);
      }
    } else if (e.key === 'Escape') {
      if (open) {
        e.preventDefault();
        e.stopPropagation();
        setOpen(false);
      }
    }
  };

  const menuEl = open ? (
    <div
      ref={menuRef}
      role="listbox"
      data-testid="themed-combobox-menu"
      data-sm-select-menu="true"
      className="sm-popover"
      style={{
        position: 'fixed',
        zIndex: 9700,
        left: coords.left,
        top: coords.top,
        width: coords.menuW,
        maxWidth: 'calc(100vw - 20px)',
        maxHeight: 256,
        overflowY: 'auto',
        padding: 4,
        boxSizing: 'border-box',
        display: 'flex',
        flexDirection: 'column',
        gap: 1.5,
        visibility: coords.ready || typeof window === 'undefined' ? 'visible' : 'hidden',
      }}
    >
      {filtered.length === 0 ? (
        <div style={{ padding: '6px 8px', fontSize: 11, color: 'var(--sm-text-tertiary)' }}>
          {emptyText}
        </div>
      ) : (
        filtered.map((opt, idx) => {
          const isSelected = opt === value;
          const isHighlighted = idx === highlightIdx;
          return (
            <button
              key={opt}
              type="button"
              role="option"
              aria-selected={isSelected}
              data-sm-tip={opt.length > 22 ? opt : undefined}
              className={`sm-pop-row ${isSelected ? 'is-active' : ''}`}
              onMouseEnter={() => setHighlightIdx(idx)}
              onMouseDown={(e) => e.preventDefault()}
              onClick={() => {
                onChange(opt);
                setOpen(false);
              }}
              style={{
                padding: '4.5px 7px',
                gap: 5,
                fontWeight: isSelected ? 600 : 400,
                fontFamily: mono ? 'var(--font-mono)' : undefined,
                fontSize: 11.4,
                background:
                  !isSelected && isHighlighted
                    ? 'color-mix(in srgb, var(--sm-accent) 14%, transparent)'
                    : undefined,
              }}
            >
              <span style={{ flex: 1, minWidth: 0, textAlign: 'left', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                {opt}
              </span>
              {isSelected && (
                <span style={{ color: 'var(--sm-accent-ink)', display: 'inline-flex', flexShrink: 0 }}>
                  <SfIcon name="checkmark" pt={10.5} />
                </span>
              )}
            </button>
          );
        })
      )}
    </div>
  ) : null;

  return (
    <>
      <div
        ref={hostRef}
        className="sm-combobox"
        data-open={open ? 'true' : 'false'}
        style={{ width, height }}
      >
        <input
          ref={inputRef}
          type="text"
          role="combobox"
          aria-label={ariaLabel}
          aria-expanded={open}
          aria-autocomplete="list"
          autoComplete="off"
          spellCheck={false}
          className="sm-combobox-input"
          value={value}
          placeholder={placeholder}
          style={{ fontFamily: mono ? 'var(--font-mono)' : undefined, fontSize: mono ? 11.5 : 11.8 }}
          onFocus={() => {
            setShowAll(false);
            setOpen(true);
          }}
          onChange={(e) => {
            onChange(e.target.value);
            setShowAll(false);
            setOpen(true);
          }}
          onKeyDown={handleKeyDown}
        />
        <button
          type="button"
          tabIndex={-1}
          aria-label={
            ariaLabel
              ? `${ariaLabel} ${typeof document !== 'undefined' && document.documentElement.lang === 'en' ? 'options' : '列表'}`
              : 'Toggle options'
          }
          className="sm-combobox-toggle"
          onMouseDown={(e) => e.preventDefault()}
          onClick={() => {
            if (open) {
              setOpen(false);
            } else {
              setShowAll(true);
              setOpen(true);
              inputRef.current?.focus();
            }
          }}
        >
          <SfIcon name="chevron.down" pt={9} />
        </button>
      </div>
      {menuEl && (typeof document !== 'undefined' ? createPortal(menuEl, document.body) : menuEl)}
    </>
  );
};

/* ==========================================================================
   ThemedCheckbox — Blueprint-1 SF Icon Checkbox (Replaces native <input type="checkbox">)
   ========================================================================== */

export const ThemedCheckbox: React.FC<{
  checked: boolean;
  onChange: (checked: boolean) => void;
  ariaLabel?: string;
  stopPropagation?: boolean;
}> = ({ checked, onChange, ariaLabel, stopPropagation = false }) => (
  <button
    type="button"
    role="checkbox"
    aria-checked={checked}
    aria-label={ariaLabel}
    className="sm-checkbox-btn"
    style={{ color: checked ? 'var(--sm-accent)' : 'var(--sm-text-tertiary)' }}
    onClick={(e) => {
      if (stopPropagation) e.stopPropagation();
      onChange(!checked);
    }}
  >
    <SfIcon name={checked ? 'checkmark.square.fill' : 'square'} pt={13.5} />
  </button>
);

/* ==========================================================================
   ThemedNumberInput — Blueprint-1 Numeric Field with Stepper (Zero OS Spinners)
   ========================================================================== */

export const ThemedNumberInput: React.FC<{
  value: number;
  min?: number;
  max?: number;
  step?: number;
  ariaLabel?: string;
  height?: number;
  onChange: (value: number) => void;
}> = ({ value, min = 0, max = 99999, step = 1, ariaLabel, height = 30, onChange }) => {
  const clamp = (n: number) => Math.max(min, Math.min(max, n));
  return (
    <div className="sm-number-stepper" style={{ width: '100%', height }}>
      <input
        type="number"
        min={min}
        max={max}
        step={step}
        aria-label={ariaLabel}
        autoComplete="off"
        className="tabular"
        value={value}
        onChange={(e) => onChange(clamp(Number(e.target.value) || min))}
      />
      <button
        type="button"
        tabIndex={-1}
        aria-label={
          ariaLabel
            ? `${ariaLabel} ${typeof document !== 'undefined' && document.documentElement.lang === 'en' ? 'decrease' : '减小'}`
            : 'Decrease'
        }
        className="sm-number-step-btn"
        onClick={() => onChange(clamp(value - step))}
      >
        <SfIcon name="minus" pt={9} />
      </button>
      <button
        type="button"
        tabIndex={-1}
        aria-label={
          ariaLabel
            ? `${ariaLabel} ${typeof document !== 'undefined' && document.documentElement.lang === 'en' ? 'increase' : '增加'}`
            : 'Increase'
        }
        className="sm-number-step-btn"
        onClick={() => onChange(clamp(value + step))}
      >
        <SfIcon name="plus" pt={9} />
      </button>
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
      <SegmentedControl
        variant="clean"
        fullWidth
        height={26}
        value={mode}
        onChange={setMode}
        style={{ marginBottom: 6 }}
        options={[
          { value: 'quick', label: t(lang, '一键保存', 'Quick Save') },
          { value: 'save_as', label: t(lang, '另存为…', 'Save As…') },
        ]}
      />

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
        data-sm-tip={defaultDir}
      >
        {defaultDir}
      </div>
    </CompactPopover>
  );
};

/* ==========================================================================
   ContextMenu (236px, r=10px, Portal-rendered, cascading submenus, exact edge clamp)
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
      children?: ContextMenuEntry[];
      onSelect?: () => void;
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
  const subRef = useRef<HTMLDivElement>(null);
  const [pos, setPos] = useState<{ left: number; top: number }>({ left: x, top: y });
  const [openSub, setOpenSub] = useState<{
    id: string;
    items: ContextMenuEntry[];
    anchorLeft: number;
    anchorRight: number;
    anchorTop: number;
    left: number;
    top: number;
  } | null>(null);

  useEffect(() => {
    if (!open) setOpenSub(null);
  }, [open]);

  useLayoutEffect(() => {
    if (!open || typeof window === 'undefined') return;
    const recompute = () => {
      const vw = window.innerWidth || 1080;
      const vh = window.innerHeight || 700;
      const mw = ref.current?.offsetWidth || width;
      const mh = ref.current?.offsetHeight || Math.min(420, items.length * 26 + 16);
      const hasSubmenus = items.some((e) => e.type !== 'sep' && Boolean(e.children?.length));
      // When menu has submenus and viewport is wide enough, keep a comfortable right runway so submenus open to the RIGHT
      const rightReserve = hasSubmenus && vw >= mw + 190 ? 168 : 10;
      const left = Math.max(10, Math.min(x, Math.max(10, vw - mw - rightReserve)));
      const top = Math.max(10, Math.min(y, Math.max(10, vh - mh - 10)));
      setPos({ left, top });
    };
    recompute();
    window.addEventListener('resize', recompute);
    return () => window.removeEventListener('resize', recompute);
  }, [open, x, y, width, items]);

  useLayoutEffect(() => {
    if (!openSub || typeof window === 'undefined') return;
    const vw = window.innerWidth || 1080;
    const vh = window.innerHeight || 700;
    const subW = subRef.current?.offsetWidth || 120;
    const subH = subRef.current?.offsetHeight || Math.min(320, openSub.items.length * 26 + 14);
    const gap = 3;
    const margin = 8;
    const rightX = openSub.anchorRight + gap;
    const leftX = openSub.anchorLeft - subW - gap;
    const nextLeft =
      rightX + subW <= vw - margin
        ? rightX
        : leftX >= margin
          ? leftX
          : Math.max(margin, Math.min(rightX, vw - subW - margin));
    const nextTop = Math.max(margin, Math.min(openSub.anchorTop - 5, Math.max(margin, vh - subH - margin)));
    if (nextLeft !== openSub.left || nextTop !== openSub.top) {
      setOpenSub((prev) => (prev ? { ...prev, left: Math.round(nextLeft), top: Math.round(nextTop) } : null));
    }
  }, [openSub?.id, openSub?.anchorLeft, openSub?.anchorRight, openSub?.anchorTop, openSub?.items.length]);

  useEffect(() => {
    if (!open) return;
    const onDown = (e: MouseEvent) => {
      const target = e.target as Node | null;
      if (!target) return;
      if (ref.current?.contains(target) || subRef.current?.contains(target)) return;
      onClose();
    };
    const onKey = (e: KeyboardEvent) => {
      if (e.isComposing || e.keyCode === 229) return;
      if (e.key === 'Escape') {
        e.preventDefault();
        e.stopPropagation();
        e.stopImmediatePropagation();
        onClose();
      }
    };
    window.addEventListener('mousedown', onDown, true);
    window.addEventListener('keydown', onKey, true);
    return () => {
      window.removeEventListener('mousedown', onDown, true);
      window.removeEventListener('keydown', onKey, true);
    };
  }, [open, onClose]);

  if (!open) return null;

  const triggerSubmenu = (item: Extract<ContextMenuEntry, { id: string }>, rowEl: HTMLButtonElement) => {
    if (!item.children || item.children.length === 0) {
      setOpenSub(null);
      return;
    }
    const rr = rowEl.getBoundingClientRect();
    const rawMr = ref.current?.getBoundingClientRect() ?? rr;
    const mrLeft = rawMr.width > 0 ? rawMr.left : pos.left;
    const mrRight = rawMr.width > 0 ? rawMr.right : pos.left + width;
    const vw = typeof window !== 'undefined' ? window.innerWidth : 1080;
    const vh = typeof window !== 'undefined' ? window.innerHeight : 700;
    const estW = 112;
    const estH = Math.min(320, item.children.length * 26 + 14);
    const gap = 3;
    const margin = 8;
    const rightX = mrRight + gap;
    const leftX = mrLeft - estW - gap;
    const left =
      rightX + estW <= vw - margin
        ? rightX
        : leftX >= margin
          ? leftX
          : Math.max(margin, Math.min(rightX, vw - estW - margin));
    const top = Math.max(margin, Math.min(rr.top - 5, Math.max(margin, vh - estH - margin)));
    setOpenSub({
      id: item.id,
      items: item.children,
      anchorLeft: mrLeft,
      anchorRight: mrRight,
      anchorTop: rr.top,
      left: Math.round(left),
      top: Math.round(top),
    });
  };

  const renderMenuNode = (
    nodeRef: React.RefObject<HTMLDivElement | null>,
    entries: ContextMenuEntry[],
    left: number,
    top: number,
    zIndex: number,
    allowSub: boolean,
  ) => {
    // 1:1 macOS NSMenu rule: if ANY item in this menu level is checkable, EVERY row reserves
    // the exact same fixed left checkmark gutter so all text labels align on one straight vertical line.
    const hasCheckColumn = entries.some((e) => e.type !== 'sep' && e.checked !== undefined);
    return (
    <div
      ref={nodeRef}
      role="menu"
      data-testid={allowSub ? 'context-menu-primary' : 'context-menu-submenu'}
      className="sm-menu"
      data-has-check-column={hasCheckColumn ? 'true' : 'false'}
      style={{
        position: 'fixed',
        left,
        top,
        width: 'max-content',
        minWidth: allowSub ? Math.min(width, 200) : 84,
        maxWidth: allowSub ? 264 : 260,
        zIndex,
      }}
    >
      {entries.map((item, idx) =>
        item.type === 'sep' ? (
          <div key={`sep-${idx}`} className="sm-menu-sep" />
        ) : (
          <button
            key={item.id}
            type="button"
            role="menuitem"
            disabled={item.disabled}
            className={`sm-menu-item ${item.danger ? 'is-danger' : ''}`}
            style={{
              padding: hasCheckColumn ? '0 10px 0 6px' : '0 10px',
              opacity: item.disabled ? 0.45 : 1,
              background: allowSub && openSub?.id === item.id ? 'var(--sm-accent)' : undefined,
              color: allowSub && openSub?.id === item.id ? 'var(--sm-accent-fg)' : undefined,
            }}
            onMouseEnter={(e) => {
              if (!allowSub || item.disabled) return;
              if (item.children?.length) triggerSubmenu(item, e.currentTarget);
              else setOpenSub(null);
            }}
            onClick={(e) => {
              if (item.disabled) return;
              if (allowSub && item.children?.length) {
                triggerSubmenu(item, e.currentTarget);
                return;
              }
              item.onSelect?.();
              onClose();
            }}
          >
            <span
              style={{
                flex: 1,
                minWidth: 0,
                display: 'inline-flex',
                alignItems: 'center',
                gap: hasCheckColumn ? 5 : 0,
                overflow: 'hidden',
              }}
            >
              {hasCheckColumn && (
                <span
                  data-menu-check-gutter="true"
                  style={{
                    width: 15,
                    height: 15,
                    flexShrink: 0,
                    display: 'inline-flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                  }}
                >
                  {item.checked ? <SfIcon name="checkmark" pt={10.5} /> : null}
                </span>
              )}
              <span
                style={{
                  flex: 1,
                  minWidth: 0,
                  textAlign: 'left',
                  overflow: 'hidden',
                  textOverflow: 'ellipsis',
                  whiteSpace: 'nowrap',
                }}
              >
                {item.label}
              </span>
            </span>
            {item.children?.length ? (
              <span style={{ display: 'inline-flex', alignItems: 'center', justifyContent: 'center', flexShrink: 0, opacity: 0.72 }}>
                <SfIcon name="chevron.right" pt={9.5} />
              </span>
            ) : (
              item.shortcut && <span className="sm-kbd" style={{ flexShrink: 0 }}>{item.shortcut}</span>
            )}
          </button>
        ),
      )}
    </div>
    );
  };

  const content = (
    <>
      {renderMenuNode(ref, items, pos.left, pos.top, 9800, true)}
      {openSub && renderMenuNode(subRef, openSub.items, openSub.left, openSub.top, 9810, false)}
    </>
  );

  return typeof document !== 'undefined' ? createPortal(content, document.body) : content;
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

export function useWindowMaximized(): boolean {
  const [maximized, setMaximized] = useState<boolean>(() => getWindowMaximizedState());
  useEffect(() => {
    setMaximized(getWindowMaximizedState());
    return subscribeWindowMaximized(setMaximized);
  }, []);
  return maximized;
}

export function handleTitlebarDoubleClick(e: React.MouseEvent) {
  const target = e.target as HTMLElement | null;
  if (target?.closest('button, input, select, textarea, a, [role="button"], [data-no-drag="true"]')) {
    return;
  }
  void toggleCurrentWindowMaximize();
}

export const WindowCaptionControls: React.FC<{
  lang: AppLanguageId;
  allowMaximize?: boolean;
  onClose?: () => void;
}> = ({ lang, allowMaximize = true, onClose }) => {
  const maximized = useWindowMaximized();

  useEffect(() => {
    if (!isTauriRuntime() || !allowMaximize) return;
    void refreshWindowMaximizedState();
  }, [allowMaximize]);

  return (
    <div className="sm-caption-group" data-no-drag="true" data-testid="window-caption-controls">
      <button
        type="button"
        className="sm-caption-btn"
        aria-label={t(lang, '最小化', 'Minimize')}
        data-sm-tip={t(lang, '最小化', 'Minimize')}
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
          data-testid="window-maximize-btn"
          aria-label={maximized ? t(lang, '还原', 'Restore') : t(lang, '最大化', 'Maximize')}
          data-sm-tip={maximized ? t(lang, '还原', 'Restore') : t(lang, '最大化', 'Maximize')}
          onClick={() => {
            void toggleCurrentWindowMaximize();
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
        data-sm-tip={t(lang, '关闭', 'Close')}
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

type ResizeDir =
  | 'North'
  | 'South'
  | 'East'
  | 'West'
  | 'NorthEast'
  | 'NorthWest'
  | 'SouthEast'
  | 'SouthWest';

const RESIZE_ZONES: { dir: ResizeDir; cursor: string; style: React.CSSProperties }[] = [
  { dir: 'North', cursor: 'ns-resize', style: { top: 6, left: 24, right: 24, height: 8 } },
  { dir: 'South', cursor: 'ns-resize', style: { bottom: 10, left: 24, right: 24, height: 8 } },
  { dir: 'West', cursor: 'ew-resize', style: { left: 8, top: 22, bottom: 26, width: 8 } },
  { dir: 'East', cursor: 'ew-resize', style: { right: 8, top: 22, bottom: 26, width: 8 } },
  { dir: 'NorthWest', cursor: 'nwse-resize', style: { top: 6, left: 8, width: 16, height: 16 } },
  { dir: 'NorthEast', cursor: 'nesw-resize', style: { top: 6, right: 8, width: 16, height: 16 } },
  { dir: 'SouthWest', cursor: 'nesw-resize', style: { bottom: 10, left: 8, width: 16, height: 16 } },
  { dir: 'SouthEast', cursor: 'nwse-resize', style: { bottom: 10, right: 8, width: 16, height: 16 } },
];

/**
 * 8-direction native Win32 drag-resize handles anchored strictly to the visible `.sm-win` border
 * & 4 rounded corners (for borderless transparent windows with CSS rounded drop shadows).
 * Automatically hidden when maximized via `:root[data-maximized="true"] .sm-resize-handle`.
 */
export const WindowResizeHandles: React.FC<{ enabled: boolean }> = ({ enabled }) => {
  if (!enabled) return null;
  return (
    <>
      {RESIZE_ZONES.map((z) => (
        <div
          key={z.dir}
          className="sm-resize-handle"
          data-testid={`window-resize-handle-${z.dir}`}
          aria-hidden="true"
          onMouseDown={(e) => {
            if (e.button !== 0) return;
            e.preventDefault();
            e.stopPropagation();
            if (isTauriRuntime()) {
              void getCurrentWindow().startResizeDragging(z.dir).catch(() => {});
            }
          }}
          style={{
            position: 'fixed',
            zIndex: 9998,
            cursor: z.cursor,
            background: 'transparent',
            ...z.style,
          }}
        />
      ))}
    </>
  );
};

/* ==========================================================================
   ResponsiveToolbar — ResizeObserver-powered single-row toolbar with
   blueprinted r=10px frosted-glass overflow `···` popover when narrow.
   At default & maximized widths, 100% of items render flat inline (zero `···`).
   ========================================================================== */

export interface ResponsiveToolbarItem {
  id: string;
  /** Pinned items stay visible in the main toolbar even when narrow. */
  pinned?: boolean;
  /** Approximate inline pixel width (default 28px for standard icon button). */
  width?: number;
  /** Optional 1px vertical divider rendered before this item when inline. */
  separatorBefore?: boolean;
  /** Render the inline toolbar control. */
  render: () => React.ReactNode;
  /** Overflow menu metadata when collapsed into `···` popover. */
  overflowLabel: string;
  overflowIcon?: React.ReactNode;
  overflowActive?: boolean;
  overflowDisabled?: boolean;
  onOverflowClick?: () => void;
}

export const ResponsiveToolbar: React.FC<{
  items: ResponsiveToolbarItem[];
  lang: AppLanguageId;
  gap?: number;
  className?: string;
  style?: React.CSSProperties;
  /** Optional override width (primarily for deterministic unit testing). */
  measuredWidthOverride?: number;
  testId?: string;
}> = ({
  items,
  lang,
  gap = 2,
  className,
  style,
  measuredWidthOverride,
  testId,
}) => {
  const hostRef = useRef<HTMLDivElement>(null);
  const moreBtnRef = useRef<HTMLButtonElement>(null);
  const [measuredWidth, setMeasuredWidth] = useState<number>(measuredWidthOverride ?? 9999);
  const [overflowOpen, setOverflowOpen] = useState(false);

  useEffect(() => {
    if (measuredWidthOverride !== undefined) {
      setMeasuredWidth(measuredWidthOverride);
      return;
    }
    const el = hostRef.current;
    if (!el) return;
    const readW = () => {
      const w = el.clientWidth;
      if (w > 0) setMeasuredWidth(w);
    };
    readW();
    if (typeof ResizeObserver === 'undefined') return;
    const ro = new ResizeObserver(() => readW());
    ro.observe(el);
    return () => ro.disconnect();
  }, [measuredWidthOverride]);

  const itemFootprint = (it: ResponsiveToolbarItem) =>
    (it.width ?? 28) + (it.separatorBefore ? 10 : 0) + gap;

  const totalWidth = items.reduce((acc, it) => acc + itemFootprint(it), 0);

  let visibleIds: Set<string>;
  let overflowItems: ResponsiveToolbarItem[] = [];

  if (measuredWidth <= 0 || totalWidth <= measuredWidth + 2) {
    visibleIds = new Set(items.map((it) => it.id));
  } else {
    const pinnedWidth = items
      .filter((it) => it.pinned)
      .reduce((acc, it) => acc + itemFootprint(it), 0);
    // Reserve 30px for the `···` overflow trigger button
    let remaining = Math.max(0, measuredWidth - pinnedWidth - 30);
    visibleIds = new Set(items.filter((it) => it.pinned).map((it) => it.id));
    for (const it of items) {
      if (it.pinned) continue;
      const cost = itemFootprint(it);
      if (cost <= remaining) {
        visibleIds.add(it.id);
        remaining -= cost;
      } else {
        overflowItems.push(it);
      }
    }
  }

  // Close overflow popover automatically if window widens enough to show everything inline
  useEffect(() => {
    if (overflowItems.length === 0 && overflowOpen) {
      setOverflowOpen(false);
    }
  }, [overflowItems.length, overflowOpen]);

  return (
    <div
      ref={hostRef}
      className={className}
      data-testid={testId}
      style={{
        display: 'flex',
        alignItems: 'center',
        gap,
        minWidth: 0,
        flex: 1,
        overflow: 'hidden',
        ...style,
      }}
    >
      {items.map((it, idx) => {
        if (!visibleIds.has(it.id)) return null;
        return (
          <React.Fragment key={it.id}>
            {it.separatorBefore && idx > 0 && (
              <div
                style={{
                  width: 1,
                  height: 14,
                  background: 'var(--sm-border-subtle)',
                  margin: '0 2px',
                  flexShrink: 0,
                }}
              />
            )}
            <div style={{ display: 'inline-flex', alignItems: 'center', flexShrink: 0 }}>
              {it.render()}
            </div>
          </React.Fragment>
        );
      })}
      {overflowItems.length > 0 && (
        <div style={{ position: 'relative', display: 'inline-flex', flexShrink: 0 }}>
          <button
            ref={moreBtnRef}
            type="button"
            className={`sm-icon-btn ${overflowOpen ? 'is-active' : ''}`}
            data-testid={testId ? `${testId}-overflow-btn` : 'responsive-toolbar-overflow-btn'}
            aria-label={t(lang, '更多工具', 'More tools')}
            data-sm-tip={t(lang, '更多工具', 'More tools')}
            onClick={() => setOverflowOpen((v) => !v)}
            style={{ width: 26, height: 26 }}
          >
            <SfIcon name="ellipsis" pt={12} />
          </button>
          <CompactPopover
            open={overflowOpen}
            onClose={() => setOverflowOpen(false)}
            align="right"
            width={200}
          >
            <div
              data-testid={testId ? `${testId}-overflow-menu` : 'responsive-toolbar-overflow-menu'}
              style={{ display: 'flex', flexDirection: 'column', gap: 2 }}
            >
              {overflowItems.map((it) => (
                <button
                  key={it.id}
                  type="button"
                  disabled={it.overflowDisabled}
                  className={`sm-pop-row ${it.overflowActive ? 'is-active' : ''}`}
                  onClick={() => {
                    setOverflowOpen(false);
                    it.onOverflowClick?.();
                  }}
                  style={{
                    padding: '6px 9px',
                    fontSize: 12,
                    opacity: it.overflowDisabled ? 0.45 : 1,
                    cursor: it.overflowDisabled ? 'not-allowed' : 'pointer',
                  }}
                >
                  {it.overflowIcon && (
                    <span style={{ display: 'inline-flex', width: 16, justifyContent: 'center' }}>
                      {it.overflowIcon}
                    </span>
                  )}
                  <span style={{ flex: 1, textAlign: 'left' }}>{it.overflowLabel}</span>
                  {it.overflowActive && <SfIcon name="checkmark" pt={11} />}
                </button>
              ))}
            </div>
          </CompactPopover>
        </div>
      )}
    </div>
  );
};

/* ==========================================================================
   WindowTitlebar — Unified Single-Row Theme-Adapted Titlebar
   Supports 3-column safe grid (when `center` is provided) or flex layout,
   with 18×18 theme-synced BrandLogo, drag region, double-click maximize,
   and 6-theme WindowCaptionControls (`— □/❐ ×`).
   ========================================================================== */

export const WindowTitlebar: React.FC<{
  theme: AppThemeId;
  logo: AppLogoStyleId;
  lang: AppLanguageId;
  title?: React.ReactNode;
  leading?: React.ReactNode;
  center?: React.ReactNode;
  trailing?: React.ReactNode;
  height?: number;
  showBrandLogo?: boolean;
  showCaptionControls?: boolean;
  showCaptionDivider?: boolean;
  testId?: string;
  style?: React.CSSProperties;
}> = ({
  theme,
  logo,
  lang,
  title,
  leading,
  center,
  trailing,
  height = 44,
  showBrandLogo = true,
  showCaptionControls = true,
  showCaptionDivider = false,
  testId,
  style,
}) => {
  const hasCenter = center !== undefined && center !== null;
  return (
    <div
      data-tauri-drag-region
      data-testid={testId}
      className={hasCenter ? 'sm-titlebar sm-titlebar-grid' : 'sm-titlebar sm-titlebar-flex'}
      onMouseDown={handleTitlebarMouseDown}
      onDoubleClick={handleTitlebarDoubleClick}
      style={{
        height,
        ...(hasCenter
          ? {
              display: 'grid',
              gridTemplateColumns: 'minmax(0, 1fr) auto minmax(0, 1fr)',
              alignItems: 'center',
              gap: 10,
            }
          : {
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              gap: 10,
            }),
        ...style,
      }}
    >
      <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8, minWidth: 0, overflow: 'hidden' }}>
        {showBrandLogo && <WindowBrandBadge theme={theme} logo={logo} size={18} />}
        {leading}
        {title !== undefined && title !== null &&
          (typeof title === 'string' ? (
            <strong
              style={{
                fontSize: 'var(--sm-font-title)',
                fontWeight: 600,
                color: 'var(--sm-text-primary)',
                whiteSpace: 'nowrap',
                overflow: 'hidden',
                textOverflow: 'ellipsis',
              }}
            >
              {title}
            </strong>
          ) : (
            title
          ))}
      </div>

      {hasCenter && <div style={{ justifySelf: 'center', display: 'inline-flex', alignItems: 'center' }}>{center}</div>}

      <div
        style={{
          display: 'inline-flex',
          alignItems: 'center',
          gap: 5,
          justifySelf: hasCenter ? 'end' : undefined,
          flexShrink: 0,
        }}
      >
        {trailing}
        {showCaptionControls && showCaptionDivider && trailing && <span className="sm-vdiv" />}
        {showCaptionControls && <WindowCaptionControls lang={lang} />}
      </div>
    </div>
  );
};

/* ==========================================================================
   SegmentedControl — Unified Segmented Switcher ('accent' | 'clean')
   Consolidates .sm-segmented, .sm-seg-clean, and custom segmented pills.
   ========================================================================== */

export interface SegmentedOption<T extends string> {
  value: T;
  label: React.ReactNode;
  sfIcon?: string;
  iconPt?: number;
  disabled?: boolean;
  ariaLabel?: string;
  tip?: string;
}

export function SegmentedControl<T extends string>({
  options,
  value,
  onChange,
  variant = 'accent',
  fullWidth = false,
  height,
  width,
  testId,
  style,
}: {
  options: SegmentedOption<T>[];
  value: T;
  onChange: (next: T) => void;
  variant?: 'accent' | 'clean';
  fullWidth?: boolean;
  height?: number;
  width?: number | string;
  testId?: string;
  style?: React.CSSProperties;
}) {
  const isClean = variant === 'clean';
  const btnHeight = height ? Math.max(20, height - 6) : 24;
  return (
    <div
      role="tablist"
      data-testid={testId}
      className={isClean ? 'sm-seg-clean' : 'sm-segmented'}
      style={{
        width: fullWidth ? '100%' : width,
        height,
        ...style,
      }}
    >
      {options.map((opt) => {
        const active = value === opt.value;
        return (
          <button
            key={opt.value}
            type="button"
            role="tab"
            aria-selected={active}
            aria-label={opt.ariaLabel}
            data-sm-tip={opt.tip}
            data-selected={active ? 'true' : 'false'}
            disabled={opt.disabled}
            className={isClean ? `sm-seg-clean-btn ${active ? 'is-active' : ''}` : 'sm-segmented-btn'}
            style={{
              flex: fullWidth || width ? 1 : undefined,
              height: btnHeight,
              display: 'inline-flex',
              alignItems: 'center',
              justifyContent: 'center',
              gap: 5,
              padding: fullWidth ? '0 6px' : undefined,
              opacity: opt.disabled ? 0.45 : 1,
            }}
            onClick={() => onChange(opt.value)}
          >
            {opt.sfIcon && <SfIcon name={opt.sfIcon} pt={opt.iconPt ?? 11.5} />}
            {opt.label}
          </button>
        );
      })}
    </div>
  );
}

/* ==========================================================================
   ConfirmPopover — Unified Destructive / Secondary Confirmation Popover
   Reused across Clipboard clear history & Recorder discard confirmation.
   ========================================================================== */

export interface ConfirmPopoverAction {
  id: string;
  label: string;
  subtitle?: string;
  variant?: 'default' | 'danger' | 'primary';
  onClick: () => void | Promise<void>;
}

export const ConfirmPopover: React.FC<{
  open: boolean;
  onClose: () => void;
  title: string;
  description: string;
  iconSf?: string;
  tone?: 'danger' | 'warning' | 'default';
  width?: number;
  align?: 'left' | 'right';
  placement?: 'bottom' | 'top';
  actions: ConfirmPopoverAction[];
  cancelLabel?: string;
  testId?: string;
}> = ({
  open,
  onClose,
  title,
  description,
  iconSf = 'exclamationmark.triangle',
  tone = 'danger',
  width = 268,
  align = 'right',
  placement = 'bottom',
  actions,
  cancelLabel,
  testId,
}) => {
  const iconColor =
    tone === 'danger'
      ? 'var(--sm-status-danger)'
      : tone === 'warning'
        ? 'var(--sm-status-warning)'
        : 'var(--sm-accent-ink)';
  return (
    <CompactPopover open={open} onClose={onClose} width={width} align={align} placement={placement} style={{ padding: 12 }}>
      <div data-testid={testId} style={{ display: 'flex', flexDirection: 'column' }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 7 }}>
          {iconSf && (
            <span style={{ color: iconColor, display: 'inline-flex', flexShrink: 0 }}>
              <SfIcon name={iconSf} pt={13} />
            </span>
          )}
          <strong style={{ fontSize: 'var(--sm-font-body)', fontWeight: 600, color: 'var(--sm-text-primary)' }}>
            {title}
          </strong>
        </div>
        <p style={{ margin: '5px 0 9px', fontSize: 'var(--sm-font-caption)', color: 'var(--sm-text-secondary)', lineHeight: 1.45 }}>
          {description}
        </p>
        <div className="sm-hdiv" style={{ marginBottom: 8 }} />
        <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
          {actions.map((act) => {
            const cls =
              act.variant === 'primary'
                ? 'sm-primary-btn'
                : act.variant === 'danger'
                  ? 'sm-secondary-btn is-danger'
                  : 'sm-secondary-btn';
            return (
              <button
                key={act.id}
                type="button"
                className={cls}
                style={
                  act.subtitle
                    ? {
                        height: 'auto',
                        padding: '6px 10px',
                        flexDirection: 'column',
                        alignItems: 'flex-start',
                        gap: 1,
                        textAlign: 'left',
                      }
                    : { justifyContent: 'center' }
                }
                onClick={() => void act.onClick()}
              >
                <span style={{ fontSize: 11.6, fontWeight: 600 }}>{act.label}</span>
                {act.subtitle && (
                  <span style={{ fontSize: 'var(--sm-font-micro)', opacity: act.variant === 'danger' ? 0.85 : 0.78, fontWeight: 400 }}>
                    {act.subtitle}
                  </span>
                )}
              </button>
            );
          })}
          {cancelLabel && (
            <button type="button" className="sm-secondary-btn" style={{ justifyContent: 'center' }} onClick={onClose}>
              {cancelLabel}
            </button>
          )}
        </div>
      </div>
    </CompactPopover>
  );
};

/* ==========================================================================
   ThemedSearchInput — Unified Search Input with Leading Icon, Count & Clear
   ========================================================================== */

export const ThemedSearchInput: React.FC<{
  value: string;
  onChange: (next: string) => void;
  placeholder?: string;
  ariaLabel?: string;
  height?: number;
  countBadge?: number | string;
  showClear?: boolean;
  onClear?: () => void;
  autoFocus?: boolean;
  inputRef?: React.Ref<HTMLInputElement>;
  onKeyDown?: React.KeyboardEventHandler<HTMLInputElement>;
  trailing?: React.ReactNode;
  testId?: string;
  style?: React.CSSProperties;
}> = ({
  value,
  onChange,
  placeholder,
  ariaLabel,
  height = 30,
  countBadge,
  showClear = true,
  onClear,
  autoFocus,
  inputRef,
  onKeyDown,
  trailing,
  testId,
  style,
}) => (
  <div className="sm-search-field" data-testid={testId} style={{ height, ...style }}>
    <span style={{ color: 'var(--sm-text-tertiary)', display: 'inline-flex', flexShrink: 0 }}>
      <SfIcon name="magnifyingglass" pt={12} />
    </span>
    <input
      ref={inputRef}
      type="text"
      autoComplete="off"
      autoFocus={autoFocus}
      value={value}
      aria-label={ariaLabel || placeholder}
      placeholder={placeholder}
      onChange={(e) => onChange(e.target.value)}
      onKeyDown={onKeyDown}
    />
    {showClear && value.length > 0 && (
      <button
        type="button"
        aria-label="Clear search"
        onClick={() => {
          onChange('');
          onClear?.();
        }}
        style={{
          width: 18,
          height: 18,
          borderRadius: 'var(--sm-radius-pill)',
          border: 0,
          background: 'transparent',
          color: 'var(--sm-text-tertiary)',
          display: 'inline-flex',
          alignItems: 'center',
          justifyContent: 'center',
          cursor: 'pointer',
          padding: 0,
          flexShrink: 0,
        }}
      >
        <SfIcon name="xmark" pt={9.5} />
      </button>
    )}
    {countBadge !== undefined && (
      <span className="sm-badge sm-badge-muted tabular" style={{ fontSize: 9.5, padding: '1px 5px', flexShrink: 0 }}>
        {countBadge}
      </span>
    )}
    {trailing}
  </div>
);

/* ==========================================================================
   ThemedSlider — Unified 6-Theme Range Slider ('slender' | 'standard')
   Replaces all raw <input type="range"> elements across business windows.
   ========================================================================== */

export const ThemedSlider: React.FC<{
  value: number;
  min: number;
  max: number;
  step?: number;
  onChange: (next: number) => void;
  ariaLabel: string;
  variant?: 'slender' | 'standard';
  width?: number | string;
  leadingIconSf?: string;
  tip?: string;
  tipPos?: 'top' | 'bottom';
  testId?: string;
  style?: React.CSSProperties;
}> = ({
  value,
  min,
  max,
  step = 1,
  onChange,
  ariaLabel,
  variant = 'standard',
  width = variant === 'slender' ? 58 : 112,
  leadingIconSf,
  tip,
  tipPos,
  testId,
  style,
}) => {
  const clamped = Math.max(min, Math.min(max, value));
  const span = Math.max(0.0001, max - min);
  const ratio = (clamped - min) / span;
  const numWidth = typeof width === 'number' ? width : 58;
  const thumbX = Math.round(ratio * Math.max(8, numWidth - 10));

  if (variant === 'slender') {
    return (
      <span
        data-testid={testId}
        data-sm-tip={tip}
        data-sm-tip-pos={tipPos}
        style={{ display: 'inline-flex', alignItems: 'center', gap: 5, ...style }}
      >
        {leadingIconSf && (
          <span style={{ color: 'var(--sm-text-secondary)', display: 'inline-flex' }}>
            <SfIcon name={leadingIconSf} pt={10.5} />
          </span>
        )}
        <span className="sm-slider-slender" style={{ width }}>
          <span className="sm-slider-slender-track">
            <i className="sm-slider-slender-fill" style={{ width: `${Math.round(ratio * 100)}%` }} />
          </span>
          <i className="sm-slider-slender-thumb" style={{ left: thumbX }} />
          <input
            type="range"
            min={min}
            max={max}
            step={step}
            value={clamped}
            aria-label={ariaLabel}
            onChange={(e) => onChange(Number(e.target.value))}
            style={{ position: 'absolute', inset: 0, opacity: 0, cursor: 'pointer', margin: 0 }}
          />
        </span>
      </span>
    );
  }

  return (
    <input
      type="range"
      data-testid={testId}
      className="sm-range"
      min={min}
      max={max}
      step={step}
      value={clamped}
      aria-label={ariaLabel}
      data-sm-tip={tip}
      data-sm-tip-pos={tipPos}
      onChange={(e) => onChange(Number(e.target.value))}
      style={{ width, ...style }}
    />
  );
};

/* ==========================================================================
   EmptyStateCard — Unified Empty State Surface
   ========================================================================== */

export const EmptyStateCard: React.FC<{
  iconSf?: string;
  title?: string;
  subtitle: string;
  action?: React.ReactNode;
  testId?: string;
  style?: React.CSSProperties;
}> = ({ iconSf, title, subtitle, action, testId, style }) => (
  <div className="sm-empty-card" data-testid={testId} style={style}>
    {iconSf && (
      <span
        style={{
          width: 32,
          height: 32,
          borderRadius: 'var(--sm-radius-control)',
          background: 'var(--sm-control-fill)',
          color: 'var(--sm-text-secondary)',
          display: 'inline-flex',
          alignItems: 'center',
          justifyContent: 'center',
        }}
      >
        <SfIcon name={iconSf} pt={15} />
      </span>
    )}
    {title && (
      <strong style={{ fontSize: 'var(--sm-font-title)', fontWeight: 600, color: 'var(--sm-text-primary)' }}>
        {title}
      </strong>
    )}
    <div style={{ fontSize: 'var(--sm-font-body)', color: 'var(--sm-text-tertiary)', lineHeight: 1.48, maxWidth: 340 }}>
      {subtitle}
    </div>
    {action && <div style={{ marginTop: 4 }}>{action}</div>}
  </div>
);
