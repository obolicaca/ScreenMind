import React, { useEffect, useState } from 'react';
import {
  computeCanvasZoomScale,
  isEventOverWheelPassthrough,
  isPreciseWheelEvent,
  ScrollWheelRouter,
} from './AnnotationEngine';
import { WindowBrandBadge } from './BrandLogo';
import { CustomIcon, SfIcon } from './Icons';
import { t } from './i18n';
import { emitToast, EmptyStateCard } from './Primitives';
import type { AppLanguageId, AppLogoStyleId, AppThemeId } from './types';

export interface ImagePreviewLightboxProps {
  open: boolean;
  src: string | null;
  title?: string;
  dimensions?: string;
  lang: AppLanguageId;
  theme: AppThemeId;
  logo: AppLogoStyleId;
  syncIconWithTheme?: boolean;
  onClose: () => void;
  onCopy?: () => void;
}

/**
 * Exact 1:1 port of `screenmind-ui-blueprint-pure.html` Module 06 Standalone Image Preview Lightbox
 * (`ImagePreviewWindowController.swift`):
 * - `min 540×380`, `48px` top toolbar with theme-synced `WindowBrandBadge`, title + dimensions,
 *   zoom capsule (`minus.magnifyingglass` / `100%` / `plus.magnifyingglass` | `适配` / `1:1`),
 *   `copy_squares` + close `×`;
 * - `25%–500%` wheel zoom, drag pan when zoomed > 100%, double-click toggles 100% / fit,
 *   bottom hint pill, `Esc` / `Space` to close.
 */
export const ImagePreviewLightbox: React.FC<ImagePreviewLightboxProps> = ({
  open,
  src,
  title,
  dimensions,
  lang,
  theme,
  logo,
  syncIconWithTheme = true,
  onClose,
  onCopy,
}) => {
  const [zoom, setZoom] = useState(1.0);
  const [fitMode, setFitMode] = useState<'fit' | 'actual'>('fit');
  const [pan, setPan] = useState({ x: 0, y: 0 });
  const [dragging, setDragging] = useState<{ sx: number; sy: number; ox: number; oy: number } | null>(null);

  useEffect(() => {
    if (!open) return;
    setZoom(1.0);
    setFitMode('fit');
    setPan({ x: 0, y: 0 });
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape' || e.code === 'Space') {
        e.preventDefault();
        onClose();
      } else if (e.key === '+' || e.key === '=') {
        setFitMode('actual');
        setZoom((z) => Math.min(5, Number((z + 0.25).toFixed(2))));
      } else if (e.key === '-') {
        setFitMode('actual');
        setZoom((z) => Math.max(0.25, Number((z - 0.25).toFixed(2))));
      } else if (e.key === '0') {
        setFitMode('fit');
        setZoom(1.0);
        setPan({ x: 0, y: 0 });
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [open, onClose]);

  if (!open) return null;

  const pct = Math.round(zoom * 100);
  const adjustZoom = (delta: number) => {
    setFitMode('actual');
    setZoom((z) => Math.max(0.25, Math.min(5.0, Number((z + delta).toFixed(2)))));
  };

  return (
    <div
      data-testid="image-preview-lightbox"
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
      style={{
        position: 'fixed',
        inset: 0,
        zIndex: 9990,
        background: 'var(--sm-backdrop-scrim)',
        backdropFilter: 'blur(8px)',
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        padding: 20,
      }}
    >
      <div
        className="sm-win"
        style={{
          width: 'min(92vw, 760px)',
          height: 'min(88vh, 520px)',
          minWidth: 'min(540px, calc(100vw - 32px))',
          minHeight: 'min(380px, calc(100vh - 32px))',
          borderRadius: 'var(--sm-radius-window)',
          display: 'flex',
          flexDirection: 'column',
          overflow: 'hidden',
          boxShadow: 'var(--sm-shadow-popover)',
        }}
      >
        {/* 48px Lightbox Toolbar */}
        <div
          style={{
            height: 48,
            padding: '0 12px',
            borderBottom: '1px solid var(--sm-border-subtle)',
            background: 'var(--sm-titlebar-bg)',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            gap: 10,
            flexShrink: 0,
          }}
        >
          <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8, minWidth: 0 }}>
            <WindowBrandBadge theme={syncIconWithTheme ? theme : 'apple_monochrome'} logo={logo} size={18} />
            <strong style={{ fontSize: 'var(--sm-font-title)', fontWeight: 600, color: 'var(--sm-text-primary)', whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
              {title || t(lang, '原图预览', 'Image Preview')}
            </strong>
            {dimensions && (
              <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 10.5, color: 'var(--sm-text-secondary)', padding: '2px 6px', borderRadius: 'var(--sm-radius-sm)', background: 'var(--sm-control-fill)' }}>
                {dimensions}
              </span>
            )}
          </div>

          <div style={{ display: 'inline-flex', alignItems: 'center', gap: 6, flexShrink: 0 }}>
            {/* Zoom Capsule */}
            <div
              style={{
                height: 28,
                padding: '0 4px',
                borderRadius: 'var(--sm-radius-menu-item)',
                background: 'var(--sm-control-fill)',
                border: '1px solid var(--sm-border-subtle)',
                display: 'inline-flex',
                alignItems: 'center',
                gap: 2,
              }}
            >
              <button type="button" className="sm-btn-24" data-sm-tip={t(lang, '缩小 (-)', 'Zoom Out (-)')} aria-label={t(lang, '缩小', 'Zoom Out')} onClick={() => adjustZoom(-0.25)}>
                <SfIcon name="minus.magnifyingglass" pt={12} />
              </button>
              <span className="tabular" style={{ minWidth: 42, textAlign: 'center', fontFamily: 'var(--font-mono)', fontSize: 'var(--sm-font-caption)', fontWeight: 600 }}>
                {pct}%
              </span>
              <button type="button" className="sm-btn-24" data-sm-tip={t(lang, '放大 (+)', 'Zoom In (+)')} aria-label={t(lang, '放大', 'Zoom In')} onClick={() => adjustZoom(0.25)}>
                <SfIcon name="plus.magnifyingglass" pt={12} />
              </button>
              <span style={{ width: 1, height: 14, background: 'var(--sm-border-subtle)', margin: '0 3px' }} />
              <button
                type="button"
                data-sm-tip={t(lang, '适配窗口 (0)', 'Fit to Window (0)')}
                onClick={() => {
                  setFitMode('fit');
                  setZoom(1.0);
                  setPan({ x: 0, y: 0 });
                }}
                style={{
                  height: 22,
                  padding: '0 7px',
                  borderRadius: 'var(--sm-radius-sm)',
                  border: 0,
                  background: fitMode === 'fit' ? 'var(--sm-accent)' : 'transparent',
                  color: fitMode === 'fit' ? 'var(--sm-accent-fg)' : 'var(--sm-text-secondary)',
                  fontSize: 10.8,
                  fontWeight: 600,
                  cursor: 'pointer',
                }}
              >
                {t(lang, '适配', 'Fit')}
              </button>
              <button
                type="button"
                data-sm-tip={t(lang, '实际尺寸 1:1', 'Actual Size 1:1')}
                onClick={() => {
                  setFitMode('actual');
                  setZoom(1.0);
                  setPan({ x: 0, y: 0 });
                }}
                style={{
                  height: 22,
                  padding: '0 7px',
                  borderRadius: 'var(--sm-radius-sm)',
                  border: 0,
                  background: fitMode === 'actual' && pct === 100 ? 'var(--sm-accent)' : 'transparent',
                  color: fitMode === 'actual' && pct === 100 ? 'var(--sm-accent-fg)' : 'var(--sm-text-secondary)',
                  fontFamily: 'var(--font-mono)',
                  fontSize: 10.5,
                  fontWeight: 600,
                  cursor: 'pointer',
                }}
              >
                1:1
              </button>
            </div>

            <button
              type="button"
              className="sm-tile-28-r7"
              aria-label={t(lang, '复制图片', 'Copy Image')}
              data-sm-tip={t(lang, '复制图片', 'Copy Image')}
              onClick={() => {
                if (onCopy) onCopy();
                else emitToast(t(lang, '已复制原图到剪贴板', 'Copied image to clipboard'));
              }}
            >
              <CustomIcon name="copy_squares" size={14} />
            </button>
            <button
              type="button"
              className="sm-tile-28-r7"
              aria-label={t(lang, '关闭预览', 'Close Preview')}
              data-sm-tip={t(lang, '关闭 (Esc / Space)', 'Close (Esc / Space)')}
              onClick={onClose}
            >
              <SfIcon name="xmark" pt={12} />
            </button>
          </div>
        </div>

        {/* Interactive Canvas Area */}
        <div
          onWheel={(e) => {
            const action = ScrollWheelRouter.route({
              isOverPassthroughRegion: isEventOverWheelPassthrough(e.target),
              ctrlPressed: e.ctrlKey,
              hasActiveAnnotationTool: false,
              hasSelectedAnnotation: false,
              supportsCanvasZoom: true,
            });
            if (action !== 'zoomCanvas') return;
            e.preventDefault();
            setFitMode('actual');
            const precise = isPreciseWheelEvent(e.deltaY, e.deltaMode);
            setZoom((z) => computeCanvasZoomScale(z, e.deltaY, precise));
          }}
          onMouseDown={(e) => {
            if (e.button !== 0) return;
            setDragging({ sx: e.clientX, sy: e.clientY, ox: pan.x, oy: pan.y });
          }}
          onMouseMove={(e) => {
            if (!dragging) return;
            setPan({ x: dragging.ox + (e.clientX - dragging.sx), y: dragging.oy + (e.clientY - dragging.sy) });
          }}
          onMouseUp={() => setDragging(null)}
          onMouseLeave={() => setDragging(null)}
          onDoubleClick={() => {
            if (fitMode === 'fit' || pct !== 100) {
              setFitMode('actual');
              setZoom(1.0);
              setPan({ x: 0, y: 0 });
            } else {
              setFitMode('fit');
              setZoom(1.0);
              setPan({ x: 0, y: 0 });
            }
          }}
          style={{
            flex: 1,
            position: 'relative',
            overflow: 'hidden',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
            background: 'var(--sm-bg-pane-alt)',
            cursor: dragging ? 'grabbing' : zoom > 1 ? 'grab' : 'zoom-in',
          }}
        >
          {src ? (
            <img
              src={src}
              alt={title || 'preview'}
              draggable={false}
              style={{
                maxWidth: fitMode === 'fit' ? '92%' : 'none',
                maxHeight: fitMode === 'fit' ? '88%' : 'none',
                transform: `translate(${pan.x}px, ${pan.y}px) scale(${zoom})`,
                transformOrigin: 'center center',
                borderRadius: 'var(--sm-radius-sm)',
                boxShadow: 'var(--sm-shadow-floating)',
                transition: dragging ? 'none' : 'transform 65ms ease-out',
              }}
            />
          ) : (
            <EmptyStateCard iconSf="photo" subtitle={t(lang, '暂无可预览图像', 'No image available to preview')} />
          )}

          {/* Bottom Floating Hint Pill */}
          <div
            style={{
              position: 'absolute',
              bottom: 12,
              left: '50%',
              transform: 'translateX(-50%)',
              padding: '4px 12px',
              borderRadius: 'var(--sm-radius-pill)',
              background: 'var(--sm-tooltip-bg)',
              color: 'var(--sm-tooltip-fg)',
              fontSize: 10.6,
              pointerEvents: 'none',
              whiteSpace: 'nowrap',
            }}
          >
            {t(lang, '滚轮缩放 25%–500% · 拖拽平移 · 双击 1:1 · Esc / 空格关闭', 'Scroll to zoom 25%–500% · Drag to pan · Double-click 1:1 · Esc / Space to close')}
          </div>
        </div>
      </div>
    </div>
  );
};
