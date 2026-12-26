import React, { useEffect, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { Eye, FlipHorizontal2, MousePointerClick, RotateCw, X } from 'lucide-react';
import { SecondaryButton } from '../shared/components';
import { isTauriRuntime, safeInvoke } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';

export const PinWindow: React.FC<{
  lang: AppLanguageId;
  label: string;
  imagePath: string;
}> = ({ lang, label, imagePath }) => {
  const [zoom, setZoom] = useState(1.0);
  const [opacity, setOpacity] = useState(1.0);
  const [rotation, setRotation] = useState(0);
  const [flipH, setFlipH] = useState(false);
  const [grayscale, setGrayscale] = useState(false);
  const [miniMode, setMiniMode] = useState(false);
  const [clickThrough, setClickThrough] = useState(false);
  const [inlineEdit, setInlineEdit] = useState(false);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.code === 'Space') {
        e.preventDefault();
        setInlineEdit((v) => !v);
      } else if (e.ctrlKey && e.altKey && e.key.toLowerCase() === 't') {
        setClickThrough((prev) => {
          const next = !prev;
          safeInvoke('set_pin_click_through', { label, enabled: next });
          return next;
        });
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [label]);

  const imgUrl = imagePath && isTauriRuntime() ? convertFileSrc(imagePath) : null;

  return (
    <div
      onMouseDown={(e) => {
        if ((e.target as HTMLElement).closest('button')) return;
        if (isTauriRuntime()) {
          getCurrentWindow().startDragging().catch(() => {});
        }
      }}
      onDoubleClick={(e) => {
        if (e.shiftKey) setMiniMode((m) => !m);
      }}
      onWheel={(e) => {
        if (e.altKey) {
          setOpacity((o) => Math.max(0.25, Math.min(1, o + (e.deltaY < 0 ? 0.05 : -0.05))));
        } else {
          setZoom((z) => Math.max(0.35, Math.min(2.0, z + (e.deltaY < 0 ? 0.08 : -0.08))));
        }
      }}
      style={{
        position: 'fixed',
        inset: 0,
        display: 'flex',
        flexDirection: 'column',
        alignItems: 'center',
        justifyContent: 'center',
        opacity,
        background: 'transparent',
        border: inlineEdit ? '1.5px solid var(--sm-accent)' : '1px solid var(--sm-border-outer)',
        borderRadius: miniMode ? 999 : 8,
        overflow: 'hidden',
        cursor: 'move',
      }}
    >
      {imgUrl ? (
        <img
          src={imgUrl}
          alt="pin"
          draggable={false}
          style={{
            maxWidth: '100%',
            maxHeight: '100%',
            transform: `scale(${zoom}) rotate(${rotation}deg) scaleX(${flipH ? -1 : 1})`,
            filter: grayscale ? 'grayscale(1)' : 'none',
            transition: 'transform 80ms linear',
          }}
        />
      ) : (
        <span style={{ fontSize: 12, color: 'var(--sm-text-primary)', padding: 12 }}>
          {lang === 'zh-Hans' ? '置顶贴图（按 Space 原地标注）' : 'Pinned Image (Space to annotate)'}
        </span>
      )}

      {inlineEdit && (
        <div
          style={{
            position: 'fixed',
            bottom: 8,
            left: '50%',
            transform: 'translateX(-50%)',
            display: 'flex',
            gap: 4,
            padding: '4px 7px',
            borderRadius: 9,
            background: 'var(--sm-popover-surface)',
            border: '1px solid var(--sm-popover-border)',
          }}
        >
          <SecondaryButton onClick={() => setRotation((r) => (r + 90) % 360)}>
            <RotateCw size={12} />
          </SecondaryButton>
          <SecondaryButton active={flipH} onClick={() => setFlipH((f) => !f)}>
            <FlipHorizontal2 size={12} />
          </SecondaryButton>
          <SecondaryButton active={grayscale} onClick={() => setGrayscale((g) => !g)}>
            <Eye size={12} />
          </SecondaryButton>
          <SecondaryButton
            active={clickThrough}
            onClick={() => {
              const next = !clickThrough;
              setClickThrough(next);
              safeInvoke('set_pin_click_through', { label, enabled: next });
            }}
          >
            <MousePointerClick size={12} />
          </SecondaryButton>
          <SecondaryButton onClick={() => safeInvoke('close_pin_window', { label })}>
            <X size={12} />
          </SecondaryButton>
        </div>
      )}
    </div>
  );
};
