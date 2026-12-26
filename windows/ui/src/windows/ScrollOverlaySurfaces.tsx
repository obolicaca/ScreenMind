import React, { useEffect, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { CustomIcon, SfIcon } from '../shared/Icons';
import { t } from '../shared/i18n';
import { emitToast } from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, safeListen } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';

interface ScrollProgressPayload {
  path: string;
  width: number;
  height: number;
  frameCount: number;
  completed: boolean;
  autoPaused?: boolean;
}

/** Transparent `WS_EX_TRANSPARENT` L-bracket border tightly framing the real desktop scroll capture region. */
export const ScrollBorderOverlayWindow: React.FC = () => (
  <div style={{ position: 'fixed', inset: 0, pointerEvents: 'none', boxSizing: 'border-box' }}>
    <div style={{ position: 'fixed', inset: 2, border: '1.5px dashed rgba(56, 189, 248, 0.72)', borderRadius: 4 }} />
    {/* 4-corner 12px L-brackets */}
    {[
      { top: 0, left: 0, borderTop: '3px solid var(--sm-accent)', borderLeft: '3px solid var(--sm-accent)' },
      { top: 0, right: 0, borderTop: '3px solid var(--sm-accent)', borderRight: '3px solid var(--sm-accent)' },
      { bottom: 0, left: 0, borderBottom: '3px solid var(--sm-accent)', borderLeft: '3px solid var(--sm-accent)' },
      { bottom: 0, right: 0, borderBottom: '3px solid var(--sm-accent)', borderRight: '3px solid var(--sm-accent)' },
    ].map((s, idx) => (
      <span key={idx} style={{ position: 'fixed', width: 12, height: 12, ...s }} />
    ))}
  </div>
);

/** Floating draggable 38px non-click-through Scroll Capture HUD anchored below/above the target region. */
export const ScrollHudOverlayWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [direction, setDirection] = useState<'vertical' | 'horizontal'>('vertical');
  const [autoScroll, setAutoScroll] = useState(true);
  const [paused, setPaused] = useState(false);
  const [frames, setFrames] = useState(1);
  const [dims, setDims] = useState<{ w: number; h: number }>({ w: 0, h: 0 });

  useEffect(() => {
    let unlisten: (() => void) | undefined;
    safeListen<ScrollProgressPayload>('screenmind://scroll-progress', (p) => {
      if (!p) return;
      setFrames(p.frameCount);
      setDims({ w: p.width, h: p.height });
      if (p.autoPaused) {
        setAutoScroll(false);
        emitToast(t(lang, '检测到页面触底，已切为手动滚动或点击「完成」', 'Reached scroll end — scroll manually or click Done'));
      }
    }).then((fn) => {
      unlisten = fn;
    });
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        void handleCancel();
      } else if (e.key === 'Enter') {
        void handleFinish('studio');
      } else if (e.code === 'Space') {
        e.preventDefault();
        setPaused((p) => {
          const next = !p;
          void safeInvoke('set_scroll_capture_options', { paused: next });
          return next;
        });
      }
    };
    window.addEventListener('keydown', onKey);
    return () => {
      if (unlisten) unlisten();
      window.removeEventListener('keydown', onKey);
    };
  }, [lang]);

  const handleCancel = async () => {
    await safeInvoke('finish_scroll_capture');
    await safeInvoke('close_scroll_overlay_windows');
  };

  const handleFinish = async (target: 'studio' | 'copy' | 'save' | 'pin') => {
    const res = await safeInvoke<{ path: string; width: number; height: number } | null>('finish_scroll_capture');
    await safeInvoke('close_scroll_overlay_windows');
    if (!res?.path) return;
    if (target === 'copy') {
      await safeInvoke('ingest_capture_to_clipboard', { imagePath: res.path, ocrText: null, copyImageToSystem: true });
      emitToast(t(lang, '已复制滚动长图至剪贴板', 'Copied stitched image to clipboard'));
      return;
    }
    if (target === 'save') {
      const saved = await safeInvoke<string | null>('export_payload', {
        category: 'screenshot',
        format: 'png',
        mode: 'quick',
        sourcePath: res.path,
        textContent: null,
        pngBase64: null,
        suggestedName: null,
      });
      if (saved) emitToast(t(lang, `已保存长图至 ${saved}`, `Saved stitched image to ${saved}`));
      return;
    }
    if (target === 'pin') {
      const dpr = window.devicePixelRatio || 1;
      await safeInvoke('create_pin_window', {
        imagePath: res.path,
        x: null,
        y: null,
        width: Math.min(820, Math.round(res.width / dpr)),
        height: Math.min(720, Math.round(res.height / dpr)),
      });
      return;
    }
    await safeInvoke('open_long_image_studio_window', {
      context: { imagePath: res.path, sourceKind: 'scroll', sourceId: null, startScroll: false },
    });
  };

  return (
    <div
      className="sm-floating-bar"
      onMouseDown={(e) => {
        if ((e.target as HTMLElement).closest('button')) return;
        if (isTauriRuntime()) getCurrentWindow().startDragging().catch(() => {});
      }}
      style={{ position: 'fixed', inset: 3, height: 38, justifyContent: 'space-between', padding: '0 8px', cursor: 'grab' }}
    >
      <div style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
        <button
          type="button"
          className="sm-tile-28"
          data-sm-tip={t(lang, '切换滚动方向', 'Toggle Direction')}
          onClick={() => {
            const next = direction === 'vertical' ? 'horizontal' : 'vertical';
            setDirection(next);
            void safeInvoke('set_scroll_capture_options', { direction: next });
          }}
        >
          <SfIcon name={direction === 'vertical' ? 'arrow.up.and.down' : 'arrow.left.and.right'} pt={12} />
        </button>
        <button
          type="button"
          className={`sm-prop-pill ${autoScroll ? 'is-active' : ''}`}
          onClick={() => {
            const next = !autoScroll;
            setAutoScroll(next);
            void safeInvoke('set_scroll_capture_options', { autoScroll: next });
          }}
        >
          {autoScroll ? t(lang, '自动滚动', 'Auto') : t(lang, '手动滚动', 'Manual')}
        </button>
        <button
          type="button"
          className="sm-tile-28"
          aria-label={paused ? t(lang, '继续', 'Resume') : t(lang, '暂停', 'Pause')}
          onClick={() => {
            const next = !paused;
            setPaused(next);
            void safeInvoke('set_scroll_capture_options', { paused: next });
          }}
        >
          <SfIcon name={paused ? 'play.fill' : 'pause.fill'} pt={11.5} />
        </button>
        <button
          type="button"
          className="sm-tile-28"
          aria-label={t(lang, '重置', 'Reset')}
          onClick={() => {
            void safeInvoke('reset_scroll_capture');
            setFrames(1);
          }}
        >
          <SfIcon name="arrow.counterclockwise" pt={11.5} />
        </button>
        <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 10.5, color: 'var(--sm-text-secondary)', padding: '0 4px' }}>
          {dims.w > 0 ? `${dims.w}×${dims.h} · ${frames}f` : `${frames}f`}
        </span>
      </div>

      <div style={{ display: 'flex', alignItems: 'center', gap: 4 }}>
        <button type="button" className="sm-tile-28" aria-label={t(lang, '贴图', 'Pin')} onClick={() => void handleFinish('pin')}>
          <SfIcon name="pin" pt={12} />
        </button>
        <button type="button" className="sm-tile-28" aria-label={t(lang, '保存', 'Save')} onClick={() => void handleFinish('save')}>
          <CustomIcon name="save_tray" size={14} />
        </button>
        <button type="button" className="sm-tile-28" aria-label={t(lang, '复制', 'Copy')} onClick={() => void handleFinish('copy')}>
          <CustomIcon name="copy_squares" size={14} />
        </button>
        <button type="button" className="sm-tile-28" aria-label={t(lang, '取消', 'Cancel')} onClick={() => void handleCancel()}>
          <SfIcon name="xmark" pt={12} />
        </button>
        <button type="button" className="sm-tile-30-cta" aria-label={t(lang, '完成并编辑', 'Finish & Edit')} onClick={() => void handleFinish('studio')}>
          <SfIcon name="checkmark" pt={12.5} />
        </button>
      </div>
    </div>
  );
};

/** 178px shadowless floating live stitched preview window anchored beside the Scroll Capture region. */
export const ScrollPreviewOverlayWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [previewUrl, setPreviewUrl] = useState<string | null>(null);
  const [meta, setMeta] = useState({ w: 0, h: 0, frames: 1 });

  useEffect(() => {
    let unlisten: (() => void) | undefined;
    safeListen<ScrollProgressPayload>('screenmind://scroll-progress', (p) => {
      if (!p) return;
      setMeta({ w: p.width, h: p.height, frames: p.frameCount });
      if (p.path && isTauriRuntime()) {
        setPreviewUrl(`${convertFileSrc(p.path)}?v=${p.frameCount}_${Date.now()}`);
      }
    }).then((fn) => {
      unlisten = fn;
    });
    return () => {
      if (unlisten) unlisten();
    };
  }, []);

  return (
    <div
      className="sm-floating-panel"
      style={{
        position: 'fixed',
        inset: 4,
        borderRadius: 10,
        padding: 8,
        display: 'flex',
        flexDirection: 'column',
        gap: 6,
        overflow: 'hidden',
      }}
    >
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', fontSize: 10.5, fontWeight: 600 }}>
        <span>{t(lang, '实时拼接预览', 'Live Stitch')}</span>
        <span className="tabular" style={{ fontFamily: 'var(--font-mono)', color: 'var(--sm-text-secondary)' }}>
          {meta.frames}f
        </span>
      </div>
      <div style={{ flex: 1, overflowY: 'auto', borderRadius: 6, background: 'rgba(0,0,0,0.18)', display: 'flex', alignItems: 'flex-start', justifyContent: 'center' }}>
        {previewUrl ? (
          <img src={previewUrl} alt="scroll-live-preview" style={{ width: '100%', height: 'auto', display: 'block' }} />
        ) : (
          <div style={{ padding: 12, fontSize: 10.5, color: 'var(--sm-text-tertiary)', textAlign: 'center', alignSelf: 'center' }}>
            {t(lang, '等待滚动拼接…', 'Waiting for scroll…')}
          </div>
        )}
      </div>
      {meta.w > 0 && (
        <div className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 10, textAlign: 'center', color: 'var(--sm-text-secondary)' }}>
          {meta.w} × {meta.h} px
        </div>
      )}
    </div>
  );
};
