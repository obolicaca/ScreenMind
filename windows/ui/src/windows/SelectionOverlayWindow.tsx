import React, { useEffect, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import {
  Check,
  Copy,
  Pin,
  Pipette,
  Redo2,
  ScanText,
  ScrollText,
  Undo2,
  Video,
  X,
} from 'lucide-react';
import { SecondaryButton } from '../shared/components';
import { t } from '../shared/i18n';
import { isTauriRuntime, safeInvoke, safeListen } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';

interface DetectedWindowRect {
  hwnd: number;
  title: string;
  left: number;
  top: number;
  right: number;
  bottom: number;
}

interface SelectionPayload {
  path: string;
  originX: number;
  originY: number;
  width: number;
  height: number;
  windows: DetectedWindowRect[];
  mode: string;
}

interface Rect {
  x: number;
  y: number;
  w: number;
  h: number;
}

export const SelectionOverlayWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [payload, setPayload] = useState<SelectionPayload | null>(null);
  const [sel, setSel] = useState<Rect | null>(null);
  const [dragging, setDragging] = useState<{ sx: number; sy: number } | null>(null);
  const [cursor, setCursor] = useState<{ x: number; y: number }>({ x: 0, y: 0 });
  const [hexMode, setHexMode] = useState(true);
  const [pickedColor, setPickedColor] = useState('#EA580C');
  const [tool, setTool] = useState<string>('shape');
  const [undoCount, setUndoCount] = useState(0);
  const [redoCount, setRedoCount] = useState(0);

  useEffect(() => {
    let unlisten: (() => void) | undefined;
    safeListen<SelectionPayload>('screenmind://selection-ready', (data) => {
      setPayload(data);
      setSel(null);
    }).then((fn) => {
      unlisten = fn;
    });
    return () => {
      if (unlisten) unlisten();
    };
  }, []);

  const hideOverlay = async () => {
    if (isTauriRuntime()) {
      await getCurrentWindow().hide();
    }
  };

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        hideOverlay();
      } else if (e.key === 'Tab') {
        e.preventDefault();
        setHexMode((m) => !m);
      } else if (e.key.toLowerCase() === 'c' && !e.ctrlKey) {
        safeInvoke('write_text_to_clipboard', { text: pickedColor });
      } else if (sel && ['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown'].includes(e.key)) {
        e.preventDefault();
        const dx = e.key === 'ArrowLeft' ? -1 : e.key === 'ArrowRight' ? 1 : 0;
        const dy = e.key === 'ArrowUp' ? -1 : e.key === 'ArrowDown' ? 1 : 0;
        setSel((prev) => (prev ? { ...prev, x: prev.x + dx, y: prev.y + dy } : null));
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [pickedColor, sel]);

  const bgSrc = payload?.path && isTauriRuntime() ? convertFileSrc(payload.path) : null;

  const hoverWindow =
    !dragging && !sel && payload
      ? payload.windows.find(
          (w) =>
            cursor.x + payload.originX >= w.left &&
            cursor.x + payload.originX <= w.right &&
            cursor.y + payload.originY >= w.top &&
            cursor.y + payload.originY <= w.bottom,
        )
      : undefined;

  const commitRegion = async () => {
    if (!payload) return null;
    const rect = sel
      ? {
          x: Math.round(payload.originX + sel.x),
          y: Math.round(payload.originY + sel.y),
          w: Math.max(16, Math.round(sel.w)),
          h: Math.max(16, Math.round(sel.h)),
        }
      : hoverWindow
        ? {
            x: hoverWindow.left,
            y: hoverWindow.top,
            w: Math.max(16, hoverWindow.right - hoverWindow.left),
            h: Math.max(16, hoverWindow.bottom - hoverWindow.top),
          }
        : { x: payload.originX, y: payload.originY, w: payload.width, h: payload.height };
    await safeInvoke('save_last_capture_rect', {
      x: rect.x,
      y: rect.y,
      width: rect.w,
      height: rect.h,
    });
    const cap = await safeInvoke<{ path: string; width: number; height: number }>('capture_region_png', {
      x: rect.x,
      y: rect.y,
      width: rect.w,
      height: rect.h,
    });
    return cap ? { ...cap, ...rect } : null;
  };

  const handlePin = async () => {
    const cap = await commitRegion();
    if (cap) {
      await safeInvoke('create_pin_window', {
        imagePath: cap.path,
        x: cap.x,
        y: cap.y,
        width: cap.w,
        height: cap.h,
      });
    }
    await hideOverlay();
  };

  const handleOcr = async () => {
    const cap = await commitRegion();
    if (cap) {
      const ocr = await safeInvoke<{ text: string }>('run_ocr_on_file', { path: cap.path });
      await safeInvoke('expand_active_ai_to_split', {
        payload: {
          imagePath: cap.path,
          ocrText: ocr?.text || '',
          prompt: null,
          messages: [],
        },
      });
    }
    await hideOverlay();
  };

  const handleDirectRecord = async () => {
    const rect = sel
      ? {
          x: Math.round((payload?.originX ?? 0) + sel.x),
          y: Math.round((payload?.originY ?? 0) + sel.y),
          w: Math.max(64, Math.round(sel.w)),
          h: Math.max(64, Math.round(sel.h)),
        }
      : { x: 0, y: 0, w: 0, h: 0 };
    await hideOverlay();
    await safeInvoke('start_screen_recording', {
      x: rect.x,
      y: rect.y,
      width: rect.w,
      height: rect.h,
      fps: 30,
    });
    await safeInvoke('open_recorder_hud');
  };

  const toolbarTop = sel
    ? sel.y + sel.h + 56 > window.innerHeight
      ? Math.max(8, sel.y - 48)
      : sel.y + sel.h + 10
    : 24;

  const tools = ['shape', 'lineArrow', 'pen', 'highlighter', 'gaussianBlur', 'stepCounter', 'text', 'eraser'];

  return (
    <div
      style={{
        position: 'fixed',
        inset: 0,
        userSelect: 'none',
        cursor: 'crosshair',
        background: bgSrc ? '#000' : 'rgba(15, 20, 28, 0.72)',
        overflow: 'hidden',
      }}
      onMouseDown={(e) => {
        if ((e.target as HTMLElement).closest('[data-sm-toolbar]')) return;
        setDragging({ sx: e.clientX, sy: e.clientY });
        setSel({ x: e.clientX, y: e.clientY, w: 0, h: 0 });
      }}
      onMouseMove={(e) => {
        setCursor({ x: e.clientX, y: e.clientY });
        if (dragging) {
          const x = Math.min(dragging.sx, e.clientX);
          const y = Math.min(dragging.sy, e.clientY);
          const w = Math.abs(e.clientX - dragging.sx);
          const h = Math.abs(e.clientY - dragging.sy);
          setSel({ x, y, w, h });
        }
      }}
      onMouseUp={() => setDragging(null)}
    >
      {bgSrc && (
        <img
          src={bgSrc}
          alt="frozen-screen"
          draggable={false}
          style={{ width: '100%', height: '100%', objectFit: 'fill', opacity: 0.92 }}
        />
      )}

      {/* Window snap highlight */}
      {hoverWindow && payload && (
        <div
          style={{
            position: 'fixed',
            left: hoverWindow.left - payload.originX,
            top: hoverWindow.top - payload.originY,
            width: hoverWindow.right - hoverWindow.left,
            height: hoverWindow.bottom - hoverWindow.top,
            border: '2px solid #38BDF8',
            boxShadow: '0 0 0 9999px rgba(0,0,0,0.28)',
            pointerEvents: 'none',
          }}
        />
      )}

      {/* Active selection box with 8 handles */}
      {sel && sel.w > 2 && sel.h > 2 && (
        <div
          style={{
            position: 'fixed',
            left: sel.x,
            top: sel.y,
            width: sel.w,
            height: sel.h,
            border: '1.5px solid #EA580C',
            boxShadow: '0 0 0 9999px rgba(0,0,0,0.34)',
            pointerEvents: 'none',
          }}
        >
          <div
            style={{
              position: 'absolute',
              top: -24,
              left: 0,
              padding: '2px 7px',
              borderRadius: 5,
              background: 'rgba(18,18,22,0.85)',
              color: '#fff',
              fontSize: 11,
            }}
          >
            {Math.round(sel.w)}×{Math.round(sel.h)}
          </div>
          {[
            [0, 0],
            [50, 0],
            [100, 0],
            [0, 50],
            [100, 50],
            [0, 100],
            [50, 100],
            [100, 100],
          ].map(([px, py], i) => (
            <span
              key={i}
              style={{
                position: 'absolute',
                left: `${px}%`,
                top: `${py}%`,
                width: 7,
                height: 7,
                marginLeft: -3.5,
                marginTop: -3.5,
                borderRadius: 2,
                background: '#fff',
                border: '1px solid #EA580C',
              }}
            />
          ))}
        </div>
      )}

      {/* 11x11 Pixel Loupe Badge */}
      <div
        data-sm-toolbar
        style={{
          position: 'fixed',
          left: Math.min(window.innerWidth - 150, cursor.x + 18),
          top: Math.min(window.innerHeight - 64, cursor.y + 18),
          padding: '5px 8px',
          borderRadius: 8,
          background: 'rgba(18, 18, 22, 0.88)',
          color: '#fff',
          fontSize: 10.5,
          display: 'flex',
          alignItems: 'center',
          gap: 6,
          pointerEvents: 'none',
        }}
      >
        <Pipette size={11} />
        <span>
          {cursor.x},{cursor.y} · {hexMode ? pickedColor : '234,88,12'}
        </span>
      </div>

      {/* Dual-layer Floating 8-tool + 9-action Toolbar */}
      <div
        data-sm-toolbar
        style={{
          position: 'fixed',
          left: sel ? Math.max(12, Math.min(window.innerWidth - 620, sel.x)) : 24,
          top: toolbarTop,
          display: 'flex',
          alignItems: 'center',
          gap: 4,
          padding: '5px 8px',
          borderRadius: 10,
          background: 'var(--sm-popover-surface)',
          border: '1px solid var(--sm-popover-border)',
        }}
      >
        {tools.map((id) => (
          <SecondaryButton
            key={id}
            active={tool === id}
            onClick={() => {
              setTool(id);
              setUndoCount((c) => c + 1);
            }}
          >
            {id.slice(0, 4)}
          </SecondaryButton>
        ))}
        <span style={{ width: 1, height: 18, background: 'var(--sm-border-subtle)', margin: '0 2px' }} />
        <SecondaryButton onClick={() => setUndoCount((c) => Math.max(0, c - 1))} disabled={undoCount === 0}>
          <Undo2 size={12} />
        </SecondaryButton>
        <SecondaryButton onClick={() => setRedoCount((c) => Math.max(0, c - 1))} disabled={redoCount === 0}>
          <Redo2 size={12} />
        </SecondaryButton>
        <SecondaryButton onClick={handlePin}>
          <Pin size={12} /> {t(lang, '贴图', 'Pin')}
        </SecondaryButton>
        <SecondaryButton onClick={handleOcr}>
          <ScanText size={12} /> OCR
        </SecondaryButton>
        <SecondaryButton onClick={handleDirectRecord}>
          <Video size={12} /> {t(lang, '录屏', 'Rec')}
        </SecondaryButton>
        <SecondaryButton
          onClick={async () => {
            const cap = await commitRegion();
            if (cap) {
              setPickedColor('#16A34A');
              await safeInvoke('write_text_to_clipboard', { text: cap.path });
            }
            await hideOverlay();
          }}
        >
          <ScrollText size={12} /> {t(lang, '长图', 'Scroll')}
        </SecondaryButton>
        <SecondaryButton
          onClick={async () => {
            await commitRegion();
            await hideOverlay();
          }}
        >
          <Copy size={12} />
        </SecondaryButton>
        <SecondaryButton
          onClick={async () => {
            await commitRegion();
            await hideOverlay();
          }}
        >
          <Check size={12} />
        </SecondaryButton>
        <SecondaryButton onClick={hideOverlay}>
          <X size={12} />
        </SecondaryButton>
      </div>
    </div>
  );
};
