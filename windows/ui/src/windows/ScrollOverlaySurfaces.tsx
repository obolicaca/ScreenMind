import React, { useEffect, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { SfIcon } from '../shared/Icons';
import { t } from '../shared/i18n';
import { emitToast } from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, subscribeEvent } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';

interface ScrollProgressPayload {
  path: string;
  width: number;
  height: number;
  frameCount: number;
  completed: boolean;
  autoPaused?: boolean;
  edge?: 'forward' | 'reverse' | 'none';
}

/**
 * Transparent `WS_EX_TRANSPARENT` click-through selection frame matching Blueprint Section 07 (Image 1):
 * - Crisp `2px` selection outline + 4 bold `12px` L-shaped corner brackets (`3.5px`), theme-synced.
 */
export const ScrollBorderOverlayWindow: React.FC = () => (
  <div style={{ position: 'fixed', inset: 0, pointerEvents: 'none', boxSizing: 'border-box' }}>
    <div style={{ position: 'fixed', inset: 1, border: '2px solid var(--sm-selection)', borderRadius: 'var(--sm-radius-xs)' }} />
    {[
      { top: 0, left: 0, borderTop: '3.5px solid var(--sm-selection)', borderLeft: '3.5px solid var(--sm-selection)', borderTopLeftRadius: 3 },
      { top: 0, right: 0, borderTop: '3.5px solid var(--sm-selection)', borderRight: '3.5px solid var(--sm-selection)', borderTopRightRadius: 3 },
      { bottom: 0, left: 0, borderBottom: '3.5px solid var(--sm-selection)', borderLeft: '3.5px solid var(--sm-selection)', borderBottomLeftRadius: 3 },
      { bottom: 0, right: 0, borderBottom: '3.5px solid var(--sm-selection)', borderRight: '3.5px solid var(--sm-selection)', borderBottomRightRadius: 3 },
    ].map((s, idx) => (
      <span key={idx} style={{ position: 'fixed', width: 12, height: 12, ...s }} />
    ))}
  </div>
);

/**
 * Floating draggable 38px Scroll Capture HUD matching:
 * - Exact visual style, height (`38px`), `28×28` tiles, `30×28` accent `✓`, `13pt` SF icons,
 *   `1px` dividers, and 6-theme sync of the Capture primary toolbar (`.sm-floating-bar`, Image 6);
 * - Exact Blueprint Section 07 button set & workflow (Image 1):
 *   Grip | Auto-Scroll | Capture Toggle | Vertical / Horizontal | Reset | Split | Edit | Cancel | Done
 */
export const ScrollHudOverlayWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [direction, setDirection] = useState<'vertical' | 'horizontal'>('vertical');
  const [autoScroll, setAutoScroll] = useState(false);
  const [capturing, setCapturing] = useState(true);
  const [draggingHud, setDraggingHud] = useState(false);

  useEffect(() => {
    const unsub = subscribeEvent<ScrollProgressPayload>('screenmind://scroll-progress', (p) => {
      if (!p) return;
      if (p.autoPaused) {
        setAutoScroll(false);
        emitToast(t(lang, '已滚动到底', 'Reached scroll end'));
      }
    });
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        void handleCancel();
      } else if (e.key === 'Enter') {
        void handleFinish('edit');
      } else if (e.code === 'Space') {
        e.preventDefault();
        setAutoScroll((prev) => {
          const next = !prev;
          void safeInvoke('set_scroll_capture_options', { autoScroll: next });
          return next;
        });
      }
    };
    window.addEventListener('keydown', onKey);
    return () => {
      unsub();
      window.removeEventListener('keydown', onKey);
    };
  }, [lang]);

  const handleCancel = async () => {
    await safeInvoke('finish_scroll_capture');
    await safeInvoke('close_scroll_overlay_windows');
  };

  const handleFinish = async (initialTab: 'edit' | 'split') => {
    const res = await safeInvoke<{ path: string; width: number; height: number } | null>('finish_scroll_capture');
    await safeInvoke('close_scroll_overlay_windows');
    if (!res?.path) return;
    await safeInvoke('open_long_image_studio_window', {
      context: {
        imagePath: res.path,
        sourceKind: 'scroll',
        sourceId: null,
        startScroll: false,
        initialTab,
      },
    });
  };

  const isEdgeOrBlankDrag = (e: React.MouseEvent<HTMLDivElement>) => {
    const target = e.target as HTMLElement;
    const rect = e.currentTarget.getBoundingClientRect();
    const edgePad = 6.5;
    const onEdge =
      e.clientX - rect.left <= edgePad ||
      rect.right - e.clientX <= edgePad ||
      e.clientY - rect.top <= edgePad ||
      rect.bottom - e.clientY <= edgePad;
    if (onEdge) return true;
    return !target.closest('button, input, textarea, [role="button"]');
  };

  return (
    <div
      data-testid="scroll-hud-bar"
      className="sm-floating-bar"
      onMouseDown={(e) => {
        if (e.button !== 0) return;
        if (!isEdgeOrBlankDrag(e)) return;
        e.preventDefault();
        setDraggingHud(true);
        if (isTauriRuntime()) {
          getCurrentWindow()
            .startDragging()
            .finally(() => setDraggingHud(false))
            .catch(() => setDraggingHud(false));
        }
      }}
      onMouseUp={() => setDraggingHud(false)}
      style={{
        position: 'fixed',
        top: 3,
        left: '50%',
        transform: 'translateX(-50%)',
        cursor: draggingHud ? 'grabbing' : 'grab',
      }}
    >
      {/* Auto-scroll toggle (pause.circle / play.circle) — no left grip icon */}
      <button
        type="button"
        className={`sm-tile-28 ${autoScroll ? 'is-soft-active' : ''}`}
        data-sm-tip={autoScroll ? t(lang, '暂停自动滚动 (Space)', 'Pause Auto-Scroll (Space)') : t(lang, '开启自动滚动 (Space)', 'Start Auto-Scroll (Space)')}
        aria-label={autoScroll ? t(lang, '暂停自动滚动', 'Pause Auto-Scroll') : t(lang, '开启自动滚动', 'Start Auto-Scroll')}
        onClick={() => {
          const next = !autoScroll;
          setAutoScroll(next);
          void safeInvoke('set_scroll_capture_options', { autoScroll: next });
        }}
      >
        <SfIcon name={autoScroll ? 'pause.circle' : 'play.circle'} pt={13} />
      </button>

      {/* Capture toggle (viewfinder) */}
      <button
        type="button"
        className={`sm-tile-28 ${capturing ? 'is-soft-active' : ''}`}
        data-sm-tip={capturing ? t(lang, '暂停捕获新帧', 'Pause Capturing') : t(lang, '继续捕获新帧', 'Resume Capturing')}
        aria-label={capturing ? t(lang, '暂停捕获', 'Pause Capturing') : t(lang, '继续捕获', 'Resume Capturing')}
        onClick={() => {
          const next = !capturing;
          setCapturing(next);
          void safeInvoke('set_scroll_capture_options', { paused: !next });
        }}
      >
        <SfIcon name="viewfinder" pt={13} />
      </button>

      <span className="sm-vdiv" />

      {/* Vertical / Horizontal scroll direction */}
      <button
        type="button"
        className={`sm-tile-28 ${direction === 'vertical' ? 'is-soft-active' : ''}`}
        data-sm-tip={t(lang, '纵向滚动拼接', 'Vertical Scroll')}
        aria-label={t(lang, '纵向滚动', 'Vertical Scroll')}
        onClick={() => {
          setDirection('vertical');
          void safeInvoke('set_scroll_capture_options', { direction: 'vertical' });
        }}
      >
        <SfIcon name="arrow.up.and.down" pt={12.5} />
      </button>
      <button
        type="button"
        className={`sm-tile-28 ${direction === 'horizontal' ? 'is-soft-active' : ''}`}
        data-sm-tip={t(lang, '横向滚动拼接', 'Horizontal Scroll')}
        aria-label={t(lang, '横向滚动', 'Horizontal Scroll')}
        onClick={() => {
          setDirection('horizontal');
          void safeInvoke('set_scroll_capture_options', { direction: 'horizontal' });
        }}
      >
        <SfIcon name="arrow.left.and.right" pt={12.5} />
      </button>

      <span className="sm-vdiv" />

      {/* Reset / Image Split / Image Edit */}
      <button
        type="button"
        className="sm-tile-28"
        data-sm-tip={t(lang, '重置已拼接长图', 'Reset Stitched Image')}
        aria-label={t(lang, '重置', 'Reset')}
        onClick={() => void safeInvoke('reset_scroll_capture')}
      >
        <SfIcon name="arrow.counterclockwise" pt={12.5} />
      </button>
      <button
        type="button"
        className="sm-tile-28"
        data-sm-tip={t(lang, '完成并进入图像分割', 'Finish & Split Image')}
        aria-label={t(lang, '图像分割', 'Image Split')}
        onClick={() => void handleFinish('split')}
      >
        <SfIcon name="rectangle.split.2x1" pt={12.5} />
      </button>
      <button
        type="button"
        className="sm-tile-28"
        data-sm-tip={t(lang, '完成并进入图像编辑', 'Finish & Edit Image')}
        aria-label={t(lang, '图像编辑', 'Image Edit')}
        onClick={() => void handleFinish('edit')}
      >
        <SfIcon name="slider.horizontal.below.rectangle" pt={12.5} />
      </button>

      <span className="sm-vdiv" />

      {/* Cancel / Complete */}
      <button
        type="button"
        className="sm-tile-28"
        data-sm-tip={t(lang, '取消滚动截图 (Esc)', 'Cancel (Esc)')}
        aria-label={t(lang, '取消', 'Cancel')}
        onClick={() => void handleCancel()}
      >
        <SfIcon name="xmark" pt={12.5} />
      </button>
      <button
        type="button"
        className="sm-tile-30-cta"
        data-sm-tip={t(lang, '完成滚动截图 (Enter)', 'Finish (Enter)')}
        aria-label={t(lang, '完成', 'Done')}
        onClick={() => void handleFinish('edit')}
      >
        <SfIcon name="checkmark" pt={13} />
      </button>
    </div>
  );
};

/** 178px shadowless floating live stitched preview window matching Blueprint Section 07 (Image 1). */
export const ScrollPreviewOverlayWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [previewUrl, setPreviewUrl] = useState<string | null>(null);
  const [meta, setMeta] = useState<{ w: number; h: number; frames: number; autoPaused: boolean; edge: 'forward' | 'reverse' | 'none' }>({
    w: 0,
    h: 0,
    frames: 1,
    autoPaused: true,
    edge: 'forward',
  });
  const scrollBoxRef = React.useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    const unsubProgress = subscribeEvent<ScrollProgressPayload>('screenmind://scroll-progress', (p) => {
      if (!p) return;
      const edge = p.edge || 'forward';
      setMeta((prev) => ({
        w: p.width,
        h: p.height,
        frames: p.frameCount,
        autoPaused: p.autoPaused ? true : prev.autoPaused,
        edge,
      }));
      if (p.path && isTauriRuntime()) {
        setPreviewUrl(`${convertFileSrc(p.path)}?v=${p.frameCount}_${Date.now()}`);
      }
      // Instant zero-animation scroll anchor: bottom/right on forward stitch, top/left on reverse stitch
      requestAnimationFrame(() => {
        const box = scrollBoxRef.current;
        if (!box) return;
        if (edge === 'reverse') {
          box.scrollTop = 0;
          box.scrollLeft = 0;
        } else if (edge === 'forward') {
          box.scrollTop = box.scrollHeight;
          box.scrollLeft = box.scrollWidth;
        }
      });
    });
    const unsubAuto = subscribeEvent<boolean>('screenmind://scroll-auto-changed', (enabled) => {
      setMeta((prev) => ({ ...prev, autoPaused: !enabled }));
    });
    return () => {
      unsubProgress();
      unsubAuto();
    };
  }, []);

  return (
    <div
      data-testid="scroll-preview-panel"
      className="sm-floating-panel"
      style={{
        position: 'fixed',
        inset: 4,
        borderRadius: 'var(--sm-radius-card)',
        padding: 10,
        display: 'flex',
        flexDirection: 'column',
        gap: 8,
        overflow: 'hidden',
      }}
    >
      <div style={{ display: 'flex', flexDirection: 'column', gap: 3, flexShrink: 0 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 11.8, fontWeight: 600 }}>
          <span style={{ width: 6.5, height: 6.5, borderRadius: '50%', background: 'var(--sm-accent)', flexShrink: 0 }} />
          <span>{t(lang, '滚动截图预览', 'Scroll Preview')}</span>
        </div>
        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', fontSize: 10.5, color: 'var(--sm-text-secondary)' }}>
          <span>{meta.autoPaused ? t(lang, '上下滚动页面', 'Scroll Up / Down') : t(lang, '自动滚动中', 'Auto-Scrolling')}</span>
          <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 10 }}>
            {meta.w > 0 ? `${meta.w} × ${meta.h} px` : `${meta.frames}f`}
          </span>
        </div>
      </div>

      <div
        ref={scrollBoxRef}
        style={{
          flex: 1,
          overflowY: 'auto',
          overflowX: 'hidden',
          borderRadius: 'var(--sm-radius-control)',
          background: 'var(--sm-control-fill)',
          border: '1px solid var(--sm-border-card)',
          display: 'flex',
          alignItems: 'flex-start',
          justifyContent: 'center',
        }}
      >
        {previewUrl ? (
          <img
            src={previewUrl}
            alt="scroll-live-preview"
            onLoad={() => {
              const box = scrollBoxRef.current;
              if (!box) return;
              if (meta.edge === 'reverse') {
                box.scrollTop = 0;
                box.scrollLeft = 0;
              } else if (meta.edge === 'forward') {
                box.scrollTop = box.scrollHeight;
                box.scrollLeft = box.scrollWidth;
              }
            }}
            style={{ width: '100%', height: 'auto', display: 'block' }}
          />
        ) : (
          <div style={{ padding: 12, fontSize: 10.8, color: 'var(--sm-text-tertiary)', textAlign: 'center', alignSelf: 'center' }}>
            {t(lang, '上下滚动页面 / 左右滑动页面', 'Scroll Up/Down or Left/Right')}
          </div>
        )}
      </div>
    </div>
  );
};
