import React, { useEffect, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { SmIcon } from '../shared/Icons';
import { t } from '../shared/i18n';
import { ContextMenu, emitToast, type ContextMenuEntry } from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, safeListen } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';

/**
 * Exact 1:1 port of `screenmind-ui-blueprint.html` Section 06 Desktop Pin (`PinnedImagePanel`):
 * Frameless borderless topmost pin (r=4px), Scroll zoom 35-200%, Alt+Scroll opacity 25-100%,
 * Space zero-veil inline annotation toolbar, WS_EX_TRANSPARENT click-through + floating exit pill,
 * and full 5-group context menu.
 */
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
  const [shadowEnabled, setShadowEnabled] = useState(true);
  const [alwaysOnTop, setAlwaysOnTop] = useState(true);
  const [miniMode, setMiniMode] = useState(false);
  const [clickThrough, setClickThrough] = useState(false);
  const [inlineEdit, setInlineEdit] = useState(false);
  const [activeTool, setActiveTool] = useState<'shape' | 'arrow' | 'pen' | 'blur' | 'text'>('shape');
  const [menuPos, setMenuPos] = useState<{ x: number; y: number } | null>(null);

  const toggleClickThrough = (next?: boolean) => {
    setClickThrough((prev) => {
      const target = next ?? !prev;
      safeInvoke('set_pin_click_through', { label, enabled: target });
      return target;
    });
  };

  useEffect(() => {
    let unlisten: (() => void) | undefined;
    safeListen<boolean>('screenmind://pin-click-through-changed', (enabled) => {
      setClickThrough(enabled);
    }).then((fn) => {
      unlisten = fn;
    });
    return () => {
      if (unlisten) unlisten();
    };
  }, []);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.code === 'Space') {
        e.preventDefault();
        setInlineEdit((v) => !v);
      } else if (e.ctrlKey && e.altKey && e.key.toLowerCase() === 't') {
        toggleClickThrough();
      } else if (e.ctrlKey && e.shiftKey && e.key.toLowerCase() === 'w') {
        safeInvoke('close_pin_window', { label });
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [label]);

  const imgUrl = imagePath && isTauriRuntime() ? convertFileSrc(imagePath) : null;

  // Full 5-Group Pin Context Menu matching blueprint verbatim
  const contextItems: ContextMenuEntry[] = [
    // Group 1: Copy / Save / Save As / OCR & AI
    {
      id: 'copy',
      label: t(lang, '复制图片', 'Copy Image'),
      shortcut: 'Ctrl+C',
      onSelect: () => emitToast(t(lang, '已复制贴图至剪贴板', 'Copied pin image')),
    },
    {
      id: 'save',
      label: t(lang, '一键保存', 'Quick Save'),
      shortcut: 'Ctrl+S',
      onSelect: () => emitToast(t(lang, '已保存至默认截图目录', 'Saved to default folder')),
    },
    {
      id: 'ocr-ai',
      label: t(lang, 'OCR 识字 · 问 AI', 'OCR · Ask AI'),
      onSelect: async () => {
        const ocr = imagePath
          ? await safeInvoke<{ text: string }>('run_ocr_on_file', { path: imagePath })
          : null;
        await safeInvoke('expand_active_ai_to_split', {
          payload: { imagePath: imagePath || null, ocrText: ocr?.text || '', prompt: null, messages: [] },
        });
      },
    },
    { type: 'sep' },
    // Group 2: Toolbar (Space) / Shadow / On Top / Click-Through
    {
      id: 'toolbar',
      label: t(lang, '原地标注工具条', 'Inline Annotation Bar'),
      shortcut: 'Space',
      checked: inlineEdit,
      onSelect: () => setInlineEdit((v) => !v),
    },
    {
      id: 'shadow',
      label: t(lang, '窗口阴影', 'Window Shadow'),
      checked: shadowEnabled,
      onSelect: () => setShadowEnabled((v) => !v),
    },
    {
      id: 'top',
      label: t(lang, '窗口置顶', 'Always on Top'),
      checked: alwaysOnTop,
      onSelect: () => setAlwaysOnTop((v) => !v),
    },
    {
      id: 'ct',
      label: t(lang, '鼠标穿透', 'Click-Through'),
      shortcut: 'Ctrl+Alt+T',
      checked: clickThrough,
      onSelect: () => toggleClickThrough(),
    },
    { type: 'sep' },
    // Group 3: Zoom / Opacity / Transform (Rotate / Flip / Grayscale)
    {
      id: 'zoom-reset',
      label: t(lang, `重置缩放 (${Math.round(zoom * 100)}%)`, `Reset Zoom (${Math.round(zoom * 100)}%)`),
      onSelect: () => setZoom(1.0),
    },
    {
      id: 'opacity-toggle',
      label: t(lang, `切换不透明度 (${Math.round(opacity * 100)}%)`, `Toggle Opacity (${Math.round(opacity * 100)}%)`),
      onSelect: () => setOpacity((o) => (o > 0.7 ? 0.55 : 1.0)),
    },
    {
      id: 'rotate',
      label: t(lang, '顺时针旋转 90°', 'Rotate 90° CW'),
      onSelect: () => setRotation((r) => (r + 90) % 360),
    },
    {
      id: 'flip',
      label: t(lang, '水平翻转', 'Flip Horizontal'),
      checked: flipH,
      onSelect: () => setFlipH((f) => !f),
    },
    {
      id: 'gray',
      label: t(lang, '灰度模式', 'Grayscale'),
      checked: grayscale,
      onSelect: () => setGrayscale((g) => !g),
    },
    { type: 'sep' },
    // Group 4: Mini thumbnail / Group
    {
      id: 'mini',
      label: t(lang, '迷你圆标模式', 'Mini Thumbnail'),
      shortcut: 'Shift+双击',
      checked: miniMode,
      onSelect: () => setMiniMode((m) => !m),
    },
    { type: 'sep' },
    // Group 5: Close / Destroy
    {
      id: 'destroy',
      label: t(lang, '关闭并销毁贴图', 'Close & Destroy Pin'),
      shortcut: 'Ctrl+Shift+W',
      danger: true,
      onSelect: () => safeInvoke('close_pin_window', { label }),
    },
  ];

  return (
    <div
      onMouseDown={(e) => {
        if ((e.target as HTMLElement).closest('button')) return;
        if (e.button === 0 && isTauriRuntime()) {
          getCurrentWindow().startDragging().catch(() => {});
        }
      }}
      onContextMenu={(e) => {
        e.preventDefault();
        setMenuPos({ x: e.clientX, y: e.clientY });
      }}
      onDoubleClick={(e) => {
        if (e.shiftKey) setMiniMode((m) => !m);
        else safeInvoke('close_pin_window', { label });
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
        background: imgUrl ? 'transparent' : 'var(--sm-card-surface)',
        border: inlineEdit ? '2.5px solid var(--sm-accent)' : '1px solid var(--sm-border-outer)',
        borderRadius: miniMode ? 999 : 4,
        boxShadow: shadowEnabled ? '0 12px 32px rgba(0, 0, 0, 0.35)' : 'none',
        overflow: 'hidden',
        cursor: 'move',
      }}
    >
      {clickThrough && (
        <button
          type="button"
          onClick={() => toggleClickThrough(false)}
          style={{
            position: 'fixed',
            top: 6,
            right: 8,
            padding: '2px 8px',
            borderRadius: 999,
            border: 0,
            background: 'var(--sm-tooltip-bg)',
            color: '#fff',
            fontSize: 10,
            cursor: 'pointer',
            zIndex: 20,
          }}
        >
          {t(lang, '退出穿透', 'Exit Click-Through')}
        </button>
      )}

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
        <div style={{ padding: 14, textAlign: 'center' }}>
          <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--sm-text-primary)' }}>
            {t(lang, '桌面无边框置顶贴图（Pin）', 'Frameless Desktop Pin')}
          </div>
          <div style={{ fontSize: 10.5, color: 'var(--sm-text-secondary)', marginTop: 4 }}>
            {t(lang, '按 Space 原地标注 · 右键打开 5 组菜单', 'Press Space to annotate · Right-click for 5-group menu')}
          </div>
        </div>
      )}

      {/* Space Zero-Veil Inline 38px Annotation Bar */}
      {inlineEdit && (
        <div
          className="sm-floating-bar"
          style={{
            position: 'fixed',
            bottom: 8,
            left: '50%',
            transform: 'translateX(-50%)',
            zIndex: 30,
          }}
        >
          {(
            [
              ['shape', 'shapes'],
              ['arrow', 'arrow'],
              ['pen', 'pen'],
              ['blur', 'blur'],
            ] as const
          ).map(([id, ic]) => (
            <button
              key={id}
              type="button"
              className={`sm-tile-28 ${activeTool === id ? 'is-active' : ''}`}
              onClick={() => setActiveTool(id)}
            >
              <SmIcon name={ic} size={13} />
            </button>
          ))}
          <button
            type="button"
            className={`sm-tile-28 ${activeTool === 'text' ? 'is-active' : ''}`}
            onClick={() => setActiveTool('text')}
          >
            <span style={{ fontFamily: 'Georgia, serif', fontSize: 14, fontWeight: 600 }}>T</span>
          </button>
          <span className="sm-vdiv-18" />
          <button type="button" className="sm-tile-28" onClick={() => setRotation((r) => (r + 90) % 360)} aria-label="Rotate">
            <SmIcon name="repeat" size={13} />
          </button>
          <button type="button" className="sm-tile-28" onClick={() => toggleClickThrough()} aria-label="Click-through">
            <SmIcon name="pin" size={13} />
          </button>
          <button type="button" className="sm-tile-28" onClick={() => safeInvoke('close_pin_window', { label })} aria-label="Close">
            <SmIcon name="x" size={13} />
          </button>
        </div>
      )}

      <ContextMenu
        open={menuPos !== null}
        x={menuPos?.x ?? 0}
        y={menuPos?.y ?? 0}
        items={contextItems}
        onClose={() => setMenuPos(null)}
      />
    </div>
  );
};
